import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:scorate/goals.dart';
import 'package:scorate/timeline.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3, SqliteException;

void main() {
  configureStorage();
  late Library db;
  late Entry item;
  late DateTime today, yesterday;
  setUp(() {
    today = DateUtils.dateOnly(DateTime.now());
    yesterday = DateTime(today.year, today.month, today.day - 1);
    db = Library(sqlite3.openInMemory());
    db.save(
      Entry(
        title: 'Сериал',
        category: 1,
        status: 5,
        progress: 3,
        total: 8,
        season: 2,
        otherSeasons: const {1: (progress: 9, total: 9)},
        score: 7,
        notes: 'Мои впечатления',
      ),
    );
    item = db.all().single;
  });
  tearDown(() => db.db.dispose());

  test(
    'Backdated completion groups tracking, rating and note and can be undone',
    () {
      final change = db.complete(item, (
        day: yesterday,
        score: 8.5,
        note: ' Финал ',
      ))!;
      final saved = db.find(item.id)!;
      expect(saved.tracking, (status: 2, season: 2, progress: 8, total: 8));
      expect(saved.otherSeasons, item.otherSeasons);
      expect(saved.updated, greaterThan(item.updated));
      expect(saved.notes, item.notes);
      expect(saved.score, 8.5);
      final event = db.timeline(start: yesterday, end: today).single;
      expect(event.note, 'Финал');
      expect(event.tracking!.tracking, saved.tracking);
      expect(event.score, 8.5);
      expect(
        db.activity(yesterday, today).map((e) => e.kind),
        unorderedEquals([
          ActivityKind.rated,
          ActivityKind.completed,
          ActivityKind.progress,
        ]),
      );
      final p = GoalProgress(
        db,
        today.subtract(const Duration(microseconds: 1)),
      );
      expect(p.counts[Goal.monthCompleted], 1);
      expect(p.counts[Goal.monthRated], 1);
      expect(db.undoTracking(change), isTrue);
      expect(db.activity(yesterday, today), isEmpty);
      expect(db.timeline(start: yesterday, end: today), isEmpty);
      expect(db.timeline(notesOnly: true), isEmpty);
      expect(db.find(item.id)!.fields, item.fields);
    },
  );
  test('No rating keeps existing score and unknown total keeps progress', () {
    db.save(
      Entry(title: 'Игра', category: 7, progress: 17, status: 1, score: 8),
    );
    final game = db.all().firstWhere((e) => e.category == 7);
    final change = db.complete(game, (day: today, score: null, note: ''))!;
    expect(db.find(game.id)!.score, 8);
    expect(db.find(game.id)!.progress, 17);
    expect(db.history(game.id), hasLength(1));
    final event = db.timeline(entryId: game.id).first;
    expect(event.rated, isFalse);
    expect(db.saveEventNote(event, 'Новая заметка'), isTrue);
    expect(db.undoTracking(change), isFalse);
    expect(db.timeline(entryId: game.id).first.note, 'Новая заметка');
  });
  test('Invalid, stale and failed writes leave no partial completion', () {
    final data = (day: yesterday, score: 9.0, note: 'Финал');
    expect(
      () => db.complete(item, (
        day: today.add(const Duration(days: 2)),
        score: null,
        note: '',
      )),
      throwsArgumentError,
    );
    expect(
      () => db.complete(item, (day: today, score: double.nan, note: '')),
      throwsArgumentError,
    );
    db.db.execute(
      "CREATE TRIGGER stop_finish BEFORE INSERT ON entry_diary BEGIN SELECT RAISE(ABORT,'error'); END",
    );
    expect(() => db.complete(item, data), throwsA(isA<SqliteException>()));
    expect(db.find(item.id)!.updated, item.updated);
    expect(db.activity(yesterday, today), isEmpty);
    expect(db.timeline(notesOnly: true), isEmpty);
    db.toggleFavorite(item.id);
    expect(db.complete(item, data), isNull);
    expect(db.find(item.id)!.score, 7);
  });
  for (final home in [true, false]) {
    testWidgets(
      'Complete from ${home ? 'narrow Home' : 'side panel'} and undo',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = home
            ? const Size(390, 844)
            : const Size(1280, 900);
        addTearDown(tester.view.reset);
        final prefs = Preferences(db);
        addTearDown(prefs.dispose);
        if (home) prefs.set('startPage', 'dashboard');
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        if (!home) await tap(find.text(item.title));
        final action = home
            ? find.byTooltip('Завершить и оценить')
            : find.text('Завершить и оценить');
        await tap(action);
        await tap(find.text('Отмена'));
        expect(db.find(item.id)!.updated, item.updated);
        await tap(action);
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Сегодня'))
              .selected,
          isTrue,
        );
        await tap(find.text('Вчера'));
        final submit = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Завершить'),
        );
        final rating = find.byKey(const ValueKey('completion-rating'));
        await tester.enterText(rating, '11');
        await tap(submit);
        expect(find.text('Введите число от 0 до 10'), findsOneWidget);
        await tester.enterText(rating, '8,5');
        await tester.enterText(
          find.byKey(const ValueKey('completion-note')),
          'Финал',
        );
        await tap(submit);
        expect(db.find(item.id)!.score, 8.5);
        expect(db.timeline(start: yesterday, end: today).single.note, 'Финал');
        await tap(find.text('Отменить'));
        expect(db.find(item.id)!.fields, item.fields);
        expect(db.timeline(notesOnly: true), isEmpty);
      },
    );
  }
}
