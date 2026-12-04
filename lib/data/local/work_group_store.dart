import 'package:flutter/foundation.dart';
import 'package:comic_reader/data/local/local_storage.dart';
import 'package:comic_reader/domain/entities/work_group.dart';
import 'package:comic_reader/domain/entities/manga.dart';

/// Persists user-confirmed [WorkGroup] groupings.
///
/// Key: `'work_groups'` in [LocalStorage].
/// Format: `{ "<canonicalKey>": { ...WorkGroup.toJson() }, ... }`
class WorkGroupStore {
  final LocalStorage _storage;
  static const _key = 'work_groups';
  Map<String, WorkGroup>? _cache;

  WorkGroupStore({required LocalStorage storage}) : _storage = storage;

  Future<void> init() async {
    await _loadAll();
  }

  Future<Map<String, WorkGroup>> _loadAll() async {
    if (_cache != null) return _cache!;
    final raw = await _storage.read(_key);
    if (raw == null) {
      _cache = {};
      return _cache!;
    }
    final map = <String, WorkGroup>{};
    for (final entry in raw.entries) {
      if (entry.value is Map) {
        try {
          final group = WorkGroup.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          map[entry.key] = group;
        } catch (e) {
          debugPrint('[work-group] 跳过损坏条目: $e');
          // Ignore corrupted entries.
        }
      }
    }
    _cache = map;
    return _cache!;
  }

  /// All stored [WorkGroup]s.
  Future<List<WorkGroup>> getAll() async {
    final all = await _loadAll();
    return all.values.toList();
  }

  /// Get a single [WorkGroup] by [canonicalKey].
  Future<WorkGroup?> get(String canonicalKey) async {
    final all = await _loadAll();
    return all[canonicalKey];
  }

  /// Persist a [WorkGroup].
  Future<void> save(WorkGroup group) async {
    final all = await _loadAll();
    all[group.canonicalKey] = group;
    await _persist(all);
  }

  /// Remove a [WorkGroup] by [canonicalKey].
  Future<void> remove(String canonicalKey) async {
    final all = await _loadAll();
    if (all.remove(canonicalKey) != null) {
      await _persist(all);
    }
  }

  /// Replace all stored groups (used when auto-grouping a search result batch).
  Future<void> saveAll(List<WorkGroup> groups) async {
    final map = <String, WorkGroup>{
      for (final g in groups) g.canonicalKey: g,
    };
    _cache = map;
    await _persist(map);
  }

  /// Clear all stored groups.
  Future<void> clearAll() async {
    _cache = {};
    await _storage.delete(_key);
  }

  Future<void> _persist(Map<String, WorkGroup> data) async {
    final encoded = {
      for (final e in data.entries) e.key: e.value.toJson(),
    };
    await _storage.write(_key, encoded);
    _cache = data;
  }

  /// Find the [WorkGroup] that contains a specific (sourceId, mangaId) pair.
  ///
  /// Scans all stored groups; O(N·members). Acceptable for typical datasets.
  Future<WorkGroup?> findByMember(String sourceId, String mangaId) async {
    final all = await _loadAll();
    for (final group in all.values) {
      if (group.members.any(
          (m) => m.sourceId == sourceId && m.mangaId == mangaId)) {
        return group;
      }
    }
    return null;
  }

  /// Explicitly links two user-selected records. This is intentionally
  /// separate from the conservative automatic title/author matcher.
  Future<void> linkWorks(MangaSummary first, MangaSummary second) async {
    if (first.workType != second.workType) {
      throw ArgumentError('漫画与插画不能建立同一个跨站作品组');
    }
    if (first.sourceId == second.sourceId && first.id == second.id) return;

    final all = await _loadAll();
    final pairs = {
      '${first.sourceId}\u0000${first.id}',
      '${second.sourceId}\u0000${second.id}',
    };
    final matching = all.entries.where((entry) => entry.value.members.any(
      (m) => pairs.contains('${m.sourceId}\u0000${m.mangaId}'),
    )).toList();

    final members = <String, WorkGroupMember>{};
    for (final entry in matching) {
      for (final member in entry.value.members) {
        members['${member.sourceId}\u0000${member.mangaId}'] = member;
      }
    }
    for (final work in [first, second]) {
      members['${work.sourceId}\u0000${work.id}'] = WorkGroupMember(
        sourceId: work.sourceId,
        mangaId: work.id,
        title: work.title,
        coverUrl: work.coverUrl,
        workType: work.workType,
      );
    }

    final canonicalKey = matching.isNotEmpty
        ? matching.first.key
        : 'manual:${first.workType.name}:${first.sourceId}:${first.id}:${second.sourceId}:${second.id}';
    final preferred = matching.isNotEmpty ? matching.first.value : null;
    for (final entry in matching) {
      all.remove(entry.key);
    }
    all[canonicalKey] = WorkGroup(
      canonicalKey: canonicalKey,
      displayTitle: preferred?.displayTitle.isNotEmpty == true
          ? preferred!.displayTitle
          : first.title,
      author: preferred?.author.isNotEmpty == true
          ? preferred!.author
          : first.author,
      workType: first.workType,
      members: members.values.toList(),
    );
    await _persist(all);
  }

  /// Removes one member from its group. A group with fewer than two members
  /// is removed completely because it no longer expresses a cross-source link.
  Future<void> unlinkMember(String sourceId, String mangaId) async {
    final all = await _loadAll();
    String? groupKey;
    WorkGroup? group;
    for (final entry in all.entries) {
      if (entry.value.members.any(
        (m) => m.sourceId == sourceId && m.mangaId == mangaId,
      )) {
        groupKey = entry.key;
        group = entry.value;
        break;
      }
    }
    if (groupKey == null || group == null) return;
    final remaining = group.members.where((m) =>
      !(m.sourceId == sourceId && m.mangaId == mangaId),
    ).toList();
    all.remove(groupKey);
    if (remaining.length >= 2) {
      all[groupKey] = group.copyWith(members: remaining);
    }
    await _persist(all);
  }

  // ---------------------------------------------------------------------------
  // Convenience: build + save groups from a flat list of summaries.
  // ---------------------------------------------------------------------------

  /// Group [summaries] using [WorkGroupMatcher] and save the result.
  Future<List<WorkGroup>> buildAndSave(
    List<dynamic> summaries, {
    bool merge = false,
  }) async {
    // summaries is List<MangaSummary> but typed dynamic to avoid a circular
    // dependency; WorkGroupMatcher accepts List<MangaSummary>.
    final groups = WorkGroupMatcher.group(List.from(summaries));
    if (merge) {
      final existing = await _loadAll();
      for (final group in groups) {
        final incomingPairs = group.members
            .map((m) => '${m.sourceId}\u0000${m.mangaId}')
            .toSet();
        final matching = existing.entries.where((entry) {
          if (entry.key == group.canonicalKey) return true;
          return entry.value.members.any((m) =>
              incomingPairs.contains('${m.sourceId}\u0000${m.mangaId}'));
        }).toList();

        if (matching.isEmpty) {
          existing[group.canonicalKey] = group;
          continue;
        }

        final primary = matching.first;
        final mergedMembers = <String, WorkGroupMember>{};
        for (final entry in matching) {
          for (final member in entry.value.members) {
            mergedMembers['${member.sourceId}\u0000${member.mangaId}'] = member;
          }
        }
        for (final member in group.members) {
          mergedMembers['${member.sourceId}\u0000${member.mangaId}'] = member;
        }
        for (final entry in matching.skip(1)) {
          existing.remove(entry.key);
        }
        existing.remove(group.canonicalKey);
        existing[primary.key] = primary.value.copyWith(
          displayTitle: primary.value.displayTitle.isNotEmpty
              ? primary.value.displayTitle
              : group.displayTitle,
          author: primary.value.author.isNotEmpty
              ? primary.value.author
              : group.author,
          members: mergedMembers.values.toList(),
        );
      }
      await _persist(existing);
      return existing.values.toList();
    } else {
      await saveAll(groups);
      return groups;
    }
  }
}
