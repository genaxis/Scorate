import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

void configureStorage() {
  if (Platform.isWindows) {
    open.overrideFor(
      OperatingSystem.windows,
      () => DynamicLibrary.open('winsqlite3.dll'),
    );
  }
}

const categories = [
  'Фильмы',
  'Сериалы',
  'Мультфильмы',
  'Мультсериалы',
  'Аниме',
  'Интернет-фильмы',
  'Веб-сериалы',
  'Игры',
  'Приложения',
  'Книги',
  'Манга',
  'Манхва',
  'Ранобэ',
  'Маньхуа',
  'Другое',
  'Музыка',
];
const statuses = [
  'В планах',
  'В процессе',
  'Завершено',
  'Отложено',
  'Брошено',
  'Повторно',
];

bool tracksSeasons(int category) =>
    category == 1 || category == 3 || category == 4 || category == 6;

typedef Tracking = ({int status, int season, int progress, int total});

bool validTracking(int category, Tracking value) =>
    value.status >= 0 &&
    value.status < statuses.length &&
    value.season >= 0 &&
    (value.season == 0 || tracksSeasons(category)) &&
    value.progress >= 0 &&
    value.total >= 0 &&
    (value.total == 0 || value.progress <= value.total);

class Entry {
  Entry({
    String? id,
    required this.title,
    this.category = 0,
    this.status = 0,
    this.score,
    this.year = '',
    this.description = '',
    this.genres = '',
    this.credits = '',
    this.source = '',
    this.notes = '',
    this.tags = '',
    this.progress = 0,
    this.total = 0,
    this.season = 0,
    this.minutes = 0,
    this.favorite = false,
    this.criteria = const {},
    this.updated = 0,
    this.created = 0,
  }) : id = id ?? const Uuid().v4();
  final String id,
      title,
      year,
      notes,
      tags,
      description,
      genres,
      credits,
      source;
  late final tagSet = Set<String>.unmodifiable(
    tags
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty),
  );
  late final sortableTitle = title.toLowerCase();
  // Search is still a substring match; the searchable text is built only
  // the first time this entry is searched.
  late final _searchText = '$sortableTitle $genres $credits $tags $year $notes'
      .toLowerCase();
  bool matchesSearch(String query) => _searchText.contains(query);
  final int category,
      status,
      progress,
      total,
      season,
      minutes,
      updated,
      created;
  final bool favorite;
  final double? score;
  bool get inProgress => status == 1 || status == 5;
  Tracking get tracking =>
      (status: status, season: season, progress: progress, total: total);
  final Map<String, List<double>> criteria;
  double? get calculated {
    double sum = 0, weight = 0;
    for (final pair in criteria.values) {
      sum += pair.first * pair.last;
      weight += pair.last;
    }
    return weight == 0 ? null : sum / weight;
  }

  Map<String, dynamic> get fields => {
    'title': title,
    'category': category,
    'status': status,
    'score': score,
    'year': year,
    'description': description,
    'genres': genres,
    'credits': credits,
    'source': source,
    'notes': notes,
    'tags': tags,
    'progress': progress,
    'total': total,
    if (season != 0) 'season': season,
    if (minutes != 0) 'minutes': minutes,
    'favorite': favorite,
    'criteria': criteria,
  };
  factory Entry.read(Row row) {
    final m = jsonDecode(row['data']) as Map<String, dynamic>;
    return Entry(
      id: row['id'],
      updated: row['updated'],
      created: row['created'],
      title: m['title'],
      category: m['category'],
      status: m['status'],
      score: m['score'],
      year: m['year'],
      description: m['description'] ?? '',
      genres: m['genres'] ?? '',
      credits: m['credits'] ?? '',
      source: m['source'] ?? '',
      notes: m['notes'],
      tags: m['tags'],
      progress: m['progress'],
      total: m['total'],
      season: m['season'] ?? 0,
      minutes: m['minutes'] ?? 0,
      favorite: m['favorite'],
      criteria: (m['criteria'] as Map<String, dynamic>).map(
        (k, v) => MapEntry(k, List<double>.from(v)),
      ),
    );
  }
}

class DiaryEvent {
  const DiaryEvent(
    this.time,
    this.category,
    this.previousStatus,
    this.tracking,
  );

  final DateTime time;
  final int category, previousStatus;
  final Tracking tracking;

  factory DiaryEvent.read(Row row) => DiaryEvent(
    DateTime.fromMicrosecondsSinceEpoch(row['changed']),
    row['category'],
    row['previous_status'],
    (
      status: row['status'],
      season: row['season'],
      progress: row['progress'],
      total: row['total'],
    ),
  );
}

enum ActivityKind { added, rated, progress, completed }

class LibraryActivity {
  const LibraryActivity(this.entryId, this.time, this.kind, {this.score});
  final String entryId;
  final DateTime time;
  final ActivityKind kind;
  final double? score;
}

class Library {
  final Database db;
  Library(this.db) {
    db.execute('PRAGMA busy_timeout=3000');
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('''CREATE TABLE IF NOT EXISTS entries(
          id TEXT PRIMARY KEY,updated INTEGER NOT NULL,
          deleted INTEGER NOT NULL DEFAULT 0,data TEXT NOT NULL,
          cover BLOB,created INTEGER NOT NULL DEFAULT 0)''');
      db.execute(
        'CREATE TABLE IF NOT EXISTS history(id TEXT,changed INTEGER,score REAL)',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS history_entry_date ON history(id,changed)',
      );
      if (!db
          .select('PRAGMA table_info(entries)')
          .any((col) => col['name'] == 'created')) {
        db.execute(
          'ALTER TABLE entries ADD COLUMN created INTEGER NOT NULL DEFAULT 0',
        );
      }
      // Older versions only recorded the last update and rating history.
      db.execute('''UPDATE entries SET created=min(updated,coalesce(
          (SELECT min(changed) FROM history WHERE history.id=entries.id),updated
        )) WHERE created=0''');
      db.execute(
        '''CREATE TABLE IF NOT EXISTS entry_activity(
        entry_id TEXT NOT NULL, changed INTEGER NOT NULL, kind TEXT NOT NULL)''',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS entry_activity_date ON entry_activity(changed)',
      );
      db.execute('''CREATE TABLE IF NOT EXISTS entry_diary(
        entry_id TEXT NOT NULL, changed INTEGER NOT NULL,
        category INTEGER NOT NULL, previous_status INTEGER NOT NULL,
        status INTEGER NOT NULL, season INTEGER NOT NULL,
        progress INTEGER NOT NULL, total INTEGER NOT NULL)''');
      db.execute('''CREATE TABLE IF NOT EXISTS entry_backdrops(
        entry_id TEXT PRIMARY KEY, image BLOB NOT NULL)''');
      db.execute(
        'CREATE INDEX IF NOT EXISTS entries_trash_date ON entries(updated) WHERE deleted=1',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS entry_diary_date ON entry_diary(entry_id,changed)',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS entries_created_date ON entries(created) WHERE deleted=0',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS entries_recent ON entries(updated DESC,id) WHERE deleted=0',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS history_rating_date ON history(changed) WHERE score IS NOT NULL',
      );
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }
  List<Entry> all() => db
      .select(
        'SELECT id,updated,created,data FROM entries WHERE deleted=0 ORDER BY updated DESC,id',
      )
      .map(Entry.read)
      .toList();
  int get dataVersion =>
      db.select('PRAGMA data_version').single.values.single as int;
  List<Entry> trash() => db
      .select(
        'SELECT id,updated,created,data FROM entries WHERE deleted=1 ORDER BY updated DESC',
      )
      .map(Entry.read)
      .toList();
  Entry? find(String id) => db
      .select(
        'SELECT id,updated,created,data FROM entries WHERE id=? AND deleted=0',
        [id],
      )
      .map(Entry.read)
      .firstOrNull;
  Uint8List? cover(String id) => db.select(
    'SELECT cover FROM entries WHERE id=?',
    [id],
  ).firstOrNull?['cover'];
  Uint8List? backdrop(String id) => db.select(
    'SELECT image FROM entry_backdrops WHERE entry_id=?',
    [id],
  ).firstOrNull?['image'];
  ResultSet history(String id) => db.select(
    'SELECT changed,score FROM history WHERE id=? ORDER BY changed DESC',
    [id],
  );
  List<DiaryEvent> diary(String id) => db
      .select(
        'SELECT * FROM entry_diary WHERE entry_id=? ORDER BY changed,rowid',
        [id],
      )
      .map(DiaryEvent.read)
      .toList();
  Map<String, int> ratingDates() => {
    for (final row in db.select(
      '''SELECT h.id,max(h.changed) AS rated FROM history h
         JOIN entries e ON e.id=h.id WHERE e.deleted=0 AND h.score IS NOT NULL
         GROUP BY h.id''',
    ))
      row['id'] as String: row['rated'] as int,
  };

  List<LibraryActivity> activity(DateTime start, DateTime end) {
    final from = start.microsecondsSinceEpoch;
    final until = end.microsecondsSinceEpoch;
    return db
        .select(
          '''SELECT id,created AS occurred,'added' AS kind,NULL AS score,rowid AS sequence
         FROM entries WHERE deleted=0 AND created>=? AND created<?
         UNION ALL
         SELECT h.id,h.changed,'rated',h.score,h.rowid FROM history h
         JOIN entries e ON e.id=h.id
         WHERE e.deleted=0 AND h.score IS NOT NULL AND h.changed>=? AND h.changed<?
         UNION ALL
         SELECT a.entry_id,a.changed,a.kind,NULL,a.rowid FROM entry_activity a
         JOIN entries e ON e.id=a.entry_id
         WHERE e.deleted=0 AND a.changed>=? AND a.changed<?
         ORDER BY occurred,sequence''',
          [from, until, from, until, from, until],
        )
        .map(
          (row) => LibraryActivity(
            row['id'],
            DateTime.fromMicrosecondsSinceEpoch(row['occurred']),
            ActivityKind.values.byName(row['kind']),
            score: (row['score'] as num?)?.toDouble(),
          ),
        )
        .toList();
  }

  bool save(
    Entry item, {
    Uint8List? image,
    bool clear = false,
    Uint8List? backdrop,
    bool clearBackdrop = false,
    int? expectedVersion,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final old = db.select(
        'SELECT data,updated,deleted FROM entries WHERE id=?',
        [item.id],
      ).firstOrNull;
      if (expectedVersion != null &&
          (old == null ||
              old['deleted'] != 0 ||
              old['updated'] != expectedVersion)) {
        db.execute('ROLLBACK');
        return false;
      }
      final timestamp = DateTime.now().toUtc().microsecondsSinceEpoch;
      final last = old?['updated'] as int? ?? 0;
      final now = timestamp > last ? timestamp : last + 1;
      final previous = old == null
          ? null
          : jsonDecode(old['data']) as Map<String, dynamic>;
      if (previous?['score'] != item.score) {
        _recordScore(item.id, now, item.score);
      }
      db.execute(
        '''INSERT INTO entries(id,updated,created,data,cover) VALUES(?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET data=excluded.data,updated=excluded.updated,deleted=0,
        cover=CASE WHEN ? THEN NULL ELSE coalesce(excluded.cover,entries.cover) END''',
        [item.id, now, now, jsonEncode(item.fields), image, clear ? 1 : 0],
      );
      _recordTracking(item.id, now, item.category, previous, item.tracking);
      if (clearBackdrop) {
        db.execute('DELETE FROM entry_backdrops WHERE entry_id=?', [item.id]);
      } else if (backdrop != null) {
        db.execute('INSERT OR REPLACE INTO entry_backdrops VALUES(?,?)', [
          item.id,
          backdrop,
        ]);
      }
      db.execute('COMMIT');
      return true;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _recordScore(String id, int changed, double? score) =>
      db.execute('INSERT INTO history VALUES(?,?,?)', [id, changed, score]);

  bool setScore(String id, double? expected, double? score) {
    if (score != null && (!score.isFinite || score < 0 || score > 10)) {
      throw ArgumentError('Invalid score');
    }
    final value = score == null ? null : (score * 10).round() / 10;
    db.execute('BEGIN IMMEDIATE');
    try {
      final row = db.select(
        'SELECT data,updated FROM entries WHERE id=? AND deleted=0',
        [id],
      ).firstOrNull;
      if (row == null) {
        db.execute('COMMIT');
        return false;
      }
      final fields = jsonDecode(row['data']) as Map<String, dynamic>;
      if (fields['score'] != expected) {
        db.execute('COMMIT');
        return false;
      }
      if (value != expected) {
        final last = row['updated'] as int;
        final now = DateTime.now().toUtc().microsecondsSinceEpoch;
        final changed = now > last ? now : last + 1;
        fields['score'] = value;
        db.execute('UPDATE entries SET data=?,updated=? WHERE id=?', [
          jsonEncode(fields),
          changed,
          id,
        ]);
        _recordScore(id, changed, value);
      }
      db.execute('COMMIT');
      return true;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void updateSelected(
    Iterable<String> ids, {
    int? status,
    bool? favorite,
    Set<String> addTags = const {},
    Set<String> removeTags = const {},
  }) {
    if (status != null && (status < 0 || status >= statuses.length)) {
      throw ArgumentError('Invalid status');
    }
    db.execute('BEGIN IMMEDIATE');
    try {
      final now = DateTime.now().toUtc().microsecondsSinceEpoch;
      final removals = removeTags.map((tag) => tag.toLowerCase()).toSet();
      for (final id in ids) {
        final item = find(id);
        if (item == null) continue;
        var tags = item.tags;
        if (addTags.isNotEmpty || removals.isNotEmpty) {
          final known = <String, String>{
            for (final tag in item.tags.split(',').map((tag) => tag.trim()))
              if (tag.isNotEmpty && !removals.contains(tag.toLowerCase()))
                tag.toLowerCase(): tag,
          };
          for (final tag in addTags) {
            known.putIfAbsent(tag.toLowerCase(), () => tag);
          }
          tags = known.values.join(', ');
        }
        final newStatus = status ?? item.status;
        final newFavorite = favorite ?? item.favorite;
        if (newStatus == item.status &&
            newFavorite == item.favorite &&
            tags == item.tags) {
          continue;
        }
        final changed = now > item.updated ? now : item.updated + 1;
        db.execute('UPDATE entries SET data=?,updated=? WHERE id=?', [
          jsonEncode({
            ...item.fields,
            'status': newStatus,
            'favorite': newFavorite,
            'tags': tags,
          }),
          changed,
          id,
        ]);
        if (newStatus != item.status) {
          _recordTracking(id, changed, item.category, item.fields, (
            status: newStatus,
            season: item.season,
            progress: item.progress,
            total: item.total,
          ));
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _recordTracking(
    String id,
    int now,
    int category,
    Map<String, dynamic>? previous,
    Tracking value,
  ) {
    final oldStatus = previous?['status'] ?? 0;
    final progressChanged =
        value.progress != (previous?['progress'] ?? 0) ||
        value.season != (previous?['season'] ?? 0);
    if (progressChanged) {
      db.execute('INSERT INTO entry_activity VALUES(?,?,?)', [
        id,
        now,
        ActivityKind.progress.name,
      ]);
    }
    if (value.status == 2 && oldStatus != 2) {
      db.execute('INSERT INTO entry_activity VALUES(?,?,?)', [
        id,
        now,
        ActivityKind.completed.name,
      ]);
    }
    if (progressChanged ||
        value.status != oldStatus ||
        value.total != (previous?['total'] ?? 0)) {
      db.execute('INSERT INTO entry_diary VALUES(?,?,?,?,?,?,?,?)', [
        id,
        now,
        category,
        oldStatus,
        value.status,
        value.season,
        value.progress,
        value.total,
      ]);
    }
  }

  bool hasCover(String id) =>
      db.select('SELECT cover IS NOT NULL AS present FROM entries WHERE id=?', [
        id,
      ]).first['present'] ==
      1;

  void toggleFavorite(String id) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final row = db.select(
        'SELECT data FROM entries WHERE id=? AND deleted=0',
        [id],
      ).firstOrNull;
      if (row != null) {
        final fields = jsonDecode(row['data']) as Map<String, dynamic>;
        fields['favorite'] = fields['favorite'] != true;
        db.execute(
          'UPDATE entries SET data=?,updated=max(?,updated+1) WHERE id=?',
          [
            jsonEncode(fields),
            DateTime.now().toUtc().microsecondsSinceEpoch,
            id,
          ],
        );
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  // Avoid overwriting changes made after the batch started, including deletions.
  bool updateMetadata(
    Entry original,
    Map<String, String> patch,
    Uint8List? image, {
    int? version,
  }) {
    const allowed = {
      'title',
      'description',
      'year',
      'genres',
      'credits',
      'source',
    };
    if (!allowed.containsAll(patch.keys)) {
      throw ArgumentError('Unexpected metadata field');
    }
    db.execute(
      'UPDATE entries SET data=?,cover=coalesce(?,cover),updated=max(?,updated+1) WHERE id=? AND updated=? AND deleted=0',
      [
        jsonEncode({...original.fields, ...patch}),
        image,
        version ?? DateTime.now().toUtc().microsecondsSinceEpoch,
        original.id,
        original.updated,
      ],
    );
    return db.updatedRows == 1;
  }

  // Retry only the missing image without rewriting already imported fields.
  bool completeCover(String id, int version, Uint8List bytes) {
    db.execute(
      'UPDATE entries SET cover=?,updated=max(?,updated+1) WHERE id=? AND updated=? AND deleted=0',
      [bytes, DateTime.now().toUtc().microsecondsSinceEpoch, id, version],
    );
    return db.updatedRows == 1;
  }

  void setDeleted(String id, bool value) => db.execute(
    'UPDATE entries SET deleted=?,updated=? WHERE id=?',
    [value ? 1 : 0, DateTime.now().toUtc().microsecondsSinceEpoch, id],
  );

  Map<String, int> deleteEntries(Iterable<String> ids) =>
      _changeDeletion(ids, deleted: true);

  void restoreEntries(Map<String, int> versions) =>
      _changeDeletion(versions.keys, deleted: false, versions: versions);

  Map<String, int> _changeDeletion(
    Iterable<String> ids, {
    required bool deleted,
    Map<String, int> versions = const {},
  }) {
    final changed = <String, int>{};
    final now = DateTime.now().toUtc().microsecondsSinceEpoch;
    db.execute('BEGIN IMMEDIATE');
    try {
      for (final id in ids) {
        final expected = versions[id];
        db.execute(
          '''UPDATE entries SET deleted=?,updated=max(?,updated+1)
             WHERE id=? AND deleted=? AND (? IS NULL OR updated=?)''',
          [deleted ? 1 : 0, now, id, deleted ? 0 : 1, expected, expected],
        );
        if (deleted && db.updatedRows == 1) {
          changed[id] =
              db.select('SELECT updated FROM entries WHERE id=?', [
                    id,
                  ]).single['updated']
                  as int;
        }
      }
      db.execute('COMMIT');
      return changed;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void backup(String path) => db.execute('VACUUM INTO ?', [path]);
}
