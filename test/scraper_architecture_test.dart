import 'package:audiochan_client/core/cache/cache_service.dart';
import 'package:audiochan_client/core/errors/scraper_exceptions.dart';
import 'package:audiochan_client/core/network/rate_limited_http_client.dart';
import 'package:audiochan_client/core/network/robots_txt_service.dart';
import 'package:audiochan_client/data/models/audio_models.dart';
import 'package:audiochan_client/data/repositories/audiochan_repository.dart';
import 'package:audiochan_client/data/scraper/audiochan_html_parser.dart';
import 'package:audiochan_client/data/scraper/audiochan_scraper_service.dart';
import 'package:audiochan_client/data/scraper/dom_renderer_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('RobotsPolicy (RFC 9309 compliance)', () {
    const sampleRobots = '''
# Audiochan Robots.txt
User-agent: *
Allow: /
Allow: /a/
Allow: /s/
Allow: /search
Disallow: /api/
Disallow: /admin/
Disallow: /*.json\$
Disallow: /*?*sort=
Disallow: /*?*filter=
Disallow: /*/edit
Sitemap: https://audiochan.com/sitemap.xml
Crawl-delay: 1
''';

    test('parses rules, crawl-delay, and sitemap correctly', () {
      final policy = RobotsPolicy.parse(sampleRobots);
      expect(policy.crawlDelay, const Duration(seconds: 1));
      expect(policy.sitemaps, contains('https://audiochan.com/sitemap.xml'));

      // Allowed public URLs
      expect(policy.isAllowed(Uri.parse('https://audiochan.com/')), isTrue);
      expect(policy.isAllowed(Uri.parse('https://audiochan.com/a/abc123')), isTrue);
      expect(policy.isAllowed(Uri.parse('https://audiochan.com/s/xyz789')), isTrue);
      expect(policy.isAllowed(Uri.parse('https://audiochan.com/search?q=asmr')), isTrue);

      // Disallowed paths and query patterns
      expect(policy.isAllowed(Uri.parse('https://audiochan.com/api/audios')), isFalse);
      expect(policy.isAllowed(Uri.parse('https://audiochan.com/feed.json')), isFalse);
      expect(policy.isAllowed(Uri.parse('https://audiochan.com/?sort=new')), isFalse);
      expect(policy.isAllowed(Uri.parse('https://audiochan.com/?filter=sfw')), isFalse);
      expect(policy.isAllowed(Uri.parse('https://audiochan.com/a/abc123/edit')), isFalse);
      expect(policy.isAllowed(Uri.parse('https://api.audiochan.com/audios')), isFalse);
    });
  });

  group('RateLimitedHttpClient', () {
    test('serializes concurrent requests and enforces crawl delay', () async {
      final sleeps = <Duration>[];
      var now = DateTime(2026, 12, 25, 12, 0, 0);
      var inFlight = 0;
      var maxConcurrent = 0;

      final mockHttp = MockClient((req) async {
        if (req.url.path == '/robots.txt') {
          return http.Response('User-agent: *\nAllow: /\nCrawl-delay: 1', 200);
        }
        inFlight++;
        if (inFlight > maxConcurrent) maxConcurrent = inFlight;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        inFlight--;
        return http.Response('<html><body>ok</body></html>', 200);
      });

      final robots = RobotsTxtService(httpClient: mockHttp);
      final client = RateLimitedHttpClient(
        robotsService: robots,
        innerClient: mockHttp,
        minDelay: const Duration(milliseconds: 1100),
        clock: () => now,
        sleeper: (d) async {
          sleeps.add(d);
          now = now.add(d);
        },
      );

      await Future.wait([
        client.get(Uri.parse('https://audiochan.com/')),
        client.get(Uri.parse('https://audiochan.com/s')),
        client.get(Uri.parse('https://audiochan.com/tags')),
      ]);

      expect(maxConcurrent, 1);
      expect(sleeps.length, 2);
      expect(sleeps.first, const Duration(milliseconds: 1100));
      expect(client.stats.totalRequests, 3);
    });

    test('blocks disallowed URLs and maps 404/429 cleanly', () async {
      final mockHttp = MockClient((req) async {
        if (req.url.path == '/robots.txt') {
          return http.Response(
            'User-agent: *\nAllow: /\nDisallow: /api/\nCrawl-delay: 0',
            200,
          );
        }
        if (req.url.path == '/a/missing') {
          return http.Response('Not Found', 404);
        }
        if (req.url.path == '/a/ratelimited') {
          return http.Response('Slow down', 429, headers: {'retry-after': '5'});
        }
        return http.Response('ok', 200);
      });

      final client = RateLimitedHttpClient(
        robotsService: RobotsTxtService(httpClient: mockHttp),
        innerClient: mockHttp,
        minDelay: Duration.zero,
        sleeper: (_) async {},
      );

      await expectLater(
        () => client.get(Uri.parse('https://audiochan.com/api/private')),
        throwsA(isA<RobotsDisallowedException>()),
      );
      expect(client.stats.blockedByRobots, 1);

      await expectLater(
        () => client.get(Uri.parse('https://audiochan.com/a/missing')),
        throwsA(isA<ResourceOfflineException>()),
      );

      await expectLater(
        () => client.get(Uri.parse('https://audiochan.com/a/ratelimited')),
        throwsA(
          isA<RateLimitException>().having(
            (e) => e.retryAfter,
            'retryAfter',
            const Duration(seconds: 5),
          ),
        ),
      );
    });
  });

  group('CacheService', () {
    test('returns fresh entries before TTL and stale entries after expiry',
        () async {
      var now = DateTime(2026, 12, 25, 12, 0, 0);
      final cache = CacheService(clock: () => now);

      await cache.put('k1', 'hello', const Duration(minutes: 5));
      expect(await cache.get('k1'), 'hello');

      now = now.add(const Duration(minutes: 6));
      expect(await cache.get('k1'), isNull);
      final stale = await cache.getStale('k1');
      expect(stale?.value, 'hello');
    });
  });

  group('AudiochanHtmlParser', () {
    final parser = AudiochanHtmlParser();

    test('parses feed cards with metadata, tags, creator, duration, audio URL',
        () {
      const html = '''
      <html><body><main>
        <article>
          <div><span># F4M</span><span># SFW</span></div>
          <h2><a href="/a/Q70bBP057oa6r90ZIJ">Cozy Rainy Evening Soundscape</a></h2>
          <div><button># Comfort</button><button># ASMR</button></div>
          <a href="/u/moonberryaudio">
            <img src="https://content.audiochan.com/avatar.png" />
            Moon Berry Audio
          </a>
          <audio src="https://cdn.audiochan.com/demo/track.mp3"></audio>
          <div><span>0:00</span><span>7:43</span></div>
        </article>
      </main></body></html>
      ''';

      final items = parser.parseFeedHtml(html);
      expect(items, hasLength(1));
      final item = items.first;
      expect(item.id, 'Q70bBP057oa6r90ZIJ');
      expect(item.title, 'Cozy Rainy Evening Soundscape');
      expect(item.audienceBadges, contains('F4M'));
      expect(item.isSfw, isTrue);
      expect(item.tags, containsAll(['Comfort', 'ASMR']));
      expect(item.creator.username, 'moonberryaudio');
      expect(item.durationSeconds, 463);
      expect(item.directAudioUrl, 'https://cdn.audiochan.com/demo/track.mp3');
    });

    test('parses exact live audiochan.com DOM (a > h2, data-value tags, data-username, duration)',
        () {
      const liveDomHtml = '''
      <html><body><main>
        <article>
          <div role="toolbar" aria-label="Sample Title status tag actions">
            <span role="button" data-value="F4A"><img src="/icons/tags-icon.svg">F4A</span>
            <span role="button" data-value="F4M"><img src="/icons/tags-icon.svg">F4M</span>
            <span role="button" data-value="SFW"><img src="/icons/tags-icon.svg">SFW</span>
          </div>
          <a href="/a/sUSmenoKQdolpJyuSD">
            <h2>Starlight Cabin Rainy Night</h2>
          </a>
          <div role="toolbar" aria-label="Sample Title content tag actions">
            <span role="button" data-value="ASMR"><img src="/icons/tags-icon.svg">ASMR</span>
            <span role="button" data-value="Sleep Aid"><img src="/icons/tags-icon.svg">Sleep Aid</span>
            <button type="button">+3 more tags</button>
          </div>
          <a data-user-id="uuid-1" data-username="pinkvelvetkat" href="/u/pinkvelvetkat">
            <img src="https://content.audiochan.com/cdn-cgi/image/width=24/avatar.png" />
            <span>pinkvelvetkat</span>
          </a>
          <div role="slider" aria-valuemax="561.333333"></div>
          <span data-audio-player-duration="true">9:21</span>
        </article>
      </main></body></html>
      ''';

      final items = parser.parseFeedHtml(liveDomHtml);
      expect(items, hasLength(1));
      final item = items.first;
      expect(item.id, 'sUSmenoKQdolpJyuSD');
      expect(item.title, 'Starlight Cabin Rainy Night');
      expect(item.isSitemapStub, isFalse);
      expect(item.audienceBadges, containsAll(['F4A', 'F4M']));
      expect(item.isSfw, isTrue);
      expect(item.tags, containsAll(['ASMR', 'Sleep Aid']));
      expect(item.creator.username, 'pinkvelvetkat');
      expect(item.durationLabel, '9:21');
      expect(item.durationSeconds, 561);
    });

    test('parses detail page with credits, comments, and JSON-LD contentUrl',
        () {
      const detailHtml = '''
      <html>
        <head>
          <script type="application/ld+json">
            {"@type": "AudioObject", "contentUrl": "https://cdn.audiochan.com/audio/sample.m4a"}
          </script>
        </head>
        <body><main>
          <div><span># M4F</span><span># SFW</span></div>
          <h1>Midnight Coffee Shop Ambience</h1>
          <button># Binaural</button>
          <a href="/u/coffeevoice">Coffee Voice</a>
          <span>12:30</span>
          <p>Relaxing rain and espresso machine sounds recorded in stereo.</p>
          <div>SCRIPT</div><div>Original Writer</div>
          <section>
            <div class="comment">
              <a href="/u/listener1">u/listener1</a>
              <p>Super relaxing atmosphere!</p>
            </div>
          </section>
        </main></body>
      </html>
      ''';

      final detail = parser.parseDetailHtml(
        detailHtml,
        fallbackId: 'demo123',
        pageUrl: 'https://audiochan.com/a/demo123',
      );
      expect(detail.item.title, 'Midnight Coffee Shop Ambience');
      expect(detail.item.durationSeconds, 750);
      expect(
        detail.item.directAudioUrl,
        'https://cdn.audiochan.com/audio/sample.m4a',
      );
      expect(detail.credits['SCRIPT'], 'Original Writer');
      expect(detail.comments, hasLength(1));
      expect(detail.comments.first.author, 'listener1');
      expect(detail.requiresWebVerification, isFalse);
    });

    test('parses XML sitemaps and detects empty SPA shells', () {
      const spaHtml = '<html><body><div id="app"></div></body></html>';
      expect(parser.isClientRenderedSpaShell(spaHtml), isTrue);
      expect(
        () => parser.parseFeedHtml(spaHtml),
        throwsA(
          isA<HtmlStructureChangedException>().having(
            (e) => e.isClientRenderedSpa,
            'isClientRenderedSpa',
            isTrue,
          ),
        ),
      );

      const sitemapXml = '''
      <?xml version="1.0" encoding="UTF-8"?>
      <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
        <url><loc>https://audiochan.com/a/abc12345</loc><lastmod>2026-12-24</lastmod></url>
        <url><loc>https://audiochan.com/s/scr99999</loc><lastmod>2026-12-23</lastmod></url>
      </urlset>
      ''';
      final entries = parser.parseSitemapUrls(sitemapXml);
      expect(entries, hasLength(2));
      expect(entries.first.id, 'abc12345');
      expect(entries.first.kind, ContentKind.audio);
      expect(entries.last.kind, ContentKind.script);
    });
  });

  group('AudiochanScraperService & Repository filtering', () {
    test('falls back to live sitemap XML when SPA shell is returned', () async {
      final mockHttp = MockClient((req) async {
        if (req.url.path == '/robots.txt') {
          return http.Response('User-agent: *\nAllow: /\nCrawl-delay: 0', 200);
        }
        if (req.url.path == '/') {
          return http.Response('<html><body><div id="app"></div></body></html>', 200);
        }
        if (req.url.path == '/sitemap.xml') {
          return http.Response(
            '<sitemapindex><sitemap><loc>https://audiochan.com/sitemaps/audios-1.xml</loc></sitemap></sitemapindex>',
            200,
          );
        }
        if (req.url.path == '/sitemaps/audios-1.xml') {
          return http.Response(
            '<urlset><url><loc>https://audiochan.com/a/liveSlug01</loc><lastmod>2026-12-24</lastmod></url></urlset>',
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final robots = RobotsTxtService(httpClient: mockHttp);
      final client = RateLimitedHttpClient(
        robotsService: robots,
        innerClient: mockHttp,
        minDelay: Duration.zero,
        sleeper: (_) async {},
      );
      final cache = CacheService();
      final scraper = AudiochanScraperService(
        httpClient: client,
        cache: cache,
        renderer: const NoopHtmlPageRenderer(),
      );

      final result = await scraper.scrapeFeed(kind: ContentKind.audio);
      expect(result.origin, DataOrigin.liveSitemap);
      expect(result.data, hasLength(1));
      expect(result.data.first.id, 'liveSlug01');
    });

    test('parses Audiochan search shortcuts and filters items cleanly', () {
      final query = ParsedSearchQuery.parse('u/luna #asmr !horror cozy');
      expect(query.creatorFilter, 'luna');
      expect(query.requiredTags, contains('asmr'));
      expect(query.blockedTags, contains('horror'));
      expect(query.freeTextTerms, contains('cozy'));
    });
  });
}
