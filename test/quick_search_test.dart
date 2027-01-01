import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/quick_search.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library library;
  setUp(() => library = Library(sqlite3.openInMemory()));
  tearDown(() => library.db.dispose());

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
  }

  Future<void> shortcut(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await shortcut(tester);
    final field = find.descendant(
      of: find.byType(QuickSearch),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, query);
    await tester.pumpAndSettle();
  }

  testWidgets('Loose title matches are confined to a single name', (
    tester,
  ) async {
    library.save(
      Entry(
        title: 'Северный ветер',
        alternateTitles: 'North Wind\nСевер-Восток',
      ),
    );
    await boot(tester);
    final field = find.byType(TextField).first;
    await tester.enterText(field, 'northwind');
    await tester.pumpAndSettle();
    expect(find.text('Северный ветер'), findsOneWidget);
    await tester.enterText(field, 'windсевер');
    await tester.pumpAndSettle();
    expect(find.text('Нет совпадений'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await search(tester, 'Север Восток');
    expect(find.text('Найдено: 1'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets('Ctrl+K jumps between entries, collections and sections', (
    tester,
  ) async {
    library.save(Entry(title: 'Звёзды'));
    library.save(Entry(title: 'Звёзды 2', genres: 'Драма, Приключения'));
    CollectionStore(library.db).save(
      name: 'На вечер',
      description: 'Моя подборка',
      franchise: false,
      cover: null,
    );
    await boot(tester);
    await tester.enterText(find.byType(TextField).first, 'скрыть все');
    await tester.pumpAndSettle();
    await search(tester, 'приключения');
    expect(find.text('Звёзды 2'), findsOneWidget);
    expect(find.textContaining('Драма, Приключения'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await search(tester, 'ЗВЕЗДЫ');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Открыть страницу'), findsOneWidget);
    expect(find.text('Звёзды 2'), findsWidgets);
    await search(tester, 'вечер');
    await tester.tap(find.text('На вечер'));
    await tester.pumpAndSettle();
    expect(find.text('Моя подборка'), findsOneWidget);
    await search(tester, 'главная');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Продолжить'), findsOneWidget);
    await search(tester, 'нет совпадений');
    expect(find.text('Ничего не найдено'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(QuickSearch), findsNothing);
  });

  testWidgets('Continue offers actions by category and respects the total', (
    tester,
  ) async {
    final show = Entry(title: 'Сериал', category: 1, status: 5, total: 1);
    library.save(show);
    library.save(Entry(title: 'Игра', category: 7, status: 1));
    final book = Entry(title: 'Книга', category: 9, status: 1);
    library.save(book);
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey('navigation-4')));
    await tester.pumpAndSettle();
    expect(find.text('0 часов'), findsOneWidget);
    expect(find.text('Записать часы'), findsOneWidget);
    expect(find.text('Обновить страницы'), findsOneWidget);
    await tester.tap(find.text('+1 серия'));
    await tester.pumpAndSettle();
    expect(library.find(show.id)!.progress, 1);
    expect(library.find(show.id)!.status, 5);
    expect(find.text('+1 серия'), findsNothing);
    expect(find.text('1/1 серия'), findsOneWidget);
    await tester.tap(find.text('Обновить страницы'));
    await tester.pumpAndSettle();
    await shortcut(tester);
    expect(find.byType(QuickSearch), findsNothing);
    tester.testTextInput.enterText('45');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(library.find(book.id)!.progress, 45);
  });
}
