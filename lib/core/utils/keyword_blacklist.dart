import 'package:comic_reader/domain/entities/manga.dart';

/// Case-insensitive keyword filtering for manga discovery/search results.
///
/// The filter is intentionally limited to metadata already present in
/// [MangaSummary], so it never needs to open or download a work to decide
/// whether it should be shown.
class KeywordBlacklist {
  const KeywordBlacklist._();

  /// Normalize terms entered as a list or as comma/newline separated text.
  static List<String> normalize(Iterable<String> values) {
    final terms = <String>[];
    final seen = <String>{};
    for (final value in values) {
      for (final part in value.split(RegExp(r'[,，;；\n\r]+'))) {
        final term = part.trim();
        if (term.isEmpty) continue;
        final key = term.toLowerCase();
        if (seen.add(key)) terms.add(term);
      }
    }
    return List.unmodifiable(terms);
  }

  static bool shouldHide(MangaSummary manga, Iterable<String> keywords) {
    final terms = keywords.where((e) => e.trim().isNotEmpty).toList();
    if (terms.isEmpty) return false;

    final searchableText = <String>[
      manga.title,
      manga.author,
      ...manga.altTitles,
      manga.latestChapter ?? '',
      manga.description ?? '',
    ].join('\n').toLowerCase();

    return terms.any((term) => searchableText.contains(term.trim().toLowerCase()));
  }

  static List<MangaSummary> filter(
    Iterable<MangaSummary> mangas,
    Iterable<String> keywords,
  ) {
    final terms = normalize(keywords);
    if (terms.isEmpty) return mangas.toList(growable: false);
    return mangas
        .where((manga) => !shouldHide(manga, terms))
        .toList(growable: false);
  }
}
