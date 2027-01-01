import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/collection_export.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/main.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  test(
    'Markdown escapes markup, keeps multiline comments and zero ratings',
    () {
      final text = collectionMarkdown('Список #1', [
        (
          title: 'А * Б',
          detail: 'Игры',
          score: '0.0',
          comment: '[ссылка](адрес)\n<текст>',
        ),
        (title: 'В', detail: 'Книги', score: null, comment: null),
      ], true);
      expect(text, contains(r'# Список \#1'));
      expect(text, contains(r'1. **А \* Б** — Игры · 0.0/10'));
      expect(text, contains(r'\[ссылка\](адрес)'));
      expect(text, contains('\n   ${r'\<текст\>'}\n2. **В** — Книги'));
    },
  );

  testWidgets(
    'PNG pagination covers every row and never truncates an oversized comment',
    (tester) async {
      const scheme = ColorScheme.dark();
      final rows = List.generate(
        120,
        (i) => (
          title: 'Фильм $i',
          detail: 'Кино',
          score: '10.0',
          comment: 'Текст\nВторая строка',
        ),
      );
      var start = 0, pages = 0;
      while (start < rows.length) {
        final page = CollectionPoster.draw(
          scheme,
          'Список',
          'Коллекция',
          rows,
          true,
          start,
        )!;
        expect(page.end, greaterThan(start));
        expect(page.height, lessThanOrEqualTo(7800));
        start = page.end;
        pages++;
        page.picture.dispose();
      }
      expect(pages, greaterThan(1));
      expect(start, rows.length);
      expect(
        CollectionPoster.draw(
          scheme,
          'Список',
          'Коллекция',
          [
            (
              title: 'Фильм',
              detail: 'Кино',
              score: null,
              comment: 'Строка\n' * 400,
            ),
          ],
          true,
          0,
        ),
        isNull,
      );
    },
  );

  testWidgets(
    'Export uses current collection order, respects privacy and writes both formats',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final store = CollectionStore(db.db);
      final a = Entry(
        title: 'Сиквел',
        year: '2025',
        score: 9,
        notes: 'Личная заметка',
      );
      final b = Entry(title: 'Пролог', year: '2018', score: 7);
      db.save(a);
      db.save(b);
      final group = store.save(
        name: 'Истории',
        description: '',
        franchise: true,
        cover: null,
      );
      store.addMembers(group, [a.id, b.id]);
      store.sortByYear(group, true);
      store.saveComment(group, a.id, 'Читать в конце');
      store.saveRule('Лучшие', const FilterPreset(minScore: 8));
      final smart = store.all().firstWhere((g) => g.rule != null);
      store.saveComment(smart.id, a.id, 'Секрет');
      final folder = Directory.systemTemp.createTempSync(
        'scorate-export-test-',
      );
      addTearDown(() => folder.deleteSync(recursive: true));
      final md = File('${folder.path}/list.md');
      final png = File('${folder.path}/list.png');
      const channel = MethodChannel('scorate/files');
      final messenger = tester.binding.defaultBinaryMessenger;
      String? destination;
      String? method;
      messenger.setMockMethodCallHandler(channel, (call) async {
        method = call.method;
        return destination;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Future<void> save(String? path) async {
        destination = path;
        final button = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Сохранить'),
        );
        await tester.runAsync(() async {
          await (button.onPressed as Future<void> Function())();
        });
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('navigation-5')));
      await tap(find.text('Истории'));
      await tap(find.byTooltip('Экспорт подборки'));
      await save(null);
      expect(method, 'saveCollectionPng');
      expect(folder.listSync(), isEmpty);
      await tap(find.text('Markdown'));
      await tap(find.text('Комментарии'));
      await tap(find.text('Личные оценки'));
      await save(md.path);
      expect(method, 'saveCollectionMarkdown');
      final data = md.readAsStringSync();
      expect(data, contains('1. **Пролог**'));
      expect(data, contains('2. **Сиквел**'));
      expect(data, contains('Читать в конце'));
      expect(data, isNot(contains('Личная заметка')));
      expect(data, isNot(contains('/10')));
      await tap(find.byTooltip('К коллекциям'));
      await tap(find.text('Лучшие'));
      await tap(find.byTooltip('Экспорт подборки'));
      await tap(find.text('Markdown'));
      await tap(find.text('Нумерация'));
      await save(md.path);
      expect(
        md.readAsStringSync(),
        '# Лучшие\n\n- **Сиквел** — Фильмы · 2025 · 9.0/10\n',
      );
      await tap(find.byTooltip('Экспорт подборки'));
      await save(md.path);
      expect(md.readAsStringSync(), startsWith('# Лучшие'));
      await save(png.path);
      expect(png.readAsBytesSync().take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(folder.listSync(), hasLength(2));
      expect(store.members(group), [a.id, b.id]);
    },
  );
}
