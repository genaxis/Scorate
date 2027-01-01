import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:scorate/catalog.dart';
import 'package:scorate/brand.dart';
import 'package:scorate/csv_import.dart';
import 'package:scorate/release_calendar.dart';
import 'package:scorate/csv_import_dialog.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/collection_export.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/timeline.dart';
import 'package:scorate/rankings_store.dart';
import 'package:scorate/preferences.dart';
import 'package:scorate/goals.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scorate/main.dart';
import 'package:scorate/library.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

class PreviewNetwork extends HttpOverrides {}

void main() {
  testWidgets('Brand artwork', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (name, size, painter) in const [
      ('bookmark', Size.square(1024), BookmarkMark()),
      (
        'lettering',
        Size(1500, 320),
        ScorateLettering(Color(0xfff9f6f1), Color(0xffff956c)),
      ),
      (
        'lettering-light',
        Size(1500, 320),
        ScorateLettering(Color(0xff201c20), Color(0xffb03d1d)),
      ),
    ]) {
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: const ValueKey('artwork'),
            child: CustomPaint(size: size, painter: painter),
          ),
        ),
      );
      await expectLater(
        find.byKey(const ValueKey('artwork')),
        matchesGoldenFile('../design/$name.png'),
      );
    }
  }, skip: !const bool.fromEnvironment('PREVIEW'));
  testWidgets('Desktop design preview', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    configureStorage();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 840);
    addTearDown(tester.view.reset);
    for (final font in ['Georgia', 'Bahnschrift', 'Segoe UI']) {
      final f = File(
        'C:/Windows/Fonts/${font.toLowerCase().replaceAll(" ", "")}.ttf',
      );
      final loader = FontLoader(font)
        ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      await loader.load();
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    if (const bool.fromEnvironment('HOME_PREVIEW')) {
      final today = DateUtils.dateOnly(DateTime.now());
      DateTime shift(int days) =>
          DateTime(today.year, today.month, today.day + days);
      for (final (title, category, year, status, progress, total, score) in [
        ('Лето у моря', 0, '2019', 2, 0, 0, 8.5),
        ('Капитан', 0, '2020', 0, 0, 0, null),
        ('Путешествие к центру Земли', 9, '1864', 0, 0, 0, null),
        ('Город за облаками', 4, '2024', 0, 0, 0, null),
        ('Созвездие северных огней', 9, '2025', 1, 132, 260, 8.0),
        ('Затерянный мир', 1, '2021', 1, 6, 10, 9.0),
      ]) {
        db.save(
          Entry(
            title: title,
            releaseDate: category == 4 ? today : null,
            reminderDate: status == 0 && category == 9
                ? shift(1)
                : title == 'Капитан'
                ? shift(2)
                : null,
            category: category,
            year: year,
            tags: switch (category) {
              1 => 'sci-fi, приключения',
              9 => 'классика, фантастика',
              4 => 'фантастика, анимация',
              _ => 'на выходные',
            },
            status: status,
            progress: progress,
            total: total,
            season: category == 1 ? 2 : 0,
            description: category == 1
                ? 'Экспедиция отправляется на поиски затерянного плато, где время словно остановилось.'
                : '',
            genres: category == 1 ? 'Приключения, фантастика' : '',
            notes: category == 1 ? 'Вернуться к седьмой серии в выходные.' : '',
            score: score,
            criteria: category == 1
                ? const {
                    'Сюжет': [9.0, 2.0],
                    'Музыка': [8.0, 1.0],
                  }
                : const {},
          ),
        );
      }
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> capture(String name) => expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('../.tools/$name.png'),
      );
      if (const bool.fromEnvironment('COMPARE_PREVIEW')) {
        final previous = DateTime(
          today.year,
          today.month - 1,
          15,
        ).microsecondsSinceEpoch;
        final entries = db.all();
        for (final (i, entry) in entries.take(4).indexed) {
          if (i < 2) {
            db.db.execute('UPDATE entries SET created=? WHERE id=?', [
              previous,
              entry.id,
            ]);
          }
          db.db.execute('INSERT INTO history VALUES(?,?,?)', [
            entry.id,
            previous,
            6 + i,
          ]);
          if (i < 3) {
            db.db.execute('INSERT INTO entry_activity VALUES(?,?,?)', [
              entry.id,
              previous,
              'completed',
            ]);
          }
          if (i == 0) {
            db.db.execute('INSERT INTO entry_activity VALUES(?,?,?)', [
              entry.id,
              previous,
              'progress',
            ]);
          }
        }
        await tester.tap(find.byKey(const ValueKey('navigation-2')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Сравнение'));
        await tester.pumpAndSettle();
        await capture('period-comparison');
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        await capture('period-compact');
        return;
      }
      await capture('library-view');
      await tester.tap(find.text('Список'));
      await tester.pumpAndSettle();
      await capture('list-view');
      await tester.tap(find.text('Таблица'));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey('resize-title')),
        const Offset(108, 0),
      );
      await tester.pumpAndSettle();
      await capture('table-view');
      await tester.tap(find.text('Затерянный мир'));
      await tester.pumpAndSettle();
      await capture('progress-panel');
      await tester.drag(
        find.byKey(const ValueKey('sort-score')),
        const Offset(-460, 0),
      );
      await tester.pumpAndSettle();
      await capture('table-panel');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Обложки'));
      await tester.pumpAndSettle();
      for (final target in [
        find.byTooltip('Инструменты библиотеки'),
        find.text('Смотреть дальше'),
        find.text('Добавить из планов'),
        find.text('Выбрать все').last,
        find.text('Применить'),
      ]) {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('../.tools/queue.png'),
      );
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Инструменты библиотеки'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Менеджер тегов'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('../.tools/tags.png'),
      );
      await tester.tap(find.byKey(const ValueKey('edit-tag-sci-fi')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('tag-name')),
        'фантастика',
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog).last,
        matchesGoldenFile('../.tools/tag-merge.png'),
      );
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Закрыть'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Затерянный мир'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Открыть страницу'));
      await tester.pumpAndSettle();
      await capture('entry-view');
      await tester.tap(find.text('Редактировать').last);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('../.tools/editor-view.png'),
      );
      await tester.ensureVisible(find.text('Добавить критерий оценки'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('../.tools/criteria-view.png'),
      );
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('navigation-3')));
      await tester.pumpAndSettle();
      await capture('settings-view');
      final desktopSize = tester.view.physicalSize;
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await capture('settings-compact');
      tester.view.physicalSize = desktopSize;
      await tester.pumpAndSettle();
      final settingsField = find.byKey(const ValueKey('settings-search'));
      await tester.enterText(settingsField, 'карточек');
      await tester.pumpAndSettle();
      await capture('settings-search');
      await tester.enterText(settingsField, '');
      await tester.pumpAndSettle();
      final templates = find.text('Шаблоны критериев');
      await tester.ensureVisible(templates);
      await tester.pumpAndSettle();
      await tester.tap(templates);
      await tester.pumpAndSettle();
      final games = find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text('Игры'),
      );
      await tester.ensureVisible(games);
      await tester.tap(games);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('../.tools/criteria-template.png'),
      );
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      final groups = CollectionStore(db.db);
      final novel = db.all().firstWhere(
        (e) => e.title == 'Созвездие северных огней',
      );
      final series = db.all().firstWhere((e) => e.category == 1);
      final now = DateTime.now();
      for (final (id, hour, category, progress, total) in [
        (series.id, 16, 1, 7, 10),
        (series.id, 17, 1, 8, 10),
        (series.id, 18, 1, 9, 10),
        (novel.id, 20, 9, 168, 260),
      ]) {
        db.db.execute('INSERT INTO entry_diary VALUES(?,?,?,?,?,?,?,?)', [
          id,
          DateTime(
            now.year,
            now.month,
            now.day - 1,
            hour,
            15,
          ).microsecondsSinceEpoch,
          category,
          1,
          1,
          category == 1 ? 2 : 0,
          progress,
          total,
        ]);
      }
      db.saveEventNote(
        db.timeline(entryId: novel.id).last,
        'Наконец стало понятно, зачем героиня каждый вечер возвращалась к маяку. Хочется перечитать первую главу.',
      );
      db.saveEventNote(
        db.timeline(entryId: series.id).first,
        'Зацепила сцена на плато. Продолжу в выходные.',
      );
      groups.saveRule('С оценкой от 8', const FilterPreset(minScore: 8));
      for (final name in ['На выходные', 'Истории о путешествиях']) {
        final id = groups.save(
          name: name,
          description: '',
          franchise: name.startsWith('Истории'),
          cover: null,
        );
        groups.addMembers(id, [series.id, novel.id]);
        if (name == 'На выходные') {
          groups.saveComment(
            id,
            series.id,
            'Посмотреть две серии в субботу. Финал оставлю на воскресенье.',
          );
          groups.saveComment(
            id,
            novel.id,
            'Перечитать первую главу перед развязкой — там есть подсказка про маяк.',
          );
        }
      }
      for (final (index, name) in [
        (1, 'catalog'),
        (5, 'collections'),
        (7, 'diary'),
        (2, 'statistics'),
      ]) {
        await tester.tap(find.byKey(ValueKey('navigation-$index')));
        await tester.pumpAndSettle();
        if (index == 7) {
          await tester.tap(find.text('Все события'));
          await tester.pumpAndSettle();
          await expectLater(
            find.byType(Overlay).first,
            matchesGoldenFile('../.tools/diary-menu.png'),
          );
          await tester.tap(find.text('Прогресс').last);
          await tester.pumpAndSettle();
        }
        await capture('$name-view');
        if (index == 5) {
          await tester.tap(find.text('На выходные'));
          await tester.pumpAndSettle();
          await capture('collection-comments');
          await tester.tap(find.byTooltip('Экспорт подборки'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Комментарии'));
          await tester.pumpAndSettle();
          await expectLater(
            find.byType(AlertDialog),
            matchesGoldenFile('../.tools/collection-export.png'),
          );
          final group = groups.all().firstWhere((g) => g.name == 'На выходные');
          final ctx = tester.element(find.byType(AlertDialog));
          final comments = groups.comments(group.id);
          final rows = [
            for (final e in groups.entriesFor(group, db.all()))
              (
                title: e.title,
                detail: '${ctx.types[e.category]} · ${e.year}',
                score: e.score?.toStringAsFixed(1),
                comment: comments[e.id],
              ),
          ];
          final poster = CollectionPoster.draw(
            Theme.of(ctx).colorScheme,
            group.name,
            'Коллекция',
            rows,
            true,
            0,
          )!;
          await tester.runAsync(() async {
            await File(
              '.tools/collection-example.png',
            ).writeAsBytes(await poster.png());
            await File(
              '.tools/collection-example.md',
            ).writeAsString(collectionMarkdown(group.name, rows, true));
          });
          poster.picture.dispose();
          await tester.tap(find.text('Закрыть'));
          await tester.pumpAndSettle();
        }
        if (index == 7) {
          await tester.enterText(
            find.byKey(const ValueKey('diary-search')),
            'маяку',
          );
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pumpAndSettle();
          await capture('diary-search');
        }
      }
      final rankings = RankingsStore(db.db);
      final boardId = rankings.createBoard('Мои фавориты');
      final ids = db.all().map((entry) => entry.id).toList();
      rankings.editBoard(boardId, (board) {
        board.setEntries(ids.toSet(), ids);
        for (final (i, id) in ids.indexed) {
          board.move(id, board.ranks[i ~/ 2].id);
        }
      });
      await tester.tap(find.byKey(const ValueKey('navigation-6')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Мои фавориты'));
      await tester.pumpAndSettle();
      await capture('tiers-view');
      await tester.tap(find.text('Дуэли'));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(OutlinedButton),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await capture('duels-view');
      await tester.tap(find.byKey(const ValueKey('navigation-4')));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('../.tools/home.png'),
      );
      final homeSize = tester.view.physicalSize;
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await capture('home-compact');
      tester.view.physicalSize = homeSize;
      await tester.pumpAndSettle();
      await tester.tap(find.text('Календарь релизов'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('../.tools/release-calendar.png'),
      );
      await tester.tap(find.text('Закрыть'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Завершить и оценить').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Вчера'));
      await tester.enterText(
        find.byKey(const ValueKey('completion-rating')),
        '9,5',
      );
      await tester.enterText(
        find.byKey(const ValueKey('completion-note')),
        'Финал хочется пересмотреть ещё раз.',
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('../.tools/completion.png'),
      );
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Настроить'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('../.tools/home-settings.png'),
      );
      await tester.tap(
        find
            .descendant(of: find.byType(AlertDialog), matching: find.text('3'))
            .first,
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Overlay).first,
        matchesGoldenFile('../.tools/home-count.png'),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final prefs = Preferences(db);
      addTearDown(prefs.dispose);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open-goals')));
      await tester.pumpAndSettle();
      for (final g in Goal.values) {
        await tester.enterText(find.byKey(ValueKey(g)), g.annual ? '40' : '3');
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      await capture('goals');
      for (final (palette, mode, density, style, scale) in [
        ('lavender', 'dark', 'compact', 'flat', '110'),
        ('lagoon', 'light', 'spacious', 'square', '120'),
        ('amber', 'dark', 'normal', 'rounded', '100'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        prefs.set('palette', palette);
        prefs.set('mode', mode);
        prefs.set('density', density);
        prefs.set('cardStyle', style);
        prefs.set('textPercent', scale);
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        await capture('palette-$palette');
      }
      await tester.pumpWidget(const SizedBox());
      prefs.saveAll({
        'palette': 'classic',
        'density': 'normal',
        'textPercent': '100',
      });
      final game = Entry(
        title: 'Маяк на краю света',
        category: 7,
        status: 2,
        score: 9.5,
        year: '2023',
        progress: 24,
        total: 24,
      );
      db.save(game);
      db.db.execute('DELETE FROM entry_diary WHERE entry_id=?', [game.id]);
      db.db.execute('DELETE FROM history WHERE id=?', [game.id]);
      for (final (year, month, day, previous, status, score, note) in [
        (2024, 6, 2, 0, 1, null, ''),
        (
          2024,
          6,
          20,
          1,
          2,
          8.0,
          'Больше всего запомнилась дорога к маяку. В следующий раз хочу исследовать северный берег.',
        ),
        (2025, 9, 4, 2, 5, null, ''),
        (
          2025,
          9,
          19,
          5,
          2,
          8.5,
          'Нашёл старую лодку и добрался до острова. Кажется, я всё ещё не знаю всей истории.',
        ),
        (2026, 1, 7, 2, 5, null, ''),
        (
          2026,
          1,
          29,
          5,
          2,
          9.5,
          'На этот раз прочитал все письма смотрителя. Теперь совсем иначе воспринимаю финал.',
        ),
      ]) {
        final time = DateTime(year, month, day).microsecondsSinceEpoch;
        db.db.execute('INSERT INTO entry_diary VALUES(?,?,?,?,?,?,?,?)', [
          game.id,
          time,
          7,
          previous,
          status,
          0,
          status == 2 ? 24 : 0,
          24,
        ]);
        if (score != null) {
          db.db.execute('INSERT INTO history VALUES(?,?,?)', [
            game.id,
            time,
            score,
          ]);
          db.db.execute('INSERT INTO diary_notes VALUES(?,?,?)', [
            game.id,
            time,
            note,
          ]);
        }
      }
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      await tester.tap(find.text(game.title));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Открыть страницу'));
      await tester.pumpAndSettle();
      await capture('run-history');
      await tester.ensureVisible(find.text('Сравнить впечатления'));
      await tester.tap(find.text('Сравнить впечатления'));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(AlertDialog),
        matchesGoldenFile('../.tools/run-comparison.png'),
      );
      await tester.pumpWidget(const SizedBox());
      final pick = picks.first;
      final cover = const bool.fromEnvironment('LIVE')
          ? await tester.runAsync(
              () => HttpOverrides.runWithHttpOverrides(
                () => downloadCover(pick.poster),
                PreviewNetwork(),
              ),
            )
          : null;
      db.save(
        Entry(
          title: 'Интерстеллар',
          year: pick.year,
          status: 2,
          source: pick.storedSource,
          credits: pick.detail,
          score: 9,
        ),
        image: cover,
      );
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('navigation-1')));
      await tester.pumpAndSettle();
      if (const bool.fromEnvironment('LIVE')) {
        final cache = tester.widget<Catalog>(find.byType(Catalog)).cache;
        await tester.runAsync(
          () => HttpOverrides.runWithHttpOverrides(() async {
            await Future.wait(picks.take(4).map((h) => cache.load(h.poster)));
          }, PreviewNetwork()),
        );
        await tester.tap(find.text('Повторить'));
        await tester.pumpAndSettle();
      }
      await tester.runAsync(() async {
        final context = tester.element(find.byType(Scaffold));
        for (final image in tester.widgetList<Image>(find.byType(Image))) {
          if (!context.mounted) return;
          await precacheImage(image.image, context, onError: (_, _) {});
        }
      });
      await tester.pumpAndSettle();
      await capture('catalog-quick');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Dialog).last,
        matchesGoldenFile('../.tools/search-palette.png'),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Вне библиотеки'));
      await tester.pumpAndSettle();
      expect(find.text('Интерстеллар'), findsNothing);
      await capture('catalog-unowned');
      await tester.tap(find.text('Вне библиотеки'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await capture('catalog-compact');
      tester.view.physicalSize = const Size(1280, 840);
      await tester.pumpAndSettle();
      if (const bool.fromEnvironment('LIVE')) {
        final cache = tester.widget<Catalog>(find.byType(Catalog)).cache;
        final retry = tester.widget<TextButton>(
          find.widgetWithText(TextButton, 'Повторить'),
        );
        await tester.runAsync(
          () => HttpOverrides.runWithHttpOverrides(() async {
            await (retry.onPressed as Future<void> Function())();
            final feed = cache.read('ru:0:featured', '')!;
            await Future.wait(feed.take(7).map((h) => cache.load(h.poster)));
          }, PreviewNetwork()),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final context = tester.element(find.byType(Scaffold));
          for (final image in tester.widgetList<Image>(find.byType(Image))) {
            if (!context.mounted) return;
            await precacheImage(image.image, context, onError: (_, _) {});
          }
        });
        await tester.pumpAndSettle();
        await capture('catalog-featured');
        await tester.tap(find.byTooltip('Режим каталога'));
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(Overlay).first,
          matchesGoldenFile('../.tools/catalog-mode.png'),
        );
        await tester.tap(find.text('Страницы'));
        await tester.pumpAndSettle();
        await capture('catalog-pages');
        tester
            .widget<Home>(find.byType(Home))
            .prefs
            .set('catalogNavigation', 'scroll');
        await tester.pumpAndSettle();
        final pointer = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await pointer.addPointer(
          location: tester.getCenter(find.byTooltip('Обновить подборку')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        await capture('catalog-refresh-hover');
        await pointer.moveTo(
          tester.getCenter(find.text('В планы').first) - const Offset(190, 0),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        await capture('catalog-card-hover');
        await pointer.removePointer();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Поиск по жанру'));
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(Overlay).first,
          matchesGoldenFile('../.tools/genre-picker.png'),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        final home = tester.widget<Home>(find.byType(Home));
        home.prefs.set('mode', 'light');
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        await capture('catalog-light');
        tester.view.physicalSize = const Size(1280, 840);
        home.prefs.set('mode', 'dark');
        await tester.pumpAndSettle();
        final featured = cache.read('ru:0:featured', '')!;
        for (final (category, text, file) in [
          ('Игры', '', 'catalog-games'),
          ('Другие', 'Ван пис', 'catalog-one-piece'),
          ('Другие', 'удивительныйцифровой цирк', 'catalog-circus'),
        ]) {
          await tester.tap(find.text(category).first);
          await tester.pumpAndSettle();
          if (text.isNotEmpty) {
            await tester.enterText(
              find.byKey(const ValueKey('catalog-query')),
              text,
            );
            await tester.pumpAndSettle();
          }
          final action = text.isEmpty
              ? tester
                    .widget<TextButton>(
                      find.widgetWithText(TextButton, 'Повторить'),
                    )
                    .onPressed
              : tester
                    .widget<FilledButton>(
                      find.widgetWithText(FilledButton, 'Найти'),
                    )
                    .onPressed;
          await tester.runAsync(
            () => HttpOverrides.runWithHttpOverrides(() async {
              await (action as Future<void> Function())();
              final page = cache.read(
                text.isEmpty ? 'ru:7:featured' : 'ru:-1:search',
                text,
              )!;
              if (file == 'catalog-circus') {
                expect(page.first.title, 'Удивительный цифровой цирк');
                expect(page.first.category, 6);
              }
              await Future.wait(page.take(7).map((h) => cache.load(h.poster)));
            }, PreviewNetwork()),
          );
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final context = tester.element(find.byType(Scaffold));
            for (final image in tester.widgetList<Image>(find.byType(Image))) {
              if (!context.mounted) return;
              await precacheImage(image.image, context, onError: (_, _) {});
            }
          });
          await tester.pumpAndSettle();
          await capture(file);
        }
        for (final hit in featured.take(4)) {
          final bytes = await cache.load(hit.poster);
          db.save(hit.entry, image: bytes);
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final context = tester.element(find.byType(Scaffold));
          for (final image in tester.widgetList<Image>(find.byType(Image))) {
            if (!context.mounted) return;
            await precacheImage(image.image, context, onError: (_, _) {});
          }
        });
        await tester.pumpAndSettle();
        await capture('library-posters');
      }
      final temp = Directory.systemTemp.createTempSync('scorate-diary-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final path = '${temp.path}/import.sqlite';
      final target = Library(sqlite3.open(path));
      target.save(Entry(title: 'Интерстеллар', year: '2014', score: 9));
      target.db.dispose();
      final sheet = CsvSheet.parse(
        'Date,Name,Year,Letterboxd URI,Rating,Rewatch,Tags,Watched Date\n'
        '2025-03-11,Прибытие,2016,,4.5,Yes,фантастика,2025-03-10\n'
        '2024-12-01,Интерстеллар,2014,,5,Yes,,2024-11-30\n'
        '2023-08-03,Идеальные дни,2023,,4,,,2023-08-02\n'
        '2022-01-01,Прибытие,2016,,4,,,2021-12-30\n'
        '2020-06-02,Любовное настроение,2000,,4.5,,,2020-06-01',
      );
      showDialog<CsvPlan>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) => CsvImportDialog(sheet, path),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Dialog),
        matchesGoldenFile('../.tools/letterboxd-profile.png'),
      );
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Предпросмотр'),
      );
      await tester.runAsync(() async {
        await (button.onPressed as Future<void> Function())();
      });
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Dialog),
        matchesGoldenFile('../.tools/letterboxd-preview.png'),
      );
      Navigator.pop(tester.element(find.byType(Dialog)));
      await tester.pumpAndSettle();
      DateTime date(int day) => DateTime(now.year, now.month, day);
      final plans = [
        Entry(
          title: 'Северное сияние',
          releaseDate: date(8),
          reminderDate: date(7),
        ),
        Entry(title: 'За горизонтом', releaseDate: date(14)),
        Entry(title: 'Город у моря', reminderDate: date(21)),
      ];
      showDialog<Entry>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) => ReleaseCalendar(plans),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Экспорт .ics'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile).at(3));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Dialog).last,
        matchesGoldenFile('../.tools/calendar-export.png'),
      );
      File('.tools/calendar-example.ics').writeAsStringSync(
        calendarIcs(
          planEvents(plans, date(1), date(29)).where((e) => e.day.day != 14),
          release: 'Выход',
          reminder: 'Напоминание',
          generated: now,
        ),
      );
      return;
    }
    for (final hit in picks.take(4)) {
      final i = picks.indexOf(hit);
      final cover = const bool.fromEnvironment('LIVE')
          ? await tester.runAsync(
              () => HttpOverrides.runWithHttpOverrides(
                () => downloadCover(hit.poster),
                PreviewNetwork(),
              ),
            )
          : null;
      db.save(
        Entry(
          title: pickNames[hit.title] ?? hit.title,
          category: 0,
          year: hit.year,
          score: [10.0, 8.5, 5.5, 2.0][i],
          status: 2,
        ),
        image: cover,
      );
    }
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final context = tester.element(find.byType(Scaffold));
      for (final image in tester.widgetList<Image>(find.byType(Image))) {
        if (!context.mounted) return;
        await precacheImage(image.image, context);
      }
    });
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('../.tools/library.png'),
    );
    await tester.tap(find.text('Редактирование'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выбрать все'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Автозаполнение'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(AlertDialog),
      matchesGoldenFile('../.tools/batch.png'),
    );
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Снять выделение'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Прибытие'));
    await tester.tap(find.text('Интерстеллар'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('../.tools/selection.png'),
    );
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('../.tools/settings.png'),
    );
  }, skip: !const bool.fromEnvironment('PREVIEW'));
}
