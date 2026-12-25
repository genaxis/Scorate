import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

class CollectionGroup {
  const CollectionGroup({
    required this.id,
    required this.name,
    required this.description,
    required this.franchise,
    required this.byYear,
    required this.hasCover,
  });

  final int id;
  final String name, description;
  final bool franchise, byYear, hasCover;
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
  }

  final Database db;

  CollectionGroup _group(Row row) => CollectionGroup(
    id: row['id'],
    name: row['name'],
    description: row['description'],
    franchise: row['franchise'] == 1,
    byYear: row['by_year'] == 1,
    hasCover: row['has_cover'] == 1,
  );

  List<CollectionGroup> all() => db
      .select(
        '''SELECT id,name,description,franchise,by_year,cover IS NOT NULL AS has_cover
                 FROM collection_groups ORDER BY name COLLATE NOCASE,id''',
      )
      .map(_group)
      .toList();

  CollectionGroup? find(int id) => db
      .select(
        '''SELECT id,name,description,franchise,by_year,cover IS NOT NULL AS has_cover
                 FROM collection_groups WHERE id=?''',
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
    db.execute('DELETE FROM collection_entries WHERE group_id=?', [id]);
    db.execute('DELETE FROM collection_groups WHERE id=?', [id]);
  });
}
