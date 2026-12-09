import 'package:equatable/equatable.dart';
import 'package:comic_reader/core/utils/tag_normalizer.dart';
import 'package:comic_reader/domain/entities/entities.dart';

/// Client-side filters shared by every source. They are deliberately applied
/// after parsing so unsupported source-side filters are never presented as
/// if they had been honored by the website.
enum WorkTypeFilter { all, manga, illustration }

class SearchFilters extends Equatable {
  final String requiredTagsText;
  final String excludedTagsText;
  final String authorQuery;
  final WorkTypeFilter workType;
  final DateTime? publishedFrom;
  final DateTime? publishedTo;

  const SearchFilters({
    this.requiredTagsText = '',
    this.excludedTagsText = '',
    this.authorQuery = '',
    this.workType = WorkTypeFilter.all,
    this.publishedFrom,
    this.publishedTo,
  });

  List<String> get requiredTags => TagNormalizer.split(requiredTagsText);
  List<String> get excludedTags => TagNormalizer.split(excludedTagsText);

  /// Raw user-entered tags are exposed so a downloaded dictionary can resolve
  /// them before the synchronous [matches] pass runs.
  List<String> get rawTagTokens => [
        ..._splitRaw(requiredTagsText),
        ..._splitRaw(excludedTagsText),
      ];

  static List<String> _splitRaw(String input) => input
      .split(RegExp(r'[,，、;；\n]+'))
      .map((tag) => tag.trim())
      .where((tag) => tag.isNotEmpty)
      .toSet()
      .toList(growable: false);

  int get activeCount => [
        requiredTags.isNotEmpty,
        excludedTags.isNotEmpty,
        authorQuery.trim().isNotEmpty,
        workType != WorkTypeFilter.all,
        publishedFrom != null,
        publishedTo != null,
      ].where((active) => active).length;

  bool get isEmpty => activeCount == 0;

  bool matches(MangaSummary work, {bool ignoreRequiredTags = false}) {
    if (workType == WorkTypeFilter.manga && work.workType != WorkType.manga) {
      return false;
    }
    if (workType == WorkTypeFilter.illustration &&
        work.workType != WorkType.illustration) {
      return false;
    }

    final author = authorQuery.trim().toLowerCase();
    if (author.isNotEmpty && !work.author.toLowerCase().contains(author)) {
      return false;
    }

    final normalizedTags = TagNormalizer.normalizeAll(work.tags);
    if (!ignoreRequiredTags &&
        requiredTags.any((tag) => !normalizedTags.contains(tag))) {
      return false;
    }
    if (excludedTags.any(normalizedTags.contains)) return false;

    if (publishedFrom != null || publishedTo != null) {
      final timestamp = _dateOf(work);
      // Do not claim a date-filter match when the source supplied no usable date.
      if (timestamp == null) return false;
      final day = DateTime(timestamp.year, timestamp.month, timestamp.day);
      if (publishedFrom != null) {
        final from = DateTime(
          publishedFrom!.year,
          publishedFrom!.month,
          publishedFrom!.day,
        );
        if (day.isBefore(from)) return false;
      }
      if (publishedTo != null) {
        final to = DateTime(
          publishedTo!.year,
          publishedTo!.month,
          publishedTo!.day,
        );
        if (day.isAfter(to)) return false;
      }
    }
    return true;
  }

  static DateTime? _dateOf(MangaSummary work) {
    final raw = (work.publishedAt?.trim().isNotEmpty ?? false)
        ? work.publishedAt
        : work.updateTime;
    if (raw == null || raw.trim().isEmpty) return null;
    final direct = DateTime.tryParse(raw.trim());
    if (direct != null) return direct;
    final match = RegExp(r'(\d{4})[-/.年](\d{1,2})[-/.月](\d{1,2})')
        .firstMatch(raw);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final parsed = DateTime(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  @override
  List<Object?> get props => [
        requiredTagsText,
        excludedTagsText,
        authorQuery,
        workType,
        publishedFrom,
        publishedTo,
      ];
}
