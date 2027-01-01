import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();

  test(
    'Calendar windows include the boundary day and move across the new year',
    () {
      final today = DateTime(2027, 1, 7, 12);
      final added = DateTime(2026, 12, 9).microsecondsSinceEpoch;
      final idle = DateTime(2026, 12, 25).microsecondsSinceEpoch;
      Entry record({
        int? created,
        int? updated,
        double? rating,
        int status = 1,
      }) => Entry(
        title: 'Запись',
        status: status,
        score: rating,
        created: created ?? added,
        updated: updated ?? idle - 1,
      );
      final match = record(rating: 8);
      final recent = record(
        rating: 9,
        created: added + Duration.microsecondsPerDay,
        updated: idle,
      );
      final items = [
        match,
        recent,
        record(rating: 10, created: added - 1),
        record(),
        record(rating: 7.9),
        record(rating: 10, status: 2),
      ];
      const filter = FilterPreset(
        minScore: 8,
        addedDays: 30,
        idleDays: 14,
        status: 1,
      );
      expect(filter.apply(items, now: today, alreadyRecent: true), [match]);
      expect(filter.apply(items, now: DateTime(2027, 1, 8)), [recent]);
      expect(
        const FilterPreset(
          minScore: 0,
        ).apply([record(), record(rating: 0)]).single.score,
        0,
      );
      expect(
        const FilterPreset(addedDays: 1).apply(items, now: today),
        isEmpty,
      );
    },
  );

  test('Saved conditions round trip and old presets stay unrestricted', () {
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    final prefs = Preferences(db);
    addTearDown(prefs.dispose);
    const rule = FilterPreset(
      minScore: 8.5,
      addedDays: 30,
      idleDays: 14,
      sort: 2,
    );
    prefs.setSavedFilters({'Набор': rule});
    final loaded = prefs.savedFilters['Набор']!;
    expect(loaded.sameAs(rule), isTrue);
    final filters = Filters()..load(loaded);
    expect(filters.active, isTrue);
    expect(filters.snapshot(-1, '').sameAs(rule), isTrue);
    filters.clear();
    expect(filters.active, isFalse);
    expect(filters.sort, 2);
    final old = FilterPreset.read(const FilterPreset(sort: 2).data);
    expect(old.sameAs(filters.snapshot(-1, '')), isTrue);
    for (final fields in [
      {'minScore': 11},
      {'minScore': double.nan},
      {'idleDays': -1},
      {'addedDays': 0},
      {'addedDays': 1.5},
      {'idleDays': 99999999},
    ]) {
      expect(
        () => FilterPreset.read({...old.data, ...fields}),
        throwsFormatException,
      );
    }
  });

  testWidgets(
    'Preview, save and edit a smart collection without changing library filters',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final item = Entry(
        title: 'Старый сериал',
        score: 8.5,
        category: 1,
        status: 1,
      );
      db.save(item);
      db.save(Entry(title: 'Новый сериал', score: 9, category: 1, status: 1));
      final past = DateTime.now()
          .subtract(const Duration(days: 20))
          .microsecondsSinceEpoch;
      db.db.execute('UPDATE entries SET created=?,updated=? WHERE id=?', [
        past,
        past,
        item.id,
      ]);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> input(String label, String value) async {
        final field = find.byKey(ValueKey(label));
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Фильтры'));
      await input('Личная оценка от', '11');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Применить'),
            )
            .onPressed,
        isNull,
      );
      await input('Личная оценка от', '8,5');
      await input('Добавлено за последние', '30');
      await input('Без изменений минимум', '14');
      expect(find.text('Совпадений: 1'), findsOneWidget);
      await tap(find.text('Применить'));
      expect(find.text(item.title), findsOneWidget);
      expect(find.text('Новый сериал'), findsNothing);
      await tap(find.byTooltip('Инструменты библиотеки'));
      await tap(find.text('Автоматические подборки'));
      await tap(find.text('Создать автоматическую подборку'));
      await tester.enterText(find.byType(TextFormField), 'Забытые');
      await tester.pumpAndSettle();
      await tap(find.text('Сохранить'));
      await tap(find.text('Забытые'));
      expect(find.text(item.title), findsOneWidget);
      expect(find.textContaining('Оценка: 8.5'), findsOneWidget);
      expect(find.textContaining('Изменено:'), findsOneWidget);
      expect(CollectionStore(db.db).all().single.rule!.idleDays, 14);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await tap(find.text('Условия'));
      await input('Без изменений минимум', '');
      expect(find.text('Совпадений: 2'), findsOneWidget);
      await tap(find.text('Сохранить'));
      expect(find.text('Новый сериал'), findsOneWidget);
      expect(CollectionStore(db.db).all().single.rule!.idleDays, isNull);
      expect(find.textContaining('Изменено:'), findsNothing);
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      await tap(find.byKey(const ValueKey('navigation-0')));
      expect(find.text('Новый сериал'), findsNothing);
      final chip = find.byKey(const ValueKey('filter-idle'));
      await tap(
        find.descendant(of: chip, matching: find.byTooltip('Снять фильтр')),
      );
      expect(find.text('Новый сериал'), findsOneWidget);
      expect(find.byKey(const ValueKey('filter-score')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
