import 'dart:convert';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'library_filters.dart';
import 'library.dart';

class CollectionGroup {
  const CollectionGroup({
    required this.id,
    required this.name,
    required this.description,
    required this.franchise,
    required this.byYear,
    required this.hasCover,
    this.rule,
  });

  final int id;
  final String name, description;
  final bool franchise, byYear, hasCover;
  final FilterPreset? rule;
}

class CollectionStore {
  CollectionStore(this.db) {
    db.execute('''CREATE TABLE IF NOT EXISTS collection_groups(
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
      description TEXT NOT NULL, franchise INTEGER NOT NULL,
      by_year INTEGER NOT NULL, cover BLOB)''');
    db.execute('''CREATE TABLE IF NOT EXISTS collection_entries(
      group_id INTEGER NOT NULL, entry_id TEXT NOT NULL,
      position INTEGER NOT NULL, PRIMARY KEY(group_id,entry_id))''');
    db.execute('''CREATE TABLE IF NOT EXISTS collection_rules(
      group_id INTEGER PRIMARY KEY, data TEXT NOT NULL)''');
    // Smart collections have no membership rows. Keep comments across filter changes.
    db.execute('''CREATE TABLE IF NOT EXISTS collection_comments(
      group_id INTEGER NOT NULL, entry_id TEXT NOT NULL,
      comment TEXT NOT NULL, PRIMARY KEY(group_id,entry_id))''');
  }

  final Database db;

  Map<String, String> comments(int group) => {
    for (final row in db.select(
      'SELECT entry_id,comment FROM collection_comments WHERE group_id=?',
      [group],
    ))
      row['entry_id'] as String: row['comment'] as String,
  };

  void saveComment(int group, String entry, String value) {
    final text = value.trim();
    if (text.isEmpty) {
      db.execute(
        'DELETE FROM collection_comments WHERE group_id=? AND entry_id=?',
        [group, entry],
      );
      return;
    }
    db.execute(
      '''INSERT INTO collection_comments(group_id,entry_id,comment)
      SELECT g.id,e.id,? FROM collection_groups g, entries e
      WHERE g.id=? AND e.id=? AND e.deleted=0
      ON CONFLICT(group_id,entry_id) DO UPDATE SET comment=excluded.comment''',
      [text, group, entry],
    );
    if (db.updatedRows == 0) {
      throw StateError('Collection or entry unavailable');
    }
  }

  CollectionGroup _group(Row row) => CollectionGroup(
    id: row['id'],
    name: row['name'],
    description: row['description'],
    franchise: row['franchise'] == 1,
    byYear: row['by_year'] == 1,
    hasCover: row['has_cover'] == 1,
    rule: row['rule'] == null
        ? null
        : FilterPreset.read(jsonDecode(row['rule']) as Map<String, dynamic>),
  );

  List<CollectionGroup> all() => db
      .select(
        '''SELECT id,name,description,franchise,by_year,cover IS NOT NULL AS has_cover,
                  r.data AS rule FROM collection_groups
                  LEFT JOIN collection_rules r ON r.group_id=id
                  ORDER BY name COLLATE NOCASE,id''',
      )
      .map(_group)
      .toList();

  CollectionGroup? find(int id) => db
      .select(
        '''SELECT id,name,description,franchise,by_year,cover IS NOT NULL AS has_cover,
                  r.data AS rule FROM collection_groups
                  LEFT JOIN collection_rules r ON r.group_id=id WHERE id=?''',
        [id],
      )
      .map(_group)
      .firstOrNull;

  Uint8List? cover(int id) => db.select(
    'SELECT cover FROM collection_groups WHERE id=?',
    [id],
  ).firstOrNull?['cover'];

  int save({
    int? id,
    required String name,
    required String description,
    required bool franchise,
    required Uint8List? cover,
  }) {
    final title = name.trim();
    if (title.isEmpty) throw ArgumentError('Empty collection name');
    if (id == null) {
      db.execute(
        'INSERT INTO collection_groups(name,description,franchise,by_year,cover) VALUES(?,?,?,0,?)',
        [title, description.trim(), franchise ? 1 : 0, cover],
      );
      return db.lastInsertRowId;
    }
    db.execute(
      'UPDATE collection_groups SET name=?,description=?,franchise=?,cover=? WHERE id=?',
      [title, description.trim(), franchise ? 1 : 0, cover, id],
    );
    return id;
  }

  void sortByYear(int id, bool byYear) => db.execute(
    'UPDATE collection_groups SET by_year=? WHERE id=?',
    [byYear ? 1 : 0, id],
  );

  void saveRule(String name, FilterPreset rule) => _transaction(() {
    final id = save(name: name, description: '', franchise: false, cover: null);
    db.execute('INSERT INTO collection_rules VALUES(?,?)', [
      id,
      jsonEncode(rule.data),
    ]);
  });

  void updateRule(int id, FilterPreset rule) => db.execute(
    'UPDATE collection_rules SET data=? WHERE group_id=?',
    [jsonEncode(rule.data), id],
  );

  Map<String, int> _positions(int id, {bool activeOnly = false}) => {
    for (final row in db.select(
      '''SELECT m.entry_id,m.position FROM collection_entries m
         LEFT JOIN entries e ON e.id=m.entry_id
         WHERE m.group_id=? ${activeOnly ? 'AND e.deleted=0' : ''}
         ORDER BY m.position,m.entry_id''',
      [id],
    ))
      row['entry_id'] as String: row['position'] as int,
  };

  List<String> members(int id) =>
      _positions(id, activeOnly: true).keys.toList();

  List<Entry> entriesFor(CollectionGroup group, List<Entry> items) {
    if (group.rule case final rule?) return rule.apply(items);
    final available = {for (final item in items) item.id: item};
    final entries = [for (final id in members(group.id)) ?available[id]];
    if (group.byYear) {
      final positions = {
        for (var i = 0; i < entries.length; i++) entries[i].id: i,
      };
      int year(Entry entry) =>
          int.tryParse(
            RegExp(r'^\d{4}').stringMatch(entry.year.trim()) ?? '',
          ) ??
          10000;
      entries.sort((a, b) {
        final byYear = year(a).compareTo(year(b));
        return byYear == 0
            ? positions[a.id]!.compareTo(positions[b.id]!)
            : byYear;
      });
    }
    return entries;
  }

  void _transaction(void Function() write) {
    db.execute('BEGIN IMMEDIATE');
    try {
      write();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _append(int id, Iterable<String> entries) {
    final last =
        db.select(
              'SELECT coalesce(max(position),0) AS last FROM collection_entries WHERE group_id=?',
              [id],
            ).single['last']
            as int;
    var position = last;
    for (final entry in entries) {
      db.execute(
        '''INSERT OR IGNORE INTO collection_entries(group_id,entry_id,position)
           SELECT ?,?,? WHERE EXISTS(SELECT 1 FROM collection_groups WHERE id=?)
                        AND EXISTS(SELECT 1 FROM entries WHERE id=? AND deleted=0)''',
        [id, entry, ++position, id, entry],
      );
    }
  }

  void addMembers(int id, Iterable<String> entries) =>
      _transaction(() => _append(id, entries));

  void setMembers(int id, Iterable<String> entries) => _transaction(() {
    final selection = entries.toSet();
    for (final entry in members(id)) {
      if (!selection.remove(entry)) {
        db.execute(
          'DELETE FROM collection_entries WHERE group_id=? AND entry_id=?',
          [id, entry],
        );
      }
    }
    _append(id, selection);
  });

  void reorder(int id, List<String> order) => _transaction(() {
    final slots = _positions(id, activeOnly: true);
    if (slots.length != order.length ||
        !slots.keys.toSet().containsAll(order) ||
        order.toSet().length != order.length) {
      return;
    }
    final positions = slots.values.toList();
    for (var i = 0; i < order.length; i++) {
      db.execute(
        'UPDATE collection_entries SET position=? WHERE group_id=? AND entry_id=?',
        [positions[i], id, order[i]],
      );
    }
  });

  void remove(int id) => _transaction(() {
    db.execute('DELETE FROM collection_comments WHERE group_id=?', [id]);
    db.execute('DELETE FROM collection_rules WHERE group_id=?', [id]);
    db.execute('DELETE FROM collection_entries WHERE group_id=?', [id]);
    db.execute('DELETE FROM collection_groups WHERE id=?', [id]);
  });
}
