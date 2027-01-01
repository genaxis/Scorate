import 'package:sqlite3/sqlite3.dart' show Row;

import 'library.dart';

enum TimelineKind { all, added, rated, status, progress, completed }

class TimelineEvent {
  TimelineEvent.read(Row row)
    : id = row['entry_id'],
      changed = row['changed'],
      added = row['added'] == 1,
      rated = row['rated'] == 1,
      score = (row['score'] as num?)?.toDouble(),
      previousScore = (row['previous_score'] as num?)?.toDouble(),
      tracking = row['status'] == null ? null : DiaryEvent.read(row),
      note = row['note'] ?? '';

  final String id, note;
  final int changed;
  final bool added, rated;
  final double? score, previousScore;
  final DiaryEvent? tracking;
  DateTime get time => DateTime.fromMicrosecondsSinceEpoch(changed);

  bool get progressOnly =>
      !added &&
      !rated &&
      note.isEmpty &&
      tracking != null &&
      tracking!.previousStatus == tracking!.tracking.status;
}

// Filter against the same active entries as the library, including aliases.
// SQLite's built-in lower() only handles ASCII on Windows.
class DiarySearch {
  DiarySearch(
    Iterable<Entry> items, {
    String query = '',
    this.category,
    this.kind = TimelineKind.all,
    this.notesOnly = false,
    this.start,
    this.end,
  }) : query = searchKey(query) {
    if (category == null && this.query.isEmpty) return;
    for (final item in items) {
      if (category != null && item.category != category) continue;
      if (category != null) eligible.add(item.id);
      if (this.query.isNotEmpty &&
          (searchKey(item.title).contains(this.query) ||
              searchKey(item.alternateTitles).contains(this.query))) {
        titles.add(item.id);
      }
    }
  }
  final String query;
  final int? category;
  final TimelineKind kind;
  final bool notesOnly;
  final DateTime? start, end;
  final eligible = <String>{}, titles = <String>{};

  List<TimelineEvent> page(
    Library library, {
    TimelineEvent? before,
    int limit = 60,
  }) {
    if (category != null && eligible.isEmpty) return [];
    final result = <TimelineEvent>[];
    final filtered = category != null || query.isNotEmpty;
    final batch = filtered && limit < 256 ? 256 : limit;
    while (result.length < limit) {
      final events = library.timeline(
        before: before,
        limit: batch,
        kind: kind,
        start: start,
        end: end,
        candidates: category != null && eligible.length <= 200
            ? eligible
            : null,
        matchingTitles:
            query.isNotEmpty && titles.isNotEmpty && titles.length <= 100
            ? titles
            : null,
        notesOnly: notesOnly || (query.isNotEmpty && titles.isEmpty),
      );
      for (final event in events) {
        if (category != null && !eligible.contains(event.id)) continue;
        if (query.isNotEmpty &&
            !titles.contains(event.id) &&
            !searchKey(event.note).contains(query)) {
          continue;
        }
        result.add(event);
        if (result.length == limit) break;
      }
      if (events.length < batch) break;
      before = events.last;
    }
    return result;
  }
}

extension Timeline on Library {
  Map<int, String> eventNotes(String id) => {
    for (final row in db.select(
      'SELECT changed,note FROM diary_notes WHERE entry_id=?',
      [id],
    ))
      row['changed'] as int: row['note'] as String,
  };

  // A single save can create an entry, rate it and update tracking together.
  // UNION groups these by entry and timestamp before we page through the keys.
  List<TimelineEvent> timeline({
    int limit = 60,
    TimelineEvent? before,
    bool notesOnly = false,
    TimelineKind kind = TimelineKind.all,
    Set<String>? candidates,
    Set<String>? matchingTitles,
    String? entryId,
    DateTime? start,
    DateTime? end,
  }) {
    final params = <Object>[];
    String source(
      String table,
      String date,
      String id, [
      String condition = '',
    ]) {
      final cursor = before == null ? '' : 'AND (s.$date,s.$id) < (?,?)';
      if (before != null) params.addAll([before.changed, before.id]);
      if (entryId != null) params.add(entryId);
      if (start != null) params.add(start.microsecondsSinceEpoch);
      if (end != null) params.add(end.microsecondsSinceEpoch);
      // Narrow sparse searches before hydrating events. Keep well below
      // the SQLite parameter limit even when the query uses all three sources.
      String ids(Set<String> values) {
        params.addAll(values);
        return 's.$id IN (${List.filled(values.length, '?').join(',')})';
      }

      final hasNote =
          'EXISTS(SELECT 1 FROM diary_notes n WHERE n.entry_id=s.$id AND n.changed=s.$date)';
      final scope = [
        if (candidates != null) 'AND ${ids(candidates)}',
        if (notesOnly && table != 'diary_notes')
          'AND $hasNote'
        else if (!notesOnly && matchingTitles != null)
          'AND (${ids(matchingTitles)} OR $hasNote)',
      ].join(' ');
      params.add(limit);
      // Bound the union even for a library with many years of history.
      return '''SELECT * FROM (
        SELECT DISTINCT s.$date AS changed,s.$id AS entry_id FROM $table s
        ${table == 'entries' ? '' : 'JOIN entries e ON e.id=s.$id'}
        WHERE ${table == 'entries' ? 's' : 'e'}.deleted=0 $cursor
        ${entryId == null ? '' : 'AND s.$id=?'}
        ${start == null ? '' : 'AND s.$date>=?'}
        ${end == null ? '' : 'AND s.$date<?'}
        $condition
        $scope
        ORDER BY s.$date DESC,s.$id DESC LIMIT ?
      )''';
    }

    final keys = [
      if (notesOnly && kind == TimelineKind.all)
        source('diary_notes', 'changed', 'entry_id')
      else ...[
        if (kind == TimelineKind.all || kind == TimelineKind.added)
          source('entries', 'created', 'id'),
        if (kind == TimelineKind.all || kind == TimelineKind.rated)
          source('history', 'changed', 'id'),
        if (kind != TimelineKind.added && kind != TimelineKind.rated)
          source('entry_diary', 'changed', 'entry_id', switch (kind) {
            TimelineKind.status => 'AND s.previous_status<>s.status',
            TimelineKind.completed => 'AND s.status=2 AND s.previous_status<>2',
            TimelineKind.progress =>
              '''AND (s.previous_status=s.status OR EXISTS(
              SELECT 1 FROM entry_activity a WHERE a.entry_id=s.entry_id
              AND a.changed=s.changed AND a.kind='progress'))''',
            _ => '',
          }),
      ],
    ].join(' UNION ');
    return db
        .select(
          '''
      WITH events AS ($keys), page AS (
        SELECT k.*,e.created,n.note FROM events k
        JOIN entries e ON e.id=k.entry_id AND e.deleted=0
        LEFT JOIN diary_notes n
          ON n.entry_id=k.entry_id AND n.changed=k.changed
        ORDER BY k.changed DESC,k.entry_id DESC LIMIT ?
      )
      SELECT p.*,p.created=p.changed AS added,h.id IS NOT NULL AS rated,h.score,
        CASE WHEN h.id IS NOT NULL THEN (
          SELECT score FROM history WHERE id=p.entry_id AND changed<p.changed
          ORDER BY changed DESC,rowid DESC LIMIT 1
        ) END AS previous_score,
        d.category,d.previous_status,d.status,d.season,d.progress,d.total,
        EXISTS(SELECT 1 FROM letterboxd_views v WHERE v.entry_id=p.entry_id
          AND v.changed=p.changed) AS imported
      FROM page p
      LEFT JOIN history h ON h.rowid=(
        SELECT rowid FROM history WHERE id=p.entry_id AND changed=p.changed
        ORDER BY rowid DESC LIMIT 1)
      LEFT JOIN entry_diary d ON d.rowid=(
        SELECT rowid FROM entry_diary WHERE entry_id=p.entry_id AND changed=p.changed
        ORDER BY rowid DESC LIMIT 1)
      ORDER BY p.changed DESC,p.entry_id DESC
    ''',
          [...params, limit],
        )
        .map(TimelineEvent.read)
        .toList();
  }

  bool saveEventNote(TimelineEvent event, String text) {
    final note = text.trim();
    if (note.runes.length > 500) throw ArgumentError.value(text, 'text');
    final key = [event.id, event.changed];
    db.execute('BEGIN IMMEDIATE');
    try {
      final target = db.select('''
        SELECT coalesce(n.note,'') AS note FROM entries e
        LEFT JOIN diary_notes n ON n.entry_id=e.id AND n.changed=?2
        WHERE e.id=?1 AND e.deleted=0 AND (
          e.created=?2 OR EXISTS(SELECT 1 FROM history WHERE id=?1 AND changed=?2)
          OR EXISTS(SELECT 1 FROM entry_diary WHERE entry_id=?1 AND changed=?2))
      ''', key).firstOrNull;
      if (target == null || target['note'] != event.note) {
        db.execute('ROLLBACK');
        return false;
      }
      if (note.isEmpty) {
        db.execute(
          'DELETE FROM diary_notes WHERE entry_id=? AND changed=?',
          key,
        );
      } else {
        db.execute(
          'INSERT OR REPLACE INTO diary_notes(entry_id,changed,note) VALUES(?,?,?)',
          [...key, note],
        );
      }
      db.execute('COMMIT');
      return true;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }
}
