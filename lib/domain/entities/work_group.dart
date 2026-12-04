import 'package:equatable/equatable.dart';
import 'package:comic_reader/core/utils/title_normalizer.dart';
import 'manga.dart';
import 'work.dart';

/// One member (a specific source's copy) of a [WorkGroup].
class WorkGroupMember extends Equatable {
  final String sourceId;
  final String mangaId;
  final String title;
  final String coverUrl;
  final WorkType workType;

  const WorkGroupMember({
    required this.sourceId,
    required this.mangaId,
    required this.title,
    this.coverUrl = '',
    this.workType = WorkType.manga,
  });

  Map<String, dynamic> toJson() => {
        'sourceId': sourceId,
        'mangaId': mangaId,
        'title': title,
        'coverUrl': coverUrl,
        'workType': workType.name,
      };

  factory WorkGroupMember.fromJson(Map<String, dynamic> json) =>
      WorkGroupMember(
        sourceId: json['sourceId'] as String? ?? '',
        mangaId: json['mangaId'] as String? ?? '',
        title: json['title'] as String? ?? '',
        coverUrl: json['coverUrl'] as String? ?? '',
        workType: WorkType.fromJson(json['workType']),
      );

  @override
  List<Object?> get props => [sourceId, mangaId, title, coverUrl, workType];
}

/// A canonical work grouping the same work surfaced by multiple sources.
///
/// [canonicalKey] is a normalized title(+author) string used both as a stable
/// identity and as the primary matching key. [members] holds one entry per
/// (sourceId, workId).
class WorkGroup extends Equatable {
  final String canonicalKey;
  final String displayTitle;
  final String author;
  final WorkType workType;
  final List<WorkGroupMember> members;

  const WorkGroup({
    required this.canonicalKey,
    required this.displayTitle,
    this.author = '',
    this.workType = WorkType.manga,
    this.members = const [],
  });

  bool containsSource(String sourceId) =>
      members.any((m) => m.sourceId == sourceId);

  WorkGroup copyWith({
    String? displayTitle,
    String? author,
    WorkType? workType,
    List<WorkGroupMember>? members,
  }) =>
      WorkGroup(
        canonicalKey: canonicalKey,
        displayTitle: displayTitle ?? this.displayTitle,
        author: author ?? this.author,
        workType: workType ?? this.workType,
        members: members ?? this.members,
      );

  Map<String, dynamic> toJson() => {
        'canonicalKey': canonicalKey,
        'displayTitle': displayTitle,
        'author': author,
        'workType': workType.name,
        'members': members.map((m) => m.toJson()).toList(),
      };

  factory WorkGroup.fromJson(Map<String, dynamic> json) => WorkGroup(
        canonicalKey: json['canonicalKey'] as String? ?? '',
        displayTitle: json['displayTitle'] as String? ?? '',
        author: json['author'] as String? ?? '',
        workType: WorkType.fromJson(json['workType']),
        members: (json['members'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((m) => WorkGroupMember.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
      );

  @override
  List<Object?> get props => [canonicalKey, displayTitle, author, workType, members];
}

/// Groups [MangaSummary] results from multiple sources into [WorkGroup]s using
/// normalized title/author/altTitles matching.
///
/// Matching heuristic (pure, deterministic, no network):
/// - Primary key = normalized title (+ author when present).
/// - Each summary is also indexed by the normalized form of every altTitle, so
///   a source that only exposes an original-language title can still join a
///   group keyed by a localized title (and vice-versa).
/// - First-seen order (i.e. source order of the input list) wins for the
///   canonical key and display title.
class WorkGroupMatcher {
  /// Build work groups from a flat list of summaries (already collected from
  /// one or more sources, in the desired priority order).
  static List<WorkGroup> group(List<MangaSummary> summaries) {
    // Map every normalized alias → the canonical key of the group it belongs to.
    final aliasToKey = <String, String>{};
    final groups = <String, _MutableGroup>{};

    for (final m in summaries) {
      final aliases = _aliasesFor(m);
      // Keep legacy manga canonical keys stable, while ensuring an artwork
      // with the same title can never be merged into a manga group.
      final typedAliases = m.workType == WorkType.manga
          ? aliases
          : aliases.map((a) => '${m.workType.name}:$a').toSet();
      if (aliases.isEmpty) continue;

      // Find an existing group any alias already points to.
      String? matchedKey;
      for (final a in typedAliases) {
        final k = aliasToKey[a];
        if (k != null) {
          matchedKey = k;
          break;
        }
      }

      final key = matchedKey ?? typedAliases.first;
      final group = groups.putIfAbsent(
        key,
        () => _MutableGroup(
          canonicalKey: key,
          displayTitle: m.title,
          author: m.author,
          workType: m.workType,
        ),
      );

      // Register all aliases for this summary onto the group key.
      for (final a in typedAliases) {
        aliasToKey.putIfAbsent(a, () => key);
      }

      // Avoid duplicate members for the exact same (source, manga).
      final alreadyMember = group.members
          .any((mm) => mm.sourceId == m.sourceId && mm.mangaId == m.id);
      if (!alreadyMember) {
        group.members.add(WorkGroupMember(
          sourceId: m.sourceId,
          mangaId: m.id,
          title: m.title,
          coverUrl: m.coverUrl,
          workType: m.workType,
        ));
      }
    }

    return groups.values
        .map((g) => WorkGroup(
              canonicalKey: g.canonicalKey,
              displayTitle: g.displayTitle,
              author: g.author,
              workType: g.workType,
              members: List.unmodifiable(g.members),
            ))
        .toList();
  }

  /// All normalized match aliases for a work summary. When an author is
  /// known, aliases are author-qualified so same-title works by different
  /// artists cannot be merged. Bare title matching is reserved for works
  /// whose source provides no author metadata.
  static Set<String> _aliasesFor(MangaSummary m) {
    final author = normalizeTitle(m.author);
    final aliases = <String>{};

    void addTitle(String raw) {
      final t = normalizeTitle(raw);
      if (t.isEmpty) return;
      // When the source exposes an author, keep the author-qualified alias.
      // A bare title is only indexed when author metadata is absent; otherwise
      // two unrelated works with the same title but different authors could
      // be merged through the weaker bare-title key. This is intentionally
      // conservative: unknown-author results do not auto-join a known-author
      // group without a stronger shared alias.
      aliases.add(author.isEmpty ? t : '$t\u0000$author');
    }

    addTitle(m.title);
    for (final alt in m.altTitles) {
      addTitle(alt);
    }
    return aliases;
  }
}

class _MutableGroup {
  final String canonicalKey;
  final String displayTitle;
  final String author;
  final WorkType workType;
  final List<WorkGroupMember> members = [];

  _MutableGroup({
    required this.canonicalKey,
    required this.displayTitle,
    required this.author,
    required this.workType,
  });
}
