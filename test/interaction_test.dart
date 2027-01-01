import 'package:flutter/services.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/dashboard.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_card.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

Finder destination(String label) => find.byKey(
  ValueKey(
    'navigation-${['Библиотека', 'Каталог', 'Статистика', 'Настройки', 'Главная', 'Коллекции', 'Топы'].indexOf(label)}',
  ),
);

void main() {
  configureStorage();
  testWidgets(
    'Settings search filters controls, clears with Escape and keeps jump targets',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      await tester.tap(destination('Настройки'));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('settings-search'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      await tester.enterText(field, 'КАРТОЧЕК  размер');
      await tester.pumpAndSettle();
      expect(find.text('Размер карточек').hitTestable(), findsOneWidget);
      expect(find.text('Стиль карточек'), findsNothing);
      await tester.enterText(field, 'несуществующая настройка');
      await tester.pumpAndSettle();
      expect(find.text('Таких настроек нет'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Интерфейс'), findsOneWidget);
      await tester.enterText(field, 'тёмная');
      await tester.pumpAndSettle();
      expect(find.text('Тема'), findsOneWidget);
      await tester.tap(find.byTooltip('Перейти к разделу'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Оценки'));
      await tester.pumpAndSettle();
      expect(find.text('Шаблоны критериев').hitTestable(), findsOneWidget);
    },
  );
  testWidgets(
    'Settings section menu keeps working after a narrow layout and a theme change',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> jump(String label) async {
        await tap(find.byTooltip('Перейти к разделу'));
        final target = find.widgetWithText(MenuItemButton, label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tap(target);
      }

      await tap(destination('Настройки'));
      await jump('Перенос библиотеки');
      expect(find.text('Импорт CSV').hitTestable(), findsOneWidget);
      await jump('Интерфейс');
      await tap(find.text('Тёмная'));
      await tap(find.text('Светлая').last);
      await jump('Блоки главной');
      expect(find.text('Настроить главную').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Recommendations open from Home and a time limit filters plans', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final library = Library(sqlite3.openInMemory());
    addTearDown(library.db.dispose);
    library.save(
      Entry(title: 'Короткий фильм', genres: 'Комедия', minutes: 25),
    );
    library.save(
      Entry(title: 'Длинный фильм', genres: 'Комедия', minutes: 140),
    );
    library.save(
      Entry(title: 'Оценённый фильм', genres: 'Comedy', score: 9, status: 2),
    );
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(destination('Главная'));
    await tap(find.text('Что выбрать сегодня?'));
    expect(find.text('Короткий фильм'), findsOneWidget);
    expect(find.text('Длинный фильм'), findsOneWidget);
    await tap(find.widgetWithText(OutlinedButton, 'Любой').last);
    await tap(find.text('До 30 мин').last);
    expect(find.text('Длинный фильм'), findsNothing);
    await tap(find.text('Предложить вариант'));
    await tap(find.text('Короткий фильм'));
    expect(find.text('Похожие произведения'), findsOneWidget);
    expect(find.text('Оценённый фильм'), findsOneWidget);
  });

  testWidgets(
    'Rating is display-only in browse and edited inline in editing mode',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final item = Entry(
        title: 'Оценка на обложке',
        category: 2,
        notes: 'Личные заметки',
      );
      library.save(item);
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Ещё'));
      await tap(find.text('Мультфильмы'));
      expect(find.text('Ещё'), findsNothing);
      expect(find.byTooltip('Редактировать запись'), findsNothing);
      final rating = find.byKey(const ValueKey('cover-rating'));
      final heart = find.byTooltip('Добавить в избранное');
      expect(tester.getSize(rating), tester.getSize(heart));
      expect(find.byTooltip('Оценка 0–10 · Enter сохраняет'), findsNothing);
      await tap(find.text('Редактирование'));
      await tap(rating);
      expect(find.byType(AlertDialog), findsNothing);
      final field = find.descendant(
        of: find.byType(LibraryCard),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, '8,75');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(library.find(item.id)?.score, 8.8);
      expect(library.find(item.id)?.notes, item.notes);

      await tap(rating);
      await tester.enterText(field, '11');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      expect(library.find(item.id)?.score, 8.8);
      await tester.enterText(field, '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(library.find(item.id)?.score, isNull);
      expect(library.history(item.id).map((row) => row['score']), [null, 8.8]);
    },
  );

  testWidgets(
    'Library tools save and apply a filter, create a smart collection and restore trash',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final deleted = Entry(title: 'Из корзины');
      library.save(Entry(title: 'Найти меня'));
      library.save(deleted);
      library.deleteEntries([deleted.id]);
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> tool(String name) async {
        await tap(find.byTooltip('Инструменты библиотеки'));
        await tap(find.text(name));
      }

      final search = find.byType(TextField);
      await tester.enterText(search, 'найти');
      await tester.pumpAndSettle();
      await tool('Сохранённые фильтры');
      await tap(find.text('Сохранить текущий'));
      await tester.enterText(find.byType(TextFormField), 'Поиск');
      await tester.pumpAndSettle();
      await tap(find.text('Сохранить'));
      expect(find.byTooltip('Точное совпадение'), findsOneWidget);
      await tap(find.byTooltip('Переименовать фильтр'));
      await tester.enterText(find.byType(TextFormField), 'Переименованный');
      await tester.pumpAndSettle();
      await tap(find.text('Сохранить'));
      await tap(find.text('Закрыть'));

      await tester.enterText(search, 'другое');
      await tester.pumpAndSettle();
      await tool('Сохранённые фильтры');
      await tap(find.byTooltip('Обновить текущими условиями'));
      await tap(find.text('Обновить'));
      await tap(find.text('Переименованный'));
      expect(tester.widget<TextField>(search).controller!.text, 'другое');
      await tester.enterText(search, 'найти');
      await tester.pumpAndSettle();

      await tool('Автоматические подборки');
      await tap(find.text('Создать автоматическую подборку'));
      await tester.enterText(find.byType(TextField).last, 'Автоподборка');
      await tester.pumpAndSettle();
      await tap(find.text('Сохранить'));
      await tap(find.text('Автоподборка'));
      expect(find.text('Найти меня'), findsOneWidget);

      await tap(destination('Библиотека'));
      await tool('Корзина');
      expect(find.text('Из корзины'), findsOneWidget);
      await tap(find.byTooltip('Восстановить запись'));
      expect(find.text('Корзина пуста.'), findsOneWidget);
      await tap(find.text('Закрыть'));
      expect(library.find(deleted.id), isNotNull);
    },
  );

  testWidgets(
    'Visible cover editor saves episodes and records a repeat only on save',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final item = Entry(
        title: 'Мой сериал',
        category: 1,
        status: 1,
        season: 2,
        progress: 1,
        total: 2,
        score: 9,
        notes: 'Заметка',
      );
      library.save(item);
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> openProgress() async {
        expect(find.byTooltip('Обновить прогресс'), findsNothing);
        await tap(find.byTooltip('Редактировать запись'));
        final button = find.byTooltip('Обновить прогресс');
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tap(button);
      }

      expect(find.byTooltip('Редактировать запись'), findsNothing);
      await tap(find.text('Редактирование'));
      expect(find.byTooltip('Редактировать запись'), findsOneWidget);
      await openProgress();
      await tap(find.byTooltip('Прибавить 1'));
      await tap(find.text('Применить'));
      expect(library.find(item.id)?.progress, 1);
      await tap(find.text('Сохранить'));
      expect(library.find(item.id)?.progress, 2);
      expect(library.find(item.id)?.status, 1);

      await openProgress();
      await tap(find.text('В процессе').last);
      await tap(find.text('Завершено').last);
      await tap(find.text('Применить'));
      await tap(find.text('Сохранить'));
      expect(library.find(item.id)?.status, 2);

      await openProgress();
      await tap(find.text('Начать повторно с нуля'));
      await tap(find.text('Отмена').last);
      await tap(find.text('Отмена'));
      expect(library.diary(item.id), hasLength(3));
      await openProgress();
      await tap(find.text('Начать повторно с нуля'));
      await tap(find.text('Применить'));
      await tap(find.text('Сохранить'));
      expect(library.find(item.id)?.tracking, (
        status: 5,
        season: 1,
        progress: 0,
        total: 0,
      ));
      expect(library.find(item.id)?.notes, 'Заметка');
      expect(library.history(item.id), hasLength(1));
      expect(library.diary(item.id).map((event) => event.tracking.status), [
        1,
        1,
        2,
        5,
      ]);

      await openProgress();
      await tap(find.text('Следующий сезон'));
      await tap(find.text('Применить'));
      await tap(find.text('Сохранить'));
      expect(library.find(item.id)?.tracking, (
        status: 5,
        season: 2,
        progress: 0,
        total: 0,
      ));

      await tap(find.text('Просмотр'));
      expect(find.byTooltip('Редактировать запись'), findsNothing);
      await tap(find.text('Мой сериал'));
      await tap(find.text('Открыть страницу'));
      expect(find.text('Дневник'), findsOneWidget);
      expect(find.textContaining('Начало:'), findsOneWidget);
      expect(find.textContaining('Завершение:'), findsNothing);
    },
  );

  testWidgets('Undo countdown expires even under cursor and supports undo', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final library = Library(sqlite3.openInMemory());
    addTearDown(library.db.dispose);
    final prefs = Preferences(library);
    expect(prefs.undoSeconds, 10);
    prefs.set('undoSeconds', '100');
    expect(prefs.undoSeconds, 60);
    prefs.set('undoSeconds', '10');
    library.save(
      Entry(
        title: 'Мой фильм',
        genres: 'Drama',
        description: 'Details',
        credits: 'Director',
        notes: 'Personal',
      ),
    );
    await tester.pumpWidget(Scorate(library, Directory.systemTemp));
    await tester.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await tap(find.text('Редактирование'));
    Future<void> remove() async {
      await mouse.moveTo(Offset.zero);
      await tester.ensureVisible(find.text('Мой фильм'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Редактировать запись'), findsOneWidget);
      await tap(find.byTooltip('Редактировать запись'));
      await tap(find.text('Удалить'));
      await tap(find.text('Удалить').last);
      expect(find.text('10 с'), findsOneWidget);
    }

    await remove();
    await tap(find.text('Вернуть'));
    expect(library.all().single.description, 'Details');
    await remove();
    await mouse.moveTo(tester.getCenter(find.text('Вернуть')));
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('5 с'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Запись удалена'), findsNothing);
    expect(library.all(), isEmpty);
    await mouse.removePointer();
  });
  testWidgets(
    'Category selected before adding and imported fields survive edits',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.reset);
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      library.save(
        Entry(
          title: 'A',
          category: 1,
          genres: 'Drama',
          source: 'Catalogue',
          description: 'Details',
          credits: 'Director',
          notes: 'Personal',
        ),
      );
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(String s) async {
        await tester.tap(find.text(s).first);
        await tester.pumpAndSettle();
      }

      await tap('Сериалы');
      await tester.ensureVisible(find.text('A').first);
      await tester.pumpAndSettle();
      await tap('A');
      await tap('Открыть страницу');
      expect(find.text('Запись библиотеки'), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
      await tap('Редактировать');
      await tap('Сохранить');
      final item = library.all().single;
      expect(
        [item.genres, item.source, item.description, item.credits, item.notes],
        ['Drama', 'Catalogue', 'Details', 'Director', 'Personal'],
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Закрыть панель'));
      await tester.pumpAndSettle();
      await tap('+  Добавить');
      await tester.enterText(find.byType(TextFormField).first, 'Z');
      await tap('Сохранить');
      expect(library.all().first.category, 1);
    },
  );

  testWidgets('Keyboard navigation, add, filter and search', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.keyF);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    await press(LogicalKeyboardKey.keyN);
    expect(find.text('Новая запись'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.keyL);
    expect(find.text('Только избранное'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.digit4);
    expect(find.text('Тема'), findsOneWidget);
    await press(LogicalKeyboardKey.digit1);
    expect(find.text('Фильтры'), findsOneWidget);
  });

  testWidgets('Desktop and compact layouts keep all sections accessible', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    final prefs = Preferences(db);
    addTearDown(prefs.dispose);
    prefs.set('mode', 'light');
    db.save(Entry(title: 'Мой фильм', score: 8, total: 3, progress: 1));

    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    final settings = tester.getCenter(destination('Настройки'));
    final library = tester.getCenter(destination('Библиотека'));
    final home = tester.getCenter(destination('Главная'));
    expect(library.dx, lessThan(110));
    expect(library.dx, settings.dx);
    expect(home.dx, library.dx);
    expect(home.dy, lessThan(library.dy));
    expect(settings.dy, greaterThan(700));
    expect(tester.getTopLeft(find.byType(TextField)).dy, lessThan(40));
    await tester.tap(find.byTooltip('Свернуть меню'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(destination('Библиотека')).dx, lessThan(40));
    expect(find.byTooltip('Библиотека'), findsOneWidget);
    final reopened = Preferences(db);
    addTearDown(reopened.dispose);
    expect(reopened.compactMenu, isTrue);
    await tester.tap(find.byTooltip('Развернуть меню'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(destination('Библиотека')), library);
    expect(find.byIcon(Icons.auto_awesome), findsNothing);
    expect(find.text('Мой фильм'), findsOneWidget);

    tester.view.physicalSize = const Size(400, 440);
    await tester.pumpAndSettle();
    expect(tester.getCenter(destination('Настройки')).dy, lessThan(60));
    expect(find.text('Мой фильм'), findsOneWidget);

    for (final (label, heading) in [
      ('Каталог', 'Каталог'),
      ('Главная', 'Сводка библиотеки'),
      ('Статистика', 'Статистика библиотеки'),
      ('Топы', 'Тир-листы и дуэли'),
      ('Настройки', 'Параметры приложения'),
      ('Библиотека', 'Поиск по библиотеке'),
    ]) {
      await tester.tap(destination(label));
      await tester.pumpAndSettle();
      expect(find.text(heading), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'Details keep the rating and actions above metadata at both widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final item = Entry(
        title: 'Путешествие к центру Земли',
        category: 1,
        season: 2,
        progress: 3,
        total: 10,
        status: 1,
        year: '2024',
        score: 9.5,
        favorite: true,
        description: 'Описание сериала',
        criteria: {
          'Музыка': [8, 1],
        },
      );
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAIAAAUAAen63NgAAAAASUVORK5CYII=',
      );
      db.save(item, image: pixel, backdrop: pixel);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Открыть страницу'));
      await tester.pumpAndSettle();
      for (final size in [const Size(1280, 800), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(Image), findsNWidgets(2));
        final title = tester.getRect(find.byKey(const ValueKey('entry-title')));
        final rating = tester.getRect(
          find.byKey(const ValueKey('personal-score')),
        );
        final bar = tester.getRect(find.byType(LinearProgressIndicator));
        final action = tester.getRect(find.text('+1 серия'));
        expect(title.bottom, lessThan(rating.top));
        expect(rating.bottom, lessThan(bar.top));
        expect(bar.bottom, lessThan(action.top));
        expect(
          action.bottom,
          lessThan(tester.getTopLeft(find.text('Описание')).dy),
        );
        expect(action.bottom, lessThan(size.height));
      }
      await tester.tap(find.text('+1 серия'));
      await tester.pumpAndSettle();
      expect(db.find(item.id)!.progress, 4);
      expect(db.backdrop(item.id), pixel);
      expect(db.cover(item.id), pixel);
    },
  );

  testWidgets('Cover fitting, corner swap, favourites and zoom are saved', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    final item = Entry(
      title: 'Моя обложка',
      year: '2026',
      score: 9.5,
      notes: 'Заметка',
    );
    final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAIAAAUAAen63NgAAAAASUVORK5CYII=',
    );
    db.save(item, image: image);

    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    final rating = find.byKey(const ValueKey('cover-rating'));
    final add = find.byTooltip('Добавить в избранное');
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.cover);
    expect(tester.getCenter(rating).dx, lessThan(tester.getCenter(add).dx));

    await tester.tap(add);
    await tester.pumpAndSettle();
    final remove = find.byTooltip('Убрать из избранного');
    expect(remove, findsOneWidget);
    expect(db.all().single.favorite, isTrue);
    expect(db.all().single.notes, item.notes);
    expect(db.cover(item.id), image);
    expect(db.history(item.id), hasLength(1));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: tester.getCenter(find.byType(Image)),
        scrollDelta: const Offset(0, -100),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final saved = Preferences(db);
    addTearDown(saved.dispose);
    expect(saved.cardSize, CardSize.large);

    await tester.tap(destination('Настройки'));
    await tester.pumpAndSettle();
    final swap = find.text('Поменять оценку и сердце местами');
    await tester.ensureVisible(swap);
    await tester.pumpAndSettle();
    await tester.tap(swap);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Заполнить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Вписать').last);
    await tester.pumpAndSettle();
    await tester.tap(destination('Библиотека'));
    await tester.pumpAndSettle();

    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
    expect(
      tester.getCenter(rating).dx,
      greaterThan(tester.getCenter(remove).dx),
    );
    final reopened = Preferences(db);
    addTearDown(reopened.dispose);
    expect(reopened.ratingOnRight, isTrue);
    expect(reopened.coverFit, BoxFit.contain);
  });

  testWidgets(
    'Selection supports individual, visible and all entries, with batch undo',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final film = Entry(title: 'Один фильм', score: 9);
      final series = Entry(
        title: 'Один сериал',
        category: 1,
        notes: 'Личные заметки',
      );
      db.save(film);
      db.save(series);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();

      Future<void> tap(String text) async {
        await tester.tap(find.text(text).last);
        await tester.pumpAndSettle();
      }

      expect(find.text('Автозаполнение'), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      await tap('Редактирование');
      expect(find.byType(Checkbox), findsNWidgets(2));
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('Выбрано: 1'), findsOneWidget);
      expect(
        tester
            .widgetList<Checkbox>(find.byType(Checkbox))
            .where((c) => c.value == true),
        hasLength(1),
      );
      await tap('Снять выделение');
      await tester.tap(find.text('Один фильм'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(find.text('Один сериал'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('Выбрано: 2'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('Открыть'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tap('Снять выделение');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Выбрано: 2'), findsOneWidget);
      await tap('Снять выделение');
      final searchField = find.byType(TextField).first;
      await tester.tap(searchField);
      await tester.enterText(searchField, 'Один');
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Выбрано: 0'), findsOneWidget);
      await tester.enterText(searchField, '');
      await tester.pumpAndSettle();
      await tap('Просмотр');
      await tap('Редактирование');
      await tester.tap(find.widgetWithText(TextButton, 'Фильмы'));
      await tester.pumpAndSettle();
      await tap('Выбрать показанные');
      await tap('Автозаполнение');
      expect(find.text('Выбрано · 1 / 2'), findsOneWidget);
      await tap('Отмена');
      await tap('Выбрать все');
      expect(find.textContaining('из них скрыто: 1'), findsOneWidget);

      await tap('Удалить выбранные');
      await tap('Отмена');
      expect(db.all(), hasLength(2));
      await tap('Удалить выбранные');
      await tap('Удалить');
      expect(db.all(), isEmpty);
      expect(find.text('Удалено записей: 2'), findsOneWidget);
      await tap('Вернуть');
      expect(db.find(film.id)?.score, 9);
      expect(db.find(series.id)?.notes, series.notes);
      expect(db.history(film.id), hasLength(1));
    },
  );

  testWidgets(
    'Dashboard startup, planned pick and Continue link use library data',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final prefs = Preferences(db);
      addTearDown(prefs.dispose);
      prefs.set('startPage', 'dashboard');
      db.save(Entry(title: 'Посмотреть позже'));
      db.save(Entry(title: 'Смотрю сериал', status: 1, total: 10, progress: 5));
      db.save(
        Entry(title: 'Смотрю снова', status: 5, score: 9, favorite: true),
      );
      db.save(Entry(title: 'Закончил книгу', status: 2, score: 7));
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      expect(find.byType(Dashboard), findsOneWidget);
      expect(find.text('8.0'), findsOneWidget);
      expect(find.text('Вся библиотека'), findsNothing);
      expect(find.text('Добавить запись'), findsNothing);
      expect(find.text('Открыть статистику'), findsNothing);

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Выбрать случайно'));
      await tap(find.byTooltip('Открыть запись'));
      expect(find.text('Посмотреть позже'), findsOneWidget);
      await tap(find.byType(BackButton));

      await tap(find.text('Показать в библиотеке').first);
      expect(find.text('В процессе или повторно'), findsOneWidget);
      expect(find.text('Смотрю сериал'), findsOneWidget);
      expect(find.text('Смотрю снова'), findsOneWidget);
      expect(find.text('Посмотреть позже'), findsNothing);
      expect(find.text('Закончил книгу'), findsNothing);
    },
  );

  testWidgets(
    'Franchises can be created from a selection and ordered by release year',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final sequel = Entry(
        title: 'Продолжение игры',
        category: 7,
        year: '2021',
      );
      final book = Entry(title: 'Первая книга', category: 9, year: '1997');
      db.save(sequel);
      db.save(book);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Редактирование'));
      await tap(find.text('Выбрать все'));
      await tap(find.text('В подборку'));
      await tap(find.text('Франшиза'));
      await tester.enterText(find.byType(TextFormField).first, 'Моя вселенная');
      await tester.pumpAndSettle();
      await tap(find.text('Сохранить'));
      final store = CollectionStore(db.db);
      final group = store.all().single;
      expect(group.franchise, isTrue);
      expect(store.members(group.id), unorderedEquals([book.id, sequel.id]));
      store.reorder(group.id, [sequel.id, book.id]);
      await tap(destination('Коллекции'));
      await tap(find.text('Моя вселенная'));
      await tap(find.byTooltip('Добавить комментарий').first);
      await tester.enterText(
        find.byKey(const ValueKey('collection-comment')),
        'После пролога',
      );
      await tap(find.text('Сохранить'));
      expect(store.comments(group.id), {sequel.id: 'После пролога'});
      expect(
        tester.getCenter(find.text('Продолжение игры')).dy,
        lessThan(tester.getCenter(find.text('Первая книга')).dy),
      );
      await tap(find.text('По году выпуска'));
      expect(find.text('После пролога'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Первая книга')).dy,
        lessThan(tester.getCenter(find.text('Продолжение игры')).dy),
      );
      await tap(find.text('Вручную'));
      expect(store.members(group.id), [sequel.id, book.id]);
      final drag = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.drag_handle).first),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(0, 20));
      await tester.pump();
      await drag.moveBy(const Offset(0, 160));
      await tester.pumpAndSettle();
      await drag.up();
      await tester.pumpAndSettle();
      expect(store.members(group.id), [book.id, sequel.id]);
      expect(store.comments(group.id), {sequel.id: 'После пролога'});
      await tap(find.byTooltip('Удалить подборку'));
      await tap(find.text('Удалить'));
      expect(store.all(), isEmpty);
      expect(store.comments(group.id), isEmpty);
      expect(db.all(), hasLength(2));
    },
  );

  testWidgets('Rating ranges can be split, named, coloured and saved', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    final oldPrefs = Preferences(db);
    addTearDown(oldPrefs.dispose);
    oldPrefs.set('color1', 'AABBCC');
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(destination('Настройки'));
    final ranges = find.text('Настроить диапазоны оценок');
    await tester.ensureVisible(ranges);
    await tester.pumpAndSettle();
    await tester.tap(ranges, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.traditional);

    await tap(find.byTooltip('Разделить диапазон').first);
    await tap(find.text('0.0 – 1.0'));
    Finder fields() => find.descendant(
      of: find.byType(AlertDialog).last,
      matching: find.byType(TextFormField),
    );
    await tester.enterText(fields().first, 'Низко');
    await tester.enterText(fields().last, '1,2');
    await tester.pumpAndSettle();
    await tap(find.text('Цвет оценки'));
    await tester.enterText(fields().first, '6699EE');
    await tester.pumpAndSettle();
    await tap(find.text('Применить').last);
    await tap(find.text('Применить').last);
    await tap(find.text('Сохранить'));

    final persisted = Preferences(db);
    addTearDown(persisted.dispose);
    expect(persisted.ratingRanges, hasLength(5));
    expect(persisted.ratingLabel(0), 'Низко · 0.0 – 1.2');
    expect(persisted.ratingIndex(1.2), 0);
    expect(persisted.ratingIndex(1.3), 1);
    expect(persisted.ratingRanges.first.hex, '6699EE');
    expect(persisted.ratingRanges[2].hex, 'AABBCC');
  });

  testWidgets(
    'Statistics switches from the daily calendar to the annual recap',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 660);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final first = Entry(
        title: 'Книга',
        category: 9,
        score: 8,
        genres: 'Фантастика',
      );
      db.save(first);
      db.save(
        Entry(
          id: first.id,
          title: first.title,
          category: 9,
          score: 9,
          status: 2,
        ),
      );
      db.save(Entry(title: 'Игра', category: 7, score: 7));
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(destination('Статистика'));
      expect(find.text('Распределение оценок'), findsOneWidget);
      await tap(find.text('Активность'));
      expect(find.text('Календарь активности'), findsOneWidget);
      final today = find.widgetWithText(
        OutlinedButton,
        '${DateTime.now().day}',
      );
      await tester.ensureVisible(today);
      await tester.pumpAndSettle();
      await tap(today);
      expect(find.textContaining('Оценено: 3'), findsOneWidget);
      await tap(find.text('Год'));
      expect(find.text('Активность по месяцам'), findsOneWidget);
      await tap(find.text('Итоги'));
      expect(find.textContaining('Мои итоги'), findsOneWidget);
      expect(find.text('8.0'), findsOneWidget);
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final copy = find.text('Скопировать итоги');
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      await tap(copy);
      expect(copied, contains('Средняя оценка за период: 8.0'));
      await tap(find.byTooltip('Предыдущий период'));
      expect(find.text('8.0'), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Скопировать итоги'),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'Home modules are optional and use compact rows without library cards',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final prefs = Preferences(db);
      addTearDown(prefs.dispose);
      prefs.set('startPage', 'dashboard');
      db.save(
        Entry(title: 'Избранный фильм', favorite: true, score: 9, status: 1),
      );
      db.save(Entry(title: 'Вечерний фильм'));
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      expect(find.text('Избранное'), findsNothing);
      expect(find.byType(LibraryCard), findsNothing);
      expect(find.text('В планах'), findsOneWidget);

      await tester.tap(destination('Настройки'));
      await tester.pumpAndSettle();
      final settingsScroll = find
          .descendant(
            of: find.byType(Settings),
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      final favourites = find.widgetWithText(SwitchListTile, 'Избранное');
      await tester.scrollUntilVisible(
        favourites.hitTestable(),
        150,
        scrollable: settingsScroll,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(favourites);
      await tester.tap(favourites);
      await tester.pumpAndSettle();
      final planned = find.widgetWithText(SwitchListTile, 'В планах');
      await tester.scrollUntilVisible(
        planned.hitTestable(),
        -120,
        scrollable: settingsScroll,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(planned);
      await tester.tap(planned);
      await tester.pumpAndSettle();
      await tester.tap(destination('Главная'));
      await tester.pumpAndSettle();
      expect(find.text('Избранное'), findsOneWidget);
      expect(find.text('В планах'), findsNothing);
      expect(find.text('Показать в библиотеке'), findsOneWidget);
      expect(find.byType(LibraryCard), findsNothing);
    },
  );

  testWidgets(
    'Desktop scrollbar has a separate gutter and the wheel still scrolls covers',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(890, 620);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      for (var i = 0; i < 18; i++) {
        db.save(Entry(title: 'Запись $i'));
      }
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();

      final grid = find.byType(CustomScrollView);
      final scrollbar = find
          .descendant(of: grid, matching: find.byType(RawScrollbar))
          .first;
      final viewport = find
          .descendant(of: scrollbar, matching: find.byType(Viewport))
          .first;
      final track = tester.getRect(scrollbar);
      final content = tester.getRect(viewport);
      expect(track.right - content.right, 12);
      expect(
        find.descendant(
          of: find.byType(LibraryCard),
          matching: find.text('Фильмы'),
        ),
        findsNothing,
      );
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: grid, matching: find.byType(Scrollable)).first,
      );
      await tester.sendEventToBinding(
        PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: content.center,
          scrollDelta: const Offset(0, 240),
        ),
      );
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(0));
    },
  );
}
