import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class CacheEntry {
  const CacheEntry({
    required this.value,
    required this.storedAt,
    required this.ttl,
  });

  final String value;
  final DateTime storedAt;
  final Duration ttl;

  bool isExpiredAt(DateTime now) => now.difference(storedAt) >= ttl;

  Map<String, dynamic> toJson() => {
        'v': value,
        'ts': storedAt.millisecondsSinceEpoch,
        'ttl': ttl.inMilliseconds,
      };

  factory CacheEntry.fromJson(Map<String, dynamic> json) {
    return CacheEntry(
      value: json['v'] as String,
      storedAt: DateTime.fromMillisecondsSinceEpoch(json['ts'] as int),
      ttl: Duration(milliseconds: json['ttl'] as int),
    );
  }
}

class CacheStats {
  const CacheStats({
    required this.memoryEntries,
    required this.hits,
    required this.misses,
  });

  final int memoryEntries;
  final int hits;
  final int misses;
}

/// Two-tier TTL cache (in-memory + SharedPreferences) with stale-offline reads.
class CacheService {
  CacheService({
    this._prefs,
    DateTime Function()? clock,
    this._maxMemoryEntries = 64,
  })  : _clock = clock ?? DateTime.now;

  static const String _keyPrefix = 'ac_cache_v2_';

  SharedPreferences? _prefs;
  final DateTime Function() _clock;
  final int _maxMemoryEntries;
  final Map<String, CacheEntry> _memory = {};

  int _hits = 0;
  int _misses = 0;

  CacheStats get stats => CacheStats(
        memoryEntries: _memory.length,
        hits: _hits,
        misses: _misses,
      );

  Future<SharedPreferences?> _ensurePrefs() async {
    if (_prefs != null) return _prefs;
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      // Allow pure in-memory operation in headless tests without prefs binding.
    }
    return _prefs;
  }

  /// Returns a fresh cached value, or `null` if absent or expired.
  Future<String?> get(String key) async {
    final entry = await _readEntry(key);
    if (entry == null || entry.isExpiredAt(_clock())) {
      _misses++;
      return null;
    }
    _hits++;
    return entry.value;
  }

  /// Returns a cached value even if expired (used as offline fallback).
  Future<CacheEntry?> getStale(String key) async {
    return _readEntry(key);
  }

  /// Stores [value] under [key] for [ttl].
  Future<void> put(String key, String value, Duration ttl) async {
    final entry = CacheEntry(
      value: value,
      storedAt: _clock(),
      ttl: ttl,
    );

    if (_memory.length >= _maxMemoryEntries && !_memory.containsKey(key)) {
      _memory.remove(_memory.keys.first);
    }
    _memory[key] = entry;

    final prefs = await _ensurePrefs();
    if (prefs != null) {
      await prefs.setString('$_keyPrefix$key', jsonEncode(entry.toJson()));
    }
  }

  Future<void> remove(String key) async {
    _memory.remove(key);
    final prefs = await _ensurePrefs();
    if (prefs != null) {
      await prefs.remove('$_keyPrefix$key');
    }
  }

  Future<void> clear() async {
    _memory.clear();
    final prefs = await _ensurePrefs();
    if (prefs != null) {
      final keys = prefs.getKeys().where((k) => k.startsWith(_keyPrefix));
      for (final k in keys.toList()) {
        await prefs.remove(k);
      }
    }
  }

  Future<CacheEntry?> _readEntry(String key) async {
    final mem = _memory[key];
    if (mem != null) return mem;

    final prefs = await _ensurePrefs();
    final raw = prefs?.getString('$_keyPrefix$key');
    if (raw == null) return null;

    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final entry = CacheEntry.fromJson(decoded);
      _memory[key] = entry;
      return entry;
    } catch (_) {
      await prefs?.remove('$_keyPrefix$key');
      return null;
    }
  }
}
