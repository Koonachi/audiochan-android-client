import 'package:http/http.dart' as http;

/// Parsed robots.txt rules for a host following RFC 9309 semantics.
class RobotsPolicy {
  const RobotsPolicy({
    required this.allowRules,
    required this.disallowRules,
    required this.crawlDelay,
    required this.sitemaps,
    required this.fetchedAt,
    required this.rawText,
    this.isFallback = false,
  });

  final List<String> allowRules;
  final List<String> disallowRules;
  final Duration crawlDelay;
  final List<String> sitemaps;
  final DateTime fetchedAt;
  final String rawText;
  final bool isFallback;

  /// Conservative fallback matching https://audiochan.com/robots.txt.
  factory RobotsPolicy.audiochanFallback() {
    return RobotsPolicy(
      allowRules: const [
        '/',
        '/a/',
        '/s/',
        '/search',
        '/features',
        '/contact',
      ],
      disallowRules: const [
        '/api/',
        '/admin/',
        '/settings/',
        '/auth/verify/',
        '/auth/change-email/',
        '/notifications/',
        '/*.json\$',
        '/*?*sort=',
        '/*?*filter=',
        '/*/edit',
        '/*/create',
      ],
      crawlDelay: const Duration(seconds: 1),
      sitemaps: const ['https://audiochan.com/sitemap.xml'],
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
      rawText: _defaultRobotsRaw,
      isFallback: true,
    );
  }

  /// Parses raw robots.txt text for the given user agent (plus `*` fallback).
  factory RobotsPolicy.parse(
    String rawText, {
    String userAgent = 'AudiochanMobileClient',
    DateTime? now,
  }) {
    final lines = rawText.split(RegExp(r'\r?\n'));
    final normalizedUa = userAgent.toLowerCase();

    final wildcardAllows = <String>[];
    final wildcardDisallows = <String>[];
    Duration? wildcardDelay;

    final specificAllows = <String>[];
    final specificDisallows = <String>[];
    Duration? specificDelay;

    final sitemaps = <String>[];

    var currentAgents = <String>[];
    var sawDirectiveInGroup = false;

    for (final rawLine in lines) {
      final hashIdx = rawLine.indexOf('#');
      final cleaned =
          (hashIdx >= 0 ? rawLine.substring(0, hashIdx) : rawLine).trim();
      if (cleaned.isEmpty) continue;

      final colonIdx = cleaned.indexOf(':');
      if (colonIdx <= 0) continue;

      final field = cleaned.substring(0, colonIdx).trim().toLowerCase();
      final value = cleaned.substring(colonIdx + 1).trim();

      if (field == 'sitemap') {
        if (value.isNotEmpty) sitemaps.add(value);
        continue;
      }

      if (field == 'user-agent') {
        if (sawDirectiveInGroup) {
          currentAgents = <String>[];
          sawDirectiveInGroup = false;
        }
        currentAgents.add(value.toLowerCase());
        continue;
      }

      sawDirectiveInGroup = true;
      final appliesToSpecific = currentAgents.any(
        (ua) => ua != '*' && normalizedUa.contains(ua),
      );
      final appliesToWildcard = currentAgents.contains('*');

      if (!appliesToSpecific && !appliesToWildcard) continue;

      switch (field) {
        case 'allow':
          if (value.isNotEmpty) {
            if (appliesToSpecific) specificAllows.add(value);
            if (appliesToWildcard) wildcardAllows.add(value);
          }
          break;
        case 'disallow':
          if (value.isNotEmpty) {
            if (appliesToSpecific) specificDisallows.add(value);
            if (appliesToWildcard) wildcardDisallows.add(value);
          }
          break;
        case 'crawl-delay':
          final seconds = double.tryParse(value);
          if (seconds != null && seconds >= 0) {
            final d = Duration(milliseconds: (seconds * 1000).round());
            if (appliesToSpecific) specificDelay = d;
            if (appliesToWildcard) wildcardDelay = d;
          }
          break;
      }
    }

    final useSpecific =
        specificAllows.isNotEmpty || specificDisallows.isNotEmpty;
    return RobotsPolicy(
      allowRules: useSpecific ? specificAllows : wildcardAllows,
      disallowRules: useSpecific ? specificDisallows : wildcardDisallows,
      crawlDelay: (useSpecific ? specificDelay : wildcardDelay) ??
          const Duration(seconds: 1),
      sitemaps: sitemaps,
      fetchedAt: now ?? DateTime.now(),
      rawText: rawText,
      isFallback: false,
    );
  }

  /// Evaluates whether [uri] is permitted by these robots.txt rules.
  ///
  /// Uses RFC 9309 longest-match precedence; on equal match length, `Allow`
  /// takes precedence over `Disallow`.
  bool isAllowed(Uri uri) {
    // api.audiochan.com explicitly disallows all crawlers (`Disallow: /`).
    if (uri.host.toLowerCase() == 'api.audiochan.com') {
      return false;
    }

    final pathWithQuery =
        uri.hasQuery ? '${uri.path.isEmpty ? '/' : uri.path}?${uri.query}' : (uri.path.isEmpty ? '/' : uri.path);

    // robots.txt itself and sitemaps are always permitted.
    if (pathWithQuery == '/robots.txt' ||
        pathWithQuery == '/sitemap.xml' ||
        pathWithQuery.startsWith('/sitemaps/')) {
      return true;
    }

    int longestAllow = -1;
    for (final rule in allowRules) {
      if (_matchesRule(pathWithQuery, rule) && rule.length > longestAllow) {
        longestAllow = rule.length;
      }
    }

    int longestDisallow = -1;
    for (final rule in disallowRules) {
      if (_matchesRule(pathWithQuery, rule) && rule.length > longestDisallow) {
        longestDisallow = rule.length;
      }
    }

    if (longestDisallow == -1) return true;
    return longestAllow >= longestDisallow;
  }

  static bool _matchesRule(String path, String rule) {
    if (rule.isEmpty) return false;
    final hasEndAnchor = rule.endsWith(r'$');
    final patternBody = hasEndAnchor ? rule.substring(0, rule.length - 1) : rule;

    final regexBuffer = StringBuffer('^');
    for (var i = 0; i < patternBody.length; i++) {
      final ch = patternBody[i];
      if (ch == '*') {
        regexBuffer.write('.*');
      } else {
        regexBuffer.write(RegExp.escape(ch));
      }
    }
    if (hasEndAnchor) {
      regexBuffer.write(r'$');
    }

    return RegExp(regexBuffer.toString()).hasMatch(path);
  }

  static const String _defaultRobotsRaw = '''
# Audiochan Robots.txt (fallback)
User-agent: *
Allow: /
Allow: /a/
Allow: /s/
Allow: /search
Allow: /features
Allow: /contact
Disallow: /api/
Disallow: /admin/
Disallow: /settings/
Disallow: /auth/verify/
Disallow: /auth/change-email/
Disallow: /notifications/
Disallow: /*.json\$
Disallow: /*?*sort=
Disallow: /*?*filter=
Disallow: /*/edit
Disallow: /*/create
Sitemap: https://audiochan.com/sitemap.xml
Crawl-delay: 1
''';
}

/// Fetches, caches, and enforces robots.txt policies per host.
class RobotsTxtService {
  RobotsTxtService({
    http.Client? httpClient,
    this._policyTtl = const Duration(hours: 24),
  })  : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;
  final Duration _policyTtl;
  final Map<String, RobotsPolicy> _policies = {};

  /// Returns cached or freshly fetched [RobotsPolicy] for [origin].
  Future<RobotsPolicy> getPolicy(Uri origin) async {
    final hostKey = origin.host.toLowerCase();
    final existing = _policies[hostKey];
    if (existing != null &&
        !existing.isFallback &&
        DateTime.now().difference(existing.fetchedAt) < _policyTtl) {
      return existing;
    }

    final robotsUri = Uri(
      scheme: origin.scheme.isEmpty ? 'https' : origin.scheme,
      host: origin.host,
      path: '/robots.txt',
    );

    try {
      final response = await _httpClient.get(
        robotsUri,
        headers: const {
          'User-Agent': 'AudiochanMobileClient/1.0 (+https://audiochan.com)',
          'Accept': 'text/plain,*/*;q=0.5',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200 && response.body.trim().isNotEmpty) {
        final parsed = RobotsPolicy.parse(response.body);
        _policies[hostKey] = parsed;
        return parsed;
      }
    } catch (_) {
      // Fall back conservatively when offline or unreachable.
    }

    final fallback = hostKey == 'api.audiochan.com'
        ? RobotsPolicy(
            allowRules: const [],
            disallowRules: const ['/'],
            crawlDelay: const Duration(seconds: 2),
            sitemaps: const [],
            fetchedAt: DateTime.now(),
            rawText: 'User-agent: *\nDisallow: /',
            isFallback: true,
          )
        : RobotsPolicy.audiochanFallback();
    _policies[hostKey] = fallback;
    return fallback;
  }

  /// Checks whether [uri] is permitted by its host's robots.txt.
  Future<bool> isAllowed(Uri uri) async {
    final policy = await getPolicy(uri);
    return policy.isAllowed(uri);
  }

  /// Returns the currently loaded policy for [host], if any.
  RobotsPolicy? peekPolicy(String host) => _policies[host.toLowerCase()];
}
