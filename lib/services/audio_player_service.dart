import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../data/models/audio_models.dart';

/// Persistent audio playback controller backed by `just_audio`.
///
/// Lives above navigation tabs so playback continues smoothly while the user
/// scrolls feeds, switches categories, or opens detail pages.
class AudioPlayerService extends ChangeNotifier {
  AudioPlayerService({
    this._enableNativeAudio = true,
    this._offlinePathResolver,
  });

  final bool _enableNativeAudio;
  final String? Function(String itemId)? _offlinePathResolver;
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;

  AudioItem? _currentItem;
  final List<AudioItem> _queue = [];
  bool _isPlaying = false;
  bool _isLoading = false;
  bool _isMuted = false;
  bool _isLooping = false;
  bool _isLocalPreview = false;
  bool _isOfflineFile = false;
  bool _requiresWebVerification = false;
  double _playbackSpeed = 1.0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String? _statusMessage;

  Timer? _fallbackTicker;

  AudioItem? get currentItem => _currentItem;
  List<AudioItem> get queue => List.unmodifiable(_queue);
  bool get hasActiveSession => _currentItem != null;
  bool get isPlaying => _isPlaying;
  bool get isLoading => _isLoading;
  bool get isMuted => _isMuted;
  bool get isLooping => _isLooping;
  bool get isLocalPreview => _isLocalPreview;
  bool get isPlayingOfflineFile => _isOfflineFile;
  bool get requiresWebVerification => _requiresWebVerification;
  double get playbackSpeed => _playbackSpeed;
  Duration get position => _position;
  Duration get duration => _duration;
  String? get statusMessage => _statusMessage;

  double get progress {
    if (_duration.inMilliseconds <= 0) return 0.0;
    return (_position.inMilliseconds / _duration.inMilliseconds)
        .clamp(0.0, 1.0);
  }

  static const List<double> speedSteps = [0.75, 1.0, 1.25, 1.5, 2.0];

  Future<void> _ensureInitialized() async {
    if (!_enableNativeAudio || _player != null) return;
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());

      final player = AudioPlayer();
      _player = player;

      _stateSub = player.playerStateStream.listen((state) {
        _isPlaying = state.playing;
        _isLoading = state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering;

        if (state.processingState == ProcessingState.completed) {
          if (_isLooping) {
            player.seek(Duration.zero);
            player.play();
          } else if (_queue.isNotEmpty) {
            playNext();
          } else {
            _isPlaying = false;
          }
        }
        notifyListeners();
      });

      _posSub = player.positionStream.listen((pos) {
        _position = pos;
        notifyListeners();
      });

      _durSub = player.durationStream.listen((dur) {
        if (dur != null) {
          _duration = dur;
          notifyListeners();
        }
      });
    } catch (_) {
      // Headless / test environment without platform audio plugin.
      _player = null;
    }
  }

  /// Starts playing an entire playlist sequentially: plays the first track
  /// immediately and queues the remaining items.
  Future<void> playPlaylist(List<AudioItem> items) async {
    if (items.isEmpty) return;
    _queue
      ..clear()
      ..addAll(items.skip(1));
    notifyListeners();
    await playItem(items.first);
  }

  /// Starts playing [item]. Prefers a locally downloaded offline file if
  /// available, then [overrideUrl] / [item.directAudioUrl]. If audiochan.com
  /// gates the stream behind Cloudflare Turnstile, activates the mini-player in
  /// an honest verification-required state without bypassing any bot check.
  Future<void> playItem(
    AudioItem item, {
    String? overrideUrl,
  }) async {
    _fallbackTicker?.cancel();
    _currentItem = item;
    _isLocalPreview = false;
    _isOfflineFile = false;
    _position = Duration.zero;
    _duration = Duration(seconds: item.durationSeconds ?? 0);
    _statusMessage = null;

    final offlinePath = _offlinePathResolver?.call(item.id);
    final streamUrl = overrideUrl ?? item.directAudioUrl;

    if (offlinePath == null && (streamUrl == null || streamUrl.isEmpty)) {
      await _player?.stop();
      _isPlaying = false;
      _isLoading = false;
      _requiresWebVerification = true;
      _statusMessage =
          'Direkter Audio-Stream ist durch audiochan.com geschützt. Öffne die Seite im In-App-Browser oder nutze die lokale Player-Vorschau.';
      notifyListeners();
      return;
    }

    _requiresWebVerification = false;
    _isOfflineFile = offlinePath != null;
    if (_isOfflineFile) {
      _statusMessage = 'Offline-Wiedergabe aus lokalem Speicher.';
    }
    _isLoading = true;
    notifyListeners();

    await _ensureInitialized();
    final player = _player;
    if (player == null) {
      _isLoading = false;
      _isPlaying = true;
      _startFallbackClock();
      notifyListeners();
      return;
    }

    try {
      final loadedDur = offlinePath != null
          ? await player.setFilePath(offlinePath)
          : await player.setUrl(streamUrl!);
      if (loadedDur != null) _duration = loadedDur;
      await player.setSpeed(_playbackSpeed);
      await player.setVolume(_isMuted ? 0.0 : 1.0);
      await player.setLoopMode(_isLooping ? LoopMode.one : LoopMode.off);
      _isLoading = false;
      notifyListeners();
      unawaited(player.play());
    } catch (e) {
      _isLoading = false;
      _isPlaying = false;
      _isOfflineFile = false;
      _requiresWebVerification = true;
      _statusMessage =
          'Audio-Link konnte nicht direkt abgespielt werden (offline oder geschützt). Öffne die Originalseite im Browser.';
      notifyListeners();
    }
  }

  /// Plays a clearly labeled, locally synthesized gentle ambient WAV tone so
  /// the user can test the native persistent mini-player, seekable waveform,
  /// speed, mute, and loop controls even when remote streams are gated.
  Future<void> playLocalAmbientPreview(AudioItem item) async {
    _fallbackTicker?.cancel();
    _currentItem = item;
    _requiresWebVerification = false;
    _isLocalPreview = true;
    _position = Duration.zero;
    _duration = const Duration(seconds: 24);
    _statusMessage =
        'Lokale Player-Vorschau (synthetisierter Ambient-Testton, kein Original-Stream).';
    _isLoading = true;
    notifyListeners();

    await _ensureInitialized();
    final player = _player;
    if (player == null) {
      _isLoading = false;
      _isPlaying = true;
      _startFallbackClock();
      notifyListeners();
      return;
    }

    try {
      final wavPath = await _writeAmbientPreviewWav();
      final loadedDur = await player.setFilePath(wavPath);
      if (loadedDur != null) _duration = loadedDur;
      await player.setSpeed(_playbackSpeed);
      await player.setVolume(_isMuted ? 0.0 : 1.0);
      await player.setLoopMode(_isLooping ? LoopMode.one : LoopMode.off);
      _isLoading = false;
      notifyListeners();
      unawaited(player.play());
    } catch (_) {
      _isLoading = false;
      _isPlaying = true;
      _startFallbackClock();
      notifyListeners();
    }
  }

  Future<void> togglePlayPause() async {
    if (_currentItem == null) return;
    if (_requiresWebVerification) return;

    final player = _player;
    if (player != null) {
      if (_isPlaying) {
        await player.pause();
      } else {
        unawaited(player.play());
      }
      return;
    }

    _isPlaying = !_isPlaying;
    if (_isPlaying) {
      _startFallbackClock();
    } else {
      _fallbackTicker?.cancel();
    }
    notifyListeners();
  }

  Future<void> seekToFraction(double fraction) async {
    if (_duration.inMilliseconds <= 0) return;
    final clamped = fraction.clamp(0.0, 1.0);
    final target = Duration(
      milliseconds: (_duration.inMilliseconds * clamped).round(),
    );
    await seek(target);
  }

  Future<void> seek(Duration target) async {
    final clamped = target < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && target > _duration ? _duration : target);
    _position = clamped;
    notifyListeners();
    await _player?.seek(clamped);
  }

  Future<void> seekRelative(Duration delta) => seek(_position + delta);

  Future<void> cycleSpeed() async {
    final idx = speedSteps.indexOf(_playbackSpeed);
    final next = speedSteps[(idx + 1) % speedSteps.length];
    await setSpeed(next);
  }

  Future<void> setSpeed(double speed) async {
    _playbackSpeed = speed;
    await _player?.setSpeed(speed);
    notifyListeners();
  }

  Future<void> toggleMute() async {
    _isMuted = !_isMuted;
    await _player?.setVolume(_isMuted ? 0.0 : 1.0);
    notifyListeners();
  }

  Future<void> toggleLoop() async {
    _isLooping = !_isLooping;
    await _player?.setLoopMode(_isLooping ? LoopMode.one : LoopMode.off);
    notifyListeners();
  }

  void addToQueue(AudioItem item) {
    if (_queue.any((q) => q.id == item.id)) return;
    _queue.add(item);
    notifyListeners();
  }

  void removeFromQueue(String itemId) {
    _queue.removeWhere((q) => q.id == itemId);
    notifyListeners();
  }

  void clearQueue() {
    _queue.clear();
    notifyListeners();
  }

  Future<void> playNext() async {
    if (_queue.isEmpty) return;
    final next = _queue.removeAt(0);
    notifyListeners();
    await playItem(next);
  }

  Future<void> stopAndDismiss() async {
    _fallbackTicker?.cancel();
    await _player?.stop();
    _currentItem = null;
    _isPlaying = false;
    _isLoading = false;
    _isLocalPreview = false;
    _requiresWebVerification = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _statusMessage = null;
    notifyListeners();
  }

  void _startFallbackClock() {
    _fallbackTicker?.cancel();
    if (_duration.inSeconds <= 0) {
      _duration = const Duration(seconds: 24);
    }
    _fallbackTicker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_isPlaying) return;
      final stepMs = (250 * _playbackSpeed).round();
      final next = _position + Duration(milliseconds: stepMs);
      if (next >= _duration) {
        if (_isLooping) {
          _position = Duration.zero;
        } else {
          _position = _duration;
          _isPlaying = false;
          _fallbackTicker?.cancel();
        }
      } else {
        _position = next;
      }
      notifyListeners();
    });
  }

  Future<String> _writeAmbientPreviewWav() async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/audiochan_preview_ambient.wav');
    if (await file.exists()) return file.path;

    const sampleRate = 22050;
    const durationSec = 24;
    const numSamples = sampleRate * durationSec;
    const dataSize = numSamples * 2;
    final buffer = ByteData(44 + dataSize);

    void writeAscii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        buffer.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    buffer.setUint32(4, 36 + dataSize, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    buffer.setUint32(16, 16, Endian.little);
    buffer.setUint16(20, 1, Endian.little); // PCM
    buffer.setUint16(22, 1, Endian.little); // mono
    buffer.setUint32(24, sampleRate, Endian.little);
    buffer.setUint32(28, sampleRate * 2, Endian.little);
    buffer.setUint16(32, 2, Endian.little);
    buffer.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    buffer.setUint32(40, dataSize, Endian.little);

    // Gentle warm harmonic pad chord (C4 + G4 + D5 with slow breath envelope).
    for (var i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      final fadeIn = (t / 1.5).clamp(0.0, 1.0);
      final fadeOut = ((durationSec - t) / 1.5).clamp(0.0, 1.0);
      final lfo = 0.65 + 0.35 * sin(2 * pi * 0.22 * t);
      final wave = 0.50 * sin(2 * pi * 261.63 * t) +
          0.32 * sin(2 * pi * 392.00 * t) +
          0.18 * sin(2 * pi * 587.33 * t);
      final sample = (wave * fadeIn * fadeOut * lfo * 6200).round().clamp(-32767, 32767);
      buffer.setInt16(44 + i * 2, sample, Endian.little);
    }

    await file.writeAsBytes(buffer.buffer.asUint8List(), flush: true);
    return file.path;
  }

  @override
  void dispose() {
    _fallbackTicker?.cancel();
    _stateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _player?.dispose();
    super.dispose();
  }
}
