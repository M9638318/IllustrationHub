import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:comic_reader/core/utils/tag_normalizer.dart';
import 'package:comic_reader/data/local/local_storage.dart';
import 'package:comic_reader/data/local/tag_dictionary_store.dart';

class MockLocalStorage extends Mock implements LocalStorage {}

void main() {
  late MockLocalStorage storage;
  late TagDictionaryStore store;

  setUp(() {
    storage = MockLocalStorage();
    when(() => storage.read(any())).thenAnswer((_) async => null);
    when(() => storage.write(any(), any())).thenAnswer((_) async {});
    store = TagDictionaryStore(storage: storage);
  });

  tearDown(() {
    TagNormalizer.setCustomAliases({});
    TagNormalizer.clearDatabaseAliases();
  });

  test('stores and applies a user-defined alias immediately', () async {
    await store.init();
    expect(await store.setAlias('white_hair_x', '银白发'), isTrue);
    expect(TagNormalizer.normalize('white_hair_x'), '银白发');
    verify(() => storage.write('illustration_tag_dictionary', any())).called(1);
  });

  test('loads user mappings before search filters use the normalizer', () async {
    when(() => storage.read('illustration_tag_dictionary')).thenAnswer(
      (_) async => {'aliases': {'白銀髪': '银白发'}},
    );
    await store.init();
    expect(TagNormalizer.normalize('白銀髪'), '银白发');
  });

  test('database mappings are used after user aliases and before built-ins', () async {
    TagNormalizer.rememberDatabaseAliases({'dataset_tag': '数据集标签', 'white_hair': '数据库白发'});
    await store.init();
    expect(TagNormalizer.normalize('dataset_tag'), '数据集标签');
    expect(TagNormalizer.normalize('white_hair'), '数据库白发');
    await store.setAlias('white_hair', '用户自定义白发');
    expect(TagNormalizer.normalize('white_hair'), '用户自定义白发');
  });

  test('custom aliases are available in autocomplete without SQLite dictionaries', () async {
    await store.init();
    await store.setAlias('white_hair', '白发');
    final suggestions = await store.suggestTags('white');
    expect(suggestions, isNotEmpty);
    expect(suggestions.first.canonical, '白发');
    expect(suggestions.first.nativeTag, 'white_hair');
  });

  test('removes only the selected custom alias', () async {
    await store.init();
    await store.setAlias('custom_a', '统一A');
    await store.setAlias('custom_b', '统一B');
    await store.removeAlias('custom_a');
    expect(TagNormalizer.normalize('custom_a'), 'custom_a');
    expect(TagNormalizer.normalize('custom_b'), '统一B');
    expect(store.aliases.keys, contains('custom_b'));
  });
}
