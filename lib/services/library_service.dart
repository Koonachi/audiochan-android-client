import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/errors/scraper_exceptions.dart';
import '../core/network/robots_txt_service.dart';
import '../data/models/audio_models.dart';
import '../data/models/library_models.dart';

/// Manages local user playlists and robots.txt-compliant offline audio
/// downloads for direct public audio URLs.
class LibraryService extends ChangeNotifier {
  LibraryService({
    this._robotsService,
    http.Client? httpClient,
    this._storageDirProvider,
  })  : _httpClient = httpClient ?? http.Client();

  static const _playlistsKey = 'ac_playlists_v1';
  static const _downloadsKey = 'ac_offline_downloads_v1';

  final RobotsTxtService? _robotsService;
  final http.Client _httpClient;
  final Future<Directory> Function()? _storageDirProvider;

  final List<UserPlaylist> _playlists = [];
  final Map<String, OfflineAudioEntry> _downloads = {};
  final Map<String, double> _activeProgress = {};

  List<UserPlaylist> get playlists => List.unmodifiable(_playlists);
  List<OfflineAudioEntry> get downloads => _downloads.values.toList()
    ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));

  int get totalOfflineBytes =>
      _downloads.values.fold(0, (sum, e) => sum + e.sizeBytes);

  bool isDownloaded(String itemId) => _downloads.containsKey(itemId);

  OfflineAudioEntry? getOfflineEntry(String itemId) => _downloads[itemId];

  String? getLocalFilePathIfReady(String itemId) {
    final entry = _downloads[itemId];
    if (entry == null) return null;
    if (File(entry.localFilePath).existsSync()) {
      return entry.localFilePath;
    }
    return null;
  }

  double? downloadProgress(String itemId) => _activeProgress[itemId];
  bool isDownloading(String itemId) => _activeProgress.containsKey(itemId);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawPlaylists = prefs.getString(_playlistsKey);
      if (rawPlaylists != null) {
        final decoded = jsonDecode(rawPlaylists) as List;
        _playlists
          ..clear()
          ..addAll(
            decoded
                .map((e) => UserPlaylist.fromJson(e as Map<String, dynamic>)),
          );
      }

      final rawDownloads = prefs.getString(_downloadsKey);
      if (rawDownloads != null) {
        final decoded = jsonDecode(rawDownloads) as List;
        _downloads.clear();
        for (final raw in decoded) {
          final entry =
              OfflineAudioEntry.fromJson(raw as Map<String, dynamic>);
          if (File(entry.localFilePath).existsSync()) {
            _downloads[entry.item.id] = entry;
          }
        }
      }
      notifyListeners();
    } catch (_) {
      // Allow clean in-memory operation in headless tests.
    }
  }

  // --- Playlists ---

  Future<UserPlaylist> createPlaylist(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Playlist-Name darf nicht leer sein.');
    }
    final playlist = UserPlaylist(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
      createdAt: DateTime.now(),
    );
    _playlists.insert(0, playlist);
    notifyListeners();
    await _persistPlaylists();
    return playlist;
  }

  Future<void> renamePlaylist(String playlistId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    _playlists[idx] = _playlists[idx].copyWith(name: trimmed);
    notifyListeners();
    await _persistPlaylists();
  }

  Future<void> deletePlaylist(String playlistId) async {
    _playlists.removeWhere((p) => p.id == playlistId);
    notifyListeners();
    await _persistPlaylists();
  }

  Future<bool> addItemToPlaylist(String playlistId, AudioItem item) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return false;
    final current = _playlists[idx];
    if (current.items.any((i) => i.id == item.id)) return false;

    _playlists[idx] = current.copyWith(items: [...current.items, item]);
    notifyListeners();
    await _persistPlaylists();
    return true;
  }

  Future<void> removeItemFromPlaylist(String playlistId, String itemId) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final current = _playlists[idx];
    _playlists[idx] = current.copyWith(
      items: current.items.where((i) => i.id != itemId).toList(),
    );
    notifyListeners();
    await _persistPlaylists();
  }

  // --- Offline Downloads ---

  /// Downloads a public direct audio link (`item.directAudioUrl` or
  /// [overrideUrl]) to local storage for offline playback.
  ///
  /// Never bypasses Cloudflare Turnstile or robots.txt rules: if no direct
  /// stream URL is exposed, throws [MediaProtectedException].
  Future<OfflineAudioEntry> downloadAudio(
    AudioItem item, {
    String? overrideUrl,
  }) async {
    final urlStr = (overrideUrl ?? item.directAudioUrl)?.trim();
    if (urlStr == null || urlStr.isEmpty) {
      throw MediaProtectedException(
        sourcePageUrl: item.pageUrl,
        userMessage:
            'Kein direkter Audio-Link verfügbar. Geschützte Streams auf audiochan.com können nicht automatisch heruntergeladen werden.',
      );
    }

    final uri = Uri.tryParse(urlStr);
    if (uri == null || !uri.hasScheme) {
      throw const ResourceOfflineException(
        statusCode: 400,
        userMessage: 'Ungültige Audio-Download-URL.',
      );
    }

    if (_robotsService != null) {
      final allowed = await _robotsService.isAllowed(uri);
      if (!allowed) {
        throw RobotsDisallowedException(uri);
      }
    }

    _activeProgress[item.id] = 0.05;
    notifyListeners();

    try {
      final request = http.Request('GET', uri)
        ..headers['User-Agent'] =
            'AudiochanMobileClient/1.0 (Android; Flutter; +https://audiochan.com)';

      final streamed =
          await _httpClient.send(request).timeout(const Duration(seconds: 30));

      if (streamed.statusCode == 403) {
        throw MediaProtectedException(
          sourcePageUrl: item.pageUrl,
          technicalDetails: 'HTTP 403 on download $uri',
        );
      }
      if (streamed.statusCode >= 400) {
        throw ResourceOfflineException(
          statusCode: streamed.statusCode,
          technicalDetails: 'HTTP ${streamed.statusCode} on download $uri',
        );
      }

      final baseDir = await _resolveStorageDir();
      final offlineDir = Directory('${baseDir.path}/offline_audio');
      if (!offlineDir.existsSync()) {
        await offlineDir.create(recursive: true);
      }

      final ext = _inferExtension(uri.path);
      final safeId = item.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final targetFile = File('${offlineDir.path}/$safeId.$ext');

      final totalLength = streamed.contentLength ?? 0;
      var received = 0;
      final sink = targetFile.openWrite();

      try {
        await for (final chunk in streamed.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (totalLength > 0) {
            _activeProgress[item.id] =
                (received / totalLength).clamp(0.05, 0.99);
            notifyListeners();
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      final entry = OfflineAudioEntry(
        item: item.copyWith(directAudioUrl: urlStr),
        localFilePath: targetFile.path,
        sizeBytes: received,
        downloadedAt: DateTime.now(),
      );
      _downloads[item.id] = entry;
      _activeProgress.remove(item.id);
      notifyListeners();
      await _persistDownloads();
      return entry;
    } on ScraperException {
      _activeProgress.remove(item.id);
      notifyListeners();
      rethrow;
    } catch (e) {
      _activeProgress.remove(item.id);
      notifyListeners();
      throw NetworkUnavailableException(
        userMessage: 'Download fehlgeschlagen. Prüfe deine Internetverbindung.',
        technicalDetails: e.toString(),
      );
    }
  }

  Future<void> deleteOfflineAudio(String itemId) async {
    final entry = _downloads.remove(itemId);
    if (entry != null) {
      try {
        final file = File(entry.localFilePath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
      notifyListeners();
      await _persistDownloads();
    }
  }

  Future<void> clearAllDownloads() async {
    final entries = _downloads.values.toList();
    _downloads.clear();
    for (final entry in entries) {
      try {
        final file = File(entry.localFilePath);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    notifyListeners();
    await _persistDownloads();
  }

  Future<Directory> _resolveStorageDir() async {
    if (_storageDirProvider != null) {
      return _storageDirProvider();
    }
    return getApplicationDocumentsDirectory();
  }

  static String _inferExtension(String path) {
    final lower = path.toLowerCase();
    for (final ext in ['mp3', 'm4a', 'ogg', 'opus', 'wav', 'aac', 'flac']) {
      if (lower.endsWith('.$ext')) return ext;
    }
    return 'mp3';
  }

  Future<void> _persistPlaylists() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _playlistsKey,
        jsonEncode(_playlists.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _persistDownloads() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _downloadsKey,
        jsonEncode(_downloads.values.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _httpClient.close();
    super.dispose();
  }
}
