import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../theme/audiochan_theme.dart';

/// Lightweight interactive In-App Browser for opening public audiochan.com
/// pages without freezing mobile devices.
///
/// Includes a toggleable **Lite-Modus** that strips heavy CSS blur/animation
/// and Rive canvas overhead (leaving interactive controls and Cloudflare
/// Turnstile verification untouched) and detects authorized `<audio>` stream
/// URLs after user interaction so playback can be handed off to the lightweight
/// native Flutter player.
class InAppBrowserScreen extends StatefulWidget {
  const InAppBrowserScreen({
    super.key,
    required this.url,
    required this.title,
    this.onResolvedAudioStream,
  });

  final String url;
  final String title;

  /// Optional callback invoked when the user clicks "Im nativen Player öffnen"
  /// after an authorized direct HTTPS stream URL is detected on the page.
  final ValueChanged<String>? onResolvedAudioStream;

  @override
  State<InAppBrowserScreen> createState() => _InAppBrowserScreenState();
}

class _InAppBrowserScreenState extends State<InAppBrowserScreen> {
  WebViewController? _controller;
  double _progress = 0.0;
  String? _errorText;
  bool _liteMode = true;
  String? _detectedStreamUrl;

  bool get _supportsWebView =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (_supportsWebView) {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setUserAgent(
          'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
        )
        ..addJavaScriptChannel(
          'AudiochanStreamHandoff',
          onMessageReceived: (JavaScriptMessage msg) {
            final candidate = msg.message.trim();
            if (candidate.startsWith('http://') ||
                candidate.startsWith('https://')) {
              if (mounted && _detectedStreamUrl != candidate) {
                setState(() => _detectedStreamUrl = candidate);
              }
            }
          },
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onProgress: (p) {
              if (mounted) setState(() => _progress = p / 100.0);
            },
            onPageFinished: (_) {
              _applyPageOptimizations();
            },
            onWebResourceError: (err) {
              if (mounted && err.isForMainFrame == true) {
                setState(() => _errorText = err.description);
              }
            },
          ),
        )
        ..loadRequest(Uri.parse(widget.url));
      _controller = controller;
    }
  }

  Future<void> _applyPageOptimizations() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      if (_liteMode) {
        await controller.runJavaScript(_liteModeCssJs);
      } else {
        await controller.runJavaScript(_removeLiteModeCssJs);
      }
      if (widget.onResolvedAudioStream != null) {
        await controller.runJavaScript(_observeAuthorizedAudioJs);
      }
    } catch (_) {}
  }

  Future<void> _toggleLiteMode() async {
    setState(() => _liteMode = !_liteMode);
    await _applyPageOptimizations();
  }

  Future<void> _handoffToNativePlayer() async {
    final url = _detectedStreamUrl;
    if (url == null || widget.onResolvedAudioStream == null) return;
    // Pause web audio and free page memory before handing off to native player.
    try {
      await _controller?.runJavaScript(
        'document.querySelectorAll("audio,video").forEach(m => m.pause());',
      );
      await _controller?.loadHtmlString('<!doctype html><html><body></body></html>');
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onResolvedAudioStream!(url);
  }

  Future<void> _openExternal() async {
    final uri = Uri.tryParse(widget.url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            Text(
              _liteMode ? 'Lite-Modus aktiv (ressourcenschonend)' : widget.url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tokens.contentTertiary),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _liteMode
                ? 'Lite-Modus deaktivieren'
                : 'Lite-Modus aktivieren (gegen Ruckeln)',
            onPressed: _toggleLiteMode,
            icon: Icon(
              _liteMode ? Icons.bolt_rounded : Icons.bolt_outlined,
              color: _liteMode ? tokens.primaryLight : null,
            ),
          ),
          if (_controller != null)
            IconButton(
              tooltip: 'Neu laden',
              onPressed: () {
                setState(() => _errorText = null);
                _controller?.reload();
              },
              icon: const Icon(Icons.refresh_rounded),
            ),
          IconButton(
            tooltip: 'Im System-Browser öffnen',
            onPressed: _openExternal,
            icon: const Icon(Icons.open_in_browser_rounded),
          ),
        ],
        bottom: _progress > 0 && _progress < 1
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(
                  value: _progress,
                  minHeight: 3,
                  color: tokens.primary,
                  backgroundColor: tokens.border,
                ),
              )
            : null,
      ),
      body: Column(
        children: [
          if (_detectedStreamUrl != null &&
              widget.onResolvedAudioStream != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.surfaceOverlay,
                border: Border(bottom: BorderSide(color: tokens.primary)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.graphic_eq_rounded,
                    color: tokens.primaryLight,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Audio-Stream bereit — direkt im leichten nativen Player abspielen?',
                      style: TextStyle(
                        color: tokens.contentPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _handoffToNativePlayer,
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.primaryButton,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                    ),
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
                            'Seite konnte nicht geladen werden',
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
                            style: TextStyle(color: tokens.contentTertiary),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () {
                              setState(() => _errorText = null);
                              _controller?.loadRequest(Uri.parse(widget.url));
                            },
                            child: const Text('Erneut versuchen'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _controller != null
                    ? WebViewWidget(controller: _controller!)
                    : Center(
                        child: FilledButton.icon(
                          onPressed: _openExternal,
                          icon: const Icon(Icons.open_in_browser_rounded),
                          label: const Text('Auf audiochan.com öffnen'),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  static const String _liteModeCssJs = r'''
(() => {
  if (document.getElementById('ac-lite-mode-style')) return;
  const style = document.createElement('style');
  style.id = 'ac-lite-mode-style';
  style.textContent = `
    html, body {
      scroll-behavior: auto !important;
    }
    *:not(iframe), *::before, *::after {
      animation: none !important;
      transition: none !important;
      backdrop-filter: none !important;
      -webkit-backdrop-filter: none !important;
      box-shadow: none !important;
      text-shadow: none !important;
    }
    canvas, [data-rive-icon] canvas, #ac-pre-app-splash {
      display: none !important;
    }
  `;
  (document.head || document.documentElement).appendChild(style);
})();
''';

  static const String _removeLiteModeCssJs = r'''
(() => {
  const el = document.getElementById('ac-lite-mode-style');
  if (el) el.remove();
})();
''';

  // Passively observes when the page's own <audio> element receives an
  // authorized HTTPS stream URL after the user clicks Play / verifies.
  static const String _observeAuthorizedAudioJs = r'''
(() => {
  if (window.__acStreamObserverAttached) return;
  window.__acStreamObserverAttached = true;

  function report(url) {
    if (typeof url === 'string' && (url.startsWith('https://') || url.startsWith('http://'))) {
      try { AudiochanStreamHandoff.postMessage(url); } catch (_) {}
    }
  }

  function scanAudioElements() {
    document.querySelectorAll('audio').forEach(a => {
      if (a.currentSrc) report(a.currentSrc);
      else if (a.src) report(a.src);
      if (!a.__acWatched) {
        a.__acWatched = true;
        ['loadedmetadata', 'play', 'canplay'].forEach(evt => {
          a.addEventListener(evt, () => report(a.currentSrc || a.src));
        });
      }
    });
  }

  scanAudioElements();
  const obs = new MutationObserver(scanAudioElements);
  obs.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['src'] });
})();
''';
}
