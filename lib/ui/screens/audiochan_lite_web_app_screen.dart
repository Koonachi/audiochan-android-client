import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../data/models/audio_models.dart';
import '../../services/audio_player_service.dart';
import '../theme/audiochan_theme.dart';
import '../widgets/audiochan_badges.dart';
import '../widgets/persistent_mini_player.dart';

/// Performance optimization tiers for running audiochan.com smoothly on mobile.
enum PerformanceTier {
  ultraLite(
    'Ultra-Lite',
    'Maximale Flüssigkeit: entfernt Blur, Animationen, Rive-Canvases und schwere SVG-Waveforms',
  ),
  lite(
    'Lite',
    'Schont RAM/GPU: entfernt Blur, Animationen und Rive-Canvases, behält Waveforms',
  ),
  normal(
    'Original',
    'Unveränderte Website ohne Performance-Eingriffe',
  );

  const PerformanceTier(this.label, this.description);
  final String label;
  final String description;
}

/// Optimized Android WebView shell for https://audiochan.com designed to stop
/// mobile browser freezes while keeping full site functionality, persistent
/// cookies, and legitimate Cloudflare Turnstile verification intact.
class AudiochanLiteWebAppScreen extends StatefulWidget {
  const AudiochanLiteWebAppScreen({
    super.key,
    required this.player,
    required this.themeController,
    this.initialUrl = 'https://audiochan.com/',
  });

  final AudioPlayerService player;
  final ThemeController themeController;
  final String initialUrl;

  @override
  State<AudiochanLiteWebAppScreen> createState() =>
      _AudiochanLiteWebAppScreenState();
}

class _AudiochanLiteWebAppScreenState extends State<AudiochanLiteWebAppScreen> {
  static const _tierPrefsKey = 'ac_perf_tier_v2';
  static const _compactBarPrefsKey = 'ac_compact_bar_v2';

  WebViewController? _controller;
  PerformanceTier _tier = PerformanceTier.ultraLite;
  bool _hideToolbar = false;
  bool _canGoBack = false;
  double _progress = 0.0;
  String _currentUrl = 'https://audiochan.com/';
  String _currentTitle = 'Audiochan';
  String? _errorText;
  String? _detectedStreamUrl;

  bool get _supportsWebView =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl;
    _loadPrefsAndInitWebView();
  }

  Future<void> _loadPrefsAndInitWebView() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedTier = prefs.getString(_tierPrefsKey);
      if (savedTier != null) {
        final match = PerformanceTier.values.where((t) => t.name == savedTier);
        if (match.isNotEmpty) _tier = match.first;
      }
      _hideToolbar = prefs.getBool(_compactBarPrefsKey) ?? false;
    } catch (_) {}

    if (mounted) setState(() {});

    if (_supportsWebView) {
      await _initController();
    }
  }

  Future<void> _initController() async {
    late final WebViewController controller;
    try {
      controller = WebViewController();
    } on Object {
      // No WebViewPlatform registered (e.g. headless widget tests).
      return;
    }
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(const Color(0xFF100D18));
    await controller.setUserAgent(
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
    );

    // Allow smooth audio playback without extra gesture friction on Android.
    final platformController = controller.platform;
    if (platformController is AndroidWebViewController) {
      await platformController.setMediaPlaybackRequiresUserGesture(false);
    }

    await controller.addJavaScriptChannel(
      'AudiochanLiteHandoff',
      onMessageReceived: (JavaScriptMessage msg) {
        final candidate = msg.message.trim();
        if (candidate.startsWith('http://') ||
            candidate.startsWith('https://')) {
          if (mounted && _detectedStreamUrl != candidate) {
            setState(() => _detectedStreamUrl = candidate);
          }
        }
      },
    );

    await controller.setNavigationDelegate(
      NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p / 100.0);
        },
        onPageStarted: (url) {
          if (mounted) {
            setState(() {
              _currentUrl = url;
              _errorText = null;
              _detectedStreamUrl = null;
            });
          }
          // Inject optimization CSS early to avoid initial GPU spike.
          unawaited(_injectOptimizations());
        },
        onPageFinished: (url) async {
          final canBack = await controller.canGoBack();
          final pageTitle = await controller.getTitle();
          if (mounted) {
            setState(() {
              _currentUrl = url;
              _canGoBack = canBack;
              if (pageTitle != null && pageTitle.trim().isNotEmpty) {
                _currentTitle = pageTitle.trim();
              }
            });
          }
          await _injectOptimizations();
        },
        onNavigationRequest: (NavigationRequest req) {
          final uri = Uri.tryParse(req.url);
          if (uri == null) return NavigationDecision.navigate;

          // Keep audiochan.com and Cloudflare Turnstile verification in-app;
          // open unrelated external creator links (Patreon, socials) cleanly
          // in the user's system browser.
          final host = uri.host.toLowerCase();
          final isAudiochan = host == 'audiochan.com' ||
              host.endsWith('.audiochan.com');
          final isVerificationOrAuth = host.contains('cloudflare.com') ||
              host.contains('challenges.cloudflare.com') ||
              host.contains('hcaptcha.com') ||
              host.contains('google.com') ||
              host.contains('gstatic.com');

          if (isAudiochan || isVerificationOrAuth || req.isMainFrame == false) {
            return NavigationDecision.navigate;
          }

          unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
          return NavigationDecision.prevent;
        },
        onWebResourceError: (err) {
          if (mounted && err.isForMainFrame == true) {
            setState(() => _errorText = err.description);
          }
        },
      ),
    );

    await controller.loadRequest(Uri.parse(_currentUrl));
    if (mounted) {
      setState(() => _controller = controller);
    }
  }

  Future<void> _injectOptimizations() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.runJavaScript(_buildOptimizationJs(_tier));
    } catch (_) {}
  }

  Future<void> _setTier(PerformanceTier tier) async {
    setState(() => _tier = tier);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tierPrefsKey, tier.name);
    } catch (_) {}
    await _injectOptimizations();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Performance-Modus: ${tier.label}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _toggleCompactToolbar() async {
    setState(() => _hideToolbar = !_hideToolbar);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_compactBarPrefsKey, _hideToolbar);
    } catch (_) {}
  }

  Future<void> _freeRamAndReload() async {
    final controller = _controller;
    if (controller == null) return;
    setState(() {
      _errorText = null;
      _detectedStreamUrl = null;
    });
    await controller.clearCache();
    await controller.loadRequest(Uri.parse(_currentUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('WebView-Cache & RAM bereinigt, Seite wird neu geladen'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _handoffToNativePlayer() async {
    final streamUrl = _detectedStreamUrl;
    if (streamUrl == null) return;
    try {
      await _controller?.runJavaScript(
        'document.querySelectorAll("audio,video").forEach(m => m.pause());',
      );
    } catch (_) {}

    final item = AudioItem(
      id: _currentUrl.hashCode.toString(),
      title: _currentTitle.replaceAll(' - audiochan', '').trim(),
      pageUrl: _currentUrl,
      creator: const CreatorInfo(username: 'audiochan'),
      directAudioUrl: streamUrl,
    );
    await widget.player.playItem(item, overrideUrl: streamUrl);
    if (mounted) {
      setState(() => _detectedStreamUrl = null);
    }
  }

  Future<void> _handleBackPress() async {
    final controller = _controller;
    if (controller != null && await controller.canGoBack()) {
      await controller.goBack();
      final stillCanBack = await controller.canGoBack();
      if (mounted) setState(() => _canGoBack = stillCanBack);
      return;
    }
  }

  void _showPerformanceSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.acTokens.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final tokens = ctx.acTokens;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tokens.borderStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Audiochan Lite • Performance',
                  style: TextStyle(
                    color: tokens.contentPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Verhindert Einfrieren auf dem Handy, indem schwere Blur-, Animations- und Canvas-Effekte der Website deaktiviert werden.',
                  style: TextStyle(color: tokens.contentTertiary, fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                for (final tier in PerformanceTier.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: _tier == tier
                          ? tokens.primary.withValues(alpha: 0.16)
                          : tokens.surfaceOverlay,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: _tier == tier ? tokens.primary : tokens.border,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        dense: true,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _setTier(tier);
                        },
                        title: Text(
                          tier.label,
                          style: TextStyle(
                            color: tokens.contentPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          tier.description,
                          style: TextStyle(
                            color: tokens.contentTertiary,
                            fontSize: 12,
                          ),
                        ),
                        trailing: _tier == tier
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: tokens.primaryLight,
                              )
                            : null,
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _freeRamAndReload();
                        },
                        icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                        label: const Text('RAM/Cache leeren'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _toggleCompactToolbar();
                        },
                        icon: Icon(
                          _hideToolbar
                              ? Icons.visibility_rounded
                              : Icons.fullscreen_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _hideToolbar ? 'Leiste zeigen' : 'Vollbild',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;

    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_handleBackPress());
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF100D18),
        appBar: _hideToolbar
            ? null
            : AppBar(
                toolbarHeight: 46,
                backgroundColor: tokens.surfaceDefault,
                titleSpacing: 8,
                leading: _canGoBack
                    ? IconButton(
                        tooltip: 'Zurück',
                        icon: const Icon(Icons.arrow_back_rounded, size: 20),
                        onPressed: _handleBackPress,
                      )
                    : IconButton(
                        tooltip: 'Startseite',
                        icon: const Icon(Icons.home_outlined, size: 20),
                        onPressed: () {
                          _controller?.loadRequest(
                            Uri.parse('https://audiochan.com/'),
                          );
                        },
                      ),
                title: Row(
                  children: [
                    const AudiochanWordmark(fontSize: 18),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _showPerformanceSheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primary.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: tokens.primary.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          _tier.label,
                          style: TextStyle(
                            color: tokens.primaryLight,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    tooltip: 'Performance-Einstellungen',
                    onPressed: _showPerformanceSheet,
                    icon: Icon(
                      Icons.bolt_rounded,
                      size: 20,
                      color: _tier == PerformanceTier.normal
                          ? tokens.contentTertiary
                          : tokens.primaryLight,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Neu laden',
                    onPressed: () {
                      setState(() => _errorText = null);
                      _controller?.reload();
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Vollbild',
                    onPressed: _toggleCompactToolbar,
                    icon: const Icon(Icons.fullscreen_rounded, size: 20),
                  ),
                ],
                bottom: _progress > 0 && _progress < 1
                    ? PreferredSize(
                        preferredSize: const Size.fromHeight(2),
                        child: LinearProgressIndicator(
                          value: _progress,
                          minHeight: 2,
                          color: tokens.primary,
                          backgroundColor: tokens.border,
                        ),
                      )
                    : PreferredSize(
                        preferredSize: const Size.fromHeight(1),
                        child: Divider(color: tokens.border, height: 1),
                      ),
              ),
        body: SafeArea(
          top: _hideToolbar,
          child: Stack(
            children: [
              Column(
                children: [
                  if (_detectedStreamUrl != null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.surfaceOverlay,
                        border: Border(
                          bottom: BorderSide(color: tokens.primary),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.graphic_eq_rounded,
                            color: tokens.primaryLight,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Audio-Stream erkannt — im nativen Player abspielen?',
                              style: TextStyle(
                                color: tokens.contentPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _handoffToNativePlayer,
                            child: const Text('Übernehmen'),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: _errorText != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.wifi_off_rounded,
                                    size: 48,
                                    color: tokens.contentTertiary,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Verbindung fehlgeschlagen',
                                    style: TextStyle(
                                      color: tokens.contentPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _errorText!,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: tokens.contentTertiary,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  FilledButton.icon(
                                    onPressed: () {
                                      setState(() => _errorText = null);
                                      _controller?.loadRequest(
                                        Uri.parse(_currentUrl),
                                      );
                                    },
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: const Text('Erneut versuchen'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : _controller != null
                            ? WebViewWidget(controller: _controller!)
                            : Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const AudiochanWordmark(fontSize: 28),
                                      const SizedBox(height: 10),
                                      Text(
                                        'Optimierter Audiochan Lite Client (${_tier.label})',
                                        style: TextStyle(
                                          color: tokens.contentSecondary,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                  ),
                  PersistentMiniPlayer(
                    player: widget.player,
                    onOpenDetail: (_) {},
                    onOpenInBrowser: (item) {
                      _controller?.loadRequest(Uri.parse(item.pageUrl));
                    },
                  ),
                ],
              ),
              // Subtle floating pill to bring back toolbar when in Fullscreen mode
              if (_hideToolbar)
                Positioned(
                  right: 12,
                  top: 8,
                  child: Material(
                    color: tokens.surfaceOverlay.withValues(alpha: 0.9),
                    shape: StadiumBorder(
                      side: BorderSide(color: tokens.borderStrong),
                    ),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: _showPerformanceSheet,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.bolt_rounded,
                              size: 15,
                              color: tokens.primaryLight,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _tier.label,
                              style: TextStyle(
                                color: tokens.contentPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _buildOptimizationJs(PerformanceTier tier) {
    if (tier == PerformanceTier.normal) {
      return r'''
(() => {
  const s = document.getElementById('ac-lite-opt-style');
  if (s) s.remove();
})();
''';
    }

    final ultraCss = tier == PerformanceTier.ultraLite
        ? r'''
    /* Ultra-Lite: replace heavy 650-rect waveform SVGs with crisp zero-cost bar */
    svg[aria-label*="waveform"],
    svg[aria-label*="Audio waveform"] {
      display: none !important;
    }
    [data-inline-audio-player="true"] [role="slider"],
    [role="slider"][aria-label*="Playback position"] {
      min-height: 36px !important;
      display: flex !important;
      align-items: center !important;
    }
    [data-inline-audio-player="true"] [role="slider"] > div,
    [role="slider"][aria-label*="Playback position"] > div {
      height: 10px !important;
      width: 100% !important;
      border-radius: 999px !important;
      background: linear-gradient(90deg, #9533DD 0%, #342742 100%) !important;
    }
'''
        : '';

    return '''
(() => {
  const css = `
    /* Disable GPU-freezing blurs, shaders, animations, and shadows (keeps Turnstile iframes untouched) */
    html, body {
      scroll-behavior: auto !important;
      overscroll-behavior-y: contain !important;
    }
    *:not(iframe), *::before, *::after {
      animation: none !important;
      animation-duration: 0s !important;
      transition: none !important;
      transition-duration: 0s !important;
      backdrop-filter: none !important;
      -webkit-backdrop-filter: none !important;
      box-shadow: none !important;
      text-shadow: none !important;
    }
    /* Hide heavy animated Rive canvases and pre-app splash overlays */
    canvas,
    [data-rive-icon] canvas,
    #ac-pre-app-splash {
      display: none !important;
    }
    /* Virtualize off-screen feed cards so Android WebView does not paint 50 cards at once */
    article {
      content-visibility: auto !important;
      contain-intrinsic-size: 0 340px !important;
    }
    $ultraCss
  `;

  let style = document.getElementById('ac-lite-opt-style');
  if (!style) {
    style = document.createElement('style');
    style.id = 'ac-lite-opt-style';
    (document.head || document.documentElement).appendChild(style);
  }
  style.textContent = css;

  // Force lazy image decoding to reduce RAM pressure during fast scrolling
  function optimizeImagesAndAudio() {
    document.querySelectorAll('img').forEach(img => {
      if (!img.hasAttribute('loading')) img.setAttribute('loading', 'lazy');
      if (!img.hasAttribute('decoding')) img.setAttribute('decoding', 'async');
    });
    document.querySelectorAll('audio').forEach(a => {
      const url = a.currentSrc || a.src;
      if (url && (url.startsWith('https://') || url.startsWith('http://'))) {
        try { AudiochanLiteHandoff.postMessage(url); } catch (_) {}
      }
      if (!a.__acLiteWatched) {
        a.__acLiteWatched = true;
        ['loadedmetadata', 'play', 'canplay'].forEach(evt => {
          a.addEventListener(evt, () => {
            const u = a.currentSrc || a.src;
            if (u && (u.startsWith('https://') || u.startsWith('http://'))) {
              try { AudiochanLiteHandoff.postMessage(u); } catch (_) {}
            }
          });
        });
      }
    });
  }

  optimizeImagesAndAudio();
  if (!window.__acLiteObserver) {
    window.__acLiteObserver = new MutationObserver(() => {
      if (window.__acLiteRaf) return;
      window.__acLiteRaf = requestAnimationFrame(() => {
        window.__acLiteRaf = 0;
        optimizeImagesAndAudio();
      });
    });
    window.__acLiteObserver.observe(document.documentElement, {
      childList: true,
      subtree: true,
    });
  }
})();
''';
  }
}
