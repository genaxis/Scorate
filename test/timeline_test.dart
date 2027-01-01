import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_management.dart';
import 'package:scorate/main.dart';
import 'package:scorate/entry_details.dart';
import 'package:scorate/run_history.dart';
import 'package:scorate/rankings_store.dart';
import 'package:scorate/timeline.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library library;
  setUp(() => library = Library(sqlite3.openInMemory()));
  tearDown(() => library.db.dispose());

  test(
    'Timeline groups saves and distinguishes a cleared rating from no change',
    () {
      final item = Entry(
        title: 'Сериал',
        status: 1,
        category: 1,
        score: 8,
        progress: 1,
      );
      library.save(item);
      final added = library.timeline().single;
      expect(added.added, isTrue);
      expect(added.score, 8);
      expect(added.tracking!.tracking.progress, 1);
      expect(library.setScore(item.id, 8, 9), isTrue);
      expect(library.setScore(item.id, 9, null), isTrue);
      final events = library.timeline();
      expect(events, hasLength(3));
      expect(events.first.rated, isTrue);
      expect(events.first.score, isNull);
      expect(events.first.previousScore, 9);
      expect(events[1].previousScore, 8);
      expect(library.saveEventNote(events[1], ' Финал '), isTrue);
      expect(library.saveEventNote(events[1], 'Устаревшая'), isFalse);
      expect(library.timeline(notesOnly: true).single.note, 'Финал');
      final deleted = library.deleteEntries([item.id]);
      expect(library.timeline(), isEmpty);
      expect(library.saveEventNote(added, 'Нельзя'), isFalse);
      library.restoreEntries(deleted);
      expect(library.timeline(notesOnly: true).single.note, 'Финал');
      library.deleteEntries([item.id]);
      purgeTrash(library, RankingsStore(library.db), DateTime(2100));
      expect(library.db.select('SELECT * FROM diary_notes'), isEmpty);
    },
  );

  test('Undo deletes only its event note and prevents resurrecting it', () {
    final item = Entry(title: 'Книга', category: 9);
    library.save(item);
    library.saveEventNote(library.timeline().single, 'Начать летом');
    final change = library.setTracking(library.find(item.id)!, (
      status: 1,
      season: 0,
      progress: 15,
      total: 240,
    ))!;
    final event = library.timeline().first;
    library.saveEventNote(event, 'Первая глава');
    expect(library.undoTracking(change), isTrue);
    expect(library.timeline().single.note, 'Начать летом');
    expect(library.saveEventNote(event, 'Ошибка'), isFalse);
    expect(library.db.select('SELECT * FROM diary_notes'), hasLength(1));
  });

  test('Pagination keeps simultaneous events on distinct entries', () {
    for (final id in ['a', 'b', 'c']) {
      library.save(Entry(id: id, title: id));
    }
    library.db.execute('UPDATE entries SET created=123');
    final page = library.timeline(limit: 2);
    expect(page.map((e) => e.id), ['c', 'b']);
    expect(library.timeline(before: page.last).single.id, 'a');
  });

  test(
    'Diary search scans past a full batch, matches aliases and respects dates and trash',
    () {
      final book = Entry(title: 'Лёд', alternateTitles: 'Ice', category: 9);
      final film = Entry(title: 'Вечер', category: 0);
      library.save(book);
      library.save(film);
      final start = DateTime(2025, 6);
      final end = DateTime(2025, 9);
      void rating(String id, int changed, String note) {
        library.db.execute(
          'INSERT INTO history(id,changed,score) VALUES(?,?,8)',
          [id, changed],
        );
        library.db.execute('INSERT INTO diary_notes VALUES(?,?,?)', [
          id,
          changed,
          note,
        ]);
      }

      rating(book.id, start.microsecondsSinceEpoch - 1, 'Тёплый май');
      rating(book.id, start.microsecondsSinceEpoch, 'Тёплый июнь');
      rating(book.id, start.microsecondsSinceEpoch + 1, 'Тёплый вечер');
      for (var i = 2; i < 305; i++) {
        rating(book.id, start.microsecondsSinceEpoch + i, 'Без совпадений');
      }
      rating(film.id, end.microsecondsSinceEpoch - 1, 'Тёплый август');
      rating(book.id, end.microsecondsSinceEpoch, 'Тёплый сентябрь');
      final items = library.all();
      final search = DiarySearch(
        items,
        query: '  ТЕПЛЫЙ ',
        notesOnly: true,
        category: 9,
        start: start,
        end: end,
        kind: TimelineKind.rated,
      );
      final first = search.page(library, limit: 1).single;
      expect(first.note, 'Тёплый вечер');
      expect(search.page(library, before: first).single.note, 'Тёплый июнь');
      for (final title in ['лед', 'ICE']) {
        expect(
          DiarySearch(
            items,
            query: title,
            category: 9,
            kind: TimelineKind.added,
          ).page(library).single.id,
          book.id,
        );
      }
      expect(
        DiarySearch(
          items,
          query: 'вечер',
          start: start,
          end: end,
        ).page(library).map((e) => e.id),
        [film.id, book.id],
      );
      library.setDeleted(book.id, true);
      expect(search.page(library), isEmpty);
    },
  );

  test(
    'Combined completions match each applicable type with the same note',
    () {
      final item = Entry(title: 'Финал', category: 1, total: 8, status: 1);
      library.save(item);
      library.complete(library.find(item.id)!, (
        day: DateTime.now(),
        score: 9,
        note: 'Развязка',
      ));
      for (final kind in TimelineKind.values) {
        final matches = DiarySearch(
          library.all(),
          category: 1,
          kind: kind,
          notesOnly: true,
          query: 'финал',
        ).page(library);
        if (kind == TimelineKind.added) {
          expect(matches, isEmpty);
        } else {
          expect(matches.single.note, 'Развязка', reason: kind.name);
          expect(matches.single.progressOnly, isFalse);
        }
      }
    },
  );

  testWidgets(
    'Diary groups progress by title and day without hiding notes or ratings',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final item = Entry(title: 'Город', category: 1, status: 1);
      library.save(item);
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day - 1);
      for (var i = 1; i <= 5; i++) {
        final time = day.add(Duration(hours: i)).microsecondsSinceEpoch;
        library.db.execute('INSERT INTO entry_diary VALUES(?,?,?,?,?,?,?,?)', [
          item.id,
          time,
          1,
          1,
          1,
          2,
          i,
          8,
        ]);
        if (i == 2) {
          library.db.execute('INSERT INTO diary_notes VALUES(?,?,?)', [
            item.id,
            time,
            'Поворот сюжета',
          ]);
        }
        if (i == 3) {
          library.db.execute(
            'INSERT INTO history(id,changed,score) VALUES(?,?,8)',
            [item.id, time],
          );
        }
      }
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('navigation-7')));
      expect(find.text('Поворот сюжета'), findsOneWidget);
      expect(find.textContaining('Оценка: 8.0'), findsOneWidget);
      expect(find.textContaining('5/8 серий'), findsNothing);
      await tap(find.textContaining('Раскрыть'));
      expect(find.textContaining('5/8 серий'), findsOneWidget);
      await tap(find.textContaining('Свернуть'));
      await tester.enterText(
        find.byKey(const ValueKey('diary-search')),
        'ПОВОРОТ',
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('Поворот сюжета'), findsOneWidget);
      expect(find.textContaining('Раскрыть'), findsNothing);
      await tap(find.text('Все события'));
      await tap(find.text('Завершения').last);
      expect(find.text('По этим условиям событий нет.'), findsOneWidget);
      await tap(find.text('Сбросить'));
      expect(find.textContaining('Раскрыть'), findsOneWidget);
    },
  );

  testWidgets(
    'Narrow diary combines categories, notes and inclusive local dates',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final note = 'Впечатление\n${'Длинная заметка. ' * 20}Финал';
      for (final (title, category, date) in [
        ('В июне', 9, DateTime(2024, 6)),
        ('В августе', 9, DateTime(2024, 8, 31, 23, 59, 59)),
        ('Кино', 0, DateTime(2024, 7)),
        ('Осень', 9, DateTime(2024, 9)),
      ]) {
        final item = Entry(title: title, category: category);
        library.save(item);
        library.db.execute('UPDATE entries SET created=? WHERE id=?', [
          date.microsecondsSinceEpoch,
          item.id,
        ]);
        library.saveEventNote(
          library.timeline(entryId: item.id).single,
          title == 'В августе' ? note : 'Лето',
        );
      }
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('navigation-7')));
      await tap(find.text('Только с заметками'));
      await tap(find.byTooltip('Фильтры'));
      await tap(find.text('Все категории'));
      await tap(find.text('Книги').last);
      await tap(find.byKey(const ValueKey('diary-period')));
      Navigator.pop(
        tester.element(find.byType(DateRangePickerDialog)),
        DateTimeRange(start: DateTime(2024, 6), end: DateTime(2024, 8, 31)),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Снять период'), findsOneWidget);
      await tap(find.text('Готово'));
      expect(find.text('Осень'), findsNothing);
      expect(find.text('Кино'), findsNothing);
      expect(tester.widget<Text>(find.text(note)).maxLines, isNull);
      await tester.drag(find.byType(ListView), const Offset(0, -1100));
      await tester.pumpAndSettle();
      expect(find.text('В июне'), findsOneWidget);
    },
  );

  testWidgets('Diary notes can be added, filtered, edited and removed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    library.save(Entry(title: 'Дюна', score: 9, status: 2));
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Добавить заметку'));
    await tester.enterText(find.byType(TextFormField), 'Первое чтение');
    await tap(find.text('Сохранить'));
    await tap(find.text('Только с заметками'));
    expect(find.text('Первое чтение'), findsOneWidget);
    await tap(find.byTooltip('Изменить заметку'));
    await tester.enterText(find.byType(TextFormField), 'Второе чтение');
    await tap(find.text('Сохранить'));
    expect(library.timeline().single.note, 'Второе чтение');
    await tap(find.text('Дюна'));
    expect(find.text('Запись библиотеки'), findsOneWidget);
    for (final section in [RunHistory, RatingHistory]) {
      expect(
        find.descendant(
          of: find.byType(section),
          matching: find.text('Второе чтение'),
        ),
        findsOneWidget,
      );
    }
    await tap(find.byType(BackButton));
    await tap(find.byTooltip('Изменить заметку'));
    await tap(find.text('Удалить заметку'));
    expect(find.text('Заметок пока нет'), findsOneWidget);
  });
}
