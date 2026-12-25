import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../errors/scraper_exceptions.dart';
import 'robots_txt_service.dart';

/// Snapshot of rate limiter & robots.txt telemetry for diagnostics UI.
class NetworkStats {
  const NetworkStats({
    required this.totalRequests,
    required this.blockedByRobots,
    required this.effectiveDelay,
    this.lastRequestAt,
  });

  final int totalRequests;
  final int blockedByRobots;
  final Duration effectiveDelay;
  final DateTime? lastRequestAt;
}

/// Serialized, rate-limited HTTP client that enforces robots.txt rules and
/// prevents parallel request spamming against audiochan.com.
class RateLimitedHttpClient {
  RateLimitedHttpClient({
    required this._robotsService,
    http.Client? innerClient,
    this._minDelay = const Duration(milliseconds: 1150),
    this._timeout = const Duration(seconds: 15),
    Future<void> Function(Duration)? sleeper,
    DateTime Function()? clock,
  })  : _innerClient = innerClient ?? http.Client(),
        _sleeper = sleeper ?? Future<void>.delayed,
        _clock = clock ?? DateTime.now;

  static const String userAgent =
      'AudiochanMobileClient/1.0 (Android; Flutter; +https://audiochan.com)';

  final RobotsTxtService _robotsService;
  final http.Client _innerClient;
  final Duration _minDelay;
  final Duration _timeout;
  final Future<void> Function(Duration) _sleeper;
  final DateTime Function() _clock;

  Future<void> _queueTail = Future<void>.value();
  DateTime? _lastRequestAt;
  int _totalRequests = 0;
  int _blockedByRobots = 0;
  Duration _lastEffectiveDelay = const Duration(milliseconds: 1150);

  NetworkStats get stats => NetworkStats(
        totalRequests: _totalRequests,
        blockedByRobots: _blockedByRobots,
        effectiveDelay: _lastEffectiveDelay,
        lastRequestAt: _lastRequestAt,
      );

  /// Performs a rate-limited, robots.txt-checked GET request.
  ///
  /// Requests are strictly serialized through [_queueTail] so concurrent UI
  /// calls never hammer the origin server in parallel.
  Future<http.Response> get(
    Uri uri, {
    Map<String, String>? extraHeaders,
    bool expectHtml = true,
  }) {
    final completer = Completer<http.Response>();

    _queueTail = _queueTail.then((_) async {
      try {
        final response = await _executeGet(
          uri,
          extraHeaders: extraHeaders,
          expectHtml: expectHtml,
        );
        completer.complete(response);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });

    return completer.future;
  }

  /// Reserves a rate-limited slot for a WebView DOM render of a robots.txt-
  /// allowed public page so browser-rendered fetches obey the exact same
  /// crawl-delay and serialization guarantees.
  Future<T> runSerializedForUri<T>(
    Uri uri,
    Future<T> Function() action,
  ) {
    final completer = Completer<T>();

    _queueTail = _queueTail.then((_) async {
      try {
        final policy = await _robotsService.getPolicy(uri);
        if (!policy.isAllowed(uri)) {
          _blockedByRobots++;
          throw RobotsDisallowedException(
            uri,
            technicalDetails: 'Blocked by robots.txt for ${uri.path}',
          );
        }

        await _waitForRateLimit(policy.crawlDelay);
        _lastRequestAt = _clock();
        _totalRequests++;

        final result = await action();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });

    return completer.future;
  }

  Future<http.Response> _executeGet(
    Uri uri, {
    Map<String, String>? extraHeaders,
    required bool expectHtml,
  }) async {
    final policy = await _robotsService.getPolicy(uri);
    if (!policy.isAllowed(uri)) {
      _blockedByRobots++;
      throw RobotsDisallowedException(
        uri,
        technicalDetails: 'Blocked by robots.txt: $uri',
      );
    }

    await _waitForRateLimit(policy.crawlDelay);

    final headers = <String, String>{
      'User-Agent': userAgent,
      'Accept': expectHtml
          ? 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
          : 'application/xml,text/xml,text/plain;q=0.9,*/*;q=0.5',
      'Accept-Language': 'en-US,en;q=0.9,de;q=0.7',
      ...?extraHeaders,
    };

    _lastRequestAt = _clock();
    _totalRequests++;

    try {
      final response =
          await _innerClient.get(uri, headers: headers).timeout(_timeout);

      if (response.statusCode == 429) {
        final retryHeader = response.headers['retry-after'];
        final retrySeconds = retryHeader != null ? int.tryParse(retryHeader) : null;
        throw RateLimitException(
          retryAfter:
              retrySeconds != null ? Duration(seconds: retrySeconds) : null,
          technicalDetails: 'HTTP 429 on $uri',
        );
      }

      if (response.statusCode == 404 || response.statusCode == 410) {
        throw ResourceOfflineException(
          statusCode: response.statusCode,
          technicalDetails: 'HTTP ${response.statusCode} on $uri',
        );
      }

      if (response.statusCode >= 500) {
        throw ResourceOfflineException(
          statusCode: response.statusCode,
          technicalDetails: 'HTTP ${response.statusCode} on $uri',
        );
      }

      if (response.statusCode == 403) {
        final bodyLower = response.body.toLowerCase();
        if (bodyLower.contains('turnstile') ||
            bodyLower.contains('verify you are human') ||
            bodyLower.contains('cf-challenge')) {
          throw MediaProtectedException(
            sourcePageUrl: uri.toString(),
            technicalDetails: 'HTTP 403 challenge on $uri',
          );
        }
        throw ResourceOfflineException(
          statusCode: 403,
          userMessage: 'Zugriff auf diese Seite wurde vom Server abgelehnt (HTTP 403).',
          technicalDetails: 'HTTP 403 on $uri',
        );
      }

      return response;
    } on ScraperException {
      rethrow;
    } on SocketException catch (e) {
      throw NetworkUnavailableException(technicalDetails: e.message);
    } on TimeoutException catch (e) {
      throw NetworkUnavailableException(
        technicalDetails: 'Timeout after ${_timeout.inSeconds}s: ${e.message ?? ''}',
      );
    } on http.ClientException catch (e) {
      throw NetworkUnavailableException(technicalDetails: e.message);
    }
  }

  Future<void> _waitForRateLimit(Duration robotsCrawlDelay) async {
    final requiredDelay =
        robotsCrawlDelay > _minDelay ? robotsCrawlDelay : _minDelay;
    _lastEffectiveDelay = requiredDelay;

    final last = _lastRequestAt;
    if (last == null) return;

    final elapsed = _clock().difference(last);
    if (elapsed < requiredDelay) {
      await _sleeper(requiredDelay - elapsed);
    }
  }

  void close() {
    _innerClient.close();
  }
}
