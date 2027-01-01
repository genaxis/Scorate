import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scorate/main.dart';
import 'package:scorate/library.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  configureStorage();
  test(
    'Activity uses half-open periods and records real progress and completion changes',
    () {
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final entry = Entry(title: 'Манга');
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      final end = DateTime(now.year, now.month, now.day + 1);
      library.save(entry);
      library.save(
        Entry(
          id: entry.id,
          title: entry.title,
          status: 2,
          score: 0,
          progress: 5,
        ),
      );
      library.save(
        Entry(
          id: entry.id,
          title: 'Переименовано',
          status: 2,
          score: 0,
          progress: 5,
        ),
      );
      library.db.execute('INSERT INTO history VALUES(?,?,?)', [
        entry.id,
        end.microsecondsSinceEpoch,
        9.0,
      ]);

      final events = library.activity(start, end);
      expect(
        events.map((event) => event.kind),
        unorderedEquals(ActivityKind.values),
      );
      expect(
        events.singleWhere((event) => event.kind == ActivityKind.rated).score,
        0,
      );
      expect(
        library.activity(end, end.add(const Duration(seconds: 1))).single.score,
        9.0,
      );
      final removed = library.deleteEntries([entry.id]);
      expect(library.activity(start, end), isEmpty);
      library.restoreEntries(removed);
      expect(library.activity(start, end), hasLength(4));
    },
  );
  test('Legacy creation dates are inferred once and survive later edits', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    db.execute(
      'CREATE TABLE entries(id TEXT PRIMARY KEY,updated INTEGER NOT NULL,deleted INTEGER NOT NULL DEFAULT 0,data TEXT NOT NULL,cover BLOB)',
    );
    db.execute('CREATE TABLE history(id TEXT,changed INTEGER,score REAL)');
    final original = Entry(id: 'legacy', title: 'Старая запись', score: 8);
    db.execute('INSERT INTO entries(id,updated,data) VALUES(?,?,?)', [
      original.id,
      400,
      jsonEncode(original.fields),
    ]);
    db.execute('INSERT INTO history VALUES(?,?,?)', [original.id, 100, 8]);

    final library = Library(db);
    expect(library.find(original.id)?.created, 100);
    library.save(Entry(id: original.id, title: 'Новое название', score: 8));
    expect(library.find(original.id)?.created, 100);
    expect(library.ratingDates(), {original.id: 100});

    // An older executable can still add a record without the new column.
    final rollbackEntry = Entry(id: 'rollback', title: 'После отката');
    db.execute('INSERT INTO entries(id,updated,data) VALUES(?,?,?)', [
      rollbackEntry.id,
      500,
      jsonEncode(rollbackEntry.fields),
    ]);
    final reopened = Library(db);
    expect(reopened.find(original.id)?.created, 100);
    expect(reopened.find(rollbackEntry.id)?.created, 500);
  });
  test('Library survives reopening, updates, soft delete and backup', () {
    final dir = Directory.systemTemp.createTempSync('scorate-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/test.sqlite';
    final entry = Entry(
      title: 'Солярис',
      score: 0,
      criteria: {
        'Сюжет': [10, 3],
        'Стиль': [8, 1],
      },
    );
    final first = Library(sqlite3.open(path));
    first.save(entry, image: Uint8List.fromList([1, 2, 3]));
    first.db.dispose();
    final library = Library(sqlite3.open(path));
    addTearDown(library.db.dispose);
    expect(library.all().single.calculated, 9.5);
    library.save(Entry(id: entry.id, title: 'Солярис', score: 8.7));
    expect(library.history(entry.id).length, 2);
    library.setDeleted(entry.id, true);
    expect(library.all(), isEmpty);
    library.setDeleted(entry.id, false);
    library.backup('$path.bak');
    final copy = Library(sqlite3.open('$path.bak'));
    addTearDown(copy.db.dispose);
    expect(copy.all().single.score, 8.7);
    expect(copy.cover(entry.id), [1, 2, 3]);
  });
  for (final size in [const Size(1280, 720), const Size(390, 844)]) {
    testWidgets('Add, search and edit at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Первая запись'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Книга');
      await tester.enterText(find.byType(TextFormField).at(2), '9,5');
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(library.all().single.score, 9.5);
      await tester.enterText(find.byType(TextField).first, 'нет');
      await tester.pumpAndSettle();
      expect(find.text('Нет совпадений'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'кни');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Книга'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Книга'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Редактировать'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Избранное').last);
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(library.all().single.favorite, isTrue);
    });
  }
}
