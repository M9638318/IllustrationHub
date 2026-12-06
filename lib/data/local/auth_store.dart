import 'dart:convert';

import 'package:comic_reader/data/local/local_storage.dart';
import 'package:comic_reader/data/local/secure_store.dart';

/// Per-source session data. Cookies and credential-like values are stored in
/// the platform secure store; non-sensitive metadata remains in LocalStorage.
class AuthStore {
  static const _storeKey = 'auth';
  static const _securePrefix = 'illustrationhub.auth.source.';

  final LocalStorage _storage;
  final SecureStore? _secureStore;
  Map<String, Map<String, dynamic>> _cache = {};
  bool _initialized = false;

  AuthStore({required LocalStorage storage, SecureStore? secureStore})
      : _storage = storage,
        _secureStore = secureStore;

  Future<void> init() async {
    if (_initialized) return;
    final raw = await _storage.read(_storeKey);
    if (raw != null && raw.isNotEmpty) {
      _cache = Map<String, Map<String, dynamic>>.from(
        raw.map((k, v) => MapEntry(
          k.toString(),
          Map<String, dynamic>.from(v as Map),
        )),
      );
    }
    final secure = _secureStore;
    if (secure != null) {
      for (final sourceId in _cache.keys.toList()) {
        final stored = await secure.read('$_securePrefix$sourceId');
        if (stored == null || stored.isEmpty) continue;
        try {
          final values = Map<String, dynamic>.from(jsonDecode(stored) as Map);
          _cache[sourceId] = {...?_cache[sourceId], ...values};
        } catch (_) {
          // An invalid secure record is ignored; it is never logged.
        }
      }
      // Migrate legacy cookies/tokens out of the ordinary local settings file.
      var migrated = false;
      for (final entry in _cache.entries) {
        final sensitive = _takeSensitive(entry.value);
        if (sensitive.isNotEmpty) {
          await _writeSecure(entry.key, sensitive);
          entry.value.addAll(sensitive);
          migrated = true;
        }
      }
      if (migrated) await _persist();
    }
    _initialized = true;
  }

  Map<String, dynamic> _takeSensitive(Map<String, dynamic> values) {
    final result = <String, dynamic>{};
    for (final key in values.keys.toList()) {
      final lower = key.toLowerCase();
      if (lower.contains('cookie') ||
          lower.contains('token') ||
          lower.contains('password') ||
          lower.contains('secret') ||
          lower.contains('authorization')) {
        result[key] = values.remove(key);
      }
    }
    return result;
  }

  Future<void> _writeSecure(String sourceId, Map<String, dynamic> values) async {
    final secure = _secureStore;
    if (secure == null || values.isEmpty) return;
    final key = '$_securePrefix$sourceId';
    final existing = await secure.read(key);
    final merged = <String, dynamic>{};
    if (existing != null && existing.isNotEmpty) {
      try { merged.addAll(Map<String, dynamic>.from(jsonDecode(existing) as Map)); } catch (_) {}
    }
    merged.addAll(values);
    await secure.write(key, jsonEncode(merged));
  }

  Map<String, dynamic>? getExtra(String sourceId) => _cache[sourceId];

  String? getCookie(String sourceId) => _cache[sourceId]?['cookie'] as String?;

  String? getUserAgent(String sourceId) => _cache[sourceId]?['userAgent'] as String?;

  Future<void> saveExtra(String sourceId, Map<String, dynamic> data) async {
    await init();
    final copy = Map<String, dynamic>.from(data);
    final sensitive = _takeSensitive(copy);
    _cache[sourceId] = {...?_cache[sourceId], ...copy, ...sensitive};
    await _writeSecure(sourceId, sensitive);
    await _persist();
  }

  Future<void> clearCookie(String sourceId) async {
    await init();
    _cache[sourceId]?.remove('cookie');
    final secure = _secureStore;
    if (secure != null) {
      final key = '$_securePrefix$sourceId';
      final raw = await secure.read(key);
      if (raw != null && raw.isNotEmpty) {
        try {
          final values = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          values.remove('cookie');
          if (values.isEmpty) {
            await secure.delete(key);
          } else {
            await secure.write(key, jsonEncode(values));
          }
        } catch (_) {
          await secure.delete(key);
        }
      }
    }
    await _persist();
  }

  Future<void> clearSource(String sourceId) async {
    await init();
    _cache.remove(sourceId);
    await _secureStore?.delete('$_securePrefix$sourceId');
    await _persist();
  }

  Future<void> clearAll() async {
    await init();
    final ids = _cache.keys.toList();
    _cache.clear();
    for (final id in ids) {
      await _secureStore?.delete('$_securePrefix$id');
    }
    await _persist();
  }

  bool hasAuth(String sourceId) => _cache.containsKey(sourceId) && _cache[sourceId]!.isNotEmpty;

  Future<void> _persist() async {
    final ordinary = <String, Map<String, dynamic>>{};
    for (final entry in _cache.entries) {
      final copy = Map<String, dynamic>.from(entry.value);
      _takeSensitive(copy);
      ordinary[entry.key] = copy;
    }
    await _storage.write(_storeKey, ordinary);
  }
}
