import 'package:audiochan_client/core/cache/cache_service.dart';
import 'package:audiochan_client/core/network/rate_limited_http_client.dart';
import 'package:audiochan_client/core/network/robots_txt_service.dart';
import 'package:audiochan_client/data/models/audio_models.dart';
import 'package:audiochan_client/data/repositories/audiochan_repository.dart';
import 'package:audiochan_client/main.dart';
import 'package:audiochan_client/services/audio_player_service.dart';
import 'package:audiochan_client/services/library_service.dart';
import 'package:audiochan_client/ui/theme/audiochan_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAudiochanRepository implements AudiochanRepository {
  final Set<String> _favs = {};

  final List<AudioItem> _items = const [
    AudioItem(
      id: 'track_01',
      title: 'Rainy Night Study Ambience',
      pageUrl: 'https://audiochan.com/a/track_01',
      creator: CreatorInfo(username: 'moonberry', displayName: 'Moon Berry'),
      audienceBadges: ['F4M'],
      isSfw: true,
      tags: ['ASMR', 'Comfort'],
      durationSeconds: 463,
      durationLabel: '7:43',
      directAudioUrl: 'https://example.com/rain.mp3',
    ),
    AudioItem(
      id: 'track_02',
      title: 'Starship Bridge Storytelling',
      pageUrl: 'https://audiochan.com/a/track_02',
      creator: CreatorInfo(username: 'cosmo', displayName: 'Cosmo VA'),
      audienceBadges: ['M4F'],
      isSfw: true,
      tags: ['Sci-Fi', 'Roleplay'],
      durationSeconds: 1200,
      durationLabel: '20:00',
    ),
  ];

  @override
  Future<ScrapeResult<List<AudioItem>>> getFeed(
    FeedFilter filter, {
    bool forceRefresh = false,
  }) async {
    final filtered = _items.where((i) {
      if (filter.audience != null &&
          !i.audienceBadges.contains(filter.audience)) {
        return false;
      }
      if (filter.selectedTags.isNotEmpty &&
          !filter.selectedTags.every((t) => i.tags.contains(t))) {
        return false;
      }
      return true;
    }).toList();

    return ScrapeResult(
      data: filtered,
      origin: DataOrigin.liveHtml,
      fetchedAt: DateTime(2026, 12, 25),
    );
  }

  @override
  Future<ScrapeResult<AudioDetail>> getDetail(
    AudioItem item, {
    bool forceRefresh = false,
  }) async {
    return ScrapeResult(
      data: AudioDetail(
        item: item,
        description: 'A relaxing public audio entry.',
        credits: const {'SCRIPT': 'Original'},
      ),
      origin: DataOrigin.liveHtml,
      fetchedAt: DateTime(2026, 12, 25),
    );
  }

  @override
  Future<ScrapeResult<List<TagCategory>>> getTags({
    bool forceRefresh = false,
  }) async {
    return ScrapeResult(
      data: const [
        TagCategory(name: 'Original', group: 'Formats', isFormat: true),
        TagCategory(name: 'ASMR', group: 'Tags'),
        TagCategory(name: 'Sci-Fi', group: 'Tags'),
      ],
      origin: DataOrigin.liveHtml,
      fetchedAt: DateTime(2026, 12, 25),
    );
  }

  @override
  Future<Set<String>> getFavoriteIds() async => Set<String>.from(_favs);

  @override
  Future<Set<String>> toggleFavorite(String itemId) async {
    if (!_favs.remove(itemId)) _favs.add(itemId);
    return Set<String>.from(_favs);
  }

  @override
  Future<void> clearCache() async {}

  @override
  CacheStats get cacheStats =>
      const CacheStats(memoryEntries: 2, hits: 3, misses: 1);

  @override
  NetworkStats get networkStats => const NetworkStats(
        totalRequests: 2,
        blockedByRobots: 0,
        effectiveDelay: Duration(milliseconds: 1150),
      );

  @override
  RobotsPolicy? get robotsPolicy => RobotsPolicy.audiochanFallback();

  @override
  Future<RobotsPolicy> refreshRobotsPolicy() async =>
      RobotsPolicy.audiochanFallback();
}

void main() {
  testWidgets(
    'renders Audiochan feed, toggles dark/light mode, creates playlist, and keeps mini-player persistent',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final repo = _FakeAudiochanRepository();
      final library = LibraryService();
      final player = AudioPlayerService(
        enableNativeAudio: false,
        offlinePathResolver: library.getLocalFilePathIfReady,
      );
      final theme = ThemeController();

      addTearDown(() {
        player.dispose();
        library.dispose();
      });

      await tester.pumpWidget(
        AudiochanClientApp(
          repository: repo,
          player: player,
          library: library,
          themeController: theme,
          useLiteWebApp: false,
        ),
      );
      await tester.pumpAndSettle();

      // First feed card rendered
      expect(find.text('Rainy Night Study Ambience'), findsOneWidget);
      expect(find.text('F4M'), findsOneWidget);

      // Start playback via inline play button on first card
      await tester.tap(find.byIcon(Icons.play_arrow_rounded).first);
      await tester.pump();

      // Persistent mini-player appears
      expect(find.byTooltip('Player schließen'), findsOneWidget);

      // Add first card to a brand-new playlist via card quick action
      await tester.tap(find.byTooltip('In Playlist speichern').first);
      await tester.pumpAndSettle();
      expect(find.text('In Playlist speichern'), findsOneWidget);

      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.hintText == 'Neue Playlist benennen…',
        ),
        'Nacht-Mix',
      );
      await tester.tap(find.text('Erstellen'));
      await tester.pumpAndSettle();
      expect(library.playlists, hasLength(1));
      expect(library.playlists.first.name, 'Nacht-Mix');
      expect(library.playlists.first.items, hasLength(1));

      // Scroll down to verify second card while mini-player stays mounted
      await tester.scrollUntilVisible(
        find.text('Starship Bridge Storytelling'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Starship Bridge Storytelling'), findsOneWidget);
      expect(find.byTooltip('Player schließen'), findsOneWidget);

      // Switch to Bibliothek -> Playlists tab and verify saved playlist
      await tester.tap(find.text('Bibliothek'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playlists (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Nacht-Mix'), findsOneWidget);
      expect(find.byTooltip('Player schließen'), findsOneWidget);

      // Toggle Dark -> Light theme via AppBar icon
      expect(theme.preset.isDark, isTrue);
      await tester.tap(find.byTooltip('Hellmodus'));
      await tester.pumpAndSettle();
      expect(theme.preset.isDark, isFalse);

      // Stop playback before teardown
      await player.stopAndDismiss();
      await tester.pump();
    },
  );

  testWidgets(
    'launches Audiochan Lite optimized web shell in Ultra-Lite mode and switches performance tiers',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final repo = _FakeAudiochanRepository();
      final library = LibraryService();
      final player = AudioPlayerService(enableNativeAudio: false);
      final theme = ThemeController();

      addTearDown(() {
        player.dispose();
        library.dispose();
      });

      await tester.pumpWidget(
        AudiochanClientApp(
          repository: repo,
          player: player,
          library: library,
          themeController: theme,
        ),
      );
      await tester.pumpAndSettle();

      // Starts in Ultra-Lite anti-freeze mode by default
      expect(find.text('Ultra-Lite'), findsOneWidget);

      // Open Performance settings sheet and switch to Lite
      await tester.tap(find.byTooltip('Performance-Einstellungen'));
      await tester.pumpAndSettle();
      expect(find.text('Audiochan Lite • Performance'), findsOneWidget);

      await tester.tap(find.text('Lite'));
      await tester.pumpAndSettle();
      expect(find.text('Lite'), findsOneWidget);
    },
  );
}
