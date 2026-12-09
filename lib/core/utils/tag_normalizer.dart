import 'dart:collection';

/// Deterministic tag normalization shared by search filters and cross-source
/// metadata comparison. User aliases override downloaded dictionaries, which
/// override the small built-in fallback map. Unknown tags are preserved.
class TagNormalizer {
  TagNormalizer._();

  static Map<String, String> _customAliases = {};
  static final LinkedHashMap<String, String> _databaseAliases =
      LinkedHashMap<String, String>();
  static const int _maxDatabaseAliases = 50000;

  /// Replaces user-defined aliases loaded from local storage. Keys must be
  /// normalized with [normalizeKey]. User mappings take precedence over the
  /// built-in dictionary and are applied consistently to search filters and
  /// source metadata.
  static void setCustomAliases(Map<String, String> aliases) {
    _customAliases = {
      for (final entry in aliases.entries)
        normalizeKey(entry.key): entry.value.trim(),
    }..removeWhere((key, value) => key.isEmpty || value.isEmpty);
  }

  static Map<String, String> get customAliases => Map.unmodifiable(_customAliases);

  /// Adds aliases resolved from the downloaded Pixiv/Danbooru SQLite tables.
  /// The cache is intentionally bounded because low-end Android devices should
  /// not retain every tag seen during a long browsing session.
  static void rememberDatabaseAliases(Map<String, String> aliases) {
    for (final entry in aliases.entries) {
      final key = normalizeKey(entry.key);
      final value = entry.value.trim();
      if (key.isEmpty || value.isEmpty) continue;
      _databaseAliases.remove(key);
      _databaseAliases[key] = value;
    }
    while (_databaseAliases.length > _maxDatabaseAliases) {
      _databaseAliases.remove(_databaseAliases.keys.first);
    }
  }

  static void clearDatabaseAliases() => _databaseAliases.clear();

  static const Map<String, String> _aliases = {
    // Characters / appearance
    'girl': '女孩',
    'girls': '女孩',
    '女の子': '女孩',
    'female': '女性',
    'boy': '男孩',
    'boys': '男孩',
    '男の子': '男孩',
    'male': '男性',
    'white_hair': '白发',
    '白髪': '白发',
    'black_hair': '黑发',
    '黒髪': '黑发',
    'blonde_hair': '金发',
    '金髪': '金发',
    'blue_eyes': '蓝眼睛',
    '青い目': '蓝眼睛',
    'red_eyes': '红眼睛',
    '赤い目': '红眼睛',
    'blue_hair': '蓝发',
    '青髪': '蓝发',
    'pink_hair': '粉发',
    'ピンク髪': '粉发',
    'red_hair': '红发',
    '赤髪': '红发',
    'purple_hair': '紫发',
    '紫髪': '紫发',
    'green_hair': '绿发',
    '緑髪': '绿发',
    'long_hair': '长发',
    '長髪': '长发',
    'short_hair': '短发',
    '短髪': '短发',
    'ponytail': '马尾',
    'ポニーテール': '马尾',
    'twintails': '双马尾',
    'ツインテール': '双马尾',
    'cat_ears': '猫耳',
    '猫耳': '猫耳',
    'animal_ears': '动物耳',
    '獣耳': '动物耳',
    'glasses': '眼镜',
    '眼鏡': '眼镜',
    // Clothing / themes
    'school_uniform': '制服',
    '制服': '制服',
    'swimsuit': '泳装',
    '水着': '泳装',
    'maid': '女仆',
    'メイド': '女仆',
    'bikini': '比基尼',
    'ビキニ': '比基尼',
    'kimono': '和服',
    '着物': '和服',
    // Expressions / scene
    'smile': '微笑',
    '笑顔': '微笑',
    'landscape': '风景',
    '風景': '风景',
    'cityscape': '城市风景',
    '桜': '樱花',
    'cherry_blossoms': '樱花',
    'solo': '单人',
    '1girl': '单人女孩',
    '1boy': '单人男孩',
  };

  static String normalizeKey(String raw) => raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '_')
      .replaceAll('-', '_');

  static String normalize(String raw) {
    final key = normalizeKey(raw);
    if (key.isEmpty) return '';
    return _customAliases[key] ??
        _databaseAliases[key] ??
        _aliases[key] ??
        key;
  }

  /// Returns the Chinese/canonical label when a mapping exists, otherwise
  /// preserves the original source spelling instead of inventing an
  /// underscore-normalized English/Japanese query.
  static String canonicalOrOriginal(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '';
    final key = normalizeKey(value);
    final canonical = normalize(value);
    return canonical == key ? value : canonical;
  }

  static List<String> split(String input) => input
      .split(RegExp(r'[,，、;；\n]+'))
      .map(normalize)
      .where((tag) => tag.isNotEmpty)
      .toSet()
      .toList(growable: false);

  static Set<String> normalizeAll(Iterable<String> tags) => tags
      .map(normalize)
      .where((tag) => tag.isNotEmpty)
      .toSet();
}
