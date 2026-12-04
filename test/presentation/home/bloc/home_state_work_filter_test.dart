import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader/domain/entities/entities.dart';
import 'package:comic_reader/presentation/home/bloc/home_state.dart';

void main() {
  const manga = MangaSummary(id: 'm', sourceId: 's', title: '漫画', coverUrl: '');
  const artwork = MangaSummary(
    id: 'i', sourceId: 'pixiv', title: '插画', coverUrl: '',
    workType: WorkType.illustration,
  );

  test('unified shelf filters manga and illustration without splitting storage', () {
    final state = const HomeState(favorites: [manga, artwork]);
    expect(state.filteredFavorites, hasLength(2));
    expect(
      state.copyWith(workFilter: HomeWorkFilter.manga).filteredFavorites,
      [manga],
    );
    expect(
      state.copyWith(workFilter: HomeWorkFilter.illustration).filteredFavorites,
      [artwork],
    );
  });
}
