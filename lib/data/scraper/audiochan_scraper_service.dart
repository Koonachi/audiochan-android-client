import 'dart:convert';

import '../../core/cache/cache_service.dart';
import '../../core/errors/scraper_exceptions.dart';
import '../../core/network/rate_limited_http_client.dart';
import '../models/audio_models.dart';
import 'audiochan_html_parser.dart';
import 'dom_renderer_service.dart';

/// Service layer responsible for robots.txt-compliant scraping of public
/// audiochan.com pages with caching, rate limiting, and resilient fallbacks.
class AudiochanScraperService {
  AudiochanScraperService({
    required this._httpClient,
    required this._cache,
    AudiochanHtmlParser? parser,
    HtmlPageRenderer? renderer,
  })  : _parser = parser ?? AudiochanHtmlParser(),
        _renderer = renderer ?? WebViewHtmlPageRenderer();

  static const String baseOrigin = 'https://audiochan.com';
  static const Duration feedTtl = Duration(minutes: 10);
  static const Duration detailTtl = Duration(minutes: 30);
  static const Duration tagsTtl = Duration(hours: 6);
  static const Duration sitemapTtl = Duration(hours: 3);

  final RateLimitedHttpClient _httpClient;
  final CacheService _cache;
  final AudiochanHtmlParser _parser;
  final HtmlPageRenderer _renderer;

  /// Scrapes public audio or script feed items from `/` or `/s`.
  ///
  /// Note: `robots.txt` disallows `/*?*sort=` and `/*?*filter=`, so this method
  /// only fetches canonical allowed URLs (`/`, `/s`, `/search?q=...`, and
  /// `/sitemaps/audios-1.xml`) and leaves sorting/filtering to the repository.
  Future<ScrapeResult<List<AudioItem>>> scrapeFeed({
    required ContentKind kind,
    String? searchQuery,
    bool forceRefresh = false,
  }) async {
    final trimmedQuery = searchQuery?.trim() ?? '';
    final Uri targetUri;
    if (trimmedQuery.isNotEmpty) {
      targetUri = Uri.https('audiochan.com', '/search', {'q': trimmedQuery});
    } else if (kind == ContentKind.script) {
      targetUri = Uri.https('audiochan.com', '/s');
    } else {
      targetUri = Uri.https('audiochan.com', '/');
    }

    final cacheKey = 'feed_${kind.name}_${targetUri.toString()}';

    if (!forceRefresh) {
      final cachedRaw = await _cache.get(cacheKey);
      if (cachedRaw != null) {
        final items = _decodeItemList(cachedRaw);
        return ScrapeResult(
          data: items,
          origin: DataOrigin.cachedFresh,
          fetchedAt: DateTime.now(),
        );
      }
    }

    try {
      final html = await _fetchPageHtml(
        targetUri,
        waitForSelector: 'article a[href^="/a/"], article a[href^="/s/"]',
      );

      final items = _parser.parseFeedHtml(html, defaultKind: kind);
      await _cache.put(cacheKey, _encodeItemList(items), feedTtl);
      return ScrapeResult(
        data: items,
        origin: DataOrigin.liveHtml,
        fetchedAt: DateTime.now(),
      );
    } on HtmlStructureChangedException catch (spaErr) {
      // When plain HTTP receives the unhydrated SPA shell and WebView hydration
      // is unavailable (or selectors changed), fall back to the live public
      // sitemap index (`audios-1.xml`) for audio listings.
      if (kind == ContentKind.audio) {
        final sitemapResult = await _trySitemapFallback(
          queryFilter: trimmedQuery,
          reason: spaErr.isClientRenderedSpa
              ? 'Live-Index über sitemap.xml geladen (SPA-Rendering auf diesem Gerät nicht verfügbar).'
              : 'Live-Index über sitemap.xml geladen (HTML-Struktur abweichend).',
        );
        if (sitemapResult != null) {
          await _cache.put(
            cacheKey,
            _encodeItemList(sitemapResult.data),
            feedTtl,
          );
          return sitemapResult;
        }
      }
      return _fallbackToStaleOrThrow(cacheKey, _decodeItemList, spaErr);
    } on ScraperException catch (err) {
      return _fallbackToStaleOrThrow(cacheKey, _decodeItemList, err);
    }
  }

  /// Scrapes a public audio or script detail page (`/a/<id>` or `/s/<id>`).
  Future<ScrapeResult<AudioDetail>> scrapeDetail(
    AudioItem item, {
    bool forceRefresh = false,
  }) async {
    final uri = Uri.parse(item.pageUrl);
    final cacheKey = 'detail_${item.kind.name}_${item.id}';

    if (!forceRefresh) {
      final cachedRaw = await _cache.get(cacheKey);
      if (cachedRaw != null) {
        return ScrapeResult(
          data: AudioDetail.fromJson(
            jsonDecode(cachedRaw) as Map<String, dynamic>,
          ),
          origin: DataOrigin.cachedFresh,
          fetchedAt: DateTime.now(),
        );
      }
    }

    try {
      final html = await _fetchPageHtml(
        uri,
        waitForSelector: 'main h1, h1',
      );
      final parsed = _parser.parseDetailHtml(
        html,
        fallbackId: item.id,
        pageUrl: item.pageUrl,
        defaultKind: item.kind,
      );

      // Merge any metadata already known from the feed card if missing on detail.
      final mergedItem = parsed.item.copyWith(
        audienceBadges: parsed.item.audienceBadges.isNotEmpty
            ? parsed.item.audienceBadges
            : item.audienceBadges,
        tags: parsed.item.tags.isNotEmpty ? parsed.item.tags : item.tags,
        durationSeconds: parsed.item.durationSeconds ?? item.durationSeconds,
        durationLabel: parsed.item.durationLabel ?? item.durationLabel,
        directAudioUrl: parsed.item.directAudioUrl ?? item.directAudioUrl,
      );

      final detail = AudioDetail(
        item: mergedItem,
        description: parsed.description,
        credits: parsed.credits,
        comments: parsed.comments,
        relatedItems: parsed.relatedItems,
        requiresWebVerification: parsed.requiresWebVerification,
      );

      await _cache.put(cacheKey, jsonEncode(detail.toJson()), detailTtl);
      return ScrapeResult(
        data: detail,
        origin: DataOrigin.liveHtml,
        fetchedAt: DateTime.now(),
      );
    } on HtmlStructureChangedException catch (err) {
      final stale = await _cache.getStale(cacheKey);
      if (stale != null) {
        return ScrapeResult(
          data: AudioDetail.fromJson(
            jsonDecode(stale.value) as Map<String, dynamic>,
          ),
          origin: DataOrigin.cachedStaleOffline,
          fetchedAt: stale.storedAt,
          warningMessage:
              'Aus dem Cache geladen (${err.userMessage})',
        );
      }

      // Return a graceful partial detail view backed by feed metadata + link.
      return ScrapeResult(
        data: AudioDetail(
          item: item,
          description: item.excerpt ??
              'Diese Detailseite wird auf audiochan.com client-seitig gerendert. Öffne die Originalseite im In-App-Browser, um Beschreibung, Kommentare und den geschützten Audio-Stream direkt anzusehen.',
          requiresWebVerification: item.directAudioUrl == null,
        ),
        origin: DataOrigin.liveSitemap,
        fetchedAt: DateTime.now(),
        warningMessage: err.userMessage,
      );
    } on ScraperException catch (err) {
      return _fallbackToStaleOrThrow(
        cacheKey,
        (raw) => AudioDetail.fromJson(jsonDecode(raw) as Map<String, dynamic>),
        err,
      );
    }
  }

  /// Scrapes public format & tag categories from `/tags`.
  Future<ScrapeResult<List<TagCategory>>> scrapeTags({
    bool forceRefresh = false,
  }) async {
    const cacheKey = 'tags_public_v1';
    if (!forceRefresh) {
      final cached = await _cache.get(cacheKey);
      if (cached != null) {
        return ScrapeResult(
          data: _decodeTagList(cached),
          origin: DataOrigin.cachedFresh,
          fetchedAt: DateTime.now(),
        );
      }
    }

    final uri = Uri.https('audiochan.com', '/tags');
    try {
      final html = await _fetchPageHtml(
        uri,
        waitForSelector: 'main button, main a[href*="/tags"]',
      );
      final parsed = _parser.parseTagsHtml(html);
      if (parsed.isNotEmpty) {
        await _cache.put(cacheKey, _encodeTagList(parsed), tagsTtl);
        return ScrapeResult(
          data: parsed,
          origin: DataOrigin.liveHtml,
          fetchedAt: DateTime.now(),
        );
      }
    } on ScraperException {
      final stale = await _cache.getStale(cacheKey);
      if (stale != null) {
        return ScrapeResult(
          data: _decodeTagList(stale.value),
          origin: DataOrigin.cachedStaleOffline,
          fetchedAt: stale.storedAt,
          warningMessage: 'Offline-Cache für Kategorien/Tags aktiv.',
        );
      }
    }

    // Well-known public Audiochan formats & SFW tags as resilient baseline.
    return ScrapeResult(
      data: defaultAudiochanTags,
      origin: DataOrigin.liveSitemap,
      fetchedAt: DateTime.now(),
      warningMessage:
          'Standard-Kategorien von audiochan.com angezeigt (Live-Tags beim nächsten Online-Render aktualisiert).',
    );
  }

  /// Fetches the live public XML sitemap index (`https://audiochan.com/sitemap.xml`
  /// -> `sitemaps/audios-1.xml`) using plain HTTP + XML/HTML parser.
  Future<List<AudioItem>> scrapeSitemapAudios({int limit = 40}) async {
    const sitemapCacheKey = 'sitemap_audios_1_xml';
    final cachedXml = await _cache.get(sitemapCacheKey);
    if (cachedXml != null) {
      return _parser.parseSitemapUrls(cachedXml, limit: limit);
    }

    final indexResp = await _httpClient.get(
      Uri.https('audiochan.com', '/sitemap.xml'),
      expectHtml: false,
    );
    final childMaps = _parser.parseSitemapIndex(indexResp.body);
    final targetMap = childMaps.firstWhere(
      (u) => u.path.contains('audios'),
      orElse: () => Uri.https('audiochan.com', '/sitemaps/audios-1.xml'),
    );

    final audiosResp = await _httpClient.get(targetMap, expectHtml: false);
    await _cache.put(sitemapCacheKey, audiosResp.body, sitemapTtl);
    return _parser.parseSitemapUrls(audiosResp.body, limit: limit);
  }

  Future<String> _fetchPageHtml(
    Uri uri, {
    required String waitForSelector,
  }) async {
    final response = await _httpClient.get(uri, expectHtml: true);
    final rawHtml = response.body;

    if (!_parser.isClientRenderedSpaShell(rawHtml)) {
      return rawHtml;
    }

    // Page is a client-side React SPA; render the robots.txt-allowed URL via
    // our rate-limited WebView extractor on Android so package:html can parse
    // the real public DOM.
    final rendered = await _httpClient.runSerializedForUri<String?>(
      uri,
      () => _renderer.renderHtml(uri, waitForSelector: waitForSelector),
    );

    if (rendered != null &&
        rendered.trim().isNotEmpty &&
        !_parser.isClientRenderedSpaShell(rendered)) {
      return rendered;
    }

    return rawHtml;
  }

  Future<ScrapeResult<List<AudioItem>>?> _trySitemapFallback({
    required String queryFilter,
    required String reason,
  }) async {
    try {
      var items = await scrapeSitemapAudios(limit: 40);
      if (queryFilter.isNotEmpty) {
        final q = queryFilter.toLowerCase();
        items = items
            .where(
              (i) =>
                  i.id.toLowerCase().contains(q) ||
                  i.title.toLowerCase().contains(q),
            )
            .toList();
      }
      if (items.isNotEmpty) {
        return ScrapeResult(
          data: items,
          origin: DataOrigin.liveSitemap,
          fetchedAt: DateTime.now(),
          warningMessage: reason,
        );
      }
    } catch (_) {
      // Ignore secondary fallback failure and let caller handle primary error.
    }
    return null;
  }

  Future<ScrapeResult<T>> _fallbackToStaleOrThrow<T>(
    String cacheKey,
    T Function(String) decoder,
    ScraperException error,
  ) async {
    final stale = await _cache.getStale(cacheKey);
    if (stale != null) {
      return ScrapeResult(
        data: decoder(stale.value),
        origin: DataOrigin.cachedStaleOffline,
        fetchedAt: stale.storedAt,
        warningMessage: 'Offline-Cache angezeigt: ${error.userMessage}',
      );
    }
    throw error;
  }

  String _encodeItemList(List<AudioItem> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  List<AudioItem> _decodeItemList(String raw) => (jsonDecode(raw) as List)
      .map((e) => AudioItem.fromJson(e as Map<String, dynamic>))
      .toList();

  String _encodeTagList(List<TagCategory> tags) =>
      jsonEncode(tags.map((e) => e.toJson()).toList());

  List<TagCategory> _decodeTagList(String raw) => (jsonDecode(raw) as List)
      .map((e) => TagCategory.fromJson(e as Map<String, dynamic>))
      .toList();

  static const List<TagCategory> defaultAudiochanTags = [
    TagCategory(name: 'CYOA', group: 'Formats', isFormat: true),
    TagCategory(name: 'Series', group: 'Formats', isFormat: true),
    TagCategory(name: 'Original', group: 'Formats', isFormat: true),
    TagCategory(name: 'Collab', group: 'Formats', isFormat: true),
    TagCategory(name: 'Improv', group: 'Formats', isFormat: true),
    TagCategory(name: 'Script Fill', group: 'Formats', isFormat: true),
    TagCategory(name: 'Script Offer', group: 'Formats', isFormat: true),
    TagCategory(name: 'Private Script Fill', group: 'Formats', isFormat: true),
    TagCategory(name: 'Verification', group: 'Formats', isFormat: true),
    TagCategory(name: 'ASMR', group: 'Popular Tags'),
    TagCategory(name: 'Comfort', group: 'Popular Tags'),
    TagCategory(name: 'Roleplay', group: 'Popular Tags'),
    TagCategory(name: 'Sleep Aid', group: 'Popular Tags'),
    TagCategory(name: 'Binaural', group: 'Popular Tags'),
    TagCategory(name: 'Whispering', group: 'Popular Tags'),
    TagCategory(name: 'Fantasy', group: 'Popular Tags'),
    TagCategory(name: 'Sci-Fi', group: 'Popular Tags'),
    TagCategory(name: 'Slice of Life', group: 'Popular Tags'),
    TagCategory(name: 'Storytelling', group: 'Popular Tags'),
    TagCategory(name: 'Wholesome', group: 'Popular Tags'),
    TagCategory(name: 'Soundscape', group: 'Popular Tags'),
  ];
}
