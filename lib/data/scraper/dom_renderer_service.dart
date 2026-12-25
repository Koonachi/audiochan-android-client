import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Abstraction for extracting rendered HTML from a public SPA page.
abstract class HtmlPageRenderer {
  Future<String?> renderHtml(
    Uri uri, {
    required String waitForSelector,
    Duration timeout = const Duration(seconds: 9),
  });
}

/// No-op renderer used in unit/widget tests or non-mobile environments.
class NoopHtmlPageRenderer implements HtmlPageRenderer {
  const NoopHtmlPageRenderer();

  @override
  Future<String?> renderHtml(
    Uri uri, {
    required String waitForSelector,
    Duration timeout = const Duration(seconds: 9),
  }) async =>
      null;
}

/// Android WebView renderer that hydrates robots.txt-allowed public pages of
/// audiochan.com (which are client-side React SPAs) and returns the resulting
/// DOM HTML to [AudiochanHtmlParser].
class WebViewHtmlPageRenderer implements HtmlPageRenderer {
  WebViewController? _controller;

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<String?> renderHtml(
    Uri uri, {
    required String waitForSelector,
    Duration timeout = const Duration(seconds: 9),
  }) async {
    if (!_isMobilePlatform) return null;

    final pageLoaded = Completer<void>();

    try {
      final controller = _controller ?? WebViewController();
      _controller = controller;

      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!pageLoaded.isCompleted) pageLoaded.complete();
          },
          onWebResourceError: (_) {
            if (!pageLoaded.isCompleted) pageLoaded.complete();
          },
        ),
      );

      await controller.loadRequest(uri);
      await pageLoaded.future.timeout(timeout, onTimeout: () {});

      // Poll gently for SPA hydration of the expected public DOM selector.
      final deadline = DateTime.now().add(timeout);
      while (DateTime.now().isBefore(deadline)) {
        final foundRaw = await controller.runJavaScriptReturningResult(
          'document.querySelector(${jsonEncode(waitForSelector)}) !== null',
        );
        if (foundRaw == true || foundRaw.toString() == 'true') {
          // Allow one short animation frame for badges/timestamps to settle.
          await Future<void>.delayed(const Duration(milliseconds: 350));
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }

      final htmlRaw = await controller.runJavaScriptReturningResult(
        'document.documentElement.outerHTML',
      );
      return _decodeJsString(htmlRaw);
    } catch (_) {
      return null;
    }
  }

  String? _decodeJsString(Object? raw) {
    if (raw == null) return null;
    final str = raw.toString();
    if (str.isEmpty || str == 'null') return null;
    try {
      final decoded = jsonDecode(str);
      if (decoded is String) return decoded;
    } catch (_) {
      // Android WebView sometimes returns an already-unquoted string.
    }
    return str;
  }
}
