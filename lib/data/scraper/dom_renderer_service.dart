import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Abstraction for extracting rendered HTML from a public SPA page.
abstract class HtmlPageRenderer {
  Future<String?> renderHtml(
    Uri uri, {
    required String waitForSelector,
    Duration timeout = const Duration(seconds: 15),
  });

  /// Builds an invisible background host widget when the underlying platform
  /// requires a mounted view (Android WebView) for JavaScript/React hydration.
  Widget buildHiddenHost();
}

/// No-op renderer used in unit/widget tests or non-mobile environments.
class NoopHtmlPageRenderer implements HtmlPageRenderer {
  const NoopHtmlPageRenderer();

  @override
  Future<String?> renderHtml(
    Uri uri, {
    required String waitForSelector,
    Duration timeout = const Duration(seconds: 15),
  }) async =>
      null;

  @override
  Widget buildHiddenHost() => const SizedBox.shrink();
}

/// Android/iOS WebView renderer that hydrates robots.txt-allowed public pages
/// of audiochan.com (which are client-side React SPAs) inside a mounted
/// background `WebViewWidget` and streams compact DOM HTML back to Dart over a
/// `JavaScriptChannel` for [AudiochanHtmlParser].
class WebViewHtmlPageRenderer implements HtmlPageRenderer {
  WebViewController? _controller;
  Completer<void>? _pageFinished;
  Completer<String>? _domPayload;

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  WebViewController? _ensureController() {
    if (!_isMobilePlatform) return null;
    if (_controller != null) return _controller;

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      )
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'AudiochanDom',
        onMessageReceived: (JavaScriptMessage msg) {
          final completer = _domPayload;
          if (completer != null && !completer.isCompleted) {
            completer.complete(msg.message);
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            final pf = _pageFinished;
            if (pf != null && !pf.isCompleted) pf.complete();
          },
          onWebResourceError: (_) {
            final pf = _pageFinished;
            if (pf != null && !pf.isCompleted) pf.complete();
          },
        ),
      );
    _controller = controller;
    return controller;
  }

  @override
  Widget buildHiddenHost() {
    final controller = _ensureController();
    if (controller == null) return const SizedBox.shrink();

    // Mounted with a real mobile viewport behind the opaque Scaffold (no
    // Opacity saveLayer over Android PlatformView) so WebView executes React
    // hydration, IntersectionObserver, and feed layout reliably.
    return Positioned(
      left: 0,
      top: 0,
      width: 390,
      height: 844,
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: WebViewWidget(controller: controller),
        ),
      ),
    );
  }

  @override
  Future<String?> renderHtml(
    Uri uri, {
    required String waitForSelector,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final controller = _ensureController();
    if (controller == null) return null;

    // Wait briefly on cold start so the Flutter widget tree mounts WebViewWidget.
    await Future<void>.delayed(const Duration(milliseconds: 250));

    final pageFinished = Completer<void>();
    _pageFinished = pageFinished;

    try {
      await controller.loadRequest(uri);
      await pageFinished.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () {},
      );

      // Inject lightweight CSS so audiochan.com's heavy blurs/animations/Rive
      // canvases never freeze or slow down low/mid-range Android phones.
      await controller.runJavaScript(_litePerformanceCssJs);

      // Poll gently until the SPA splash detaches and target DOM elements exist.
      final deadline = DateTime.now().add(timeout);
      var hydrated = false;
      while (DateTime.now().isBefore(deadline)) {
        final foundRaw = await controller.runJavaScriptReturningResult(
          'document.querySelector(${jsonEncode(waitForSelector)}) !== null',
        );
        if (foundRaw == true ||
            foundRaw.toString().toLowerCase() == 'true' ||
            foundRaw.toString() == '1') {
          hydrated = true;
          await Future<void>.delayed(const Duration(milliseconds: 450));
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }

      if (!hydrated) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }

      // Extract compact, clean HTML (head meta/ld+json + stripped main/app DOM
      // without bulky inline SVG waveforms or scripts) via JavaScriptChannel.
      final payloadCompleter = Completer<String>();
      _domPayload = payloadCompleter;

      await controller.runJavaScript(_extractCompactHtmlJs);
      final html = await payloadCompleter.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => '',
      );

      // Free audiochan.com SPA RAM/GPU immediately after scraping completes.
      await controller.loadHtmlString('<!doctype html><html><body></body></html>');

      if (html.trim().isNotEmpty) return html;
    } catch (_) {
      return null;
    }
    return null;
  }

  static const String _litePerformanceCssJs = r'''
(() => {
  if (document.getElementById('ac-lite-perf-style')) return;
  const style = document.createElement('style');
  style.id = 'ac-lite-perf-style';
  style.textContent = `
    *, *::before, *::after {
      animation: none !important;
      transition: none !important;
      backdrop-filter: none !important;
      -webkit-backdrop-filter: none !important;
      box-shadow: none !important;
    }
    canvas, svg[aria-label*="waveform"], [data-rive-icon] {
      display: none !important;
    }
  `;
  (document.head || document.documentElement).appendChild(style);
})();
''';

  static const String _extractCompactHtmlJs = r'''
(() => {
  try {
    const headParts = [];
    document.querySelectorAll('head title, head meta[property^="og:"], head script[type="application/ld+json"]').forEach(el => {
      headParts.push(el.outerHTML);
    });
    const root = document.querySelector('main') || document.getElementById('app') || document.body;
    const clone = root.cloneNode(true);
    clone.querySelectorAll('script, style, svg, canvas, noscript, link').forEach(el => el.remove());
    const compact = '<!doctype html><html><head>' + headParts.join('') + '</head><body><main>' + clone.innerHTML + '</main></body></html>';
    AudiochanDom.postMessage(compact);
  } catch (e) {
    AudiochanDom.postMessage('');
  }
})();
''';
}
