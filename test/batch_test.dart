import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/batch.dart';
import 'package:scorate/catalog.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library db;
  setUp(() => db = Library(sqlite3.openInMemory()));
  tearDown(() => db.db.dispose());
  const hit = Hit(
    'Новое',
    0,
    '2021',
    'Автор',
    genres: 'Драма',
    description: 'Текст',
    poster: 'https://example.com/image',
  );
  Future<List<Hit>> found(Entry e, String lang) async => [hit];
  Future<Hit> details(Hit h, String lang) async => h;
  test(
    'Only missing selected fields, no ratings or personal changes',
    () async {
      db.save(
        Entry(
          title: 'Мой фильм',
          score: 9,
          notes: 'Отзыв',
          genres: 'История',
          tags: 'тег',
          favorite: true,
          progress: 3,
          criteria: {
            'A': [5, 1],
          },
        ),
        image: Uint8List.fromList([7]),
      );
      final old = db.all().single;
      final job = BatchRun(
        db,
        [old],
        {'genres', 'description', 'cover'},
        true,
        'ru',
        search: found,
        details: details,
        cover: (_) async => throw StateError('Should not fetch'),
      );
      await job.run(() {});
      expect(job.updated, 1);
      expect(db.all().single.fields, {...old.fields, 'description': 'Текст'});
      expect(db.cover(old.id), [7]);
      expect(db.history(old.id).length, 1);
    },
  );
  test(
    'Replace selected fields only, skip ambiguous and failed, keep going',
    () async {
      for (final name in ['A', 'B', 'C', 'D', 'E']) {
        db.save(Entry(title: name, year: '2021', genres: 'Old'));
      }
      final job = BatchRun(
        db,
        db.all(),
        {'genres', 'cover'},
        false,
        'ru',
        delay: Duration.zero,
        search: (e, l) async => switch (e.title) {
          'A' => [hit, hit],
          'B' => throw const HttpException('offline'),
          'C' => [],
          'D' => [const Hit('D', 0, '2020', '')],
          _ => [hit],
        },
        details: details,
        cover: (_) async => Uint8List.fromList([2]),
      );
      await job.run(() {});
      expect(job.done, 5);
      expect(job.updated, 1);
      expect(
        job.report,
        containsAll([
          ('A', Outcome.ambiguous),
          ('B', Outcome.failed),
          ('C', Outcome.missing),
          ('D', Outcome.missing),
          ('E', Outcome.updated),
        ]),
      );
      final e = db.all().firstWhere((e) => e.title == 'E');
      expect(e.genres, 'Драма');
      expect(e.description, '');
      expect(db.cover(e.id), [2]);
    },
  );
  test(
    'Cancellation prevents in-flight save and concurrent changes are preserved',
    () async {
      db.save(Entry(title: 'One'));
      db.save(Entry(title: 'Two'));
      final entries = db.all();
      late BatchRun job;
      job = BatchRun(
        db,
        entries,
        {'year'},
        true,
        'ru',
        search: found,
        details: (h, l) async {
          if (job.done == 1) job.stopped = true;
          return h;
        },
        delay: Duration.zero,
      );
      await job.run(() {});
      expect(job.done, 1);
      expect(db.all().where((e) => e.year.isNotEmpty).length, 1);
      db.setDeleted(entries.last.id, true);
      expect(db.updateMetadata(entries.last, {'year': '2020'}, null), isFalse);
      expect(db.updateMetadata(entries.first, {'year': '2020'}, null), isFalse);
      expect(db.all().length, 1);
    },
  );
  testWidgets(
    'More is last, batch includes all categories and validates selection',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      db.save(Entry(title: 'A'));
      db.save(Entry(title: 'B', category: 1));
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(String s) async {
        await tester.tap(find.text(s).first);
        await tester.pumpAndSettle();
      }

      expect(
        tester.getCenter(find.text('Ещё')).dx,
        greaterThan(tester.getCenter(find.text('Аниме')).dx),
      );
      await tap('Сериалы');
      await tap('Редактирование');
      await tap('Выбрать все');
      await tap('Автозаполнение');
      expect(find.text('Вся библиотека · 2'), findsOneWidget);
      await tap('Снять все');
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Начать'))
            .onPressed,
        isNull,
      );
      await tap('Название');
      await tap('Начать');
      expect(find.textContaining('100%'), findsOneWidget);
      await tap('Закрыть');
    },
  );

  test(
    'Retry only a failed cover and keep unique counts for identical titles',
    () async {
      db.save(Entry(title: 'Same'));
      db.save(Entry(title: 'Same'));
      final entries = db.all();
      int calls = 0, images = 0;
      final run = BatchRun(
        db,
        entries,
        {'cover', 'description'},
        true,
        'ru',
        delay: Duration.zero,
        search: (entry, lang) async {
          calls++;
          return [hit];
        },
        details: details,
        cover: (_) async => ++images == 1 ? null : Uint8List.fromList([images]),
      );
      await run.run(() {});
      expect(run.errors.single.id, entries.first.id);
      expect(run.updated, 2);
      await run.retry(() {});
      expect(run.errors, isEmpty);
      expect(run.updated, 2);
      expect(run.done, 2);
      expect(run.passTotal, 1);
      expect(calls, 2);
      expect(db.cover(entries.first.id), [3]);
      expect(db.cover(entries.last.id), [2]);
    },
  );
  test('Manual choice survives detail failure and retry', () async {
    db.save(Entry(title: 'A', year: '1999'));
    int lookups = 0, requests = 0;
    final run = BatchRun(
      db,
      db.all(),
      {'year'},
      false,
      'ru',
      delay: Duration.zero,
      search: (e, l) async {
        lookups++;
        return [const Hit('A', 0, '2000', ''), hit];
      },
      details: (h, l) async {
        if (requests++ == 0) throw const HttpException('offline');
        return h;
      },
    );
    await run.run(() {});
    final entry = run.entries.single;
    await run.resolve(entry, run.candidates[entry.id]!.last, () {});
    expect(run.errors.length, 1);
    await run.retry(() {}, only: entry);
    expect(db.all().single.year, '2021');
    expect(lookups, 1);
    expect(run.report, [('A', Outcome.updated)]);
  });
}
