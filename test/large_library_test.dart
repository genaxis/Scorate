import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/cover_cache.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_card.dart';
import 'package:scorate/main.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  configureStorage();

  test('Cover cache retains recent byte objects within its size limit', () {
    var reads = 0;
    final cache = CoverCache(
      (id) {
        reads++;
        return id == 'empty' ? null : Uint8List(4);
      },
      maxBytes: 8,
      maxEntries: 3,
    );
    final first = cache.read('first');
    cache.read('second');
    expect(cache.read('first'), same(first));
    cache.read('third');
    expect(cache.read('first'), same(first));
    expect(reads, 3);
    cache.read('second');
    expect(reads, 4);
    cache.read('empty');
    cache.read('empty');
    expect(reads, 5);
    cache.invalidate('empty');
    cache.read('empty');
    expect(reads, 6);
  });

  testWidgets(
    'A 10000-entry library searches, scrolls and updates without building every card',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final cover = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAIAAAUAAen63NgAAAAASUVORK5CYII=',
      );
      library.db.execute('BEGIN');
      final statement = library.db.prepare(
        'INSERT INTO entries(id,updated,created,data,cover) VALUES(?,?,?,?,?)',
      );
      try {
        for (var i = 1; i <= 10000; i++) {
          final item = Entry(
            id: 'media-$i',
            title: 'Запись $i',
            notes: i == 42 ? 'Единственное совпадение' : '',
            tags: i.isEven ? 'Тест, Приключения' : '',
            category: i % categories.length,
          );
          statement.execute([item.id, i, i, jsonEncode(item.fields), cover]);
        }
        library.db.execute('COMMIT');
      } finally {
        statement.dispose();
      }

      final clock = Stopwatch()..start();
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      final opening = clock.elapsedMilliseconds;
      expect(find.text('Записей: 10000'), findsOneWidget);
      expect(find.byType(LibraryCard).evaluate().length, lessThan(100));

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1800));
      await tester.pumpAndSettle();
      expect(find.byType(LibraryCard).evaluate().length, lessThan(100));
      clock.reset();
      await tester.enterText(find.byType(TextField), 'ЕДИНСТВЕННОЕ');
      await tester.pumpAndSettle();
      final search = clock.elapsedMilliseconds;
      expect(find.text('Показано: 1 из 10000'), findsOneWidget);
      expect(find.text('Запись 42'), findsOneWidget);

      clock.reset();
      await tester.tap(find.byTooltip('Добавить в избранное'));
      await tester.pumpAndSettle();
      expect(library.find('media-42')?.favorite, isTrue);
      expect(find.text('Показано: 1 из 10000'), findsOneWidget);
      debugPrint(
        '10000-entry widget test: opening ${opening}ms, search ${search}ms, '
        'favourite ${clock.elapsedMilliseconds}ms (including widget pumps)',
      );
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Таблица'));
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('sort-title'));
      final position = tester.getTopLeft(header);
      final titles = find.textContaining('Запись ');
      expect(titles.evaluate().length, inInclusiveRange(1, 100));
      final top = tester.widget<Text>(titles.first).data!;
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1800));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(header), position);
      expect(find.text(top), findsNothing);
      expect(titles.evaluate().length, inInclusiveRange(1, 100));
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(find.text('Запись 1'), findsOneWidget);
    },
  );
}
