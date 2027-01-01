import 'dart:io';
import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/rankings_store.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  configureStorage();

  test('Tier boards preserve ranked order and membership across edits', () {
    final library = Library(sqlite3.openInMemory());
    addTearDown(library.db.dispose);
    final store = RankingsStore(library.db);
    final id = store.createBoard('Первая подборка');
    final rank = store.board(id)!.ranks.first.id;
    store.editBoard(id, (board) {
      board.setEntries({'a', 'b', 'c'}, ['a', 'b', 'c']);
      board.move('a', rank);
      board.move('b', rank, before: 'a');
    });
    final reopened = RankingsStore(library.db);
    expect(reopened.board(id)!.ranks.first.entries, ['b', 'a']);
    expect(reopened.board(id)!.pool, ['c']);
    // Hidden entries keep their position; they may be restored from the library.
    reopened.editBoard(id, (board) => board.setEntries({'a', 'c'}, ['a']));
    expect(reopened.board(id)!.ranks.first.entries, ['b', 'a']);
    expect(reopened.board(id)!.pool, isEmpty);
  });

  testWidgets(
    'Tier lists accept dragged entries and duels build a separate ranking',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final a = Entry(id: 'a', title: 'Один фильм', score: 9);
      final b = Entry(id: 'b', title: 'Другой фильм', score: 9.5);
      library.save(a);
      library.save(b);
      final store = RankingsStore(library.db);
      final id = store.createBoard('Мой тир-лист');
      store.editBoard(
        id,
        (board) => board.setEntries({a.id, b.id}, [a.id, b.id]),
      );
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('navigation-6')));
      await tap(find.text('Мой тир-лист'));
      final tile = find
          .ancestor(
            of: find.text(a.title),
            matching: find.byType(Draggable<String>),
          )
          .first;
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      // Scroll enough to keep both source and target in the viewport.
      final target = find.text('D');
      final gesture = await tester.startGesture(tester.getCenter(tile));
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(target));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        store.board(id)!.ranks.singleWhere((rank) => rank.name == 'D').entries,
        [a.id],
      );

      await tap(find.text('Дуэли'));
      await tap(find.text(a.title));
      final standings = store.duels().standings;
      expect(standings[a.id]!.wins, 1);
      expect(standings[b.id]!.losses, 1);
      expect(standings[a.id]!.points, greaterThan(standings[b.id]!.points));
      expect(library.find(a.id)!.score, 9);
      expect(library.find(b.id)!.score, 9.5);
      expect(find.text('Личный топ по дуэлям'), findsOneWidget);
    },
  );

  testWidgets('Exporting a tier board writes a PNG to the chosen path', (
    tester,
  ) async {
    final library = Library(sqlite3.openInMemory());
    addTearDown(library.db.dispose);
    final entry = Entry(title: 'Фильм в ранге');
    library.save(entry);
    final store = RankingsStore(library.db);
    final id = store.createBoard('Тестовый экспорт');
    store.editBoard(id, (board) => board.ranks.first.entries.add(entry.id));

    final directory = Directory.systemTemp.createTempSync('scorate-png-test-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final output = File('${directory.path}/tier-list.png');
    const files = MethodChannel('scorate/files');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(files, (call) async {
      expect(call.method, 'saveTierPng');
      return output.path;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(files, null));
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('navigation-6')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тестовый экспорт'));
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      // On Windows a modify event can arrive before flush and close.
      final button = tester.widget<TextButton>(
        find.ancestor(
          of: find.text('Сохранить PNG'),
          matching: find.byWidgetPredicate((w) => w is TextButton),
        ),
      );
      final written = (button.onPressed as Future<void> Function())();
      await tester.pumpAndSettle();
      await written.timeout(const Duration(seconds: 10));
      final bytes = await output.readAsBytes();
      expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    });
    await tester.pumpAndSettle();
    expect(find.text('Тир-лист сохранён в PNG'), findsOneWidget);
  });
}
