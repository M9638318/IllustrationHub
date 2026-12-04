import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;

import 'package:comic_reader/core/utils/tag_normalizer.dart';
import 'local_storage.dart';

enum TagDictionaryKind { pixiv, danbooru }

class TagDictionaryDescriptor {
  final TagDictionaryKind kind;
  final String displayName;
  final String repository;
  final String fileName;
  final int expectedBytes;

  const TagDictionaryDescriptor({
    required this.kind,
    required this.displayName,
    required this.repository,
    required this.fileName,
    required this.expectedBytes,
  });

  List<String> get urls => [
        'https://raw.githubusercontent.com/$repository/main/tag.sqlite',
        'https://github.com/$repository/raw/refs/heads/main/tag.sqlite',
      ];
}

class TagDictionaryStore extends ChangeNotifier {
  final LocalStorage _storage;
  final Dio _dio;

  static const String _key = 'illustration_tag_dictionary';
  static const String pixivRepository =
      'ffdkj/Pixiv_Tag-Chinese-English-Translation-Table';
  static const String danbooruRepository =
      'ffdkj/ffdkj-Danbooru_Tag-Chinese-English-Translation-Table';

  static const Map<TagDictionaryKind, TagDictionaryDescriptor> descriptors = {
    TagDictionaryKind.pixiv: TagDictionaryDescriptor(
      kind: TagDictionaryKind.pixiv,
      displayName: 'Pixiv 标签词典',
      repository: pixivRepository,
      fileName: 'pixiv_tags.sqlite',
      expectedBytes: 16080896,
    ),
    TagDictionaryKind.danbooru: TagDictionaryDescriptor(
      kind: TagDictionaryKind.danbooru,
      displayName: 'Danbooru 标签词典',
      repository: danbooruRepository,
      fileName: 'danbooru_tags.sqlite',
      expectedBytes: 25190400,
    ),
  };

  Map<String, String> _aliases = {};
  bool _initialized = false;
  Directory? _dictionaryDirectory;
  final Map<TagDictionaryKind, sqflite.Database> _databases = {};
  final Map<TagDictionaryKind, String> _tableNames = {};
  final Map<TagDictionaryKind, Set<String>> _columns = {};
  final Map<TagDictionaryKind, int> _rowCounts = {};
  final Map<TagDictionaryKind, double> _progress = {};
  final Set<TagDictionaryKind> _downloading = {};

  TagDictionaryStore({required LocalStorage storage, Dio? dio})
      : _storage = storage,
        _dio = dio ?? Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 25),
          receiveTimeout: const Duration(minutes: 6),
          sendTimeout: const Duration(minutes: 1),
          followRedirects: true,
          maxRedirects: 8,
          headers: const {'User-Agent': 'IllustrationHub/1.0 tag-dictionary'},
        ));

  bool get isInitialized => _initialized;
  Map<String, String> get aliases => Map.unmodifiable(_aliases);
  bool get isDatabaseSupported => !kIsWeb &&
      (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  bool hasDictionary(TagDictionaryKind kind) =>
      _databases.containsKey(kind) || _rowCounts.containsKey(kind);

  int rowCount(TagDictionaryKind kind) => _rowCounts[kind] ?? 0;
  double progress(TagDictionaryKind kind) => _progress[kind] ?? 0;
  bool isDownloading(TagDictionaryKind kind) => _downloading.contains(kind);

  int fileSize(TagDictionaryKind kind) {
    final path = _databasePath(kind);
    if (path == null) return 0;
    try {
      final file = File(path);
      return file.existsSync() ? file.lengthSync() : 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> init() async {
    if (_initialized) return;
    final data = await _storage.read(_key);
    final raw = data?['aliases'];
    if (raw is Map) {
      _aliases = {
        for (final entry in raw.entries)
          if (entry.key is String && entry.value is String)
            TagNormalizer.normalizeKey(entry.key as String):
                (entry.value as String).trim(),
      }..removeWhere((key, value) => key.isEmpty || value.isEmpty);
    }
    TagNormalizer.setCustomAliases(_aliases);
    _initialized = true;

    if (isDatabaseSupported) {
      _dictionaryDirectory = await _getDictionaryDirectory();
      for (final kind in TagDictionaryKind.values) {
        final path = _databasePath(kind)!;
        final destination = File(path);
        await _recoverDatabaseFiles(kind, destination);
        if (await destination.exists()) {
          try {
            await _openAndValidate(kind, path);
          } catch (e) {
            debugPrint('[tag-dictionary] ${kind.name} 本地数据库不可用: $e');
            await _closeDatabase(kind);
          }
        }
      }
    }
  }

  /// Reload after a data-backup restore replaces the underlying JSON key.
  Future<void> reload() async {
    // A data restore replaces the JSON aliases but not the SQLite files.
    // Close handles first so init() does not open duplicate connections.
    for (final kind in TagDictionaryKind.values) {
      await _closeDatabase(kind);
    }
    _rowCounts.clear();
    TagNormalizer.clearDatabaseAliases();
    _initialized = false;
    _aliases = {};
    await init();
    notifyListeners();
  }

  Future<bool> setAlias(String alias, String canonical) async {
    await init();
    final key = TagNormalizer.normalizeKey(alias);
    final value = canonical.trim();
    if (key.isEmpty || value.isEmpty) return false;
    _aliases[key] = value;
    TagNormalizer.setCustomAliases(_aliases);
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> removeAlias(String alias) async {
    await init();
    final key = TagNormalizer.normalizeKey(alias);
    if (_aliases.remove(key) == null) return;
    TagNormalizer.setCustomAliases(_aliases);
    await _persist();
    notifyListeners();
  }

  Future<void> clearCustomAliases() async {
    await init();
    if (_aliases.isEmpty) return;
    _aliases.clear();
    TagNormalizer.setCustomAliases(_aliases);
    await _persist();
    notifyListeners();
  }

  /// Downloads one of the MIT-licensed upstream SQLite dictionaries. The file
  /// is staged, signature-checked and schema-checked before replacing the old
  /// copy, so an interrupted update never destroys a working dictionary.
  Future<void> downloadDictionary(
    TagDictionaryKind kind, {
    void Function(double progress)? onProgress,
  }) async {
    await init();
    _ensureDatabaseSupported();
    if (_downloading.contains(kind)) return;
    _downloading.add(kind);
    _progress[kind] = 0;
    notifyListeners();

    final descriptor = descriptors[kind]!;
    final destination = File(_databasePath(kind)!);
    final temp = File('${destination.path}.download');
    Object? lastError;
    try {
      await destination.parent.create(recursive: true);
      for (final url in descriptor.urls) {
        try {
          if (await temp.exists()) await temp.delete();
          await _dio.download(
            url,
            temp.path,
            deleteOnError: true,
            onReceiveProgress: (received, total) {
              final value = total > 0
                  ? (received / total).clamp(0.0, 1.0).toDouble()
                  : 0.0;
              _progress[kind] = value;
              onProgress?.call(value);
              notifyListeners();
            },
          );
          await _validateSqliteSignature(temp);
          await _validateDatabase(kind, temp.path);
          await _installValidatedDatabase(kind, temp, destination);
          _progress[kind] = 1;
          notifyListeners();
          return;
        } catch (e) {
          lastError = e;
          debugPrint('[tag-dictionary] download mirror failed ($url): $e');
        }
      }
      throw StateError('下载${descriptor.displayName}失败：$lastError');
    } finally {
      if (await temp.exists()) await temp.delete();
      _downloading.remove(kind);
      notifyListeners();
    }
  }

  /// Imports a database file downloaded manually (useful when GitHub is not
  /// reachable from the device network). The database is validated before use.
  Future<void> importDatabase(TagDictionaryKind kind, String sourcePath) async {
    await init();
    _ensureDatabaseSupported();
    final source = File(sourcePath);
    if (!await source.exists()) throw StateError('选择的数据库文件不存在');
    final destination = File(_databasePath(kind)!);
    final temp = File('${destination.path}.import');
    await destination.parent.create(recursive: true);
    await source.copy(temp.path);
    try {
      await _validateSqliteSignature(temp);
      await _validateDatabase(kind, temp.path);
      await _installValidatedDatabase(kind, temp, destination);
      notifyListeners();
    } catch (_) {
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  Future<void> removeDatabase(TagDictionaryKind kind) async {
    await init();
    await _closeDatabase(kind);
    final path = _databasePath(kind);
    if (path != null) {
      final file = File(path);
      final backup = File('$path.previous');
      if (await file.exists()) await file.delete();
      if (await backup.exists()) await backup.delete();
    }
    _rowCounts.remove(kind);
    TagNormalizer.clearDatabaseAliases();
    notifyListeners();
  }

  /// Resolve only tags present in the current result page. This avoids loading
  /// 500k dictionary rows into RAM on low-end Android devices. Resolved aliases
  /// are placed in TagNormalizer's bounded in-memory cache for sync filtering.
  Future<void> resolveTags(Iterable<String> rawTags) async {
    await init();
    if (!isDatabaseSupported || _databases.isEmpty) return;
    final tags = <String>{};
    for (final raw in rawTags) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      // Keep the exact source spelling for SQL lookup (some Pixiv English
      // tags contain spaces), and also query the app's underscore-normalized
      // spelling used by Danbooru metadata.
      tags
        ..add(trimmed)
        ..add(TagNormalizer.normalizeKey(trimmed));
    }
    final lookupTags = tags.toList(growable: false);
    if (lookupTags.isEmpty) return;

    final resolved = <String, String>{};
    for (final kind in [TagDictionaryKind.pixiv, TagDictionaryKind.danbooru]) {
      final database = _databases[kind];
      if (database == null) continue;
      final table = _tableNames[kind]!;
      final columns = _columns[kind]!;
      const chunkSize = 350;
      for (var start = 0; start < lookupTags.length; start += chunkSize) {
        final chunk = lookupTags.skip(start).take(chunkSize).toList();
        final placeholders = List.filled(chunk.length, '?').join(',');
        final where = columns.contains('en_name')
            ? 'name COLLATE NOCASE IN ($placeholders) OR en_name COLLATE NOCASE IN ($placeholders)'
            : 'name COLLATE NOCASE IN ($placeholders)';
        final args = columns.contains('en_name') ? [...chunk, ...chunk] : chunk;
        final rows = await database.rawQuery(
          'SELECT name, cn_name${columns.contains('en_name') ? ', en_name' : ''} '
          'FROM "$table" WHERE $where',
          args,
        );
        for (final row in rows) {
          final cn = (row['cn_name']?.toString() ?? '').trim();
          if (cn.isEmpty) continue;
          final name = row['name'];
          if (name is String && name.isNotEmpty) {
            resolved.putIfAbsent(TagNormalizer.normalizeKey(name), () => cn);
          }
          final english = row['en_name'];
          if (english is String && english.isNotEmpty) {
            resolved.putIfAbsent(TagNormalizer.normalizeKey(english), () => cn);
          }
        }
      }
    }
    TagNormalizer.rememberDatabaseAliases(resolved);
  }


  /// Replaces a validated database while keeping the previous copy recoverable.
  /// The old file is first renamed in the same directory, then the staged file
  /// is installed and opened. If either operation fails, the old file is put
  /// back and reopened before the error is surfaced to the UI.
  Future<void> _installValidatedDatabase(
    TagDictionaryKind kind,
    File staged,
    File destination,
  ) async {
    final backup = File('${destination.path}.previous');
    await _closeDatabase(kind);
    await _recoverDatabaseFiles(kind, destination);
    final hadPrevious = await destination.exists();
    try {
      if (hadPrevious) {
        await destination.rename(backup.path);
      }
      await staged.rename(destination.path);
      await _openAndValidate(kind, destination.path);
      TagNormalizer.clearDatabaseAliases();
      if (await backup.exists()) {
        try {
          await backup.delete();
        } catch (e) {
          // A stale backup is harmless; do not roll back a working database
          // merely because the OS temporarily refused backup cleanup.
          debugPrint('[tag-dictionary] 无法清理旧词典备份: $e');
        }
      }
    } catch (_) {
      await _closeDatabase(kind);
      if (await backup.exists()) {
        if (await destination.exists()) {
          await destination.delete();
        }
        await backup.rename(destination.path);
      } else if (!hadPrevious && await destination.exists()) {
        await destination.delete();
      }
      if (await destination.exists()) {
        try {
          await _openAndValidate(kind, destination.path);
        } catch (restoreError) {
          debugPrint('[tag-dictionary] 恢复旧词典失败: $restoreError');
        }
      }
      rethrow;
    }
  }

  /// Resolves a leftover `.previous` file from an interrupted replacement.
  /// If both files exist, the destination must pass schema validation before
  /// the backup is discarded; otherwise the previous copy is restored.
  Future<void> _recoverDatabaseFiles(
    TagDictionaryKind kind,
    File destination,
  ) async {
    final backup = File('${destination.path}.previous');
    final hasDestination = await destination.exists();
    final hasBackup = await backup.exists();
    if (!hasDestination && hasBackup) {
      await backup.rename(destination.path);
      return;
    }
    if (hasDestination && hasBackup) {
      try {
        await _validateDatabase(kind, destination.path);
        await backup.delete();
      } catch (e) {
        debugPrint('[tag-dictionary] 新词典校验失败，恢复旧词典: $e');
        await destination.delete();
        await backup.rename(destination.path);
      }
    }
  }

  Future<Directory> _getDictionaryDirectory() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/tag_dictionaries');
    await dir.create(recursive: true);
    return dir;
  }

  String? _databasePath(TagDictionaryKind kind) {
    final dir = _dictionaryDirectory;
    if (dir == null) return null;
    return '${dir.path}/${descriptors[kind]!.fileName}';
  }

  void _ensureDatabaseSupported() {
    if (!isDatabaseSupported) {
      throw UnsupportedError('大容量 SQLite 标签词典目前支持 Android、iOS 和 macOS');
    }
  }

  Future<void> _validateSqliteSignature(File file) async {
    if (!await file.exists() || await file.length() < 100) {
      throw const FormatException('数据库文件太小或不存在');
    }
    final handle = await file.open();
    try {
      final bytes = await handle.read(16);
      const signature = [83, 81, 76, 105, 116, 101, 32, 102, 111, 114, 109, 97, 116, 32, 51, 0];
      if (bytes.length != signature.length ||
          List<int>.generate(bytes.length, (i) => bytes[i]).join(',') !=
              signature.join(',')) {
        throw const FormatException('文件不是有效的 SQLite 数据库');
      }
    } finally {
      await handle.close();
    }
  }

  Future<void> _validateDatabase(TagDictionaryKind kind, String path) async {
    final db = await _openDatabase(path);
    try {
      final schema = await _findTagTable(db, kind: kind);
      if (schema == null) {
        throw FormatException('${descriptors[kind]!.displayName}缺少 name/cn_name 标签表');
      }
    } finally {
      await db.close();
    }
  }

  Future<void> _openAndValidate(TagDictionaryKind kind, String path) async {
    final db = await _openDatabase(path);
    try {
      final schema = await _findTagTable(db, kind: kind);
      if (schema == null) {
        throw FormatException('${descriptors[kind]!.displayName}数据库结构不匹配');
      }
      final count = await db.rawQuery('SELECT COUNT(*) AS c FROM "${schema.$1}"');
      _databases[kind] = db;
      _tableNames[kind] = schema.$1;
      _columns[kind] = schema.$2;
      _rowCounts[kind] = (count.first['c'] as num?)?.toInt() ?? 0;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  Future<(String, Set<String>)?> _findTagTable(
    sqflite.Database db, {
    required TagDictionaryKind kind,
  }) async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
    );
    for (final row in tables) {
      final name = row['name'];
      if (name is! String || !RegExp(r'^[A-Za-z0-9_]+$').hasMatch(name)) continue;
      final info = await db.rawQuery('PRAGMA table_info("$name")');
      final columns = info
          .map((e) => (e['name'] as String? ?? '').toLowerCase())
          .where((e) => e.isNotEmpty)
          .toSet();
      final requiredColumns = kind == TagDictionaryKind.pixiv
          ? const {'name', 'cn_name', 'en_name', 'posts', 'categories'}
          : const {'name', 'cn_name', 'category', 'post_count'};
      if (columns.containsAll(requiredColumns)) {
        return (name, columns);
      }
    }
    return null;
  }

  Future<sqflite.Database> _openDatabase(String path) =>
      sqflite.openDatabase(path, readOnly: true, singleInstance: false);

  Future<void> _closeDatabase(TagDictionaryKind kind) async {
    final db = _databases.remove(kind);
    if (db != null) await db.close();
    _tableNames.remove(kind);
    _columns.remove(kind);
  }

  Future<void> _persist() => _storage.write(_key, {'aliases': _aliases});
}
