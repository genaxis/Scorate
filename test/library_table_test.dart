import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/entry_panel.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/library_table.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  testWidgets(
    'Clicking the star edits and clears the table rating without opening the panel',
    (tester) async {
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final item = Entry(title: 'Оценка в таблице');
      db.save(item);
      Preferences(db).set('view', 'table');
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      final cell = find.byKey(ValueKey('table-rating-${item.id}'));
      for (final value in ['9,5', '']) {
        await tester.tap(cell);
        await tester.pumpAndSettle();
        expect(find.byType(EntryPanel), findsNothing);
        final field = find.descendant(
          of: cell,
          matching: find.byType(TextField),
        );
        await tester.enterText(field, value);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(db.find(item.id)!.score, value.isEmpty ? null : 9.5);
      }
    },
  );

  test('All table sorts round-trip through saved filters', () {
    final first = Entry(
      title: 'A',
      progress: 10,
      year: '2010',
      status: 1,
      updated: 1,
      score: 3,
    );
    final last = Entry(
      title: 'B',
      progress: 20,
      year: '2021',
      status: 2,
      updated: 2,
      score: 8,
    );
    for (final sort in LibrarySort.values) {
      final preset = FilterPreset.read(FilterPreset(sort: sort.index).data);
      final descending =
          sort == LibrarySort.recent || sort.name.endsWith('Down');
      expect(
        preset.apply([last, first]).first,
        descending ? last : first,
        reason: sort.name,
      );
    }
  });

  testWidgets(
    'Pinned titles follow vertical scroll and widths survive view changes',
    (tester) async {
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      tester.view.physicalSize = const Size(860, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (var i = 0; i < 80; i++) {
        db.save(Entry(title: 'Строка $i'));
      }
      Preferences(db).set('view', 'table');
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Finder keyed(String name) => find.byKey(ValueKey(name));
      final title = keyed('sort-title');
      final grip = keyed('resize-title');
      final score = keyed('sort-score');
      final first = find.textContaining('Строка ').first;
      final start = tester.getTopLeft(first);
      final initial = tester.getCenter(grip).dx;
      await tester.drag(grip, const Offset(85, 0));
      await tester.pumpAndSettle();
      final resized = tester.getCenter(grip).dx;
      expect(resized, greaterThan(initial));
      expect(Preferences(db).values['tableWidth_title'], isNotNull);
      final position = tester.getTopLeft(title);
      final x = tester.getTopLeft(score).dx;
      await tester.drag(first, const Offset(-320, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(first), start);
      expect(tester.getTopLeft(title), position);
      expect(tester.getTopLeft(score).dx, lessThan(x));
      expect(keyed('sort-activity').hitTestable(), findsOneWidget);
      tester.view.physicalSize = const Size(1600, 800);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(score).dx - tester.getTopLeft(title).dx,
        closeTo(x - position.dx, 0.1),
      );
      tester.view.physicalSize = const Size(860, 800);
      await tester.pumpAndSettle();
      await tester.drag(first, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(title), position);
      expect(tester.getTopLeft(first).dx, start.dx);
      for (final mode in ['Список', 'Таблица']) {
        await tester.tap(find.byTooltip(mode));
        await tester.pumpAndSettle();
      }
      expect(tester.getCenter(grip).dx, resized);
      await tester.tap(find.byTooltip('Настроить колонки'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сбросить ширину'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(grip).dx, initial);
      await tester.enterText(find.byType(TextField), 'xxx');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Строка');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Запись библиотеки'), findsNothing);
    },
  );

  testWidgets('Arrow keys select rows and Enter opens their panel', (
    tester,
  ) async {
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (var i = 0; i < 40; i++) {
      db.save(Entry(title: 'Строка $i'));
    }
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Таблица'));
    await tester.pumpAndSettle();
    final items = tester.widget<LibraryTable>(find.byType(LibraryTable)).items;
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
    }

    for (var i = 0; i < 15; i++) {
      await key(LogicalKeyboardKey.arrowDown);
    }
    expect(find.byType(EntryPanel), findsNothing);
    expect(find.text(items[14].title).hitTestable(), findsOneWidget);
    await key(LogicalKeyboardKey.enter);
    expect(
      tester.widget<EntryPanel>(find.byType(EntryPanel)).item.id,
      items[14].id,
    );
    await key(LogicalKeyboardKey.escape);
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.numpadEnter);
    expect(
      tester.widget<EntryPanel>(find.byType(EntryPanel)).item.id,
      items[13].id,
    );
  });

  testWidgets('Table sorts, saves columns, selects ranges and opens entries', (
    tester,
  ) async {
    final library = Library(sqlite3.openInMemory());
    addTearDown(library.db.dispose);
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    library.save(Entry(title: 'Первый', score: 1, year: '2000'));
    library.save(Entry(title: 'Второй', score: 5));
    library.save(Entry(title: 'Третий', score: 9));
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Таблица'));
    expect(Preferences(library).libraryView, 'table');
    final score = find.byKey(const ValueKey('sort-score'));
    final first = find.text('Первый');
    final last = find.text('Третий');
    await tap(score);
    expect(tester.getTopLeft(last).dy, lessThan(tester.getTopLeft(first).dy));
    await tap(score);
    expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(last).dy));
    await tap(find.byTooltip('Настроить колонки'));
    await tap(find.widgetWithText(MenuItemButton, 'Год'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('2000'), findsNothing);
    expect(Preferences(library).values['table_year'], 'false');
    await tap(find.text('Редактирование'));
    await tap(first);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tap(last);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('Выбрано: 3'), findsOneWidget);
    await tap(find.text('Список'));
    expect(find.text('Выбрано: 3'), findsOneWidget);
    await tap(find.text('Таблица'));
    await tap(find.text('Просмотр'));
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.byType(LibraryTable), findsOneWidget);
    await tap(first);
    expect(find.text('Запись библиотеки'), findsOneWidget);
  });
}
