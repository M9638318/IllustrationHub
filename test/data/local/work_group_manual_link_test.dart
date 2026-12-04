import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/data/local/local_storage.dart';
import 'package:comic_reader/data/local/work_group_store.dart';
import 'package:comic_reader/domain/entities/manga.dart';
import 'package:comic_reader/domain/entities/work.dart';

class MemoryLocalStorage extends LocalStorage {
  final Map<String, Map<String, dynamic>> values = {};

  @override
  Future<Map<String, dynamic>?> read(String name) async => values[name];

  @override
  Future<void> write(String name, Map<String, dynamic> data) async {
    values[name] = data;
  }

  @override
  Future<void> delete(String name) async {
    values.remove(name);
  }
}

MangaSummary work({
  required String id,
  required String source,
  String title = 'Same work',
  WorkType type = WorkType.manga,
}) => MangaSummary(
  id: id,
  sourceId: source,
  title: title,
  coverUrl: '',
  workType: type,
);

void main() {
  late WorkGroupStore store;

  setUp(() {
    store = WorkGroupStore(storage: MemoryLocalStorage());
  });

  test('manually links different titles and keeps them through auto-merge', () async {
    final a = work(id: 'a', source: 'source_a', title: 'Localized title');
    final b = work(id: 'b', source: 'source_b', title: 'Original title');
    await store.linkWorks(a, b);
    var group = await store.findByMember('source_a', 'a');
    expect(group, isNotNull);
    expect(group!.members, hasLength(2));

    await store.buildAndSave([a], merge: true);
    group = await store.findByMember('source_b', 'b');
    expect(group, isNotNull);
    expect(group!.members, hasLength(2));
  });

  test('unlink removes only the selected member', () async {
    await store.linkWorks(
      work(id: 'a', source: 'source_a'),
      work(id: 'b', source: 'source_b'),
    );
    await store.unlinkMember('source_b', 'b');
    expect(await store.findByMember('source_a', 'a'), isNull);
    expect(await store.findByMember('source_b', 'b'), isNull);
  });

  test('does not link manga and illustration records', () async {
    await expectLater(
      store.linkWorks(
        work(id: 'm', source: 'source_a'),
        work(id: 'i', source: 'source_b', type: WorkType.illustration),
      ),
      throwsArgumentError,
    );
  });
}
