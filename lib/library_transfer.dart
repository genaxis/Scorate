import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import 'collection_store.dart';
import 'library.dart';
import 'library_filters.dart';
import 'preferences.dart';
import 'rankings_store.dart';

enum LibraryExport { sqlite, json, csv }

enum LibraryCheck { healthy, sqlite, schema, records, links }

class LiveLibraryFile implements Exception {
  const LiveLibraryFile();
}

class PreparedLibraryCopy {
  const PreparedLibraryCopy._(
    this.path,
    this.entries,
    this.collections,
    this.tierLists,
  );
  final String path;
  final int entries, collections, tierLists;

  Future<void> discard() => File(path).parent.delete(recursive: true);
}

class LibraryTransfer {
  LibraryTransfer(this.folder);
  final Directory folder;

  String get databasePath => '${folder.path}/library.sqlite';

  Future<void> export(String destination, LibraryExport format) {
    final source = databasePath;
    return Isolate.run(() => _export(source, destination, format));
  }

  Future<PreparedLibraryCopy> prepareRestore(String path) {
    final source = databasePath;
    final workspace = folder.path;
    return Isolate.run(() => _prepareCopy(source, path, workspace));
  }

  Future<String> restore(PreparedLibraryCopy copy) {
    final source = databasePath;
    final backups = '${folder.path}/Backups';
    final staged = copy.path;
    return Isolate.run(() => _restore(source, staged, backups));
  }

  Future<LibraryCheck> checkIntegrity() {
    final path = databasePath;
    return Isolate.run(() => _checkIntegrity(path));
  }
}

// Only known data is copied. A supplied file never provides the destination
// schema, SQL definitions, triggers, or indexes.
const _tables = {
  'entries': ['id', 'updated', 'deleted', 'data', 'cover', 'created'],
  'history': ['id', 'changed', 'score'],
  'preferences': ['name', 'value'],
  'entry_activity': ['entry_id', 'changed', 'kind'],
  'diary_notes': ['entry_id', 'changed', 'note'],
  'letterboxd_views': ['entry_id', 'changed', 'watched', 'uri', 'rewatch'],
  'entry_backdrops': ['entry_id', 'image'],
  'watch_queue': ['entry_id', 'position'],
  'entry_diary': [
    'entry_id',
    'changed',
    'category',
    'previous_status',
    'status',
    'season',
    'progress',
    'total',
  ],
  'collection_groups': [
    'id',
    'name',
    'description',
    'franchise',
    'by_year',
    'cover',
  ],
  'collection_entries': ['group_id', 'entry_id', 'position'],
  'collection_comments': ['group_id', 'entry_id', 'comment'],
  'collection_rules': ['group_id', 'data'],
  'tier_boards': ['id', 'name', 'data'],
  'duel_votes': ['id', 'winner', 'loser'],
};

String _canonicalPath(String path) {
  final file = File(path).absolute;
  final resolved = file.existsSync()
      ? file.resolveSymbolicLinksSync()
      : '${file.parent.resolveSymbolicLinksSync()}${Platform.pathSeparator}${file.uri.pathSegments.last}';
  return Platform.isWindows ? resolved.toLowerCase() : resolved;
}

void _protectLiveFile(String live, String candidate) {
  final target = _canonicalPath(candidate);
  for (final protected in [live, '$live-wal', '$live-shm', '$live-journal']) {
    if (target == _canonicalPath(protected) ||
        (File(candidate).existsSync() &&
            File(protected).existsSync() &&
            FileSystemEntity.identicalSync(candidate, protected))) {
      throw const LiveLibraryFile();
    }
  }
}

Database _open(String path, OpenMode mode) {
  configureStorage();
  final db = sqlite3.open(path, mode: mode, uri: true);
  db.execute('PRAGMA busy_timeout=5000');
  db.execute('PRAGMA trusted_schema=OFF');
  return db;
}

void _initializeSchema(Database db) {
  final library = Library(db);
  Preferences(library).dispose();
  CollectionStore(db);
  RankingsStore(db);
}

void _attach(Database db, String path) {
  final uri = File(path).absolute.uri.replace(queryParameters: {'mode': 'ro'});
  db.execute('ATTACH DATABASE ? AS backup_data', [uri.toString()]);
}

Map<String, List<String>> _inspectTables(
  Database db, {
  required bool allowLegacy,
  String schema = 'backup_data',
}) {
  final known = <String, List<String>>{};
  for (final row in db.select(
    'SELECT name,type,sql FROM $schema.sqlite_master',
  )) {
    final name = row['name'] as String;
    final type = row['type'] as String;
    if (name.startsWith('sqlite_') || type == 'index') continue;
    final columns = _tables[name];
    final declaration = (row['sql'] as String?)?.trimLeft().toUpperCase() ?? '';
    if (type != 'table' ||
        columns == null ||
        !declaration.startsWith('CREATE TABLE')) {
      throw const FormatException('Unsupported backup schema.');
    }
    final present = db
        .select('PRAGMA $schema.table_info($name)')
        .map((column) => column['name'] as String)
        .toSet();
    final expected = [
      for (final column in columns)
        if (!(allowLegacy &&
            name == 'entries' &&
            column == 'created' &&
            !present.contains(column)))
          column,
    ];
    if (expected.length != present.length || !present.containsAll(expected)) {
      throw const FormatException('Unsupported backup columns.');
    }
    known[name] = expected;
  }
  if (!known.containsKey('entries') ||
      !known.containsKey('history') ||
      (!allowLegacy && known.length != _tables.length)) {
    throw const FormatException('This file is not a valid Scorate backup.');
  }
  return known;
}

Map<String, List<String>> _sourceTables(
  Database db, {
  required bool allowLegacy,
}) {
  final rows = db.select('PRAGMA backup_data.quick_check');
  if (rows.length != 1 || rows.single.values.single != 'ok') {
    throw const FormatException('This file is not a valid Scorate backup.');
  }
  return _inspectTables(db, allowLegacy: allowLegacy);
}

void _copyRows(Database db, Map<String, List<String>> tables) {
  for (final table in tables.entries) {
    final columns = table.value.join(',');
    final order =
        const ['history', 'entry_activity', 'entry_diary'].contains(table.key)
        ? ' ORDER BY rowid'
        : '';
    db.execute(
      'INSERT INTO main.${table.key}($columns) SELECT $columns FROM backup_data.${table.key}$order',
    );
  }
}

void _validateContent(Database db, [Iterable<String> tables = const []]) {
  bool has(String table) => tables.isEmpty || tables.contains(table);
  // Covers are intentionally excluded: large media files must not be loaded
  // into memory when checking a backup.
  final statement = db.prepare('SELECT id,updated,created,data FROM entries');
  try {
    final rows = statement.selectCursor();
    while (rows.moveNext()) {
      final item = Entry.read(rows.current);
      if (item.title.trim().isEmpty ||
          item.id.isEmpty ||
          item.category < 0 ||
          item.category >= categories.length ||
          item.status < 0 ||
          item.status >= statuses.length ||
          item.season < specials ||
          item.minutes < 0 ||
          item.minutes > 10080 ||
          (item.season != 0 && !tracksSeasons(item.category)) ||
          (item.score != null &&
              (!item.score!.isFinite || item.score! < 0 || item.score! > 10)) ||
          item.criteria.values.any((pair) => pair.length != 2)) {
        throw const FormatException('Invalid entry in backup.');
      }
    }
  } finally {
    statement.dispose();
  }
  if (db.select(
        '''SELECT 1 FROM history
      WHERE typeof(changed)!='integer' OR (score IS NOT NULL AND
      (typeof(score) NOT IN ('real','integer') OR score<0 OR score>10)) LIMIT 1''',
      ).isNotEmpty ||
      (has('entry_activity') &&
          db.select(
            '''SELECT 1 FROM entry_activity
      WHERE typeof(changed)!='integer' OR kind NOT IN ('progress','completed') LIMIT 1''',
          ).isNotEmpty)) {
    throw const FormatException('Invalid history in backup.');
  }
  if (has('entry_diary') &&
      db
          .select(
            '''SELECT 1 FROM entry_diary
       WHERE typeof(changed) != 'integer' OR abs(CAST(changed AS REAL)) > 8640000000000000000
         OR typeof(category) != 'integer' OR category NOT BETWEEN 0 AND ?
         OR typeof(previous_status) != 'integer' OR previous_status NOT BETWEEN 0 AND ?
         OR typeof(status) != 'integer' OR status NOT BETWEEN 0 AND ?
         OR typeof(season) != 'integer' OR season < -1
         OR (season != 0 AND category NOT IN (1,3,4,6))
         OR typeof(progress) != 'integer' OR progress < 0
         OR typeof(total) != 'integer' OR total < 0 OR (total > 0 AND progress > total)
       LIMIT 1''',
            [categories.length - 1, statuses.length - 1, statuses.length - 1],
          )
          .isNotEmpty) {
    throw const FormatException('Invalid diary in backup.');
  }
  if (has('letterboxd_views')) {
    if (!has('entry_diary') ||
        db.select(
          '''SELECT 1 FROM letterboxd_views v
        WHERE NOT EXISTS (SELECT 1 FROM entry_diary d WHERE d.entry_id=v.entry_id
          AND d.changed=v.changed AND d.status=2 AND d.previous_status!=2) LIMIT 1''',
        ).isNotEmpty) {
      throw const FormatException('Missing Letterboxd diary event.');
    }
    for (final row in db.select(
      "SELECT watched,uri,rewatch,changed FROM letterboxd_views",
    )) {
      if (readCalendarDay(row['watched']) == null ||
          row['uri'] is! String ||
          row['changed'] is! int ||
          !const {0, 1}.contains(row['rewatch'])) {
        throw const FormatException('Invalid Letterboxd history.');
      }
    }
  }
  if (has('diary_notes') &&
      db.select('''SELECT 1 FROM diary_notes n
      WHERE typeof(n.changed) != 'integer' OR typeof(n.note) != 'text'
      OR length(n.note) NOT BETWEEN 1 AND 500
      OR NOT (
        EXISTS(SELECT 1 FROM entries WHERE id=n.entry_id AND created=n.changed)
        OR EXISTS(SELECT 1 FROM history WHERE id=n.entry_id AND changed=n.changed)
        OR EXISTS(SELECT 1 FROM entry_diary WHERE entry_id=n.entry_id AND changed=n.changed)
      ) LIMIT 1''').isNotEmpty) {
    throw const FormatException('Invalid diary note in backup.');
  }
  if (has('preferences')) {
    final preferences = {
      for (final row in db.select('SELECT name,value FROM preferences'))
        row['name'] as String: row['value'] as String,
    };
    if (!const [
          'dark',
          'light',
          'system',
        ].contains(preferences['mode'] ?? 'dark') ||
        !const ['ru', 'en'].contains(preferences['lang'] ?? 'ru')) {
      throw const FormatException('Invalid settings in backup.');
    }
  }
  if (has('tier_boards')) {
    for (final row in db.select('SELECT id,name,data FROM tier_boards')) {
      TierBoard.read(row);
    }
  }
  if (has('collection_comments') &&
      db
          .select(
            "SELECT 1 FROM collection_comments WHERE typeof(comment)!='text' OR trim(comment)='' LIMIT 1",
          )
          .isNotEmpty) {
    throw const FormatException('Invalid collection comment.');
  }
  if (has('collection_rules')) {
    for (final row in db.select('SELECT data FROM collection_rules')) {
      FilterPreset.read(jsonDecode(row['data']) as Map<String, dynamic>);
    }
  }
}

bool _invalidLinks(Database db, Iterable<String> tables) {
  for (final (table, field, target) in [
    ('history', 'id', 'entries'),
    ('entry_activity', 'entry_id', 'entries'),
    ('entry_diary', 'entry_id', 'entries'),
    ('diary_notes', 'entry_id', 'entries'),
    ('letterboxd_views', 'entry_id', 'entries'),
    ('entry_backdrops', 'entry_id', 'entries'),
    ('watch_queue', 'entry_id', 'entries'),
    ('collection_entries', 'entry_id', 'entries'),
    ('collection_entries', 'group_id', 'collection_groups'),
    ('collection_comments', 'entry_id', 'entries'),
    ('collection_comments', 'group_id', 'collection_groups'),
    ('collection_rules', 'group_id', 'collection_groups'),
    ('duel_votes', 'winner', 'entries'),
    ('duel_votes', 'loser', 'entries'),
  ]) {
    if (!tables.contains(table)) continue;
    final found = tables.contains(target)
        ? db.select(
            'SELECT 1 FROM $table s WHERE NOT EXISTS '
            '(SELECT 1 FROM $target t WHERE t.id=s.$field) LIMIT 1',
          )
        : db.select('SELECT 1 FROM $table LIMIT 1');
    if (found.isNotEmpty) return true;
  }
  if (tables.contains('duel_votes') &&
      db
          .select('SELECT 1 FROM duel_votes WHERE winner=loser LIMIT 1')
          .isNotEmpty) {
    return true;
  }
  if (tables.contains('tier_boards')) {
    final ids = db
        .select('SELECT id FROM entries')
        .map((row) => row['id'])
        .toSet();
    for (final row in db.select('SELECT id,name,data FROM tier_boards')) {
      final linked = TierBoard.read(row).entries.toList();
      if (linked.toSet().length != linked.length || !ids.containsAll(linked)) {
        return true;
      }
    }
  }
  return false;
}

LibraryCheck _checkIntegrity(String path) {
  final db = _open(path, OpenMode.readOnly);
  try {
    // Keep diagnostics on one read-only SQLite snapshot, even while the app
    // has another connection open. No schema initialization or repair here.
    db.execute('BEGIN');
    try {
      final results = db.select('PRAGMA integrity_check(20)');
      if (results.length != 1 || results.single.values.single != 'ok') {
        return LibraryCheck.sqlite;
      }
    } on SqliteException catch (error) {
      if (error.resultCode == 11 || error.resultCode == 26) {
        return LibraryCheck.sqlite;
      }
      rethrow;
    }
    Map<String, List<String>> tables;
    try {
      tables = _inspectTables(db, allowLegacy: true, schema: 'main');
      if (!tables['entries']!.contains('created')) return LibraryCheck.schema;
    } on FormatException {
      return LibraryCheck.schema;
    }
    try {
      _validateContent(db, tables.keys);
    } on FormatException {
      return LibraryCheck.records;
    } on TypeError {
      return LibraryCheck.records;
    }
    return _invalidLinks(db, tables.keys)
        ? LibraryCheck.links
        : LibraryCheck.healthy;
  } finally {
    db.dispose();
  }
}

PreparedLibraryCopy _prepareCopy(String live, String source, String folder) {
  _protectLiveFile(live, source);
  final workspace = Directory(folder).createTempSync('Scorate-Restore-');
  final path = '${workspace.path}/copy.sqlite';
  try {
    final staged = _open(path, OpenMode.readWriteCreate);
    try {
      _initializeSchema(staged);
      _attach(staged, source);
      staged.execute('BEGIN');
      try {
        _copyRows(staged, _sourceTables(staged, allowLegacy: true));
        _validateContent(staged);
        staged.execute('COMMIT');
      } catch (_) {
        staged.execute('ROLLBACK');
        rethrow;
      }
      staged.execute('DETACH DATABASE backup_data');
      // Fill creation dates for backups written before this field existed.
      Library(staged);
      int count(String sql) => staged.select(sql).single.values.single as int;
      return PreparedLibraryCopy._(
        path,
        count('SELECT count(*) FROM entries WHERE deleted=0'),
        count('SELECT count(*) FROM collection_groups'),
        count('SELECT count(*) FROM tier_boards'),
      );
    } finally {
      staged.dispose();
    }
  } catch (_) {
    workspace.deleteSync(recursive: true);
    rethrow;
  }
}

String _restore(String live, String staged, String backups) {
  _protectLiveFile(live, staged);
  final recovery =
      '$backups/before-restore-${DateTime.now().microsecondsSinceEpoch}-$pid.sqlite';
  final db = _open(live, OpenMode.readWrite);
  try {
    _initializeSchema(db);
    _attach(db, staged);
    db.execute('BEGIN IMMEDIATE');
    try {
      final tables = _sourceTables(db, allowLegacy: false);
      Directory(backups).createSync(recursive: true);
      // The write reservation keeps another app window from editing between
      // taking the old snapshot and committing the replacement.
      writeSnapshots(live, [recovery]);
      for (final table in _tables.keys) {
        db.execute('DELETE FROM main.$table');
      }
      _copyRows(db, tables);
      _validateContent(db);
      db.execute('COMMIT');
      return recovery;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  } finally {
    db.dispose();
  }
}

Future<void> _export(
  String live,
  String destination,
  LibraryExport format,
) async {
  _protectLiveFile(live, destination);
  final workspace = File(
    destination,
  ).absolute.parent.createTempSync('.scorate-export-');
  final staged = File('${workspace.path}/export');
  try {
    if (format == LibraryExport.sqlite) {
      writeSnapshots(live, [staged.path]);
    } else {
      final db = _open(live, OpenMode.readOnly);
      try {
        db.execute('BEGIN');
        switch (format) {
          case LibraryExport.json:
            await staged.writeAsString(_jsonExport(db), flush: true);
          case LibraryExport.csv:
            await _csvExport(db, staged);
          case LibraryExport.sqlite:
            throw StateError('Expected a text export.');
        }
      } finally {
        db.dispose();
      }
    }
    staged.renameSync(destination);
  } finally {
    workspace.deleteSync(recursive: true);
  }
}

List<Entry> _exportEntries(Database db) => db
    .select(
      'SELECT id,updated,created,data FROM entries WHERE deleted=0 ORDER BY created,id',
    )
    .map(Entry.read)
    .toList();

String _date(int time) =>
    DateTime.fromMicrosecondsSinceEpoch(time, isUtc: true).toIso8601String();

String _jsonExport(Database db) {
  final notes = <String, List<Map<String, Object?>>>{};
  for (final row in db.select(
    '''SELECT n.* FROM diary_notes n JOIN entries e ON e.id=n.entry_id
       WHERE e.deleted=0 ORDER BY n.changed''',
  )) {
    notes.putIfAbsent(row['entry_id'] as String, () => []).add({
      'date': _date(row['changed'] as int),
      'note': row['note'],
    });
  }
  final history = <String, List<Map<String, Object?>>>{};
  for (final row in db.select(
    '''SELECT h.id,h.changed,h.score FROM history h
    JOIN entries e ON e.id=h.id WHERE e.deleted=0 ORDER BY h.changed,h.rowid''',
  )) {
    history.putIfAbsent(row['id'] as String, () => []).add({
      'date': _date(row['changed'] as int),
      'score': row['score'],
    });
  }
  final diary = <String, List<Map<String, Object?>>>{};
  for (final row in db.select(
    '''SELECT d.* FROM entry_diary d JOIN entries e ON e.id=d.entry_id
       WHERE e.deleted=0 ORDER BY d.changed,d.rowid''',
  )) {
    diary.putIfAbsent(row['entry_id'] as String, () => []).add({
      'date': _date(row['changed'] as int),
      'category': row['category'],
      'previousStatus': row['previous_status'],
      'status': row['status'],
      'season': row['season'],
      'progress': row['progress'],
      'total': row['total'],
    });
  }
  return const JsonEncoder.withIndent('  ').convert({
    'format': 'scorate-library',
    'version': 1,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'entries': [
      for (final item in _exportEntries(db))
        {
          'id': item.id,
          'createdAt': _date(item.created),
          'updatedAt': _date(item.updated),
          ...item.fields,
          'ratingHistory': history[item.id] ?? const [],
          'diary': diary[item.id] ?? const [],
          'diaryNotes': notes[item.id] ?? const [],
        },
    ],
  });
}

String _csvCell(Object? value) {
  var text = value?.toString() ?? '';
  // Quoting alone does not stop spreadsheets from interpreting a text formula.
  if (value is String &&
      RegExp(r'^[\s\uFEFF]*[=+@-]|^[\t\r\n]').hasMatch(text)) {
    text = "'$text";
  }
  return '"${text.replaceAll('"', '""')}"';
}

Future<void> _csvExport(Database db, File file) async {
  final writer = file.openWrite();
  void row(List<Object?> values) =>
      writer.write('${values.map(_csvCell).join(',')}\r\n');
  try {
    writer.write('\uFEFF');
    row([
      'id',
      'title',
      'category',
      'status',
      'score',
      'weighted_score',
      'year',
      'genres',
      'credits',
      'description',
      'notes',
      'tags',
      'favorite',
      'progress',
      'total',
      'source',
      'created_at',
      'updated_at',
      'season',
      'duration_minutes',
      'alternate_titles',
      'other_seasons',
    ]);
    for (final item in _exportEntries(db)) {
      row([
        item.id,
        item.title,
        categories[item.category],
        statuses[item.status],
        item.score,
        item.calculated,
        item.year,
        item.genres,
        item.credits,
        item.description,
        item.notes,
        item.tags,
        item.favorite,
        item.progress,
        item.total,
        item.source,
        _date(item.created),
        _date(item.updated),
        item.season == specials
            ? 'specials'
            : item.season == 0
            ? null
            : item.season,
        item.minutes == 0 ? null : item.minutes,
        item.alternateTitles,
        item.otherSeasons.isEmpty
            ? null
            : jsonEncode(encodeSeasons(item.otherSeasons)),
      ]);
    }
    await writer.flush();
  } finally {
    await writer.close();
  }
}
