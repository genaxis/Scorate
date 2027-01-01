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
// Zero remains the unnumbered counter used by older libraries.
const specials = -1;
typedef Episodes = ({int progress, int total});
typedef Seasons = Map<int, Episodes>;

Map<String, List<int>> encodeSeasons(Seasons seasons) => {
  for (final e in seasons.entries)
    '${e.key}': [e.value.progress, e.value.total],
};

Seasons decodeSeasons(Object? raw, int category, int active) {
  if (raw == null) return const {};
  if (raw is! Map || !tracksSeasons(category)) {
    throw const FormatException('Invalid seasons');
  }
  final result = <int, Episodes>{};
  for (final e in raw.entries) {
    final key = int.tryParse('${e.key}');
    if (key == null || '$key' != e.key || key < specials || key == active) {
      throw const FormatException('Invalid season number');
    }
    if (e.value case [
      int progress,
      int total,
    ] when progress >= 0 && total >= 0 && (total == 0 || progress <= total)) {
      result[key] = (progress: progress, total: total);
    } else {
      throw const FormatException('Invalid episode count');
    }
  }
  return result;
}

// Only inactive counters are stored here. The active one always lives in
// Tracking, so existing filters, sorting and quick actions see the same data.
Seasons switchSeason(Seasons saved, Tracking before, Tracking after) {
  if (before.season == after.season) return saved;
  return {
    ...saved,
    if (before.season != 0 || before.progress != 0 || before.total != 0)
      before.season: (progress: before.progress, total: before.total),
  }..remove(after.season);
}

bool validTracking(int category, Tracking value) =>
    value.status >= 0 &&
    value.status < statuses.length &&
    value.season >= specials &&
    (value.season == 0 || tracksSeasons(category)) &&
    value.progress >= 0 &&
    value.total >= 0 &&
    (value.total == 0 || value.progress <= value.total);

String searchKey(String text) => text.trim().toLowerCase().replaceAll('ё', 'е');
final _titleSeparators = RegExp(r'[\s‐‑–—-]+');
String titleKey(String text) =>
    searchKey(text).replaceAll(_titleSeparators, '');
String tagKey(String tag) => tag.trim().toLowerCase();

// Calendar dates are local civil days. Do not shift them when changing zones.
String calendarDay(DateTime day) => day.toIso8601String().split('T').first;

DateTime? readCalendarDay(Object? raw) {
  if (raw == null) return null;
  final day = raw is String ? DateTime.tryParse(raw) : null;
  if (day == null ||
      day.year < 1900 ||
      day.year > 9999 ||
      calendarDay(day) != raw) {
    throw const FormatException('Invalid calendar date');
  }
  return day;
}

String alternateNames(String title, Iterable<String> values) {
  final seen = {'', searchKey(title)};
  return values
      .expand((value) => value.split('\n'))
      .map((value) => value.trim())
      .where((value) => seen.add(searchKey(value)))
      .join('\n');
}

class DuplicateEntry implements Exception {
  const DuplicateEntry(this.entry);
  final Entry entry;
}

class Entry {
  Entry({
    String? id,
    required this.title,
    this.alternateTitles = '',
    this.category = 0,
    this.status = 0,
    this.score,
    this.year = '',
    this.releaseDate,
    this.reminderDate,
    this.description = '',
    this.genres = '',
    this.credits = '',
    this.source = '',
    this.notes = '',
    this.tags = '',
    this.progress = 0,
    this.total = 0,
    this.season = 0,
    this.otherSeasons = const {},
    this.minutes = 0,
    this.favorite = false,
    this.criteria = const {},
    this.updated = 0,
    this.created = 0,
  }) : id = id ?? const Uuid().v4();
  final String id,
      title,
      alternateTitles,
      year,
      notes,
      tags,
      description,
      genres,
      credits,
      source;
  late final tagSet = Set<String>.unmodifiable(
    tags.split(',').map(tagKey).where((s) => s.isNotEmpty),
  );
  late final sortableTitle = title.toLowerCase();
  // Keep the title index separate so matches never cross field boundaries.
  late final _searchText = searchKey(
    '$title $genres $credits $tags $year $notes\n$alternateTitles',
  );
  late final _titleIndex = [
    titleKey(title),
    if (alternateTitles.isNotEmpty)
      ...alternateTitles.split('\n').map(titleKey),
  ];
  bool matchesSearch(String query, {String compact = ''}) =>
      _searchText.contains(query) ||
      (compact.length >= 3 &&
          _titleIndex.any((name) => name.contains(compact)));
  final int category,
      status,
      progress,
      total,
      season,
      minutes,
      updated,
      created;
  final bool favorite;
  final DateTime? releaseDate, reminderDate;
  final double? score;
  bool get inProgress => status == 1 || status == 5;
  final Seasons otherSeasons;
  Tracking get tracking =>
      (status: status, season: season, progress: progress, total: total);
  final Map<String, List<double>> criteria;
  double? get calculated => weightedScore(criteria.values);

  static double? weightedScore(Iterable<List<double>> pairs) {
    double sum = 0, weight = 0;
    for (final pair in pairs) {
      sum += pair.first * pair.last;
      weight += pair.last;
    }
    return weight == 0 ? null : sum / weight;
  }

  Map<String, dynamic> get fields => {
    'title': title,
    'alternateTitles': alternateTitles,
    'category': category,
    'status': status,
    'score': score,
    'year': year,
    if (releaseDate != null) 'releaseDate': calendarDay(releaseDate!),
    if (reminderDate != null) 'reminderDate': calendarDay(reminderDate!),
    'description': description,
    'genres': genres,
    'credits': credits,
    'source': source,
    'notes': notes,
    'tags': tags,
    'progress': progress,
    'total': total,
    if (season != 0) 'season': season,
    if (otherSeasons.isNotEmpty) 'otherSeasons': encodeSeasons(otherSeasons),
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
      alternateTitles: m['alternateTitles'] ?? '',
      category: m['category'],
      status: m['status'],
      score: m['score'],
      year: m['year'],
      releaseDate: readCalendarDay(m['releaseDate']),
      reminderDate: readCalendarDay(m['reminderDate']),
      description: m['description'] ?? '',
      genres: m['genres'] ?? '',
      credits: m['credits'] ?? '',
      source: m['source'] ?? '',
      notes: m['notes'],
      tags: m['tags'],
      progress: m['progress'],
      total: m['total'],
      season: m['season'] ?? 0,
      otherSeasons: decodeSeasons(
        m['otherSeasons'],
        m['category'],
        m['season'] ?? 0,
      ),
      minutes: m['minutes'] ?? 0,
      favorite: m['favorite'],
      criteria: (m['criteria'] as Map<String, dynamic>).map(
        (k, v) => MapEntry(k, List<double>.from(v)),
      ),
    );
  }
}

Map<String, dynamic> selectedPatch(
  Entry item, {
  int? status,
  bool? favorite,
  Set<String> addTags = const {},
  Set<String> removeTags = const {},
}) {
  var tags = item.tags;
  if (addTags.isNotEmpty || removeTags.isNotEmpty) {
    final removals = removeTags.map((tag) => tag.toLowerCase()).toSet();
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
  return {
    if (status != null && status != item.status) 'status': status,
    if (favorite != null && favorite != item.favorite) 'favorite': favorite,
    if (tags != item.tags) 'tags': tags,
  };
}

class SelectedEntryChange {
  const SelectedEntryChange(this.id, this.version, this.before, this.absent);

  final String id;
  final int version;
  final Map<String, dynamic> before;
  final Set<String> absent;
}

class SelectedUpdate {
  const SelectedUpdate(this.changes, this.skipped);

  final List<SelectedEntryChange> changes;
  final int skipped;
}

typedef Completion = ({DateTime day, double? score, String note});

Tracking completedTracking(Entry item) => (
  status: 2,
  season: item.season,
  progress: item.total > 0 ? item.total : item.progress,
  total: item.total,
);

class TrackingChange {
  const TrackingChange(
    this.id,
    this.category,
    this.before,
    this.after,
    this.version,
    this.previousSeasons, {
    this.completion,
  });

  final ({int time, bool rated, double? previousScore, String note})?
  completion;

  final String id;
  final int category, version;
  final Tracking before, after;
  final Seasons previousSeasons;
}

typedef ImportedView = ({
  String day,
  String uri,
  bool rewatch,
  double? score,
  String note,
});

class DiaryEvent {
  const DiaryEvent(
    this.time,
    this.category,
    this.previousStatus,
    this.tracking, {
    this.imported = false,
  });

  final DateTime time;
  final int category, previousStatus;
  final bool imported;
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
    imported: row.containsKey('imported') && row['imported'] == 1,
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
      db.execute('''CREATE TABLE IF NOT EXISTS diary_notes(
        entry_id TEXT NOT NULL, changed INTEGER NOT NULL, note TEXT NOT NULL,
        PRIMARY KEY(entry_id,changed))''');
      db.execute('''CREATE TABLE IF NOT EXISTS letterboxd_views(
        entry_id TEXT NOT NULL, changed INTEGER NOT NULL, watched TEXT NOT NULL,
        uri TEXT NOT NULL, rewatch INTEGER NOT NULL,
        PRIMARY KEY(entry_id,changed),UNIQUE(entry_id,watched,uri,rewatch))''');
      db.execute(
        'CREATE INDEX IF NOT EXISTS diary_timeline ON entry_diary(changed,entry_id)',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS note_timeline ON diary_notes(changed,entry_id)',
      );
      db.execute(
        'CREATE INDEX IF NOT EXISTS rating_timeline ON history(changed,id)',
      );
      db.execute('''CREATE TABLE IF NOT EXISTS entry_backdrops(
        entry_id TEXT PRIMARY KEY, image BLOB NOT NULL)''');
      db.execute('''CREATE TABLE IF NOT EXISTS watch_queue(
        entry_id TEXT PRIMARY KEY, position INTEGER NOT NULL)''');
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
  List<DiaryEvent> diary(String id, {bool saveOrder = false}) => db
      .select(
        '''SELECT d.*,EXISTS(SELECT 1 FROM letterboxd_views v
           WHERE v.entry_id=d.entry_id AND v.changed=d.changed) AS imported
           FROM entry_diary d WHERE d.entry_id=? ORDER BY ${saveOrder ? 'd.rowid' : 'd.changed,d.rowid'}''',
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
    Entry? Function(List<Entry>)? findDuplicate,
  }) {
    db.execute('BEGIN IMMEDIATE');
    try {
      if (findDuplicate != null) {
        final duplicate = findDuplicate(all());
        if (duplicate != null) throw DuplicateEntry(duplicate);
      }
      final saved = _save(
        item,
        image: image,
        clear: clear,
        backdrop: backdrop,
        clearBackdrop: clearBackdrop,
        expectedVersion: expectedVersion,
      );
      db.execute(saved ? 'COMMIT' : 'ROLLBACK');
      return saved;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  // Keep the preview, recovery copy and writes consistent across app windows.
  void importEntries(
    List<Entry> changes,
    Map<String, int> versions,
    void Function() backup, {
    Map<String, List<ImportedView>> views = const {},
  }) {
    if (changes.isEmpty) return;
    db.execute('BEGIN IMMEDIATE');
    try {
      final current = db.select(
        'SELECT id,updated FROM entries WHERE deleted=0',
      );
      if (current.length != versions.length ||
          current.any((row) => versions[row['id']] != row['updated'])) {
        throw StateError('Library changed since preview');
      }
      backup();
      for (final item in changes) {
        final version = versions[item.id];
        if (version == null &&
            db.select('SELECT 1 FROM entries WHERE id=?', [
              item.id,
            ]).isNotEmpty) {
          throw StateError('Entry already exists');
        }
        final history = views[item.id];
        if (history != null && version != null) {
          // A diary import must not replace the current status, rating or any
          // user-edited metadata. Advance the version for concurrent editors.
          db.execute('UPDATE entries SET updated=max(updated+1,?) WHERE id=?', [
            DateTime.now().microsecondsSinceEpoch,
            item.id,
          ]);
        } else if (!_save(
          item,
          expectedVersion: version,
          preserveUnknown: true,
          recordEvents: history == null,
        )) {
          throw StateError('Entry changed since preview');
        }
        if (history != null) _importViews(item, history);
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _importViews(Entry item, List<ImportedView> views) {
    final id = item.id;
    final occupied = db
        .select(
          '''SELECT changed FROM history WHERE id=?1
      UNION ALL SELECT changed FROM entry_diary WHERE entry_id=?1
      UNION ALL SELECT changed FROM diary_notes WHERE entry_id=?1
      UNION ALL SELECT created FROM entries WHERE id=?1''',
          [id],
        )
        .map((row) => row['changed'] as int)
        .toSet();
    for (final view in views) {
      final day = readCalendarDay(view.day)!;
      // Letterboxd supplies a civil day, not the time of the screening.
      var time = DateTime(
        day.year,
        day.month,
        day.day,
        12,
      ).microsecondsSinceEpoch;
      while (!occupied.add(time)) {
        time++;
      }
      db.execute('INSERT INTO letterboxd_views VALUES(?,?,?,?,?)', [
        id,
        time,
        view.day,
        view.uri,
        view.rewatch ? 1 : 0,
      ]);
      _recordTracking(
        id,
        time,
        item.category,
        {'status': view.rewatch ? 5 : 0},
        (status: 2, season: 0, progress: 0, total: 0),
      );
      if (view.score != null) _recordScore(id, time, view.score);
      if (view.note.isNotEmpty) {
        db.execute('INSERT INTO diary_notes VALUES(?,?,?)', [
          id,
          time,
          view.note,
        ]);
      }
    }
  }

  bool _save(
    Entry item, {
    Uint8List? image,
    bool clear = false,
    Uint8List? backdrop,
    bool clearBackdrop = false,
    int? expectedVersion,
    bool preserveUnknown = false,
    bool recordEvents = true,
  }) {
    final old = db.select(
      'SELECT data,updated,deleted FROM entries WHERE id=?',
      [item.id],
    ).firstOrNull;
    if (expectedVersion != null &&
        (old == null ||
            old['deleted'] != 0 ||
            old['updated'] != expectedVersion)) {
      return false;
    }
    final timestamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    final last = old?['updated'] as int? ?? 0;
    final now = timestamp > last ? timestamp : last + 1;
    final previous = old == null
        ? null
        : jsonDecode(old['data']) as Map<String, dynamic>;
    if (recordEvents && previous?['score'] != item.score) {
      _recordScore(item.id, now, item.score);
    }
    final fields = item.fields;
    if (preserveUnknown && previous != null) {
      for (final field in previous.entries) {
        if (field.key != 'season' &&
            field.key != 'minutes' &&
            field.key != 'otherSeasons') {
          fields.putIfAbsent(field.key, () => field.value);
        }
      }
    }
    db.execute(
      '''INSERT INTO entries(id,updated,created,data,cover) VALUES(?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET data=excluded.data,updated=excluded.updated,deleted=0,
        cover=CASE WHEN ? THEN NULL ELSE coalesce(excluded.cover,entries.cover) END''',
      [item.id, now, now, jsonEncode(fields), image, clear ? 1 : 0],
    );
    if (recordEvents) {
      _recordTracking(item.id, now, item.category, previous, item.tracking);
    }
    if (clearBackdrop) {
      db.execute('DELETE FROM entry_backdrops WHERE entry_id=?', [item.id]);
    } else if (backdrop != null) {
      db.execute('INSERT OR REPLACE INTO entry_backdrops VALUES(?,?)', [
        item.id,
        backdrop,
      ]);
    }
    return true;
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

  TrackingChange? setTracking(
    Entry expected,
    Tracking value, {
    bool restart = false,
  }) => _track(expected, value, restart: restart);

  TrackingChange? complete(Entry expected, Completion completion) {
    final score = completion.score;
    if ((score != null && (!score.isFinite || score < 0 || score > 10)) ||
        completion.note.trim().runes.length > 500) {
      throw ArgumentError('Invalid completion');
    }
    return _track(
      expected,
      completedTracking(expected),
      completion: completion,
    );
  }

  int _completionTime(Entry entry, DateTime day, int version) {
    final now = DateTime.now();
    final date = DateTime(day.year, day.month, day.day);
    final today = DateTime(now.year, now.month, now.day);
    if (date.isAfter(today)) throw ArgumentError('Future completion');
    if (date == today) return version;
    // Reserve a separate event key at the end of the selected local day.
    final end = DateTime(
      day.year,
      day.month,
      day.day + 1,
    ).microsecondsSinceEpoch;
    var time = end - 1;
    while (time == entry.created ||
        db
            .select(
              '''
      SELECT 1 FROM history WHERE id=?1 AND changed=?2
      UNION ALL SELECT 1 FROM entry_diary WHERE entry_id=?1 AND changed=?2
      UNION ALL SELECT 1 FROM entry_activity WHERE entry_id=?1 AND changed=?2
      UNION ALL SELECT 1 FROM diary_notes WHERE entry_id=?1 AND changed=?2 LIMIT 1
    ''',
              [entry.id, time],
            )
            .isNotEmpty) {
      time--;
    }
    return time;
  }

  TrackingChange? _track(
    Entry expected,
    Tracking value, {
    bool restart = false,
    Completion? completion,
  }) {
    if (!validTracking(expected.category, value) ||
        value.progress > 0x7fffffffffffffff ||
        value.total > 0x7fffffffffffffff ||
        value.season > 0x7fffffffffffffff) {
      throw ArgumentError('Invalid tracking');
    }
    db.execute('BEGIN IMMEDIATE');
    try {
      final current = find(expected.id);
      if (current == null ||
          (completion != null &&
              (current.updated != expected.updated || current.status == 2)) ||
          current.category != expected.category ||
          current.tracking != expected.tracking ||
          current.otherSeasons.length != expected.otherSeasons.length ||
          current.otherSeasons.entries.any(
            (e) => expected.otherSeasons[e.key] != e.value,
          ) ||
          current.tracking == value) {
        db.execute('COMMIT');
        return null;
      }
      final row = db.select('SELECT data FROM entries WHERE id=?', [
        current.id,
      ]).single;
      final fields = jsonDecode(row['data']) as Map<String, dynamic>;
      final now = DateTime.now().toUtc().microsecondsSinceEpoch;
      final changed = now > current.updated ? now : current.updated + 1;
      final time = completion == null
          ? changed
          : _completionTime(current, completion.day, changed);
      final score = completion?.score;
      final note = completion?.note.trim() ?? '';
      if (score != null) {
        final rounded = (score * 10).round() / 10;
        fields['score'] = rounded;
        _recordScore(current.id, time, rounded);
      }
      if (note.isNotEmpty) {
        db.execute('INSERT INTO diary_notes VALUES(?,?,?)', [
          current.id,
          time,
          note,
        ]);
      }
      final Seasons saved = restart
          ? const {}
          : switchSeason(current.otherSeasons, current.tracking, value);
      fields.remove('otherSeasons');
      db.execute('UPDATE entries SET data=?,updated=? WHERE id=?', [
        jsonEncode({
          ...fields,
          if (saved.isNotEmpty) 'otherSeasons': encodeSeasons(saved),
          'status': value.status,
          'season': value.season,
          'progress': value.progress,
          'total': value.total,
        }),
        changed,
        current.id,
      ]);
      _recordTracking(current.id, time, current.category, fields, value);
      db.execute('COMMIT');
      return TrackingChange(
        current.id,
        current.category,
        current.tracking,
        value,
        changed,
        current.otherSeasons,
        completion: completion == null
            ? null
            : (
                time: time,
                rated: score != null,
                previousScore: current.score,
                note: note,
              ),
      );
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  bool undoTracking(TrackingChange change) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final current = find(change.id);
      if (current == null ||
          current.updated != change.version ||
          current.category != change.category ||
          current.tracking != change.after) {
        db.execute('COMMIT');
        return false;
      }
      final fields =
          jsonDecode(
                db.select('SELECT data FROM entries WHERE id=?', [
                  change.id,
                ]).single['data'],
              )
              as Map<String, dynamic>;
      final value = change.before;
      final completion = change.completion;
      if (completion != null) {
        final key = [change.id, completion.time];
        final note =
            db
                .select(
                  'SELECT note FROM diary_notes WHERE entry_id=? AND changed=?',
                  key,
                )
                .firstOrNull?['note'] ??
            '';
        if (note != completion.note) {
          db.execute('ROLLBACK');
          return false;
        }
        if (completion.rated) {
          fields['score'] = completion.previousScore;
          db.execute('DELETE FROM history WHERE id=? AND changed=?', key);
        }
      }
      fields.remove('otherSeasons');
      final now = DateTime.now().toUtc().microsecondsSinceEpoch;
      db.execute('UPDATE entries SET data=?,updated=? WHERE id=?', [
        jsonEncode({
          ...fields,
          if (change.previousSeasons.isNotEmpty)
            'otherSeasons': encodeSeasons(change.previousSeasons),
          'status': value.status,
          'season': value.season,
          'progress': value.progress,
          'total': value.total,
        }),
        now > current.updated ? now : current.updated + 1,
        change.id,
      ]);
      _removeTracking(change.id, completion?.time ?? change.version);
      db.execute('COMMIT');
      return true;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  SelectedUpdate updateSelected(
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
      var skipped = 0;
      final changes = <SelectedEntryChange>[];
      for (final id in ids.toSet()) {
        final item = find(id);
        if (item == null) {
          skipped++;
          continue;
        }
        final row = db.select(
          'SELECT updated,data FROM entries WHERE id=? AND deleted=0',
          [id],
        ).firstOrNull;
        if (row == null) {
          skipped++;
          continue;
        }
        final raw = jsonDecode(row['data']) as Map<String, dynamic>;
        final patch = selectedPatch(
          item,
          status: status,
          favorite: favorite,
          addTags: addTags,
          removeTags: removeTags,
        );
        if (patch.isEmpty) continue;
        final changed = now > item.updated ? now : item.updated + 1;
        final before = <String, dynamic>{};
        final absent = <String>{};
        for (final key in patch.keys) {
          if (raw.containsKey(key)) {
            before[key] = raw[key];
          } else {
            absent.add(key);
          }
        }
        final updatedFields = {...raw, ...patch};
        db.execute(
          'UPDATE entries SET data=?,updated=? WHERE id=? AND deleted=0',
          [jsonEncode(updatedFields), changed, id],
        );
        final updated = db.select(
          'SELECT updated FROM entries WHERE id=? AND deleted=0',
          [id],
        ).firstOrNull;
        if (updated == null || updated['updated'] != changed) {
          skipped++;
          continue;
        }
        if (status != null && patch.containsKey('status')) {
          _recordTracking(id, changed, item.category, raw, (
            status: status,
            season: item.season,
            progress: item.progress,
            total: item.total,
          ));
        }
        changes.add(SelectedEntryChange(id, changed, before, absent));
      }
      db.execute('COMMIT');
      return SelectedUpdate(changes, skipped);
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  SelectedUpdate undoSelected(SelectedUpdate update) {
    db.execute('BEGIN IMMEDIATE');
    try {
      var skipped = update.skipped;
      final restored = <SelectedEntryChange>[];
      for (final change in update.changes) {
        final row = db.select(
          'SELECT updated,data FROM entries WHERE id=? AND deleted=0',
          [change.id],
        ).firstOrNull;
        if (row == null || row['updated'] != change.version) {
          skipped++;
          continue;
        }
        final fields = jsonDecode(row['data']) as Map<String, dynamic>;
        final now = DateTime.now().toUtc().microsecondsSinceEpoch;
        final changed = now > change.version ? now : change.version + 1;
        final next = {...fields, ...change.before};
        for (final key in change.absent) {
          next.remove(key);
        }
        db.execute('UPDATE entries SET data=?,updated=? WHERE id=?', [
          jsonEncode(next),
          changed,
          change.id,
        ]);
        _removeTracking(change.id, change.version);
        restored.add(
          SelectedEntryChange(change.id, changed, change.before, change.absent),
        );
      }
      db.execute('COMMIT');
      return SelectedUpdate(restored, skipped);
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _removeTracking(String id, int changed) {
    for (final table in ['entry_diary', 'entry_activity', 'diary_notes']) {
      db.execute('DELETE FROM $table WHERE entry_id=? AND changed=?', [
        id,
        changed,
      ]);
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
      'alternateTitles',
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
  bool completeCover(
    String id,
    int version,
    Uint8List bytes, {
    bool onlyMissing = false,
  }) {
    db.execute(
      'UPDATE entries SET cover=?,updated=max(?,updated+1) WHERE id=? AND updated=? AND deleted=0'
      '${onlyMissing ? ' AND cover IS NULL' : ''}',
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
