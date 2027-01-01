import 'dart:convert';

import 'library.dart';
import 'collection_store.dart';

class TagInfo {
  TagInfo(this.name);
  final String name;
  final ids = <String>{};
  int get entries => ids.length;
  int filters = 0, groups = 0;
}

class TagIndex {
  TagIndex(this.collections, List<Entry> items) {
    for (final item in items) {
      versions[item.id] = item.updated;
      for (final name in item.tags.split(',')) {
        final key = tagKey(name);
        if (key.isNotEmpty) {
          tags.putIfAbsent(key, () => TagInfo(name.trim())).ids.add(item.id);
        }
      }
    }
    saved = _saved();
    rules = _rules();
    void references(Map<String, dynamic> data, bool group) {
      for (final key
          in (data['tags'] as List).cast<String>().map(tagKey).toSet()) {
        if (key.isEmpty) continue;
        final info = tags.putIfAbsent(key, () => TagInfo(key));
        if (group) {
          info.groups++;
        } else {
          info.filters++;
        }
      }
    }

    for (final filter in _filters().values) {
      references(filter as Map<String, dynamic>, false);
    }
    for (final value in rules.values) {
      references(jsonDecode(value) as Map<String, dynamic>, true);
    }
  }

  final CollectionStore collections;
  final tags = <String, TagInfo>{};
  final versions = <String, int>{};
  late final String? saved;
  late final Map<int, String> rules;

  String? _saved() =>
      collections.db
              .select("SELECT value FROM preferences WHERE name='savedFilters'")
              .firstOrNull?['value']
          as String?;
  Map<String, dynamic> _filters() =>
      jsonDecode(saved ?? '{}') as Map<String, dynamic>;
  Map<int, String> _rules() => {
    for (final row in collections.db.select(
      'SELECT group_id,data FROM collection_rules',
    ))
      row['group_id'] as int: row['data'] as String,
  };

  // Use the exact same preview for confirmation and writing, including rules
  // changed by a second app window while the backup was being created.
  bool rename(String source, String name) {
    final old = tagKey(source), dest = tagKey(name);
    if (!tags.containsKey(old) ||
        dest.isEmpty ||
        name.contains(',') ||
        name.contains('\n') ||
        name.contains('\r')) {
      throw ArgumentError('Invalid tag');
    }
    final display = old == dest ? name.trim() : tags[dest]?.name ?? name.trim();
    bool replaceRule(Map<String, dynamic> rule) {
      final list = (rule['tags'] as List).cast<String>();
      if (old == dest || !list.any((tag) => tagKey(tag) == old)) return false;
      rule['tags'] = {
        for (final tag in list) tagKey(tag) == old ? dest : tagKey(tag),
      }.toList();
      return true;
    }

    final db = collections.db;
    db.execute('BEGIN IMMEDIATE');
    try {
      final rows = db.select('SELECT id,updated FROM entries WHERE deleted=0');
      final currentRules = _rules();
      if (rows.length != versions.length ||
          rows.any((r) => versions[r['id']] != r['updated']) ||
          saved != _saved() ||
          currentRules.length != rules.length ||
          rules.entries.any((e) => currentRules[e.key] != e.value)) {
        db.execute('ROLLBACK');
        return false;
      }
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final read = db.prepare('SELECT data FROM entries WHERE id=?');
      final update = db.prepare(
        'UPDATE entries SET data=?,updated=max(?,updated+1) WHERE id=?',
      );
      try {
        for (final id in tags[old]!.ids) {
          final fields =
              jsonDecode(read.select([id]).single['data'])
                  as Map<String, dynamic>;
          final labels = (fields['tags'] as String).split(',');
          if (!labels.any((s) => tagKey(s) == old)) continue;
          final unique = <String, String>{};
          for (final tag in labels) {
            final key = tagKey(tag);
            if (key.isEmpty) continue;
            if (key == old || key == dest) {
              unique[dest] = display;
            } else {
              unique.putIfAbsent(key, tag.trim);
            }
          }
          final changed = unique.values.join(', ');
          if (fields['tags'] == changed) continue;
          fields['tags'] = changed;
          update.execute([jsonEncode(fields), stamp, id]);
        }
      } finally {
        read.dispose();
        update.dispose();
      }
      final filters = _filters();
      var modified = false;
      for (final filter in filters.values) {
        if (replaceRule(filter as Map<String, dynamic>)) modified = true;
      }
      if (modified) {
        db.execute("UPDATE preferences SET value=? WHERE name='savedFilters'", [
          jsonEncode(filters),
        ]);
      }
      for (final rule in rules.entries) {
        final data = jsonDecode(rule.value) as Map<String, dynamic>;
        if (replaceRule(data)) {
          db.execute('UPDATE collection_rules SET data=? WHERE group_id=?', [
            jsonEncode(data),
            rule.key,
          ]);
        }
      }
      db.execute('COMMIT');
      return true;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }
}
