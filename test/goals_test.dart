import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:scorate/goals.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library db;
  late Preferences prefs;
  setUp(() {
    db = Library(sqlite3.openInMemory());
    prefs = Preferences(db)..set('startPage', 'dashboard');
  });
  tearDown(() {
    prefs.dispose();
    db.db.dispose();
  });
  test('Goals use calendar boundaries and unique active entries', () {
    for (final id in ['a', 'b', 'c']) {
      db.save(Entry(id: id, title: id));
    }
    void event(String id, DateTime date) {
      db.db.execute('INSERT INTO history VALUES(?,?,?)', [
        id,
        date.microsecondsSinceEpoch,
        9,
      ]);
      db.db.execute('INSERT INTO entry_activity VALUES(?,?,?)', [
        id,
        date.microsecondsSinceEpoch,
        'completed',
      ]);
    }

    event('c', DateTime(2023, 12, 31, 23, 59));
    event('b', DateTime(2024, 1));
    event('a', DateTime(2024, 2));
    event('a', DateTime(2024, 2, 29));
    event('c', DateTime(2024, 3));
    GoalProgress read(DateTime date) => GoalProgress(db, date);
    final leapDay = DateTime(2024, 2, 29);
    final progress = read(leapDay);
    for (final g in Goal.values) {
      expect(progress.counts[g], g.annual ? 2 : 1);
      expect(read(DateTime(2025)).counts[g], 0);
    }
    final removed = db.deleteEntries(['a']);
    expect(read(leapDay).counts[Goal.monthCompleted], 0);
    db.restoreEntries(removed);
    expect(read(leapDay).counts[Goal.monthRated], 1);
  });
  testWidgets('Save goals, cancel edits and disable on narrow Home', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    prefs.set('textPercent', '120');
    db.save(Entry(title: 'Запись', score: 9, status: 2));
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    expect(find.byKey(const ValueKey('open-profile')), findsNothing);
    final goals = find.byKey(const ValueKey('open-goals'));
    await tap(goals);
    for (final g in Goal.values) {
      await tester.enterText(find.byKey(ValueKey(g)), g.annual ? '12' : '1');
    }
    await tap(find.text('Сохранить'));
    prefs.reload();
    expect(find.text('1 / 1'), findsNWidgets(2));
    expect(find.text('1 / 12'), findsNWidgets(2));
    await tap(goals);
    await tester.enterText(find.byKey(const ValueKey(Goal.monthRated)), '9');
    await tap(find.text('Отмена'));
    expect(find.text('1 / 1'), findsNWidgets(2));
    await tap(goals);
    await tester.enterText(find.byKey(const ValueKey(Goal.monthRated)), '');
    await tap(find.text('Сохранить'));
    expect(find.text('1 / 1'), findsOneWidget);
    await tap(find.text('Настроить'));
    await tap(find.widgetWithText(CheckboxListTile, 'Цели'));
    await tap(find.text('Сохранить'));
    expect(find.byType(GoalsCard), findsNothing);
    prefs.reload();
    expect(Goal.yearRated.target(prefs), 12);
  });
}
