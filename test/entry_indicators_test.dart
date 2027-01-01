import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/entry_indicators.dart';
import 'package:scorate/entry_panel.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:scorate/progress.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library db;
  setUp(() {
    db = Library(sqlite3.openInMemory());
    db.save(
      Entry(
        title: 'Сериал',
        category: 1,
        season: 2,
        progress: 3,
        total: 8,
        status: 1,
        score: 0,
        criteria: const {
          'Сюжет': [9, 1],
        },
      ),
    );
  });
  tearDown(() => db.db.dispose());

  testWidgets(
    'Views and panel agree on the active season and distinguish zero from no rating',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      const label = 'Сезон 2 · 3/8 серий';
      for (final mode in ['Обложки', 'Список', 'Таблица']) {
        if (mode != 'Обложки') {
          await tester.tap(find.text(mode));
          await tester.pumpAndSettle();
        }
        expect(find.text(label), findsOneWidget);
        expect(find.text('В процессе'), findsOneWidget);
        expect(find.text('0.0'), findsOneWidget);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          3 / 8,
        );
        if (mode != 'Таблица') expect(find.text('Σ 9.0'), findsOneWidget);
      }
      await tester.tap(find.text('Сериал'));
      await tester.pumpAndSettle();
      final panel = find.byType(EntryPanel);
      for (final value in ['0.0', label, 'В процессе']) {
        expect(
          find.descendant(of: panel, matching: find.text(value)),
          findsOneWidget,
        );
      }
    },
  );

  for (final lang in ['ru', 'en']) {
    testWidgets('Progress units and missing totals in $lang', (tester) async {
      Preferences(db).set('lang', lang);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(EntryStatus));
      for (final (category, n, total, season, ru, en) in [
        (1, 3, 8, 2, 'Сезон 2 · 3/8 серий', 'Season 2 · 3/8 episodes'),
        (1, 2, 4, specials, 'Спецвыпуски · 2/4', 'Specials · 2/4'),
        (4, 1, 0, 0, '1 серия', '1 episode'),
        (7, 21, 0, 0, '21 час', '21 hours'),
        (7, 112, 0, 0, '112 часов', '112 hours'),
        (9, 132, 260, 0, '132/260 страниц', '132/260 pages'),
        (9, 22, 0, 0, '22 страницы', '22 pages'),
        (10, 1, 11, 0, '1/11 глав', '1/11 chapters'),
        (12, 4, 0, 0, '4 главы', '4 chapters'),
        (0, 2, 3, 0, 'Прогресс: 2/3', 'Progress: 2/3'),
      ]) {
        expect(
          progressLabel(context, category, (
            status: 1,
            season: season,
            progress: n,
            total: total,
          )),
          lang == 'ru' ? ru : en,
        );
      }
      expect(entryProgress(context, Entry(title: 'Планы')), isNull);
    });
  }
}
