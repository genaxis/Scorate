import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scorate/main.dart';
import 'package:scorate/library.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  configureStorage();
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
