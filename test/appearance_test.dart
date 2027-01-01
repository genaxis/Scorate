import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/appearance.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_card.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library db;
  late Preferences prefs;
  setUp(() {
    db = Library(sqlite3.openInMemory());
    prefs = Preferences(db);
    db.save(
      Entry(
        title: 'Длинное название произведения для проверки переноса',
        category: 1,
        year: '2025',
        tags: 'Путешествия, приключения',
        score: 9.5,
        progress: 6,
        total: 12,
        status: 1,
        criteria: const {
          'Сюжет': [9, 1],
        },
      ),
    );
  });
  tearDown(() {
    prefs.dispose();
    db.db.dispose();
  });
  test('Legacy and unknown appearance settings keep the original layout', () {
    for (final key in ['density', 'cardStyle', 'textPercent', 'palette']) {
      prefs.set(key, 'unknown');
    }
    expect(prefs.textPercent, 100);
    expect(prefs.density, InterfaceDensity.normal);
    expect(prefs.cardStyle, LibraryCardStyle.rounded);
    expect(prefs.palette, VisualPalette.classic);
    expect(const AppTextScaler(TextScaler.linear(1.25), 1.2).scale(16), 24);
  });
  testWidgets('Change appearance on a narrow screen and reopen the library', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    prefs.set('accent', 'ab6789');
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const ValueKey('navigation-3')));
    for (final label in [
      'Лаванда',
      '100%',
      '120%',
      'Обычная',
      'Компактная',
      'Скруглённые',
      'Без рамки',
    ]) {
      await tap(find.text(label).last);
    }
    prefs.reload();
    expect(prefs.palette, VisualPalette.lavender);
    expect(prefs.accent, const Color(0xffab6789));
    expect(prefs.cardStyle, LibraryCardStyle.flat);
    expect(prefs.density, InterfaceDensity.compact);
    expect(prefs.textPercent, 120);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(LibraryCard).first);
    expect(MediaQuery.textScalerOf(context).scale(10), 12);
    expect(Theme.of(context).visualDensity, InterfaceDensity.compact.visual);
  });
  testWidgets('Compact windows keep all sections accessible at 120 percent', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    prefs.set('density', 'spacious');
    prefs.set('textPercent', '120');
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    for (final size in [const Size(360, 540), const Size(800, 480)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      for (final index in [3, 4, 1, 7, 2, 6, 5, 0]) {
        await tester.tap(find.byKey(ValueKey('navigation-$index')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size page $index');
      }
    }
  });
  for (final view in ['grid', 'list', 'table']) {
    testWidgets('Large text and spacious density in $view', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      prefs.set('density', 'spacious');
      prefs.set('textPercent', '120');
      prefs.set('view', view);
      prefs.set('mode', 'light');
      prefs.set('palette', 'lagoon');
      prefs.set('cardSize', 'small');
      prefs.set('cardStyle', 'square');
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      for (final size in [
        const Size(1280, 800),
        const Size(1100, 580),
        const Size(600, 680),
        const Size(390, 844),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
      }
      if (view == 'grid') {
        for (final index in [3, 4, 1, 7, 2, 6, 5]) {
          await tester.tap(find.byKey(ValueKey('navigation-$index')));
          await tester.pumpAndSettle();
        }
      }
    });
  }
}
