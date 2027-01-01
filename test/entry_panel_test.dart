import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/entry_details.dart';
import 'package:scorate/entry_panel.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_card.dart';
import 'package:scorate/library_table.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:scorate/quick_search.dart';
import 'package:scorate/timeline.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library library;
  setUp(() => library = Library(sqlite3.openInMemory()));
  tearDown(() => library.db.dispose());

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('Aliases survive editing and match in both searches', (
    tester,
  ) async {
    final item = Entry(
      title: 'Унесённые призраками',
      category: 4,
      year: '2001',
      status: 2,
    );
    library.save(item);
    library.save(Entry(title: 'Другой фильм'));
    await start(tester);
    await tap(tester, find.text(item.title));
    await tap(tester, find.text('Редактировать'));
    final field = find.widgetWithText(TextFormField, 'Альтернативные названия');
    await tester.ensureVisible(field);
    await tester.enterText(
      field,
      'Spirited Away\n spirited away \nУнесенные призраками\n千と千尋の神隠し',
    );
    await tap(tester, find.text('Сохранить'));
    expect(library.find(item.id)!.alternateTitles, 'Spirited Away\n千と千尋の神隠し');
    await tap(tester, find.byTooltip('Закрыть панель'));
    await tester.enterText(find.byType(TextField), 'SPIRITED');
    await tester.pumpAndSettle();
    expect(find.text(item.title), findsOneWidget);
    expect(find.text('Другой фильм'), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(QuickSearch),
        matching: find.byType(TextField),
      ),
      '千尋',
    );
    await tester.pumpAndSettle();
    expect(find.text('Аниме · 2001 · Завершено'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.widget<EntryPanel>(find.byType(EntryPanel)).item.id, item.id);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(EntryPanel), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'SPIRITED',
    );
  });

  for (final mode in ['grid', 'list', 'table']) {
    testWidgets(
      '$mode panel updates the current item and keeps the library in place',
      (tester) async {
        Preferences(library).set('view', mode);
        for (var i = 0; i < 80; i++) {
          library.save(
            Entry(
              title: 'Сериал $i',
              category: 1,
              status: 1,
              progress: 1,
              total: 8,
              score: 7,
            ),
          );
        }
        await start(tester);
        final view = find.byType(CustomScrollView);
        final controller = tester.widget<CustomScrollView>(view).controller!;
        controller.jumpTo(1400);
        await tester.pumpAndSettle();
        final targets = find.textContaining('Сериал ').hitTestable();
        final title = tester.widget<Text>(targets.last).data!;
        final entry = library.all().singleWhere((e) => e.title == title);
        final neighbour = tester.widget<Text>(targets.first).data!;
        await tester.tap(targets.last);
        await tester.pumpAndSettle();
        final panel = find.byType(EntryPanel);
        expect(
          tester
              .getRect(mode == 'table' ? find.byType(LibraryTable) : view)
              .right,
          lessThanOrEqualTo(tester.getRect(panel).left),
        );
        expect(find.text('Последние события'), findsOneWidget);
        await tap(tester, find.text('+1 серия'));
        expect(library.find(entry.id)!.progress, 2);
        await tap(tester, find.byTooltip('Изменить оценку'));
        final rating = find.byKey(const ValueKey('panel-rating'));
        await tester.enterText(rating, '11');
        await tap(tester, find.byTooltip('Сохранить оценку'));
        expect(library.find(entry.id)!.score, 7);
        expect(find.text('От 0 до 10'), findsOneWidget);
        await tester.enterText(rating, '9,5');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(library.find(entry.id)!.score, 9.5);
        expect(find.textContaining('7.0 → 9.5'), findsOneWidget);
        expect(library.timeline(entryId: entry.id), hasLength(3));
        await tap(tester, find.text('Открыть страницу'));
        expect(find.byType(EntryDetails), findsOneWidget);
        await tap(tester, find.byType(BackButton));
        await tap(tester, find.byTooltip('Закрыть панель'));
        expect(controller.offset, greaterThan(900));
        expect(find.text(neighbour).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Missing cover and long title stay usable when resizing', (
    tester,
  ) async {
    final item = Entry(
      title: List.filled(10, 'Очень длинное название').join(' '),
      category: 9,
    );
    library.save(item);
    await start(tester);
    expect(find.text('КНИГИ'), findsOneWidget);
    await tap(tester, find.byType(LibraryCard));
    expect(find.text('Обновить страницы'), findsOneWidget);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.byType(EntryPanel), findsNothing);
    expect(find.byType(EntryDetails), findsOneWidget);
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.byType(LibraryCard));
    expect(find.byType(EntryDetails), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
