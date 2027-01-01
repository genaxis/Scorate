import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/watch_queue.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3, SqliteException;

void main() {
  configureStorage();
  late Library db;
  late List<String> ids;
  setUp(() {
    db = Library(sqlite3.openInMemory());
    for (final name in ['Один', 'Два', 'Три']) {
      db.save(Entry(title: name));
    }
    ids = db.all().map((e) => e.id).toList();
  });
  tearDown(() => db.db.dispose());

  test('Completion, undo, trash and restore change the next suggestion', () {
    expect(db.saveQueue([], ids), isTrue);
    String next() => db.queued(db.all()).first.id;
    final change = db.complete(db.find(ids.first)!, (
      day: DateUtils.dateOnly(DateTime.now()),
      score: null,
      note: '',
    ))!;
    expect(next(), ids[1]);
    expect(db.undoTracking(change), isTrue);
    expect(next(), ids.first);
    final deleted = db.deleteEntries([ids.first]);
    expect(next(), ids[1]);
    db.restoreEntries(deleted);
    expect(next(), ids.first);
  });

  test('Invalid, stale and failed writes preserve stored order', () {
    expect(db.saveQueue([], ids), isTrue);
    expect(db.saveQueue([], []), isFalse);
    expect(db.saveQueue(ids, ['missing']), isFalse);
    expect(
      () => db.saveQueue(ids, [ids.first, ids.first]),
      throwsArgumentError,
    );
    db.db.execute("""CREATE TRIGGER reject_second BEFORE INSERT ON watch_queue
      WHEN NEW.position=1 BEGIN SELECT RAISE(ABORT,'test'); END""");
    expect(
      () => db.saveQueue(ids, ids.reversed.toList()),
      throwsA(isA<SqliteException>()),
    );
    expect(db.queueIds, ids);
  });

  testWidgets('Pick plans, drag, remove and save the home queue', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Инструменты библиотеки'));
    await tap(find.text('Смотреть дальше'));
    await tap(find.text('Добавить из планов'));
    await tap(find.text('Выбрать все').last);
    await tap(find.text('Применить'));
    final handles = find.byIcon(Icons.drag_handle);
    final distance =
        tester.getCenter(handles.last) - tester.getCenter(handles.first);
    await tester.timedDrag(
      handles.first,
      distance + const Offset(0, 25),
      const Duration(milliseconds: 600),
    );
    await tester.pumpAndSettle();
    await tap(find.byTooltip('Убрать из очереди').last);
    await tap(find.text('Сохранить'));
    expect(db.queueIds, ids.skip(1).toList());
    await tap(find.byKey(const ValueKey('navigation-4')));
    expect(find.text('Открыть следующую'), findsOneWidget);
    expect(db.all(), hasLength(3));
  });
}
