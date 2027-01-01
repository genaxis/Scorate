import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_card.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library library;
  setUp(() => library = Library(sqlite3.openInMemory()));
  tearDown(() => library.db.dispose());

  Entry add() {
    final item = Entry(
      title: 'Сериал',
      category: 1,
      status: 1,
      season: 2,
      progress: 3,
      total: 5,
      score: 8,
      notes: 'Личное',
      tags: 'уют, вечер',
      favorite: true,
      criteria: {
        'Сюжет': [9, 2],
      },
    );
    library.save(
      item,
      image: Uint8List.fromList([1, 2]),
      backdrop: Uint8List.fromList([3, 4]),
    );
    return library.find(item.id)!;
  }

  test(
    'Quick tracking preserves all data and undo removes only its own events',
    () {
      final original = add();
      final beforeDiary = library.diary(original.id).length;
      final beforeActivity = library.db
          .select('SELECT * FROM entry_activity')
          .length;
      final row = library.db.select('SELECT data FROM entries WHERE id=?', [
        original.id,
      ]).single;
      final fields = jsonDecode(row['data']) as Map<String, dynamic>;
      fields['future-field'] = {'keep': true};
      library.db.execute('UPDATE entries SET data=? WHERE id=?', [
        jsonEncode(fields),
        original.id,
      ]);
      final change = library.setTracking(original, (
        status: 2,
        season: 2,
        progress: 5,
        total: 5,
      ))!;
      final current = library.find(original.id)!;
      expect(current.created, original.created);
      expect(current.score, 8);
      expect(current.notes, 'Личное');
      expect(current.criteria, original.criteria);
      expect(library.cover(original.id), [1, 2]);
      expect(library.backdrop(original.id), [3, 4]);
      expect(library.history(original.id), hasLength(1));
      expect(library.diary(original.id), hasLength(beforeDiary + 1));
      expect(
        library.db.select('SELECT * FROM entry_activity'),
        hasLength(beforeActivity + 2),
      );
      expect(library.undoTracking(change), isTrue);
      expect(library.find(original.id)!.tracking, original.tracking);
      expect(library.diary(original.id), hasLength(beforeDiary));
      expect(
        library.db.select('SELECT * FROM entry_activity'),
        hasLength(beforeActivity),
      );
      final restored = jsonDecode(
        library.db.select('SELECT data FROM entries WHERE id=?', [
          original.id,
        ]).single['data'],
      );
      expect(restored['future-field'], {'keep': true});
      expect(library.undoTracking(change), isFalse);
    },
  );

  test(
    'Tracking rejects stale changes and undo never overwrites later edits',
    () {
      final original = add();
      final change = library.setTracking(original, (
        status: 1,
        season: 2,
        progress: 4,
        total: 5,
      ))!;
      expect(
        library.setTracking(original, (
          status: 2,
          season: 2,
          progress: 5,
          total: 5,
        )),
        isNull,
      );
      library.toggleFavorite(original.id);
      expect(library.undoTracking(change), isFalse);
      expect(library.find(original.id)!.progress, 4);
      expect(library.find(original.id)!.favorite, isFalse);
      final fresh = library.find(original.id)!;
      final next = library.setTracking(fresh, (
        status: 1,
        season: 3,
        progress: 0,
        total: 0,
      ))!;
      library.deleteEntries([fresh.id]);
      expect(library.undoTracking(next), isFalse);
      expect(library.setTracking(fresh, original.tracking), isNull);
      expect(library.find(fresh.id), isNull);
    },
  );

  test(
    'Tracking keeps intervening metadata and rejects invalid values and no-ops',
    () {
      final original = add();
      library.toggleFavorite(original.id);
      expect(library.setTracking(original, original.tracking), isNull);
      expect(
        () => library.setTracking(original, (
          status: 1,
          season: 2,
          progress: 6,
          total: 5,
        )),
        throwsArgumentError,
      );
      expect(
        () => library.setTracking(original, (
          status: 7,
          season: 2,
          progress: 4,
          total: 5,
        )),
        throwsArgumentError,
      );
      final change = library.setTracking(original, (
        status: 1,
        season: 2,
        progress: 4,
        total: 5,
      ));
      expect(change, isNotNull);
      expect(library.find(original.id)!.favorite, isFalse);
    },
  );

  test('Tracking and undo roll back completely on a database error', () {
    final original = add();
    final before = library.diary(original.id).length;
    library.db.execute('''CREATE TRIGGER fail_diary BEFORE INSERT ON entry_diary
      BEGIN SELECT RAISE(ABORT, 'test failure'); END''');
    expect(
      () => library.setTracking(original, (
        status: 2,
        season: 2,
        progress: 5,
        total: 5,
      )),
      throwsA(anything),
    );
    expect(library.find(original.id)!.tracking, original.tracking);
    expect(library.find(original.id)!.updated, original.updated);
    expect(library.diary(original.id), hasLength(before));
    library.db.execute('DROP TRIGGER fail_diary');
    final change = library.setTracking(original, (
      status: 2,
      season: 2,
      progress: 5,
      total: 5,
    ))!;
    library.db.execute('''CREATE TRIGGER fail_undo BEFORE DELETE ON entry_diary
      BEGIN SELECT RAISE(ABORT, 'test failure'); END''');
    expect(() => library.undoTracking(change), throwsA(anything));
    expect(library.find(original.id)!.tracking, change.after);
    expect(library.find(original.id)!.updated, change.version);
    expect(library.diary(original.id), hasLength(before + 1));
    library.db.execute('DROP TRIGGER fail_undo');
    expect(library.undoTracking(change), isTrue);
  });

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  test(
    'Season switches preserve legacy counters and undo restores the entire set',
    () {
      final old = Entry(
        title: 'Архив',
        category: 4,
        progress: 4,
        total: 12,
        status: 1,
      );
      library.save(old);
      Entry read() => library.find(old.id)!;
      library.setTracking(read(), (
        season: 2,
        progress: 3,
        total: 8,
        status: 1,
      ));
      expect(read().otherSeasons[0], (progress: 4, total: 12));
      library.setTracking(read(), (
        season: specials,
        progress: 1,
        total: 2,
        status: 2,
      ));
      final before = read();
      expect(before.otherSeasons[2], (progress: 3, total: 8));
      final change = library.setTracking(before, (
        season: 1,
        progress: 0,
        total: 0,
        status: 5,
      ), restart: true)!;
      expect(read().otherSeasons, isEmpty);
      expect(library.undoTracking(change), isTrue);
      expect(read().fields, before.fields);
      expect(library.diary(old.id).last.tracking.season, specials);
      expect(
        () => decodeSeasons(
          {
            '2': [9, 8],
          },
          4,
          1,
        ),
        throwsFormatException,
      );
      expect(
        () => decodeSeasons(
          {
            '1': [1, 1],
          },
          4,
          1,
        ),
        throwsFormatException,
      );
      expect(
        () => decodeSeasons(
          {
            '2': [1, 1],
          },
          9,
          1,
        ),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'Switch seasons and specials in the panel without losing counts',
    (tester) async {
      final item = Entry(
        title: 'Сезоны',
        category: 1,
        season: 1,
        progress: 10,
        total: 10,
        status: 1,
      );
      library.save(item);
      Entry read() => library.find(item.id)!;
      await boot(tester);
      await tap(tester, find.text(item.title));
      await tap(tester, find.text('Следующий сезон'));
      expect(read().season, 2);
      await tap(tester, find.byTooltip('Обновить прогресс'));
      await tester.enterText(find.widgetWithText(TextField, 'Серии'), '3');
      await tester.enterText(find.widgetWithText(TextField, 'Всего'), '8');
      await tap(tester, find.text('Применить'));
      expect(read().otherSeasons[1], (progress: 10, total: 10));
      await tap(tester, find.byTooltip('Обновить прогресс'));
      await tap(tester, find.text('Спецвыпуски'));
      await tester.enterText(find.widgetWithText(TextField, 'Серии'), '1');
      await tap(tester, find.text('Применить'));
      expect(read().season, specials);
      await tap(tester, find.text('Сезон 1 · 10/10'));
      expect(read().tracking, (season: 1, progress: 10, total: 10, status: 1));
      await tap(tester, find.text('Сезон 2 · 3/8'));
      await tap(tester, find.text('+1 серия'));
      expect(read().tracking, (season: 2, progress: 4, total: 8, status: 1));
      expect(read().otherSeasons[specials], (progress: 1, total: 0));
      await tap(tester, find.text('Отменить'));
      expect(read().progress, 3);
      await tap(tester, find.text('Открыть страницу'));
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(ChoiceChip, 'Спецвыпуски · 1'));
      expect(read().season, specials);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Details save progress immediately, complete and undo with diary intact',
    (tester) async {
      final item = Entry(
        title: 'Мой сериал',
        category: 1,
        status: 1,
        season: 2,
        progress: 1,
        total: 2,
        notes: 'Сохранить',
      );
      library.save(item);
      await boot(tester);
      await tap(tester, find.text(item.title));
      await tap(tester, find.text('Открыть страницу'));
      await tap(tester, find.byTooltip('Прибавить 1'));
      expect(library.find(item.id)!.progress, 2);
      expect(library.diary(item.id), hasLength(2));
      await tap(tester, find.byTooltip('Прибавить 1'));
      expect(library.find(item.id)!.progress, 2);
      expect(library.diary(item.id), hasLength(2));
      await tap(tester, find.text('Отменить'));
      expect(library.find(item.id)!.progress, 1);
      expect(library.diary(item.id), hasLength(1));
      await tap(tester, find.text('Завершить'));
      expect(library.find(item.id)!.tracking, (
        status: 2,
        season: 2,
        progress: 2,
        total: 2,
      ));
      expect(library.diary(item.id).last.tracking.status, 2);
      await tap(tester, find.text('Отменить'));
      expect(library.find(item.id)!.status, 1);
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.byKey(const ValueKey('navigation-4')));
      await tap(tester, find.byTooltip('Прибавить 1'));
      expect(library.find(item.id)!.progress, 2);
      expect(find.text('Запись библиотеки'), findsNothing);
      await tap(tester, find.text('Отменить'));
      expect(library.find(item.id)!.progress, 1);
      expect(library.find(item.id)!.notes, 'Сохранить');
    },
  );

  testWidgets(
    'Progress dialog starts plans, changes season and restarts completed entries',
    (tester) async {
      final item = Entry(title: 'Планы', category: 1);
      library.save(item);
      await boot(tester);
      await tap(tester, find.text(item.title));
      await tap(tester, find.byTooltip('Прибавить 1'));
      expect(library.find(item.id)!.status, 1);
      await tap(tester, find.byTooltip('Обновить прогресс'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Сезон (необязательно)'),
        '2',
      );
      await tap(tester, find.text('Применить'));
      expect(library.find(item.id)!.season, 2);
      await tap(tester, find.text('Завершить'));
      await tap(tester, find.byTooltip('Обновить прогресс'));
      await tap(tester, find.text('Начать повторно с нуля'));
      await tap(tester, find.text('Применить'));
      expect(library.find(item.id)!.tracking, (
        status: 5,
        season: 1,
        progress: 0,
        total: 0,
      ));
      await tap(tester, find.text('Отменить'));
      expect(library.find(item.id)!.status, 2);
      expect(library.find(item.id)!.season, 2);
    },
  );

  testWidgets(
    'Card context menu works without selection and deletion can be cancelled',
    (tester) async {
      final item = Entry(title: 'Контекст', category: 9);
      library.save(item);
      await boot(tester);
      Future<void> menu() async {
        await tester.tap(
          find.byType(LibraryCard),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
      }

      await menu();
      await tap(tester, find.text('Добавить в избранное'));
      expect(library.find(item.id)!.favorite, isTrue);
      await menu();
      await tap(tester, find.text('Изменить статус'));
      await tap(
        tester,
        find.ancestor(
          of: find.text('В процессе'),
          matching: find.byType(PopupMenuItem<int>),
        ),
      );
      expect(library.find(item.id)!.status, 1);
      await tap(tester, find.text('Отменить'));
      expect(library.find(item.id)!.status, 0);
      await menu();
      await tap(tester, find.text('Удалить'));
      await tap(tester, find.text('Отмена'));
      expect(library.find(item.id), isNotNull);
      await menu();
      await tap(tester, find.text('Открыть'));
      expect(find.text('Запись библиотеки'), findsOneWidget);
      expect(find.text('Выбрано:'), findsNothing);
    },
  );

  testWidgets(
    'List context menu targets its own entry without changing batch selection',
    (tester) async {
      final first = Entry(title: 'Выбранная');
      final second = Entry(title: 'В подборку');
      library.save(first);
      library.save(second);
      Preferences(library).set('view', 'list');
      final groups = CollectionStore(library.db);
      final group = groups.save(
        name: 'Тестовая подборка',
        description: '',
        franchise: false,
        cover: null,
      );
      await boot(tester);
      await tap(tester, find.text('Редактирование'));
      await tap(tester, find.text(first.title));
      final target = find.ancestor(
        of: find.text(second.title),
        matching: find.byType(LibraryCard),
      );
      await tester.tap(target, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Добавить в подборку'));
      await tap(tester, find.text('Тестовая подборка'));
      expect(
        library.db
            .select(
              'SELECT entry_id FROM collection_entries WHERE group_id=?',
              [group],
            )
            .map((row) => row['entry_id']),
        [second.id],
      );
      final cards = tester.widgetList<LibraryCard>(find.byType(LibraryCard));
      expect(
        cards.singleWhere((card) => card.item.id == first.id).selected,
        isTrue,
      );
      expect(
        cards.singleWhere((card) => card.item.id == second.id).selected,
        isFalse,
      );
      await tester.tap(target, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Удалить'));
      await tap(tester, find.text('Удалить'));
      expect(library.find(second.id), isNull);
      expect(library.find(first.id), isNotNull);
      await tap(tester, find.text('Вернуть'));
      expect(library.find(second.id), isNotNull);
    },
  );

  testWidgets('Compact Home and long filter chips stay usable', (tester) async {
    final item = Entry(
      title: 'Книга',
      category: 9,
      status: 5,
      progress: 10,
      total: 100,
    );
    library.save(item);
    await boot(tester);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('navigation-4')));
    await tap(tester, find.byTooltip('Прибавить 1'));
    expect(library.find(item.id)!.progress, 11);
    expect(library.find(item.id)!.status, 5);
    await tap(tester, find.text('Отменить'));
    await tap(tester, find.byKey(const ValueKey('navigation-0')));
    await tester.enterText(
      find.byType(TextField).first,
      List.filled(100, 'Поиск').join(),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final chip = find.byKey(const ValueKey('filter-search'));
    await tap(
      tester,
      find.descendant(of: chip, matching: find.byTooltip('Снять фильтр')),
    );
    expect(chip, findsNothing);
  });

  testWidgets(
    'Each filter chip removes only its own condition and reset preserves sort',
    (tester) async {
      library.save(
        Entry(
          title: 'Тест',
          category: 9,
          status: 1,
          tags: 'уют, вечер',
          favorite: true,
        ),
      );
      final prefs = Preferences(library);
      prefs.setSavedFilters({
        'Набор': const FilterPreset(
          category: 9,
          query: 'Тест',
          status: 1,
          favorite: true,
          tags: {'уют', 'вечер'},
          sort: 3,
        ),
      });
      await boot(tester);
      await tap(tester, find.byTooltip('Инструменты библиотеки'));
      await tap(tester, find.text('Сохранённые фильтры'));
      await tap(tester, find.text('Набор'));
      expect(find.byType(InputChip), findsNWidgets(6));
      Future<void> remove(String key) async {
        final chip = find.byKey(ValueKey('filter-$key'));
        tester.widget<InputChip>(chip).onDeleted!();
        await tester.pumpAndSettle();
        expect(chip, findsNothing);
      }

      await remove('tag-уют');
      expect(find.byKey(const ValueKey('filter-tag-вечер')), findsOneWidget);
      await remove('favorite');
      await remove('status');
      await remove('category');
      expect(find.byKey(const ValueKey('filter-search')), findsOneWidget);
      await remove('search');
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
      expect(find.byType(InputChip), findsOneWidget);
      await tap(tester, find.text('Сбросить'));
      expect(find.byType(InputChip), findsNothing);
      expect(find.text('Название'), findsOneWidget);
    },
  );
}
