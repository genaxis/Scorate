import 'dart:convert';

import 'collection_store.dart';
import 'library.dart';
import 'rankings_store.dart';

List<List<Entry>> duplicateGroups(Iterable<Entry> entries) {
  final groups = <(int, String), List<Entry>>{};
  final separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
  for (final entry in entries) {
    final title = entry.title.toLowerCase().replaceAll(separators, ' ').trim();
    if (title.isNotEmpty) {
      groups.putIfAbsent((entry.category, title), () => []).add(entry);
    }
  }
  return groups.values.where((group) => group.length > 1).toList()..sort(
    (a, b) =>
        a.first.title.toLowerCase().compareTo(b.first.title.toLowerCase()),
  );
}

int purgeTrash(Library library, RankingsStore rankings, DateTime cutoff) {
  final db = library.db;
  final time = cutoff.microsecondsSinceEpoch;
  const due = 'SELECT id FROM entries WHERE deleted=1 AND updated<=?';
  if (db.select('$due LIMIT 1', [time]).isEmpty) return 0;
  db.execute('BEGIN IMMEDIATE');
  try {
    CollectionStore(db);
    final entries = db
        .select(due, [time])
        .map((row) => row['id'] as String)
        .toSet();
    rankings.dropEntries(entries);
    for (final (table, key) in [
      ('history', 'id'),
      ('entry_diary', 'entry_id'),
      ('entry_activity', 'entry_id'),
      ('entry_backdrops', 'entry_id'),
      ('collection_entries', 'entry_id'),
      ('duel_votes', 'winner'),
      ('duel_votes', 'loser'),
    ]) {
      db.execute('DELETE FROM $table WHERE $key IN ($due)', [time]);
    }
    db.execute('DELETE FROM entries WHERE deleted=1 AND updated<=?', [time]);
    db.execute('COMMIT');
    return entries.length;
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}

bool mergeEntries(
  Library library,
  RankingsStore rankings,
  Entry kept,
  Entry removed,
) {
  if (kept.id == removed.id || kept.category != removed.category) return false;
  final db = library.db;
  db.execute('BEGIN IMMEDIATE');
  try {
    if (library.find(kept.id)?.updated != kept.updated ||
        library.find(removed.id)?.updated != removed.updated) {
      db.execute('ROLLBACK');
      return false;
    }
    final data = {...kept.fields};
    for (final field in [
      'year',
      'description',
      'genres',
      'credits',
      'source',
    ]) {
      if ((data[field] as String).trim().isEmpty) {
        data[field] = removed.fields[field];
      }
    }
    if (removed.notes.isNotEmpty && kept.notes != removed.notes) {
      data['notes'] = [
        kept.notes,
        removed.notes,
      ].where((note) => note.isNotEmpty).join('\n\n');
    }
    final tags = <String, String>{};
    for (final tag
        in '${kept.tags},${removed.tags}'.split(',').map((tag) => tag.trim())) {
      if (tag.isNotEmpty) tags.putIfAbsent(tag.toLowerCase(), () => tag);
    }
    data['tags'] = tags.values.join(', ');
    data['favorite'] = kept.favorite || removed.favorite;
    data['score'] = kept.score ?? removed.score;
    if (kept.minutes == 0 && removed.minutes > 0) {
      data['minutes'] = removed.minutes;
    }
    final now = DateTime.now().toUtc().microsecondsSinceEpoch;
    db.execute(
      '''UPDATE entries SET data=?, updated=max(?,updated+1),
           cover=coalesce(cover,(SELECT cover FROM entries WHERE id=?))
         WHERE id=?''',
      [jsonEncode(data), now, removed.id, kept.id],
    );
    if (kept.score == null && removed.score != null) {
      db.execute('INSERT INTO history VALUES(?,?,?)', [
        kept.id,
        now,
        removed.score,
      ]);
    }
    db.execute(
      '''INSERT OR IGNORE INTO collection_entries(group_id,entry_id,position)
         SELECT group_id,?,position FROM collection_entries WHERE entry_id=?''',
      [kept.id, removed.id],
    );
    db.execute('DELETE FROM collection_entries WHERE entry_id=?', [removed.id]);
    db.execute(
      '''INSERT OR IGNORE INTO entry_backdrops(entry_id,image)
        SELECT ?,image FROM entry_backdrops WHERE entry_id=?''',
      [kept.id, removed.id],
    );
    rankings.replaceEntry(removed.id, kept.id);
    db.execute(
      'UPDATE entries SET deleted=1,updated=max(?,updated+1) WHERE id=?',
      [now, removed.id],
    );
    db.execute('COMMIT');
    return true;
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}
