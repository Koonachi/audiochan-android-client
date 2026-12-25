/// Typed exception hierarchy for scraping, networking, caching, and playback.
sealed class ScraperException implements Exception {
  const ScraperException(
    this.userMessage, {
    this.technicalDetails,
    this.isRetryable = true,
  });

  /// Human-readable message suitable for display in the UI.
  final String userMessage;

  /// Optional technical diagnostics (HTTP status, URL, parser detail).
  final String? technicalDetails;

  /// Whether a retry button makes sense for this failure.
  final bool isRetryable;

  @override
  String toString() =>
      '$runtimeType: $userMessage${technicalDetails != null ? ' ($technicalDetails)' : ''}';
}

/// Device is offline, DNS failed, or request timed out.
final class NetworkUnavailableException extends ScraperException {
  const NetworkUnavailableException({
    String userMessage =
        'Keine Internetverbindung oder Zeitüberschreitung beim Laden von audiochan.com.',
    super.technicalDetails,
  }) : super(userMessage, isRetryable: true);
}

/// Request was intentionally blocked by our robots.txt compliance guard.
final class RobotsDisallowedException extends ScraperException {
  const RobotsDisallowedException(
    this.uri, {
    super.technicalDetails,
  }) : super(
          'Dieser Pfad ist laut robots.txt von audiochan.com nicht für automatisierte Abrufe freigegeben.',
          isRetryable: false,
        );

  final Uri uri;
}

/// Server returned HTTP 429 Too Many Requests.
final class RateLimitException extends ScraperException {
  const RateLimitException({
    this.retryAfter,
    super.technicalDetails,
  }) : super(
          'Zu viele Anfragen an audiochan.com. Bitte warte kurz, bevor du es erneut versuchst.',
          isRetryable: true,
        );

  final Duration? retryAfter;
}

/// Target resource returned 404/410 or is temporarily offline (5xx).
final class ResourceOfflineException extends ScraperException {
  const ResourceOfflineException({
    required this.statusCode,
    String? userMessage,
    super.technicalDetails,
  }) : super(
          userMessage ??
              (statusCode == 404 || statusCode == 410
                  ? 'Dieser Eintrag ist nicht mehr verfügbar oder wurde entfernt.'
                  : 'Der Server von audiochan.com ist derzeit nicht erreichbar (HTTP $statusCode).'),
          isRetryable: statusCode >= 500,
        );

  final int statusCode;
}

/// HTML/XML structure changed or returned an unrendered SPA shell.
final class HtmlStructureChangedException extends ScraperException {
  const HtmlStructureChangedException({
    String userMessage =
        'Die HTML-Struktur von audiochan.com konnte nicht vollständig ausgelesen werden.',
    super.technicalDetails,
    this.isClientRenderedSpa = false,
  }) : super(userMessage, isRetryable: true);

  final bool isClientRenderedSpa;
}

/// Audio stream requires interactive human verification (e.g. Cloudflare Turnstile).
final class MediaProtectedException extends ScraperException {
  const MediaProtectedException({
    required this.sourcePageUrl,
    String userMessage =
        'Dieser Audio-Stream ist durch eine Verifizierung auf audiochan.com geschützt. Öffne die Seite direkt im In-App-Browser.',
    super.technicalDetails,
  }) : super(userMessage, isRetryable: false);

  final String sourcePageUrl;
}
