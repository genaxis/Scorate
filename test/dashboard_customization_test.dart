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
  late Library library;
  late Preferences prefs;
  late CollectionStore groups;
  setUp(() {
    library = Library(sqlite3.openInMemory());
    prefs = Preferences(library)..set('startPage', 'dashboard');
    groups = CollectionStore(library.db);
  });
  tearDown(() {
    prefs.dispose();
    library.db.dispose();
  });

  testWidgets('Side buttons have a gap and Home hover stays within its row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
    Rect button(int i) => tester.getRect(find.byKey(ValueKey('navigation-$i')));
    expect(button(0).top - button(4).bottom, greaterThanOrEqualTo(4));
    await tester.tap(find.text('Настроить'));
    await tester.pumpAndSettle();
    final tile = find.widgetWithText(CheckboxListTile, 'Продолжить');
    final row = find.ancestor(of: tile, matching: find.byType(Material)).first;
    expect(tester.getSize(row).height, tester.getSize(tile).height);
    expect(
      tester.widget<CheckboxListTile>(tile).contentPadding,
      const EdgeInsets.symmetric(horizontal: 8),
    );
  });

  test('Existing order, missing sections, manual and chronological pins', () {
    prefs.set('dashboardOrder', 'planned,obsolete,inProgress,planned');
    expect(prefs.dashboardOrder.take(3), [
      DashboardSection.pinned,
      DashboardSection.planned,
      DashboardSection.inProgress,
    ]);
    expect(prefs.dashboardOrder.length, DashboardSection.values.length);
    final first = Entry(title: 'Сиквел', year: '2025');
    final second = Entry(title: 'Начало', year: '2018');
    library.save(first);
    library.save(second);
    final id = groups.save(
      name: 'Истории',
      description: '',
      franchise: true,
      cover: null,
    );
    groups.addMembers(id, [first.id, second.id]);
    List<String> order() => groups
        .entriesFor(groups.find(id)!, library.all())
        .map((e) => e.id)
        .toList();
    expect(order(), [first.id, second.id]);
    groups.sortByYear(id, true);
    expect(order(), [second.id, first.id]);
    library.deleteEntries([first.id]);
    expect(order(), [second.id]);
  });

  test('Interrupted Home settings save rolls back every choice', () {
    library.db.execute(
      "CREATE TRIGGER fail_home BEFORE INSERT ON preferences WHEN NEW.name='dashboardLimit' BEGIN SELECT RAISE(ABORT,'error'); END",
    );
    expect(
      () => prefs.saveDashboard({
        'dashboardSummary': 'false',
        'dashboardLimit': '1',
      }),
      throwsA(anything),
    );
    expect(prefs.dashboardSummary, isTrue);
    prefs.reload();
    expect(prefs.dashboardSummary, isTrue);
    expect(prefs.dashboardLimit, 3);
  });

  testWidgets(
    'Customize Home, pin a smart collection, cancel changes, unpin and reset on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      library.save(Entry(title: 'Первая', score: 9, status: 2));
      library.save(Entry(title: 'Вторая', score: 8, status: 2));
      library.save(Entry(title: 'Третья', score: 6, status: 2));
      groups.saveRule('Лучшие', const FilterPreset(minScore: 8, sort: 1));
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> click(String text) => tap(find.text(text).last);
      await click('Настроить');
      await tap(find.byType(SwitchListTile));
      await tap(
        find
            .descendant(of: find.byType(AlertDialog), matching: find.text('3'))
            .first,
      );
      await click('1');
      await click('Не закреплять');
      await click('Лучшие');
      await tap(find.widgetWithText(CheckboxListTile, 'Продолжить'));
      await tap(find.widgetWithText(CheckboxListTile, 'На этой неделе'));
      await click('Сохранить');
      prefs.reload();
      expect(prefs.dashboardSummary, isFalse);
      expect(prefs.dashboardLimit, 1);
      expect(prefs.showDashboardSection(DashboardSection.thisWeek), isFalse);
      expect(prefs.pinnedGroup, groups.all().single.id);
      expect(find.text('Сводка библиотеки'), findsNothing);
      expect(find.text('Продолжить'), findsNothing);
      final pin = find.byKey(const ValueKey(DashboardSection.pinned));
      expect(
        find.descendant(of: pin, matching: find.text('Первая')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pin, matching: find.text('Вторая')),
        findsNothing,
      );
      await click('Настроить');
      await click('Сбросить');
      await click('Отмена');
      expect(pin, findsOneWidget);
      await click('Открыть подборку');
      expect(find.text('Вторая'), findsOneWidget);
      expect(find.text('Третья'), findsNothing);
      await tap(find.byTooltip('К коллекциям'));
      expect(find.byTooltip('Закреплено на главной'), findsOneWidget);
      await click('Лучшие');
      await tap(find.byTooltip('Открепить от главной'));
      expect(find.byTooltip('Закрепить на главной'), findsOneWidget);
      await tap(find.byTooltip('К коллекциям'));
      expect(find.byTooltip('Закреплено на главной'), findsNothing);
      await tap(find.byKey(const ValueKey('navigation-4')));
      expect(pin, findsNothing);
      await click('Настроить');
      await click('Сбросить');
      await click('Сохранить');
      prefs.reload();
      expect(prefs.dashboardLimit, 3);
      expect(prefs.dashboardSummary, isTrue);
      expect(prefs.pinnedGroup, isNull);
      expect(find.byTooltip('Открыть статистику'), findsNothing);
      await tap(find.byKey(const ValueKey('navigation-2')));
      expect(find.text('Библиотека сейчас'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
