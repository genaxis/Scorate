import 'package:scorate/batch.dart';
import 'package:scorate/library.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:flutter_test/flutter_test.dart';
import 'package:scorate/catalog.dart';

void main() {
  for (final request in [
    (0, 'Inception'),
    (0, 'Дюна'),
    (7, 'Hades'),
    (15, 'Queen'),
    (9, 'Dune'),
    (1, 'Dark'),
  ]) {
    test('Live metadata ${request.$2}', () async {
      final results = await lookup(request.$2, request.$1, 'ru');
      expect(results, isNotEmpty);
      final h = await enrich(results.first, 'ru');
      expect(h.poster, isNotEmpty);
      expect(h.year, isNotEmpty);
      expect(h.genres, isNotEmpty);
      if (request.$1 == 0 || request.$1 == 1) {
        expect(h.title, matches(RegExp('[А-Яа-яЁё]')));
        expect(h.description, matches(RegExp('[А-Яа-яЁё]')));
        expect(h.genres, matches(RegExp('[А-Яа-яЁё]')));
      }
      expect(await downloadCover(h.poster), isNotNull);
    }, skip: !const bool.fromEnvironment('LIVE'));
  }
  test(
    'Live batch uses a saved ID and an exact title, persists Russian data',
    () async {
      configureStorage();
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      db.save(
        Entry(
          title: 'Interstellar',
          source: 'Cinemeta · tt0816692',
          notes: 'test',
        ),
      );
      db.save(Entry(title: 'Dune', year: '2021', score: 8));
      final job = BatchRun(
        db,
        db.all(),
        {'title', 'genres', 'description'},
        false,
        'ru',
      );
      await job.run(() {});
      expect(job.updated, 2, reason: job.report.toString());
      expect(
        db.all().map((e) => e.title),
        containsAll(['Интерстеллар', 'Дюна']),
      );
      expect(
        db.all().every((e) => e.description.isNotEmpty && e.genres.isNotEmpty),
        isTrue,
      );
    },
    skip: !const bool.fromEnvironment('LIVE'),
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
