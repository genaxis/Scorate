import 'dart:io';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/editor.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library library;
  late Entry item;
  setUp(() {
    library = Library(sqlite3.openInMemory());
    final entry = Entry(
      title: 'Редактор',
      category: 1,
      status: 1,
      progress: 1,
      total: 3,
      notes: 'Заметка',
      score: 8,
    );
    library.save(entry);
    item = library.find(entry.id)!;
  });
  tearDown(() => library.db.dispose());

  test(
    'Category templates persist independently and reset without changing ratings',
    () {
      final prefs = Preferences(library);
      expect(prefs.criteriaTemplate(7).keys, ['Геймплей', 'Сюжет', 'Звук']);
      expect(prefs.criteriaTemplate(9).keys, ['Стиль', 'Персонажи', 'Темп']);
      expect(prefs.criteriaTemplate(1), isEmpty);
      prefs.saveCriteriaTemplate(7, {'Звук': 2.5});
      prefs.saveCriteriaTemplate(9, {});
      final loaded = Preferences(library);
      expect(loaded.criteriaTemplate(7), {'Звук': 2.5});
      expect(loaded.criteriaTemplate(9), isEmpty);
      loaded.saveCriteriaTemplate(7, null);
      expect(loaded.criteriaTemplate(7)['Звук'], 1);
      loaded.set('criteriaTemplate.9', '{');
      expect(loaded.criteriaTemplate(9)['Темп'], 1);
      for (final invalid in <Map<String, double>>[
        {'': 1},
        {'A': 1, 'a': 2},
        {'A': 0},
        {'A': 101},
        {'A': double.nan},
      ]) {
        expect(
          () => loaded.saveCriteriaTemplate(7, invalid),
          throwsArgumentError,
        );
      }
      expect(library.find(item.id)!.updated, item.updated);
    },
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
    await tap(tester, find.text(item.title));
    await tap(tester, find.text('Редактировать'));
  }

  Finder field(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  Future<void> shortcut(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool control = false,
  }) async {
    if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Unchanged editor closes without a prompt and reverted values are clean',
    (tester) async {
      await open(tester);
      await tester.enterText(field('Название'), 'Временное');
      await tester.enterText(field('Название'), item.title);
      await tap(tester, find.text('Отмена'));
      expect(find.byType(Editor), findsNothing);
      expect(find.text('Сохранить изменения?'), findsNothing);
      expect(library.find(item.id)!.updated, item.updated);
    },
  );

  testWidgets(
    'Cancel and Escape protect changes, keep editing and discard do not touch storage',
    (tester) async {
      await open(tester);
      await tester.enterText(field('Название'), 'Новое название');
      await tap(tester, find.text('Отмена'));
      expect(find.text('Сохранить изменения?'), findsOneWidget);
      expect(library.find(item.id)!.title, item.title);
      await tap(tester, find.text('Продолжить редактирование'));
      expect(find.text('Новое название'), findsOneWidget);
      await shortcut(tester, LogicalKeyboardKey.escape);
      expect(find.text('Сохранить изменения?'), findsOneWidget);
      await tap(tester, find.text('Не сохранять'));
      expect(find.byType(Editor), findsNothing);
      expect(library.find(item.id)!.title, item.title);
      expect(library.history(item.id), hasLength(1));
      expect(library.diary(item.id), hasLength(1));
    },
  );

  testWidgets('Back navigation prompts and Save uses normal validation', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(field('Название'), '');
    final context = tester.element(find.byType(Editor));
    await Navigator.of(context).maybePop();
    await tester.pumpAndSettle();
    expect(find.text('Сохранить изменения?'), findsOneWidget);
    await tap(tester, find.text('Сохранить').last);
    expect(find.byType(Editor), findsOneWidget);
    expect(find.text('Введите название'), findsOneWidget);
    expect(library.find(item.id)!.updated, item.updated);
    await tester.enterText(field('Название'), 'Сохранённое');
    await tap(tester, find.text('Отмена'));
    await tap(tester, find.text('Сохранить').last);
    expect(find.byType(Editor), findsNothing);
    expect(library.find(item.id)!.title, 'Сохранённое');
  });

  testWidgets(
    'Ctrl+S validates and saves exactly once while a text field is focused',
    (tester) async {
      await open(tester);
      await tester.enterText(field('Название'), '');
      await shortcut(tester, LogicalKeyboardKey.keyS, control: true);
      expect(find.text('Введите название'), findsOneWidget);
      expect(find.byType(Editor), findsOneWidget);
      await tester.enterText(field('Название'), 'Через Ctrl+S');
      await shortcut(tester, LogicalKeyboardKey.keyS, control: true);
      expect(find.byType(Editor), findsNothing);
      expect(library.find(item.id)!.title, 'Через Ctrl+S');
      expect(library.history(item.id), hasLength(1));
      expect(library.diary(item.id), hasLength(1));
    },
  );

  testWidgets('Progress-only and favourite-only changes are protected', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.byTooltip('Обновить прогресс').last);
    await tap(tester, find.byTooltip('Прибавить 1').last);
    await tap(tester, find.text('Применить'));
    await tap(tester, find.text('Отмена'));
    expect(find.text('Сохранить изменения?'), findsOneWidget);
    await tap(tester, find.text('Не сохранять'));
    expect(library.find(item.id)!.progress, 1);
    await tap(tester, find.text('Редактировать'));
    await tap(tester, find.byTooltip('Избранное'));
    await tap(tester, find.text('Отмена'));
    expect(find.text('Сохранить изменения?'), findsOneWidget);
    await tap(tester, find.text('Не сохранять'));
    expect(library.find(item.id)!.favorite, isFalse);
  });

  testWidgets(
    'Cover, backdrop and criteria changes cannot be silently discarded',
    (tester) async {
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAIAAAUAAen63NgAAAAASUVORK5CYII=',
      );
      library.save(item, image: bytes, backdrop: bytes);
      await open(tester);
      await tap(tester, find.byTooltip('Убрать обложку'));
      await tap(tester, find.text('Убрать фон'));
      await tap(tester, find.text('Отмена'));
      expect(find.text('Сохранить изменения?'), findsOneWidget);
      await tap(tester, find.text('Не сохранять'));
      expect(library.cover(item.id), bytes);
      expect(library.backdrop(item.id), bytes);
      await tap(tester, find.text('Редактировать'));
      await tap(tester, find.text('Добавить критерий оценки'));
      await tap(tester, find.text('Отмена'));
      expect(find.text('Сохранить изменения?'), findsOneWidget);
      await tap(tester, find.text('Сохранить').last);
      expect(find.textContaining('Укажите разные критерии'), findsOneWidget);
      expect(find.byType(Editor), findsOneWidget);
      await tap(tester, find.text('Отмена'));
      await tap(tester, find.text('Не сохранять'));
      expect(library.find(item.id)!.criteria, isEmpty);
    },
  );

  testWidgets(
    'Weighted preview validates criteria and preserves personal rating',
    (tester) async {
      await open(tester);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      for (final (name, score) in [('Сюжет', '9'), ('Музыка', '6')]) {
        await tap(tester, find.text('Добавить критерий оценки'));
        await tester.enterText(field('Критерий').last, name);
        await tester.enterText(field('Балл').last, score);
      }
      final preview = find.byKey(const ValueKey('criteria-preview'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(preview).data, '7.5');
      await tester.enterText(field('Вес').last, '0');
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      await tester.enterText(field('Вес').last, '0,5');
      await tester.enterText(field('Балл').last, '3');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(preview).data, '7.0');
      await tap(tester, find.text('Сохранить'));
      final saved = library.find(item.id)!;
      expect(saved.calculated, 7);
      expect(saved.score, 8);
    },
  );

  testWidgets(
    'Template fills missing rows, skips empty scores and keeps individual weights',
    (tester) async {
      library.save(
        Entry(
          id: item.id,
          title: item.title,
          category: 7,
          score: 8,
          criteria: const {
            'сюжет': [9, 2],
          },
        ),
      );
      await open(tester);
      await tap(tester, find.text('Применить шаблон'));
      expect(field('Критерий'), findsNWidgets(3));
      await tester.enterText(field('Балл').at(1), '0');
      await tester.enterText(field('Вес').at(1), '0,5');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('criteria-preview')))
            .data,
        '7.2',
      );
      await tap(tester, find.text('Сохранить'));
      final saved = library.find(item.id)!;
      expect(saved.criteria, {
        'сюжет': [9, 2],
        'Геймплей': [0, .5],
      });
      expect(saved.score, 8);
      final prefs = Preferences(library);
      expect(prefs.criteriaTemplate(7)['Геймплей'], 1);
      prefs.saveCriteriaTemplate(7, {'Геймплей': 5});
      expect(library.find(item.id)!.calculated, 7.2);
    },
  );

  testWidgets(
    'Create a template in a narrow editor without editing the entry',
    (tester) async {
      await open(tester);
      tester.view.physicalSize = const Size(390, 700);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Настроить шаблон'));
      await tap(tester, find.text('Добавить критерий'));
      await tester.enterText(field('Критерий'), 'Операторская работа');
      await tester.enterText(field('Вес'), '0');
      await tap(tester, find.text('Сохранить шаблон'));
      expect(find.textContaining('Укажите разные названия'), findsOneWidget);
      await tester.enterText(field('Вес'), '2,5');
      await tap(tester, find.text('Сохранить шаблон'));
      expect(find.text('Применить шаблон'), findsOneWidget);
      await tap(tester, find.text('Отмена'));
      expect(find.byType(Editor), findsNothing);
      expect(Preferences(library).criteriaTemplate(1), {
        'Операторская работа': 2.5,
      });
      expect(library.find(item.id)!.updated, item.updated);
    },
  );

  testWidgets('Ctrl+S does not overwrite a concurrent change', (tester) async {
    await open(tester);
    await tester.enterText(field('Название'), 'Не перезаписать');
    library.toggleFavorite(item.id);
    await shortcut(tester, LogicalKeyboardKey.keyS, control: true);
    expect(
      find.textContaining('Запись была изменена или удалена'),
      findsOneWidget,
    );
    expect(find.byType(Editor), findsOneWidget);
    expect(library.find(item.id)!.title, item.title);
    expect(library.find(item.id)!.favorite, isTrue);
    await tap(tester, find.text('Отмена'));
    await tap(tester, find.text('Не сохранять'));
  });
}
