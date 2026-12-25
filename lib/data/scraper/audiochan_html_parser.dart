import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../../core/errors/scraper_exceptions.dart';
import '../models/audio_models.dart';

/// Pure Dart HTML & XML parser for https://audiochan.com public pages.
///
/// Supports both rendered DOM HTML (from SSR or WebView hydration) and
/// public XML sitemaps (`/sitemap.xml`, `/sitemaps/audios-1.xml`).
class AudiochanHtmlParser {
  static const String baseOrigin = 'https://audiochan.com';

  static final RegExp _audienceRegex = RegExp(
    r'^(?:[FMNAT]|NB|TF|TM|A)4(?:[FMNAT]|NB|TF|TM|A)$',
    caseSensitive: false,
  );
  static final RegExp _durationRegex = RegExp(r'^\d{1,2}:\d{2}(?::\d{2})?$');
  static final RegExp _audioFileUrlRegex = RegExp(
    r'https?://[^\s"<>]+\.(?:mp3|m4a|ogg|opus|wav|aac|flac|webm|m3u8)(?:\?[^\s"<>]*)?',
    caseSensitive: false,
  );

  /// Returns `true` when [rawHtml] is an unhydrated client-side SPA shell
  /// (`<div id="app"></div>` without rendered content cards).
  bool isClientRenderedSpaShell(String rawHtml) {
    final doc = html_parser.parse(rawHtml);
    final appRoot = doc.getElementById('app');
    if (appRoot == null) return false;
    final hasArticles = doc.querySelectorAll('article').isNotEmpty;
    final hasHeading = doc.querySelectorAll('h1, h2').isNotEmpty;
    return appRoot.innerHtml.trim().isEmpty && !hasArticles && !hasHeading;
  }

  /// Returns `true` when [rawHtml] contains a Cloudflare Turnstile or bot
  /// verification prompt.
  bool hasVerificationChallenge(String rawHtml) {
    final lower = rawHtml.toLowerCase();
    return lower.contains('verify to continue listening') ||
        lower.contains('cf-turnstile') ||
        lower.contains('verify you are human');
  }

  /// Parses `https://audiochan.com/sitemap.xml` and returns child sitemap URLs.
  List<Uri> parseSitemapIndex(String xmlText) {
    final doc = html_parser.parse(xmlText);
    final urls = <Uri>[];
    for (final loc in doc.querySelectorAll('sitemap > loc, loc')) {
      final text = loc.text.trim();
      final uri = Uri.tryParse(text);
      if (uri != null &&
          uri.host.toLowerCase().endsWith('audiochan.com') &&
          uri.path.endsWith('.xml')) {
        urls.add(uri);
      }
    }
    return urls;
  }

  /// Parses `https://audiochan.com/sitemaps/audios-1.xml` into public
  /// [AudioItem] index entries.
  List<AudioItem> parseSitemapUrls(String xmlText, {int limit = 40}) {
    final doc = html_parser.parse(xmlText);
    final items = <AudioItem>[];
    final urlNodes = doc.querySelectorAll('url');

    for (final node in urlNodes) {
      if (items.length >= limit) break;
      final loc = node.querySelector('loc')?.text.trim() ?? '';
      if (loc.isEmpty) continue;

      final uri = Uri.tryParse(loc);
      if (uri == null) continue;
      final segments = uri.pathSegments;
      if (segments.length < 2) continue;

      final prefix = segments[0];
      if (prefix != 'a' && prefix != 's') continue;
      final id = segments[1];
      if (id.isEmpty) continue;

      final lastMod = node.querySelector('lastmod')?.text.trim();
      final isScript = prefix == 's';
      items.add(
        AudioItem(
          id: id,
          title: isScript ? 'Script #$id' : 'Audio #$id',
          pageUrl: loc,
          creator: const CreatorInfo(username: 'audiochan'),
          kind: isScript ? ContentKind.script : ContentKind.audio,
          audienceBadges: const [],
          isSfw: true,
          tags: const ['Public', 'Sitemap'],
          publishedDate: lastMod,
          isSitemapStub: true,
        ),
      );
    }
    return items;
  }

  /// Parses an Audiochan feed HTML page (`/`, `/s`, or `/search?q=...`).
  List<AudioItem> parseFeedHtml(
    String rawHtml, {
    ContentKind defaultKind = ContentKind.audio,
  }) {
    if (isClientRenderedSpaShell(rawHtml)) {
      throw const HtmlStructureChangedException(
        userMessage:
            'audiochan.com liefert eine Client-Side-SPA ohne vorgerendertes HTML.',
        technicalDetails: 'Detected empty #app container in raw HTTP response.',
        isClientRenderedSpa: true,
      );
    }

    final doc = html_parser.parse(rawHtml);
    final articles = doc.querySelectorAll('article');
    if (articles.isEmpty) {
      throw const HtmlStructureChangedException(
        userMessage:
            'Keine Einträge im HTML gefunden. Möglicherweise hat sich das Seitenlayout geändert.',
        technicalDetails: '0 <article> elements found in parsed DOM.',
      );
    }

    final results = <AudioItem>[];
    final seenIds = <String>{};

    for (final article in articles) {
      final parsed = _parseFeedArticle(article, defaultKind: defaultKind);
      if (parsed != null && seenIds.add(parsed.id)) {
        results.add(parsed);
      }
    }

    if (results.isEmpty) {
      throw HtmlStructureChangedException(
        userMessage:
            'Die Artikel-Karten konnten nicht interpretiert werden (HTML-Struktur geändert).',
        technicalDetails:
            'Found ${articles.length} <article> nodes but 0 valid /a/ or /s/ entries.',
      );
    }

    return results;
  }

  /// Parses a public audio or script detail page (`/a/<id>` or `/s/<id>`).
  AudioDetail parseDetailHtml(
    String rawHtml, {
    required String fallbackId,
    required String pageUrl,
    ContentKind defaultKind = ContentKind.audio,
  }) {
    if (isClientRenderedSpaShell(rawHtml)) {
      throw HtmlStructureChangedException(
        userMessage:
            'Detailseite ist client-seitig gerendert und benötigt DOM-Rendering.',
        technicalDetails: 'Empty #app shell on $pageUrl',
        isClientRenderedSpa: true,
      );
    }

    final doc = html_parser.parse(rawHtml);
    final heading = doc.querySelector('main h1') ?? doc.querySelector('h1');
    final metaTitle = doc
        .querySelector('meta[property="og:title"]')
        ?.attributes['content']
        ?.trim();
    final title = _cleanText(heading?.text) ??
        (metaTitle != null && !metaTitle.toLowerCase().startsWith('audiochan -')
            ? metaTitle
            : null);

    if (title == null || title.isEmpty) {
      throw HtmlStructureChangedException(
        userMessage:
            'Titel und Metadaten der Detailseite konnten nicht gelesen werden.',
        technicalDetails: 'Missing <h1> and content og:title on $pageUrl',
      );
    }

    final mainEl = doc.querySelector('main') ?? doc.body ?? doc.documentElement!;

    // Extract tags and audience badges from header/badge containers (`data-value` or `#`).
    final audienceBadges = <String>[];
    final tags = <String>[];
    bool isSfw = true;

    for (final el in mainEl.querySelectorAll('[data-value], a, button, span')) {
      final dataVal = el.attributes['data-value']?.trim();
      final text = _normalizeTagText(dataVal ?? el.text);
      if (text == null) continue;
      final upper = text.toUpperCase();
      if (upper == 'SFW') {
        isSfw = true;
      } else if (upper == 'NSFW' || upper == '18+') {
        isSfw = false;
      } else if (_audienceRegex.hasMatch(upper)) {
        if (!audienceBadges.contains(upper)) audienceBadges.add(upper);
      } else if (dataVal != null ||
          el.text.trim().startsWith('#') ||
          (el.attributes['href']?.contains('/tags/') ?? false)) {
        if (!tags.contains(text) && tags.length < 24) {
          tags.add(text);
        }
      }
    }

    // Extract creator card (`/u/<username>`).
    final creator = _extractCreator(mainEl);

    // Extract duration timestamp (e.g., `7:43` alongside `0:00`).
    final durationLabel = _extractDurationLabel(mainEl);
    final durationSeconds = parseDurationToSeconds(durationLabel);

    // Extract direct audio link if present in <audio>, <source>, meta, or JSON-LD.
    final directAudioUrl = _extractDirectAudioUrl(doc, rawHtml);

    // Extract description & credits.
    final descriptionParts = <String>[];
    final credits = <String, String>{};
    for (final p in mainEl.querySelectorAll('p')) {
      final t = _cleanText(p.text);
      if (t == null || t.length < 4) continue;
      if (t.toLowerCase().contains('sign in or sign up to leave a comment')) {
        continue;
      }
      if (!descriptionParts.contains(t) && descriptionParts.length < 12) {
        descriptionParts.add(t);
      }
    }

    // Parse structured credits like SCRIPT / SOUND DESIGN / SFX.
    const creditLabels = {'VOICE', 'SCRIPT', 'SOUND DESIGN', 'SFX', 'WRITER'};
    for (final el in mainEl.querySelectorAll('div, dt, span, h3, h4, label')) {
      if (el.children.isNotEmpty) continue;
      final label = _cleanText(el.text)?.toUpperCase();
      if (label != null && creditLabels.contains(label)) {
        final siblingText = _cleanText(el.nextElementSibling?.text);
        if (siblingText != null &&
            !creditLabels.contains(siblingText.toUpperCase()) &&
            siblingText.length <= 120) {
          credits.putIfAbsent(label, () => siblingText);
        }
      }
    }
    final fullTextLines = mainEl.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    for (var i = 0; i < fullTextLines.length - 1; i++) {
      final upper = fullTextLines[i].toUpperCase();
      if (creditLabels.contains(upper)) {
        final next = fullTextLines[i + 1];
        if (!creditLabels.contains(next.toUpperCase()) && next.length <= 120) {
          credits.putIfAbsent(upper, () => next);
        }
      }
    }

    // Extract public comments if present.
    final comments = <CommentItem>[];
    for (final commentEl in mainEl.querySelectorAll(
      '[data-comment], .comment, section li',
    )) {
      final authorLink = commentEl.querySelector('a[href^="/u/"]');
      if (authorLink == null) continue;
      final author = _cleanUsername(authorLink.attributes['href'] ?? authorLink.text);
      final bodyText = _cleanText(commentEl.querySelector('p')?.text);
      if (bodyText != null && bodyText.isNotEmpty) {
        comments.add(CommentItem(author: author, body: bodyText));
      }
    }

    // Related items ("Listeners Also Enjoyed").
    final related = <AudioItem>[];
    for (final article in mainEl.querySelectorAll('article')) {
      final parsed = _parseFeedArticle(article, defaultKind: defaultKind);
      if (parsed != null && parsed.id != fallbackId) {
        related.add(parsed);
      }
    }

    final item = AudioItem(
      id: fallbackId,
      title: title,
      pageUrl: pageUrl,
      creator: creator,
      kind: defaultKind,
      audienceBadges: audienceBadges,
      isSfw: isSfw,
      tags: tags,
      durationSeconds: durationSeconds,
      durationLabel: durationLabel,
      directAudioUrl: directAudioUrl,
    );

    return AudioDetail(
      item: item,
      description: descriptionParts.join('\n\n'),
      credits: credits,
      comments: comments,
      relatedItems: related,
      requiresWebVerification:
          directAudioUrl == null || hasVerificationChallenge(rawHtml),
    );
  }

  /// Parses `/tags` page HTML into grouped [TagCategory] entries.
  List<TagCategory> parseTagsHtml(String rawHtml) {
    if (isClientRenderedSpaShell(rawHtml)) {
      throw const HtmlStructureChangedException(
        userMessage: 'Tags-Seite ist client-seitig gerendert.',
        isClientRenderedSpa: true,
      );
    }

    final doc = html_parser.parse(rawHtml);
    final tags = <TagCategory>[];
    final seen = <String>{};

    const knownFormats = {
      'CYOA',
      'Series',
      'Original',
      'Collab',
      'Improv',
      'Script Fill',
      'Script Offer',
      'Private Script Fill',
      'Verification',
    };

    for (final el in doc.querySelectorAll('main button, main a')) {
      final raw = _cleanText(el.text);
      if (raw == null) continue;
      final normalized = raw.replaceFirst(RegExp(r'^#\s*'), '').trim();
      if (normalized.isEmpty || normalized.length > 40) continue;

      final lower = normalized.toLowerCase();
      if (lower == 'combine tags' ||
          lower == 'cancel' ||
          lower == 'search' ||
          lower == '18+' ||
          lower == 'sign up' ||
          lower == 'audios' ||
          lower == 'scripts' ||
          lower == 'tags') {
        continue;
      }

      if (seen.add(lower)) {
        final isFormat = knownFormats.contains(normalized);
        tags.add(
          TagCategory(
            name: normalized,
            group: isFormat ? 'Formats' : 'Tags',
            isFormat: isFormat,
          ),
        );
      }
    }

    return tags;
  }

  AudioItem? _parseFeedArticle(
    dom.Element article, {
    required ContentKind defaultKind,
  }) {
    final contentLink = article.querySelector('a[href^="/a/"], a[href^="/s/"]') ??
        article.querySelector('h2 a[href], h3 a[href]');
    if (contentLink == null) return null;

    final href = contentLink.attributes['href']?.trim() ?? '';
    final resolvedUri = _resolveUri(href);
    if (resolvedUri == null) return null;

    final segments = resolvedUri.pathSegments;
    if (segments.length < 2) return null;
    final kindSegment = segments[0];
    final id = segments[1];
    if (id.isEmpty || (kindSegment != 'a' && kindSegment != 's')) return null;

    // Live audiochan.com structure puts <h2> inside <a href="/a/<slug>">.
    final title = _cleanText(contentLink.querySelector('h2, h3')?.text) ??
        _cleanText(contentLink.text) ??
        _cleanText(article.querySelector('h2, h3')?.text) ??
        'Audio #$id';

    final kind = kindSegment == 's' ? ContentKind.script : defaultKind;
    final audienceBadges = <String>[];
    final tags = <String>[];
    bool isSfw = true;

    void classifyBadgeOrTag(
      String rawValue, {
      required bool isExplicitContentTag,
      required bool isExplicitStatusTag,
    }) {
      final normalized = _normalizeTagText(rawValue);
      if (normalized == null) return;
      final upper = normalized.toUpperCase();

      if (upper == 'SFW') {
        isSfw = true;
      } else if (upper == 'NSFW' || upper == '18+') {
        isSfw = false;
      } else if (_audienceRegex.hasMatch(upper) ||
          (isExplicitStatusTag && upper.length <= 6)) {
        if (!audienceBadges.contains(upper)) audienceBadges.add(upper);
      } else if (isExplicitContentTag) {
        if (!tags.contains(normalized) && tags.length < 16) {
          tags.add(normalized);
        }
      }
    }

    // 1. Live audiochan.com status/content tag toolbars use `data-value="..."`.
    final statusToolbar = article.querySelector(
      '[role="toolbar"][aria-label*="status tag"]',
    );
    if (statusToolbar != null) {
      for (final el in statusToolbar.querySelectorAll('[data-value]')) {
        final v = el.attributes['data-value'] ?? el.text;
        classifyBadgeOrTag(
          v,
          isExplicitContentTag: false,
          isExplicitStatusTag: true,
        );
      }
    }

    final contentToolbar = article.querySelector(
      '[role="toolbar"][aria-label*="content tag"]',
    );
    if (contentToolbar != null) {
      for (final el in contentToolbar.querySelectorAll('[data-value]')) {
        final v = el.attributes['data-value'] ?? el.text;
        classifyBadgeOrTag(
          v,
          isExplicitContentTag: true,
          isExplicitStatusTag: false,
        );
      }
    }

    // 2. Fallback for generic/SSR HTML or `#Tag` markup.
    if (audienceBadges.isEmpty && tags.isEmpty) {
      for (final chip in article.querySelectorAll('[data-value], button, a, span')) {
        if (chip == contentLink || contentLink.contains(chip)) continue;
        final dataVal = chip.attributes['data-value']?.trim();
        final raw = dataVal ?? chip.text.trim();
        if (raw.isEmpty || raw.length > 36) continue;
        if (raw.startsWith('+') && raw.toLowerCase().contains('more')) continue;

        final isTagSignal = dataVal != null ||
            raw.startsWith('#') ||
            (chip.attributes['href']?.contains('/tags/') ?? false);
        classifyBadgeOrTag(
          raw,
          isExplicitContentTag: isTagSignal,
          isExplicitStatusTag: false,
        );
      }
    }

    final creator = _extractCreator(article);
    final durationLabel = _extractDurationLabel(article);
    final sliderMax = article
        .querySelector('[role="slider"][aria-valuemax]')
        ?.attributes['aria-valuemax'];
    final durationSeconds = parseDurationToSeconds(durationLabel) ??
        (sliderMax != null ? double.tryParse(sliderMax)?.round() : null);

    String? excerpt;
    if (kind == ContentKind.script) {
      for (final p in article.querySelectorAll('p')) {
        final t = _cleanText(p.text);
        if (t != null && t.length >= 12) {
          excerpt = t;
          break;
        }
      }
    }

    final directAudioUrl = _extractDirectAudioFromElement(article);

    return AudioItem(
      id: id,
      title: title,
      pageUrl: resolvedUri.toString(),
      creator: creator,
      kind: kind,
      audienceBadges: audienceBadges,
      isSfw: isSfw,
      tags: tags,
      durationSeconds: durationSeconds,
      durationLabel: durationLabel,
      excerpt: excerpt,
      directAudioUrl: directAudioUrl,
    );
  }

  CreatorInfo _extractCreator(dom.Element container) {
    final userLink = container.querySelector('a[href^="/u/"]');
    final href = userLink?.attributes['href']?.trim();
    final dataUsername = userLink?.attributes['data-username']?.trim();
    final img = userLink?.querySelector('img[src]') ??
        container.querySelector('img[src*="content.audiochan.com"]') ??
        container.querySelector('img[src]');
    final avatarRaw = img?.attributes['src']?.trim();
    final avatarUrl =
        avatarRaw != null ? _resolveUri(avatarRaw)?.toString() : null;

    final rawName = _cleanText(userLink?.text);
    final username = _cleanUsername(dataUsername ?? href ?? rawName ?? 'creator');

    final externalLinks = <String, String>{};
    for (final a in container.querySelectorAll('a[href^="http"]')) {
      final linkHref = a.attributes['href']?.trim();
      final label = _cleanText(a.text);
      if (linkHref != null &&
          label != null &&
          !linkHref.contains('audiochan.com') &&
          externalLinks.length < 6) {
        externalLinks[label] = linkHref;
      }
    }

    return CreatorInfo(
      username: username,
      displayName: (rawName != null && !rawName.startsWith('u/')) ? rawName : null,
      avatarUrl: avatarUrl,
      profileUrl: href != null ? _resolveUri(href)?.toString() : null,
      externalLinks: externalLinks,
    );
  }

  String? _extractDurationLabel(dom.Element container) {
    final explicit = _cleanText(
      container.querySelector('[data-audio-player-duration="true"]')?.text,
    );
    if (explicit != null && _durationRegex.hasMatch(explicit)) {
      return explicit;
    }

    String? candidate;
    for (final el in container.querySelectorAll('span, time, div')) {
      if (el.children.isNotEmpty) continue;
      final t = el.text.trim();
      if (_durationRegex.hasMatch(t) && t != '0:00' && t != '00:00') {
        candidate = t;
      }
    }
    return candidate;
  }

  String? _extractDirectAudioFromElement(dom.Element el) {
    final audio = el.querySelector('audio[src]');
    final src = audio?.attributes['src']?.trim();
    if (src != null && src.isNotEmpty && !src.startsWith('blob:')) {
      return _resolveUri(src)?.toString();
    }
    final source = el.querySelector('audio source[src], source[src]');
    final sourceSrc = source?.attributes['src']?.trim();
    if (sourceSrc != null &&
        sourceSrc.isNotEmpty &&
        !sourceSrc.startsWith('blob:')) {
      return _resolveUri(sourceSrc)?.toString();
    }
    final dataUrl = el.attributes['data-audio-url']?.trim();
    if (dataUrl != null && dataUrl.isNotEmpty) {
      return _resolveUri(dataUrl)?.toString();
    }
    return null;
  }

  String? _extractDirectAudioUrl(dom.Document doc, String rawHtml) {
    final fromDom = _extractDirectAudioFromElement(doc.documentElement!);
    if (fromDom != null) return fromDom;

    final ogAudio = doc
        .querySelector('meta[property="og:audio"], meta[property="og:audio:url"]')
        ?.attributes['content']
        ?.trim();
    if (ogAudio != null && ogAudio.isNotEmpty) {
      return _resolveUri(ogAudio)?.toString();
    }

    // Inspect JSON-LD AudioObject.contentUrl when available.
    for (final script
        in doc.querySelectorAll('script[type="application/ld+json"]')) {
      try {
        final decoded = jsonDecode(script.text);
        final url = _findAudioUrlInJsonLd(decoded);
        if (url != null) return url;
      } catch (_) {
        // Ignore non-JSON or unrelated JSON-LD blocks.
      }
    }

    final regexMatch = _audioFileUrlRegex.firstMatch(rawHtml);
    return regexMatch?.group(0);
  }

  String? _findAudioUrlInJsonLd(dynamic node) {
    if (node is Map) {
      final contentUrl = node['contentUrl'];
      if (contentUrl is String && contentUrl.startsWith('http')) {
        return contentUrl;
      }
      for (final v in node.values) {
        final found = _findAudioUrlInJsonLd(v);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final item in node) {
        final found = _findAudioUrlInJsonLd(item);
        if (found != null) return found;
      }
    }
    return null;
  }

  static int? parseDurationToSeconds(String? label) {
    if (label == null || label.trim().isEmpty) return null;
    final parts = label.trim().split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null)) return null;
    if (parts.length == 2) {
      return parts[0]! * 60 + parts[1]!;
    }
    if (parts.length == 3) {
      return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    }
    return null;
  }

  static Uri? _resolveUri(String raw) {
    if (raw.isEmpty) return null;
    final base = Uri.parse(baseOrigin);
    final parsed = Uri.tryParse(raw);
    if (parsed == null) return null;
    return parsed.hasScheme ? parsed : base.resolveUri(parsed);
  }

  static String? _cleanText(String? input) {
    if (input == null) return null;
    final normalized = input.replaceAll(RegExp(r'\s+'), ' ').trim();
    return normalized.isEmpty ? null : normalized;
  }

  static String? _normalizeTagText(String raw) {
    final cleaned = _cleanText(raw);
    if (cleaned == null) return null;
    final withoutHash = cleaned.replaceFirst(RegExp(r'^#\s*'), '').trim();
    if (withoutHash.isEmpty || withoutHash.length > 32) return null;
    return withoutHash;
  }

  static String _cleanUsername(String raw) {
    var v = raw.trim();
    if (v.startsWith('/u/')) v = v.substring(3);
    if (v.startsWith('u/')) v = v.substring(2);
    final slash = v.indexOf('/');
    if (slash > 0) v = v.substring(0, slash);
    final query = v.indexOf('?');
    if (query > 0) v = v.substring(0, query);
    return v.isEmpty ? 'creator' : v;
  }
}
