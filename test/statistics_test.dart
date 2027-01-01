import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/timeline.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library db;
  setUp(() => db = Library(sqlite3.openInMemory()));
  tearDown(() => db.db.dispose());

  test(
    'Diary filters all event sources before paging and keeps previous ratings',
    () {
      final item = Entry(title: 'История', score: 5);
      db.save(item);
      final added = db.timeline().single;
      db.setScore(item.id, 5, 7);
      final first = db.timeline().first;
      db.saveEventNote(first, 'Начало');
      db.setTracking(db.find(item.id)!, (
        status: 1,
        season: 0,
        progress: 1,
        total: 2,
      ));
      final second = db.timeline().first;
      db.setScore(item.id, 7, 9);
      final end = db.timeline().first;
      db.saveEventNote(end, 'За границей');
      final page = db.timeline(start: first.time, end: end.time, limit: 1);
      expect(page.single.changed, second.changed);
      final previous = db.timeline(
        start: first.time,
        end: end.time,
        before: page.single,
        limit: 1,
      );
      expect(previous.single.previousScore, 5);
      expect(previous.single.changed, first.changed);
      expect(
        db
            .timeline(start: first.time, end: end.time, notesOnly: true)
            .single
            .note,
        'Начало',
      );
      expect(
        db.timeline(start: added.time, end: first.time).single.added,
        isTrue,
      );
      expect(db.timeline(start: first.time, end: first.time), isEmpty);
    },
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('navigation-2')));
  }

  testWidgets(
    'Compare months uses exact boundaries, distinct works and last ratings; swap and drill down',
    (tester) async {
      final now = DateTime.now();
      final boundary = DateTime(now.year, now.month).microsecondsSinceEpoch;
      final prior = DateTime(now.year, now.month - 1).microsecondsSinceEpoch;
      final a = Entry(title: 'Север'),
          b = Entry(title: 'Юг'),
          removed = Entry(title: 'Удалено');
      for (final entry in [a, b, removed]) {
        db.save(entry);
      }
      db.deleteEntries([removed.id]);
      db.db.execute('UPDATE entries SET created=? WHERE id=?', [prior, a.id]);
      for (final (id, time, value) in [
        (a.id, prior - 1, 1),
        (a.id, prior, 4),
        (a.id, boundary - 1, 6),
        (a.id, boundary, 8),
        (b.id, boundary, 9),
        (removed.id, boundary, 1),
      ]) {
        db.db.execute('INSERT INTO history VALUES(?,?,?)', [id, time, value]);
      }
      for (final kind in ['progress', 'completed', 'progress', 'completed']) {
        db.db.execute('INSERT INTO entry_activity VALUES(?,?,?)', [
          a.id,
          boundary - 1,
          kind,
        ]);
      }
      await start(tester);
      await tap(tester, find.text('Сравнение'));
      Finder key(String value) => find.byKey(ValueKey(value));
      String delta(String metric) =>
          tester.widget<Text>(key('delta-$metric')).data!;
      expect(delta('average'), '+2.5');
      expect(delta('completed'), '-1');
      expect(delta('progress'), '-2');
      expect(delta('added'), '0');
      expect(delta('all'), '+1');
      await tap(tester, key('compare-average-0'));
      expect(find.text('6.0'), findsOneWidget);
      expect(find.text('Юг'), findsNothing);
      await tap(tester, find.text('Север'));
      expect(find.text('Запись библиотеки'), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.byTooltip('Поменять местами'));
      expect(delta('average'), '-2.5');
      await tap(tester, key('compare-progress-1'));
      expect(find.textContaining('Обновлений прогресса: 2'), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      await tap(tester, key('period-1'));
      await tap(tester, find.byTooltip('Предыдущий год'));
      await tap(tester, find.byType(ListTile).first);
      expect(delta('average'), '—');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Compare years selects non-adjacent years and handles missing data and zero ratings',
    (tester) async {
      final year = DateTime.now().year;
      final entry = Entry(title: 'История');
      db.save(entry);
      db.db.execute('INSERT INTO history VALUES(?,?,?)', [
        entry.id,
        DateTime(year - 3, 12, 31, 23, 59).microsecondsSinceEpoch,
        0,
      ]);
      await start(tester);
      await tap(tester, find.text('Сравнение'));
      await tap(tester, find.text('Год'));
      Future<void> pick(int index, int value) async {
        await tap(tester, find.byKey(ValueKey('period-$index')));
        await tap(
          tester,
          find.descendant(
            of: find.byType(YearPicker),
            matching: find.text('$value'),
          ),
        );
      }

      await pick(0, year - 3);
      await tap(tester, find.byKey(const ValueKey('compare-average-0')));
      expect(find.text('0.0'), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      await pick(1, year - 2);
      await pick(0, year - 1);
      expect(
        find.textContaining('За оба периода нет действий'),
        findsOneWidget,
      );
      await tap(tester, find.text('Месяц'));
      expect(find.text('Всего произведений'), findsOneWidget);
    },
  );

  testWidgets(
    'Recap uses historic events and collects distinct works, diary stays in period',
    (tester) async {
      final series = Entry(title: 'Снова в процессе', category: 1, score: 8);
      db.save(series);
      db.setTracking(db.find(series.id)!, (
        status: 2,
        season: 1,
        progress: 8,
        total: 8,
      ));
      db.setTracking(db.find(series.id)!, (
        status: 5,
        season: 1,
        progress: 1,
        total: 8,
      ));
      db.setScore(series.id, 8, 9);
      db.setScore(series.id, 9, null);
      db.save(Entry(title: 'За прошлый год'));
      db.db.execute('UPDATE entries SET created=? WHERE id!=?', [
        DateTime(DateTime.now().year - 1).microsecondsSinceEpoch,
        series.id,
      ]);
      db.save(Entry(title: 'Другая запись'));
      await start(tester);
      Future<void> click(String text) => tap(tester, find.text(text));
      Future<void> back() => tap(tester, find.byType(BackButton));
      await click('Итоги');
      await click('Завершено');
      expect(find.text(series.title), findsOneWidget);
      expect(find.text('Другая запись'), findsNothing);
      await click(series.title);
      expect(find.text('Запись библиотеки'), findsOneWidget);
      await back();
      await back();
      await click('Оценено');
      expect(find.text('9.0'), findsOneWidget);
      await back();
      await click('Обновлений прогресса');
      expect(find.textContaining('Обновлений прогресса: 2'), findsOneWidget);
      await click('Добавить в подборку');
      await tester.enterText(find.byType(TextFormField).first, 'За месяц');
      await tester.pumpAndSettle();
      await click('Сохранить');
      final store = CollectionStore(db.db);
      expect(store.members(store.all().single.id), [series.id]);
      await click('Открыть дневник');
      expect(find.text('Другая запись'), findsOneWidget);
      expect(find.text('За прошлый год'), findsNothing);
      await back();
      await back();
      await click('Все за период');
      expect(find.textContaining('Произведений: 2'), findsOneWidget);
      expect(find.text(series.title), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Library chart, daily activity and annual chart open their corresponding entries',
    (tester) async {
      db.save(Entry(title: 'С оценкой', category: 9, score: 8));
      db.save(Entry(title: 'Без оценки'));
      await start(tester);
      await tap(tester, find.text('Оценено'));
      expect(find.text('С оценкой'), findsOneWidget);
      expect(find.text('Без оценки'), findsNothing);
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.text('Активность'));
      final now = DateTime.now();
      await tap(tester, find.widgetWithText(OutlinedButton, '${now.day}'));
      await tap(tester, find.text('Произведения за день'));
      expect(find.textContaining('Произведений: 2'), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.text('Год'));
      final dates = MaterialLocalizations.of(tester.element(find.text('Год')));
      await tap(tester, find.text(dates.formatMonthYear(now)));
      expect(find.textContaining('Мои итоги'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
