import 'library.dart';

class EntryRun {
  const EntryRun(
    this.number,
    this.start,
    this.finish,
    this.status,
    this.score,
    this.note,
  );
  final int number, status;
  final DateTime? start, finish;
  final double? score;
  final String? note;
}

// Use save order for status transitions: a backdated completion can sort
// before the start that it closes. Keep the diary itself in calendar order.
List<EntryRun> entryRuns(
  List<DiaryEvent> saved,
  Map<int, double?> ratings,
  Map<int, String> notes,
) {
  final runs = <EntryRun>[];
  // A later repeat may be logged with a date inside an earlier run.
  // Its completion values belong exclusively to that repeat.
  final finishes = {
    for (final e in saved)
      if (e.tracking.status == 2 && e.previousStatus != 2)
        e.time.microsecondsSinceEpoch,
  };
  final ratingTimes =
      ratings.keys.where((time) => !finishes.contains(time)).toList()..sort();
  final noteTimes =
      notes.keys.where((time) => !finishes.contains(time)).toList()..sort();
  DateTime? start;
  int? status;
  var number = 0;
  void record(DateTime? finish) {
    final end = finish?.microsecondsSinceEpoch;
    final from = start?.microsecondsSinceEpoch;
    final hasStart = from != null && (end == null || from <= end);
    // A missing start only supports an exact match at completion.
    final lower = hasStart ? from : end!;
    int? latest(List<int> times) {
      var left = 0, right = times.length;
      while (left < right) {
        final mid = (left + right) ~/ 2;
        if (end == null || times[mid] <= end) {
          left = mid + 1;
        } else {
          right = mid;
        }
      }
      return left > 0 && times[left - 1] >= lower ? times[left - 1] : null;
    }

    runs.add(
      EntryRun(
        number,
        hasStart ? start : null,
        finish,
        status!,
        ratings[ratings.containsKey(end) ? end : latest(ratingTimes)],
        notes[notes.containsKey(end) ? end : latest(noteTimes)],
      ),
    );
  }

  final imported = <EntryRun>[];
  for (final event in saved) {
    // Historical viewings are independent of any currently open run.
    if (event.imported) {
      final time = event.time.microsecondsSinceEpoch;
      imported.add(
        EntryRun(
          event.previousStatus == 5 ? 1 : 0,
          null,
          event.time,
          2,
          ratings[time],
          notes[time],
        ),
      );
      continue;
    }
    status = event.tracking.status;
    if (status == event.previousStatus) continue;
    if (status == 0) {
      start = null;
    } else if (status == 1 || status == 5) {
      // Pausing, resuming, or changing seasons does not start another run.
      if (status == 5 && number == 0) {
        number = 1;
        if (event.previousStatus == 1) start = event.time;
      }
      start ??= event.time;
    } else if (status == 2) {
      if (event.previousStatus == 5 && number == 0) number = 1;
      record(event.time);
      number++;
      start = null;
    }
  }
  if (start != null) record(null);
  if (imported.isEmpty) return runs;
  imported.sort((a, b) => a.finish!.compareTo(b.finish!));
  final merged = <EntryRun>[];
  var next = 0;
  void append(EntryRun run) {
    final index = merged.isEmpty ? run.number : merged.last.number + 1;
    merged.add(
      EntryRun(index, run.start, run.finish, run.status, run.score, run.note),
    );
  }

  for (final run in runs) {
    while (next < imported.length &&
        (run.finish == null || imported[next].finish!.isBefore(run.finish!))) {
      append(imported[next++]);
    }
    append(run);
  }
  while (next < imported.length) {
    append(imported[next++]);
  }
  return merged;
}
