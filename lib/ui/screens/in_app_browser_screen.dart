import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../theme/audiochan_theme.dart';

/// Interactive In-App Browser for opening public audiochan.com pages directly
/// (e.g. when Cloudflare Turnstile human verification is needed for playback).
class InAppBrowserScreen extends StatefulWidget {
  const InAppBrowserScreen({
    super.key,
    required this.url,
    required this.title,
  });

  final String url;
  final String title;

  @override
  State<InAppBrowserScreen> createState() => _InAppBrowserScreenState();
}

class _InAppBrowserScreenState extends State<InAppBrowserScreen> {
  WebViewController? _controller;
  double _progress = 0.0;
  String? _errorText;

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
        ..setNavigationDelegate(
          NavigationDelegate(
            onProgress: (p) {
              if (mounted) setState(() => _progress = p / 100.0);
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
              widget.url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tokens.contentTertiary),
            ),
          ],
        ),
        actions: [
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
      body: _errorText != null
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
    );
  }
}
