import 'package:shared_preferences/shared_preferences.dart';

import '../../core/cache/cache_service.dart';
import '../../core/network/rate_limited_http_client.dart';
import '../../core/network/robots_txt_service.dart';
import '../models/audio_models.dart';
import '../scraper/audiochan_scraper_service.dart';

/// Parsed query tokens supporting Audiochan's native search shortcut syntax:
/// `u/creator`, `#tag`, `!blockedTag`, `a/audioTitle`, `s/scriptTitle`.
class ParsedSearchQuery {
  const ParsedSearchQuery({
    required this.freeTextTerms,
    required this.creatorFilter,
    required this.requiredTags,
    required this.blockedTags,
    required this.forcedKind,
  });

  final List<String> freeTextTerms;
  final String? creatorFilter;
  final List<String> requiredTags;
  final List<String> blockedTags;
  final ContentKind? forcedKind;

  factory ParsedSearchQuery.parse(String raw) {
    final freeText = <String>[];
    String? creator;
    final reqTags = <String>[];
    final blkTags = <String>[];
    ContentKind? forcedKind;

    for (final token in raw.trim().split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      if (token.startsWith('u/') && token.length > 2) {
        creator = token.substring(2).toLowerCase();
      } else if (token.startsWith('#') && token.length > 1) {
        reqTags.add(token.substring(1).toLowerCase());
      } else if (token.startsWith('!') && token.length > 1) {
        blkTags.add(token.substring(1).toLowerCase());
      } else if (token.startsWith('a/') && token.length > 2) {
        forcedKind = ContentKind.audio;
        freeText.add(token.substring(2).toLowerCase());
      } else if (token.startsWith('s/') && token.length > 2) {
        forcedKind = ContentKind.script;
        freeText.add(token.substring(2).toLowerCase());
      } else {
        freeText.add(token.toLowerCase());
      }
    }

    return ParsedSearchQuery(
      freeTextTerms: freeText,
      creatorFilter: creator,
      requiredTags: reqTags,
      blockedTags: blkTags,
      forcedKind: forcedKind,
    );
  }
}

/// Clean repository interface decoupling the Flutter UI from scraping & HTTP.
abstract class AudiochanRepository {
  Future<ScrapeResult<List<AudioItem>>> getFeed(
    FeedFilter filter, {
    bool forceRefresh = false,
  });

  Future<ScrapeResult<AudioDetail>> getDetail(
    AudioItem item, {
    bool forceRefresh = false,
  });

  Future<ScrapeResult<List<TagCategory>>> getTags({bool forceRefresh = false});

  Future<Set<String>> getFavoriteIds();
  Future<Set<String>> toggleFavorite(String itemId);

  Future<void> clearCache();
  CacheStats get cacheStats;
  NetworkStats get networkStats;
  RobotsPolicy? get robotsPolicy;
  Future<RobotsPolicy> refreshRobotsPolicy();
}

/// Default implementation backed by [AudiochanScraperService] and local storage.
class DefaultAudiochanRepository implements AudiochanRepository {
  DefaultAudiochanRepository({
    required this._scraper,
    required this._cache,
    required this._httpClient,
    required this._robotsService,
  });

  static const String _favoritesKey = 'ac_favorites_v1';

  final AudiochanScraperService _scraper;
  final CacheService _cache;
  final RateLimitedHttpClient _httpClient;
  final RobotsTxtService _robotsService;

  Set<String>? _favoritesCache;

  @override
  Future<ScrapeResult<List<AudioItem>>> getFeed(
    FeedFilter filter, {
    bool forceRefresh = false,
  }) async {
    final parsedQuery = ParsedSearchQuery.parse(filter.query);
    final effectiveKind = parsedQuery.forcedKind ?? filter.kind;

    // Pass clean search text (without disallowed sort/filter query params).
    final remoteQuery = [
      ...parsedQuery.freeTextTerms,
      if (parsedQuery.creatorFilter != null) 'u/${parsedQuery.creatorFilter}',
      ...parsedQuery.requiredTags.map((t) => '#$t'),
      ...filter.selectedTags.map((t) => '#$t'),
    ].join(' ');

    final rawResult = await _scraper.scrapeFeed(
      kind: effectiveKind,
      searchQuery: remoteQuery.isEmpty ? null : remoteQuery,
      forceRefresh: forceRefresh,
    );

    final filtered = applyFilterAndSort(rawResult.data, filter, parsedQuery);
    return ScrapeResult(
      data: filtered,
      origin: rawResult.origin,
      fetchedAt: rawResult.fetchedAt,
      warningMessage: rawResult.warningMessage,
    );
  }

  @override
  Future<ScrapeResult<AudioDetail>> getDetail(
    AudioItem item, {
    bool forceRefresh = false,
  }) {
    return _scraper.scrapeDetail(item, forceRefresh: forceRefresh);
  }

  @override
  Future<ScrapeResult<List<TagCategory>>> getTags({bool forceRefresh = false}) {
    return _scraper.scrapeTags(forceRefresh: forceRefresh);
  }

  /// Applies client-side filtering & sorting (keeping server requests strictly
  /// compliant with `Disallow: /*?*sort=` and `Disallow: /*?*filter=`).
  List<AudioItem> applyFilterAndSort(
    List<AudioItem> items,
    FeedFilter filter,
    ParsedSearchQuery parsedQuery,
  ) {
    final allRequiredTags = {
      ...filter.selectedTags.map((t) => t.toLowerCase()),
      ...parsedQuery.requiredTags,
    };
    final allBlockedTags = {
      ...filter.blockedTags.map((t) => t.toLowerCase()),
      ...parsedQuery.blockedTags,
    };

    var list = items.where((item) {
      if (!filter.allowNsfw && !item.isSfw) return false;

      if (filter.audience != null && filter.audience!.isNotEmpty) {
        final target = filter.audience!.toUpperCase();
        final matchesAudience = item.audienceBadges.any((b) {
          final bu = b.toUpperCase();
          return bu == target || bu.endsWith(target);
        });
        if (item.audienceBadges.isNotEmpty && !matchesAudience) return false;
      }

      if (filter.duration != DurationBucket.all &&
          item.durationSeconds != null) {
        final mins = item.durationSeconds! / 60.0;
        switch (filter.duration) {
          case DurationBucket.all:
            break;
          case DurationBucket.under10:
            if (mins >= 10) return false;
            break;
          case DurationBucket.from10To30:
            if (mins < 10 || mins > 30) return false;
            break;
          case DurationBucket.from30To60:
            if (mins < 30 || mins > 60) return false;
            break;
          case DurationBucket.over60:
            if (mins < 60) return false;
            break;
        }
      }

      final itemTagsLower = item.tags.map((t) => t.toLowerCase()).toSet();
      if (allBlockedTags.any(itemTagsLower.contains)) return false;

      if (allRequiredTags.isNotEmpty && !item.isSitemapStub) {
        final matchesAllTags = allRequiredTags.every(
          (req) =>
              itemTagsLower.any((t) => t.contains(req)) ||
              item.title.toLowerCase().contains(req),
        );
        if (!matchesAllTags) return false;
      }

      if (parsedQuery.creatorFilter != null) {
        final c = parsedQuery.creatorFilter!;
        final matchesCreator =
            item.creator.username.toLowerCase().contains(c) ||
                item.creator.label.toLowerCase().contains(c);
        if (!matchesCreator) return false;
      }

      if (parsedQuery.freeTextTerms.isNotEmpty) {
        final haystack =
            '${item.title} ${item.creator.label} ${item.creator.username} ${item.tags.join(' ')} ${item.excerpt ?? ''}'
                .toLowerCase();
        if (!parsedQuery.freeTextTerms.every(haystack.contains)) return false;
      }

      return true;
    }).toList();

    switch (filter.sort) {
      case FeedSort.forYou:
        break;
      case FeedSort.trending:
        list.sort((a, b) => b.tags.length.compareTo(a.tags.length));
        break;
      case FeedSort.newest:
        list.sort((a, b) {
          final da = a.publishedDate ?? '';
          final db = b.publishedDate ?? '';
          return db.compareTo(da);
        });
        break;
    }

    return list;
  }

  @override
  Future<Set<String>> getFavoriteIds() async {
    if (_favoritesCache != null) return Set<String>.from(_favoritesCache!);
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_favoritesKey) ?? const [];
      _favoritesCache = saved.toSet();
    } catch (_) {
      _favoritesCache = <String>{};
    }
    return Set<String>.from(_favoritesCache!);
  }

  @override
  Future<Set<String>> toggleFavorite(String itemId) async {
    final favs = await getFavoriteIds();
    if (!favs.remove(itemId)) {
      favs.add(itemId);
    }
    _favoritesCache = favs;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_favoritesKey, favs.toList());
    } catch (_) {}
    return Set<String>.from(favs);
  }

  @override
  Future<void> clearCache() => _cache.clear();

  @override
  CacheStats get cacheStats => _cache.stats;

  @override
  NetworkStats get networkStats => _httpClient.stats;

  @override
  RobotsPolicy? get robotsPolicy => _robotsService.peekPolicy('audiochan.com');

  @override
  Future<RobotsPolicy> refreshRobotsPolicy() =>
      _robotsService.getPolicy(Uri.https('audiochan.com', '/'));
}
