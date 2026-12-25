import 'package:material_ui/material_ui.dart';

import 'core/cache/cache_service.dart';
import 'core/network/rate_limited_http_client.dart';
import 'core/network/robots_txt_service.dart';
import 'data/repositories/audiochan_repository.dart';
import 'data/scraper/audiochan_html_parser.dart';
import 'data/scraper/audiochan_scraper_service.dart';
import 'data/scraper/dom_renderer_service.dart';
import 'services/audio_player_service.dart';
import 'services/library_service.dart';
import 'ui/screens/audiochan_lite_web_app_screen.dart';
import 'ui/screens/home_shell_screen.dart';
import 'ui/theme/audiochan_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final robotsService = RobotsTxtService();
  final httpClient = RateLimitedHttpClient(robotsService: robotsService);
  final cacheService = CacheService();
  final renderer = WebViewHtmlPageRenderer();
  final scraperService = AudiochanScraperService(
    httpClient: httpClient,
    cache: cacheService,
    parser: AudiochanHtmlParser(),
    renderer: renderer,
  );
  final repository = DefaultAudiochanRepository(
    scraper: scraperService,
    cache: cacheService,
    httpClient: httpClient,
    robotsService: robotsService,
  );
  final libraryService = LibraryService(robotsService: robotsService)..load();
  final playerService = AudioPlayerService(
    offlinePathResolver: libraryService.getLocalFilePathIfReady,
  );
  final themeController = ThemeController()..load();

  runApp(
    AudiochanClientApp(
      repository: repository,
      player: playerService,
      library: libraryService,
      themeController: themeController,
      renderer: renderer,
      useLiteWebApp: true,
    ),
  );
}

class AudiochanClientApp extends StatelessWidget {
  const AudiochanClientApp({
    super.key,
    required this.repository,
    required this.player,
    required this.library,
    required this.themeController,
    this.renderer = const NoopHtmlPageRenderer(),
    this.useLiteWebApp = true,
  });

  final AudiochanRepository repository;
  final AudioPlayerService player;
  final LibraryService library;
  final ThemeController themeController;
  final HtmlPageRenderer renderer;
  final bool useLiteWebApp;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        return MaterialApp(
          title: 'Audiochan Lite',
          debugShowCheckedModeBanner: false,
          theme: themeController.themeData,
          builder: useLiteWebApp
              ? null
              : (context, child) {
                  return Stack(
                    children: [
                      renderer.buildHiddenHost(),
                      child ?? const SizedBox.shrink(),
                    ],
                  );
                },
          home: useLiteWebApp
              ? AudiochanLiteWebAppScreen(
                  player: player,
                  themeController: themeController,
                )
              : HomeShellScreen(
                  repository: repository,
                  player: player,
                  library: library,
                  themeController: themeController,
                ),
        );
      },
    );
  }
}
