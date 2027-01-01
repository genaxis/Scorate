import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/entry_runs.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/run_history.dart';
import 'package:scorate/timeline.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library db;
  late Entry game;
  setUp(() {
    db = Library(sqlite3.openInMemory());
    game = Entry(title: 'Остров', category: 7, status: 1, total: 20);
    db.save(game);
  });
  tearDown(() => db.db.dispose());
  Entry current() => db.find(game.id)!;
  List<EntryRun> runs() => entryRuns(db.diary(game.id, saveOrder: true), {
    for (final row in db.history(game.id))
      row['changed'] as int: row['score'] as double?,
  }, db.eventNotes(game.id));
  TrackingChange finish(double? score, String note, {DateTime? day}) =>
      db.complete(current(), (
        day: day ?? DateTime.now(),
        score: score,
        note: note,
      ))!;
  TrackingChange repeat() => db.setTracking(current(), (
    status: 5,
    progress: 0,
    total: 20,
    season: 0,
  ), restart: true)!;

  test(
    'Repeated completions do not inherit ratings and undo restores the open run',
    () {
      finish(8, 'Первая концовка');
      repeat();
      final last = finish(null, 'Вторая концовка');
      expect(current().score, 8);
      expect(runs().map((r) => r.score), [8, null]);
      expect(runs().map((r) => r.note), ['Первая концовка', 'Вторая концовка']);
      expect(db.undoTracking(last), isTrue);
      expect(runs().last.finish, isNull);
      expect(runs().last.note, isNull);
      finish(0, '');
      db.saveEventNote(db.timeline().first, 'Из дневника');
      expect(runs().last.note, 'Из дневника');
      expect(runs().last.score, 0);
      expect(runs().first.score, 8);
    },
  );

  test(
    'Past dates close the right run even when the diary sorts differently',
    () {
      finish(8, 'Первая');
      repeat();
      finish(9, 'Повтор', day: DateTime(2020, 2, 29));
      final result = runs();
      expect(result.map((r) => r.number), [0, 1]);
      expect(result.last.start, isNull);
      expect(result.last.finish!.day, 29);
      expect(result.last.note, 'Повтор');
      expect(result.last.score, 9);
      expect(result.first.note, 'Первая');
    },
  );

  test('Seasons, pauses and resumed progress stay in the same run', () {
    DiaryEvent event(int day, int from, int to, int season) => DiaryEvent(
      DateTime(2025, 1, day),
      1,
      from,
      (status: to, progress: 0, total: 10, season: season),
    );
    int time(int day) => DateTime(2025, 1, day).microsecondsSinceEpoch;
    final result = entryRuns(
      [
        event(1, 0, 1, 1),
        event(2, 1, 1, 2),
        event(3, 1, 3, 2),
        event(4, 3, 1, 2),
        event(5, 1, 2, 2),
        event(6, 2, 5, 1),
        event(7, 5, 3, 1),
        event(8, 3, 5, 1),
        event(9, 5, 2, 1),
      ],
      {time(2): 6, time(3): 8, time(7): 9, time(8): null},
      {time(2): 'Глава', time(3): 'Пауза'},
    );
    expect(result.map((r) => r.start?.day), [1, 6]);
    expect(result.map((r) => r.finish?.day), [5, 9]);
    expect(result.map((r) => r.note), ['Пауза', null]);
    expect(result.map((r) => r.score), [8, null]);
    final overlap = entryRuns(
      [
        event(1, 0, 1, 1),
        event(5, 1, 2, 1),
        event(6, 2, 5, 1),
        event(4, 5, 2, 1),
      ],
      {time(4): 9},
      {time(4): 'Повтор'},
    );
    expect(overlap.map((r) => r.note), [null, 'Повтор']);
    expect(overlap.map((r) => r.score), [null, 9]);
  });

  testWidgets(
    'Details compare any pair of playthroughs on desktop and narrow windows',
    (tester) async {
      finish(7, 'Начало');
      repeat();
      finish(9, 'Другой путь');
      repeat();
      finish(8, 'Финал');
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text(game.title));
      await tap(find.text('Открыть страницу'));
      expect(find.text('История прохождений'), findsOneWidget);
      await tap(find.text('Показать все (3)'));
      expect(
        find.descendant(
          of: find.byType(RunHistory),
          matching: find.text('Первое прохождение'),
        ),
        findsOneWidget,
      );
      await tap(find.text('Сравнить впечатления'));
      expect(find.text('Изменение оценки: +1.0'), findsOneWidget);
      await tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(OutlinedButton),
            )
            .last,
      );
      await tap(find.text('Повтор 1').last);
      expect(find.text('Изменение оценки: +2.0'), findsOneWidget);
      tester.view.physicalSize = const Size(390, 720);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Другой путь'),
        ),
        findsOneWidget,
      );
      await tap(find.text('Закрыть'));
      expect(db.diary(game.id), hasLength(6));
      await tap(find.text('Начать повтор'));
      await tap(find.text('Отмена'));
      expect(current().status, 2);
      await tap(find.text('Начать повтор'));
      await tap(find.text('Применить'));
      expect(current().status, 5);
      expect(current().progress, 0);
      expect(find.text('Повтор 3'), findsOneWidget);
      await tap(find.text('Отменить'));
      expect(current().status, 2);
      expect(runs(), hasLength(3));
    },
  );
}
