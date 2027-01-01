import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:scorate/catalog.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

class _Client extends Fake implements HttpClient {
  final requests = <Uri>[];
  @override
  set userAgent(String? value) {}
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests.add(url);
    if (url.path.contains('search=Slow')) {
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return _Request(url);
  }

  @override
  void close({bool force = false}) {}
}

class _Request extends Fake implements HttpClientRequest {
  final Uri url;
  _Request(this.url);
  @override
  Future<HttpClientResponse> close() async => _Response(url);
}

class _Response extends Fake implements HttpClientResponse {
  final Uri url;
  _Response(this.url);
  static bool failRetry = false;
  static bool offline = false;
  @override
  int get statusCode =>
      offline ||
          url.host == 'broken.example' ||
          failRetry && url.path.contains('search=Retry')
      ? 503
      : 200;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    if (url.host == 'posters.example') {
      return Stream<List<int>>.value(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAIAAAA2iEnWAAAAEklEQVR4nGP43+D0v8GJAYUCAHMCCoee+aXoAAAAAElFTkSuQmCC',
        ),
      ).listen(
        onData,
        onDone: onDone,
        onError: onError,
        cancelOnError: cancelOnError,
      );
    }
    final json = url.host == 'v3.sg.media-imdb.com'
        ? {
            'd': [
              {'id': 'tt9999999', 'l': 'Другое', 'y': 1999, 'qid': 'movie'},
              {
                'id': 'tt5753856',
                'l': 'Dark',
                'y': 2017,
                'qid': 'tvSeries',
                's': 'Cast',
              },
            ],
          }
        : url.path == '/api/appdetails'
        ? {
            '1145360': {
              'success': true,
              'data': {
                'steam_appid': 1145360,
                'name': 'Hades',
                'release_date': {'date': '17 Sep, 2020'},
                'short_description': 'Побег из подземного мира',
              },
            },
          }
        : url.path == '/api/featured/'
        ? {
            'featured_win': [
              for (var i = 1; i <= 12; i++)
                {'type': 0, 'name': 'Game $i', 'id': i},
            ],
          }
        : url.path == '/search/results/'
        ? {
            'items': [
              for (
                var i = 8 + int.parse(url.queryParameters['start']!);
                i <= 32 + int.parse(url.queryParameters['start']!);
                i++
              )
                {
                  'name': 'Game $i',
                  'logo': 'https://broken.example/apps/$i/poster.jpg',
                },
            ],
          }
        : url.path.contains('search=Pages')
        ? {
            'metas': [
              for (var i = 1; i <= 20; i++)
                {
                  'name':
                      'Page item ${url.path.contains('skip=20') ? i + 20 : i}',
                  'id': 'tt${url.path.contains('skip=20') ? i + 20 : i}',
                  'genre': ['Drama'],
                },
            ],
          }
        : url.path.contains('search=Saved')
        ? {
            'metas': [
              for (final i in [1, 2])
                {
                  'name': 'Cached $i',
                  'id': 'tt900000$i',
                  'poster': 'http://posters.example/p.png',
                },
            ],
          }
        : url.path.contains('search=None')
        ? {'metas': []}
        : url.path.contains('search=Poster')
        ? {
            'metas': [
              {
                'name':
                    'Очень длинное название фильма, которое должно оставаться читаемым даже в узком окне и никогда не перекрывать кнопки',
                'id': 'tt9999990',
                'poster': 'https://broken.example/art',
              },
              {'name': 'Без постера', 'id': 'tt9999991'},
            ],
          }
        : url.path.contains('search=Twin')
        ? {
            'metas': [
              {'name': 'Twin', 'id': 'tt001', 'releaseInfo': '1995'},
              {'name': 'Twin', 'id': 'tt002', 'releaseInfo': '2020'},
            ],
          }
        : url.path.contains('search=Retry')
        ? {
            'metas': [
              {'name': 'Retry', 'id': 'tt003', 'releaseInfo': '2024'},
            ],
          }
        : url.path.contains('/catalog/')
        ? {
            'metas': [
              {
                'name': 'Выбранный сериал',
                'id': 'tt1234567',
                'releaseInfo': '2017',
              },
            ],
          }
        : {
            'meta': {
              'director': ['Автор'],
              'genre': ['Mystery'],
              'description': 'Описание',
            },
          };
    return Stream<List<int>>.value(utf8.encode(jsonEncode(json))).listen(
      onData,
      onDone: onDone,
      onError: onError,
      cancelOnError: cancelOnError,
    );
  }
}

void main() {
  testWidgets('Typing searches once and load size applies to both modes', (
    tester,
  ) async {
    configureStorage();
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    final client = _Client();
    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('navigation-1')));
      final field = find.byKey(const ValueKey('catalog-query'));
      await tester.enterText(field, 'Slow');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('Предыдущие результаты'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Ищем произведения…'), findsOneWidget);
      await tester.enterText(field, 'Pag');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(field, 'Pages');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Page item 1'), findsOneWidget);
      expect(
        client.requests.where((r) => r.path.contains('/search=Pag')),
        hasLength(1),
      );
      await tap(find.text('10'));
      await tap(find.widgetWithText(MenuItemButton, '5'));
      final saved = Preferences(db);
      addTearDown(saved.dispose);
      expect(saved.catalogSize, 5);
      final list = find.descendant(
        of: find.byType(Catalog),
        matching: find.byType(ListView),
      );
      expect(tester.widget<ListView>(list).semanticChildCount, 6);
      await tap(find.byTooltip('Режим каталога'));
      await tap(find.text('Страницы'));
      expect(tester.widget<ListView>(list).semanticChildCount, 5);
      await tap(find.byTooltip('Следующая страница'));
      expect(find.text('Page item 6'), findsOneWidget);
      await tap(field);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pumpAndSettle();
      expect(find.text('Page item 1'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      expect(find.text('Page item 6'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    }, createHttpClient: (_) => client);
  });
  testWidgets(
    'Offline search finds built-in picks by alternate and compact names',
    (tester) async {
      configureStorage();
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      _Response.offline = true;
      addTearDown(() => _Response.offline = false);
      final client = _Client();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('navigation-1')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Другие'));
        await tester.pumpAndSettle();
        for (final (query, title) in [
          ('murderdrones', 'Дроны-убийцы'),
          ('цифровойцирк', 'Удивительный цифровой цирк'),
        ]) {
          await tester.enterText(
            find.byKey(const ValueKey('catalog-query')),
            query,
          );
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pumpAndSettle();
          expect(find.text(title), findsOneWidget);
          expect(find.textContaining('Подборка Scorate'), findsOneWidget);
        }
      }, createHttpClient: (_) => client);
    },
  );
  testWidgets(
    'Steam page four fills across overlapping batches before clicking Next',
    (tester) async {
      configureStorage();
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final client = _Client();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await tap(find.byKey(const ValueKey('navigation-1')));
        await tap(find.text('Игры'));
        await tap(find.byTooltip('Режим каталога'));
        await tap(find.text('Страницы'));
        final next = find.byTooltip('Следующая страница');
        await tap(next);
        expect(find.text('Game 11'), findsOneWidget);
        await tap(next);
        expect(find.text('Game 21'), findsOneWidget);
        expect(
          client.requests
              .where((r) => r.path == '/search/results/')
              .map((r) => r.queryParameters['start']),
          ['0', '25'],
        );
        await tap(next);
        expect(find.text('Страница 4'), findsOneWidget);
        expect(find.text('Game 31'), findsOneWidget);
        final list = find.descendant(
          of: find.byType(Catalog),
          matching: find.byType(ListView),
        );
        expect(tester.widget<ListView>(list).semanticChildCount, 10);
        await tap(next);
        expect(find.text('Game 41'), findsOneWidget);
        await tap(find.byTooltip('Предыдущая страница'));
        expect(find.text('Game 31'), findsOneWidget);
      }, createHttpClient: (_) => client);
    },
  );
  testWidgets(
    'Pages, remote continuation, infinite scroll and persisted mode',
    (tester) async {
      configureStorage();
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final client = _Client();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await tap(find.byKey(const ValueKey('navigation-1')));
        await tester.enterText(
          find.byKey(const ValueKey('catalog-query')),
          'Pages',
        );
        await tester.pumpAndSettle();
        await tap(find.text('Найти'));
        await tap(find.byTooltip('Режим каталога'));
        await tap(find.text('Страницы'));
        expect(find.text('Страница 1'), findsOneWidget);
        expect(
          tester.widget<Catalog>(find.byType(Catalog)).prefs.catalogPages,
          isTrue,
        );
        await tap(find.byTooltip('Следующая страница'));
        expect(find.text('Page item 11'), findsOneWidget);
        await tap(find.byTooltip('Следующая страница'));
        expect(find.text('Page item 21'), findsOneWidget);
        await tap(find.byTooltip('Предыдущая страница'));
        expect(find.text('Page item 11'), findsOneWidget);
        await tap(find.byTooltip('Режим каталога'));
        await tap(find.text('Бесконечная прокрутка'));
        expect(find.text('Страница 2'), findsNothing);
        final list = find.descendant(
          of: find.byType(Catalog),
          matching: find.byType(ListView),
        );
        final state = tester.state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        );
        for (var i = 0; i < 4; i++) {
          state.position.jumpTo(state.position.maxScrollExtent);
          await tester.pumpAndSettle();
        }
        expect(client.requests.any((r) => r.path.contains('skip=40')), isTrue);
      }, createHttpClient: (_) => client);
    },
  );
  testWidgets(
    'Genre picker searches the active category and shows translated genres',
    (tester) async {
      configureStorage();
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final client = _Client();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(library, Directory.systemTemp));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('navigation-1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Поиск по жанру'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Боевик').last);
        await tester.pumpAndSettle();
        expect(
          client.requests.any((r) => r.path.endsWith('/genre=Action.json')),
          isTrue,
        );
        expect(find.text('Детектив'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, createHttpClient: (_) => client);
    },
  );
  test(
    'Opened details survive restart and late responses cannot replace a newer search',
    () {
      configureStorage();
      final folder = Directory.systemTemp.createTempSync('scorate-details-');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = '${folder.path}/cache.sqlite';
      const slot = 'ru:15:search';
      const first = Hit('Track A', 15, '', 'Album', source: 'Deezer', id: '42');
      const second = Hit(
        'Track B',
        15,
        '',
        'Album',
        source: 'Deezer',
        id: '42',
      );
      const info = Hit(
        'Track B',
        15,
        '2024',
        'Album',
        source: 'Deezer · 42',
        genres: 'Rock',
      );
      final cache = CatalogCache(path);
      cache.save(slot, 'Album', [first, second]);
      cache.rememberDetails(second, info);
      cache.close();
      final reopened = CatalogCache(path);
      expect(reopened.lastSearch('ru', 15), 'Album');
      expect(reopened.lastSearch('en', 15), isNull);
      expect(reopened.lastSearch('ru', 0), isNull);
      final page = reopened.read(slot, 'Album')!;
      expect(reopened.detailsFor(page.first), isNull);
      expect(reopened.detailsFor(page.last)?.genres, 'Rock');
      expect(reopened.detailsFor(page.last)?.storedSource, 'Deezer · 42');
      reopened.save(slot, 'Track A', [first]);
      reopened.rememberDetails(page.last, info);
      reopened.close();
      final latest = CatalogCache(path);
      addTearDown(latest.close);
      expect(latest.read(slot, 'Album'), isNull);
      expect(latest.lastSearch('ru', 15), 'Track A');
      expect(latest.read(slot, 'Track A')!.single.title, 'Track A');
    },
  );

  for (final (cached, opened) in [
    (false, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets(
      'Preview survives disconnect in quick add and editor (cached: $cached, details: $opened)',
      (tester) async {
        configureStorage();
        final db = Library(sqlite3.openInMemory());
        addTearDown(db.db.dispose);
        final client = _Client();
        addTearDown(() => _Response.offline = false);
        await HttpOverrides.runZoned(() async {
          await tester.pumpWidget(Scorate(db, Directory.systemTemp));
          await tester.pumpAndSettle();
          Future<void> tap(Finder f) async {
            await tester.ensureVisible(f);
            await tester.pumpAndSettle();
            await tester.tap(f);
            await tester.pumpAndSettle();
          }

          await tap(find.byKey(const ValueKey('navigation-1')));
          final cache = tester.widget<Catalog>(find.byType(Catalog)).cache;
          final bytes = await tester.runAsync(
            () => HttpOverrides.runZoned(() async {
              final both = await Future.wait([
                cache.load('http://posters.example/p.png'),
                cache.load('//posters.example/p.png'),
              ]);
              expect(both.first, same(both.last));
              return both.first;
            }, createHttpClient: (_) => client),
          );
          expect(bytes, isNotNull);
          await tester.enterText(
            find.byKey(const ValueKey('catalog-query')),
            'Saved',
          );
          await tap(find.text('Найти'));
          if (opened) {
            for (final index in [0, 1]) {
              await tap(find.byTooltip('Подробности').at(index));
              expect(find.text('Описание'), findsOneWidget);
              await tap(find.byTooltip('Скрыть подробности'));
            }
          }
          _Response.offline = true;
          if (cached) await tap(find.text('Найти'));
          final requests = client.requests.length;
          if (cached) {
            await tap(find.byTooltip('Подробности').first);
            expect(find.text('Описание'), findsOneWidget);
            await tap(find.byTooltip('Скрыть подробности'));
          }
          await tap(find.text('В планы').first);
          expect(db.cover(db.all().single.id), bytes);
          await tap(find.text('Cached 2'));
          await tap(find.text('Сохранить'));
          expect(db.all(), hasLength(2));
          if (opened) expect(client.requests, hasLength(requests));
          for (final entry in db.all()) {
            expect(db.cover(entry.id), bytes);
            if (opened) expect(entry.description, 'Описание');
          }
          expect(
            client.requests
                .where((r) => r.host == 'posters.example')
                .single
                .scheme,
            'https',
          );
        }, createHttpClient: (_) => client);
      },
    );
  }
  testWidgets(
    'A missing cover can be saved after reconnect without replacing personal artwork',
    (tester) async {
      configureStorage();
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final client = _Client();
      addTearDown(() => _Response.offline = false);
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('navigation-1')));
        await tester.pumpAndSettle();
        final cache = tester.widget<Catalog>(find.byType(Catalog)).cache;
        const hit = Hit(
          'Offline',
          0,
          '2026',
          '',
          source: 'Cinemeta',
          id: 'tt9000001',
          poster: 'https://posters.example/p.png',
        );
        cache.save('ru:0:search', 'Offline', [hit]);
        _Response.offline = true;
        await tester.enterText(
          find.byKey(const ValueKey('catalog-query')),
          'Offline',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Найти'));
        await tester.pumpAndSettle();
        final count = client.requests.length;
        await tester.tap(find.text('В планы'));
        await tester.pumpAndSettle();
        expect(client.requests, hasLength(count));
        final saved = db.all().single;
        expect(db.cover(saved.id), isNull);
        await tester.pump(const Duration(seconds: 8));
        await tester.pumpAndSettle();
        _Response.offline = false;
        final bytes = await tester.runAsync(
          () => HttpOverrides.runZoned(
            () => cache.load(hit.poster),
            createHttpClient: (_) => client,
          ),
        );
        expect(bytes, isNotNull);
        final save = find.byTooltip('Сохранить обложку в библиотеке');
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(db.cover(saved.id), bytes);
        expect(save, findsNothing);
        expect(
          db.completeCover(
            saved.id,
            db.find(saved.id)!.updated,
            bytes!,
            onlyMissing: true,
          ),
          isFalse,
        );
      }, createHttpClient: (_) => client);
    },
  );
  testWidgets(
    'Featured and exact search cache, offline retry, keyboard and poster states',
    (tester) async {
      configureStorage();
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      addTearDown(() => _Response.offline = false);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final client = _Client();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        final field = find.byKey(const ValueKey('catalog-query'));
        Future<void> search(String text) async {
          await tester.enterText(field, text);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
        }

        await tap(find.byKey(const ValueKey('navigation-1')));
        expect(find.textContaining('Популярное'), findsOneWidget);
        _Response.offline = true;
        await tap(find.byTooltip('Обновить подборку'));
        expect(find.textContaining('Сохранённая выдача'), findsOneWidget);
        expect(find.text('Выбранный сериал'), findsOneWidget);
        await tap(find.text('Книги'));
        expect(find.text('Солярис'), findsOneWidget);
        await tap(find.text('Фильмы'));
        _Response.offline = false;
        await tap(find.text('Повторить'));
        await search('Twin');
        expect(find.byTooltip('Twin'), findsNWidgets(2));
        _Response.offline = true;
        await search('Twin');
        expect(find.byTooltip('Twin'), findsNWidgets(2));
        await search('None');
        expect(find.text('Twin'), findsNothing);
        expect(find.textContaining('Совпадений нет'), findsNothing);
        _Response.offline = false;
        await tap(find.text('Повторить'));
        expect(find.textContaining('Совпадений нет'), findsOneWidget);
        await tap(find.byTooltip('Очистить поиск'));
        final history = find.byTooltip('Последний поиск: Twin');
        expect(history, findsOneWidget);
        await tap(find.text('Книги'));
        expect(history, findsNothing);
        await tap(find.text('Фильмы'));
        final count = client.requests.length;
        await tap(history);
        expect(client.requests.length, greaterThan(count));
        expect(find.byTooltip('Twin'), findsNWidgets(2));
        expect(find.textContaining('Сохранённая выдача'), findsNothing);
        expect(tester.widget<TextField>(field).controller!.text, 'Twin');
        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        await tester.pumpAndSettle();
        expect(client.requests.length, greaterThan(count));
        expect(find.textContaining('Сохранённая выдача'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        await search('Poster');
        expect(find.byTooltip('Нет обложки'), findsOneWidget);
        await tap(find.byTooltip('Не удалось загрузить обложку. Повторить'));
        expect(
          client.requests.where((r) => r.host == 'broken.example'),
          hasLength(2),
        );
        await tap(find.byTooltip('Очистить поиск'));
        _Response.offline = true;
        await tap(find.byTooltip('Последний поиск: Poster'));
        expect(find.textContaining('Сохранённая выдача'), findsOneWidget);
        _Response.offline = false;
        final beforeRestore = client.requests.length;
        await tap(find.byTooltip('Загрузить обложку'));
        expect(
          find.byTooltip('Не удалось загрузить обложку. Повторить'),
          findsOneWidget,
        );
        expect(client.requests.length, greaterThan(beforeRestore));
        expect(tester.takeException(), isNull);
      }, createHttpClient: (_) => client);
    },
  );
  testWidgets(
    'Unowned filter respects aliases and years, quick add, cached results and direct links',
    (tester) async {
      configureStorage();
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      db.save(
        Entry(
          title: 'Двойник',
          alternateTitles: 'Twin',
          category: 0,
          year: '1995',
        ),
      );
      final client = _Client();
      addTearDown(() => _Response.offline = false);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 840);
      addTearDown(tester.view.reset);
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        Future<void> search(String text) async {
          await tester.enterText(
            find.byKey(const ValueKey('catalog-query')),
            text,
          );
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
        }

        await tap(find.byKey(const ValueKey('navigation-1')));
        await search('Twin');
        expect(find.text('Открыть'), findsOneWidget);
        expect(find.text('В планы'), findsOneWidget);
        final count = client.requests.length;
        await tap(find.text('Вне библиотеки'));
        expect(client.requests, hasLength(count));
        expect(find.textContaining('1 из 2'), findsOneWidget);
        expect(find.text('1995 · Фильмы'), findsNothing);
        expect(find.text('2020 · Фильмы'), findsOneWidget);
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.byTooltip('Вне библиотеки'), findsOneWidget);
        _Response.offline = true;
        await search('Twin');
        final offlineCount = client.requests.length;
        await tap(find.text('В планы'));
        expect(find.text('Все произведения уже в библиотеке.'), findsOneWidget);
        expect(find.textContaining('Совпадений нет'), findsNothing);
        await tap(find.text('Показать все'));
        expect(find.text('Открыть'), findsNWidgets(2));
        expect(client.requests, hasLength(offlineCount));
        expect(db.all(), hasLength(2));
        await tap(find.byTooltip('Вне библиотеки'));
        _Response.offline = false;
        await search('https://store.steampowered.com/app/1145360/Hades/');
        await tap(find.text('В планы'));
        expect(find.text('Открыть'), findsOneWidget);
        expect(find.byTooltip('Вне библиотеки'), findsNothing);
        expect(tester.takeException(), isNull);
      }, createHttpClient: (_) => client);
    },
  );
  test(
    'Link parsing restricts hosts and paths; exact IDs outrank local aliases',
    () {
      expect(catalogLink(' https://m.imdb.com/title/tt5753856/?ref_=x#part '), (
        provider: 'Cinemeta',
        id: 'tt5753856',
      ));
      expect(
        catalogLink('store.steampowered.com/app/1145360/Hades/?l=russian'),
        (provider: 'Steam', id: '1145360'),
      );
      for (final url in [
        'https://imdb.com.fake/title/tt5753856',
        'https://imdb.com/name/nm1111111',
        'https://imdb.com/title/tt1234567x',
        'https://steamcommunity.com/app/1145360',
        'https://user@store.steampowered.com/app/12',
        'https://store.steampowered.com/app/0',
        'file:///title/tt5753856',
      ]) {
        expect(catalogLink(url), isNull, reason: url);
      }
      const hit = Hit('Hades', 7, '2020', '', source: 'Steam', id: '1145360');
      final alias = Entry(
        title: 'Аид',
        category: 7,
        alternateTitles: 'Hades',
        year: '2020',
      );
      final other = Entry(
        title: 'Hades',
        category: 7,
        year: '2020',
        source: 'Steam · 34',
      );
      final exact = Entry(
        title: 'Своё название',
        category: 7,
        source: 'Steam · 1145360',
      );
      expect(catalogMatch([other], hit), isNull);
      expect(catalogMatch([alias, other, exact], hit), exact);
      expect(catalogMatch([alias], hit), alias);
      expect(
        catalogMatch([Entry(title: 'Hades', category: 7, year: '1999')], hit),
        isNull,
      );
    },
  );

  testWidgets(
    'Pasted IMDb link previews exact series; old links open offline without a second save',
    (tester) async {
      configureStorage();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 840);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final client = _Client();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        Future<void> tap(String text) async {
          await tester.tap(find.text(text).first);
          await tester.pumpAndSettle();
        }

        Future<void> paste(String text) async {
          await tester.enterText(find.byType(TextFormField).first, text);
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pumpAndSettle();
        }

        await tap('+  Добавить');
        await paste('https://example.com/title/tt5753856');
        expect(client.requests, isEmpty);
        expect(find.textContaining('Нужна ссылка'), findsOneWidget);
        await paste('https://www.imdb.com/title/tt0000001/');
        expect(find.textContaining('Проверьте ссылку'), findsOneWidget);
        expect(db.all(), isEmpty);
        const link = 'https://www.imdb.com/title/tt5753856/?ref_=private';
        await paste(link);
        expect(
          client.requests.every((u) => !u.toString().contains('private')),
          isTrue,
        );
        expect(find.text('Сериалы · 2017 · IMDb'), findsOneWidget);
        expect(db.all(), isEmpty);
        await tap('Сохранить');
        final saved = db.all().single;
        expect(
          [saved.title, saved.category, saved.year, saved.source],
          ['Dark', 1, '2017', 'IMDb · tt5753856'],
        );
        client.requests.clear();
        await tap('+  Добавить');
        await paste(link);
        expect(client.requests, isEmpty);
        await tap('Открыть запись');
        expect(find.text('Запись библиотеки'), findsOneWidget);
        expect(db.all(), hasLength(1));
      }, createHttpClient: (_) => client);
    },
  );

  testWidgets(
    'Steam link in a narrow catalogue adds once and exposes status, details and editor',
    (tester) async {
      configureStorage();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final client = _Client();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await tap(find.byKey(const ValueKey('navigation-1')));
        await tester.enterText(
          find.byKey(const ValueKey('catalog-query')),
          'https://store.steampowered.com/app/1145360/Hades/?utm_source=abc',
        );
        await tap(find.text('Найти'));
        expect(find.text('2020 · Игры'), findsOneWidget);
        expect(
          client.requests
              .where((u) => u.path == '/api/appdetails')
              .single
              .queryParameters['appids'],
          '1145360',
        );
        await tap(find.byTooltip('Подробности'));
        expect(find.text('Побег из подземного мира'), findsOneWidget);
        await tap(find.text('В планы'));
        expect(find.text('В библиотеке'), findsOneWidget);
        expect(find.text('В планах'), findsOneWidget);
        final saved = db.all().single;
        expect(
          [saved.title, saved.category, saved.year, saved.source, saved.status],
          ['Hades', 7, '2020', 'Steam · 1145360', 0],
        );
        await tap(find.text('Открыть'));
        expect(find.text('Запись библиотеки'), findsOneWidget);
        await tap(find.byType(BackButton));
        await tap(find.byTooltip('Редактировать запись'));
        expect(find.text('Изменить запись'), findsOneWidget);
        expect(db.all(), hasLength(1));
      }, createHttpClient: (_) => client);
    },
  );

  test('An entry added between preview and save is never overwritten', () {
    configureStorage();
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    const hit = Hit('Игра', 7, '2021', '', source: 'Steam', id: '123');
    final saved = Entry(
      title: 'Переименовано',
      category: 7,
      source: 'Steam · 123',
      status: 2,
      score: 9,
    );
    db.save(saved);
    expect(
      () => db.save(
        hit.entry,
        findDuplicate: (items) => catalogMatch(items, hit),
      ),
      throwsA(isA<DuplicateEntry>()),
    );
    expect(db.all().single.score, 9);
    db.deleteEntries([saved.id]);
    expect(
      db.save(hit.entry, findDuplicate: (items) => catalogMatch(items, hit)),
      isTrue,
    );
    expect(db.all().single.status, 0);
  });
  testWidgets('Type, pick a series, persist details and keep personal score', (
    tester,
  ) async {
    configureStorage();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        await tester.tap(find.text(text).first);
        await tester.pumpAndSettle();
      }

      await tap('Сериалы');
      await tap('+  Добавить');
      await tester.enterText(find.byType(TextFormField).at(2), '8,7');
      await tester.enterText(find.byType(TextFormField).first, 'Сер');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      await tap('Выбранный сериал');
      await tap('Сохранить');
      final entry = db.all().single;
      expect(
        [
          entry.title,
          entry.category,
          entry.year,
          entry.description,
          entry.genres,
          entry.credits,
          entry.score,
        ],
        ['Выбранный сериал', 1, '2017', 'Описание', 'Детектив', 'Автор', 8.7],
      );
    }, createHttpClient: (_) => _Client());
  });

  testWidgets(
    'Refresh an existing record, preserve personal fields and allow cancelling',
    (tester) async {
      configureStorage();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      final original = Entry(
        title: 'Сериал',
        category: 1,
        year: '2016',
        description: 'Мой текст',
        score: 9.1,
        notes: 'Отзыв',
        progress: 3,
        total: 8,
        favorite: true,
        tags: 'Дом',
        status: 1,
        criteria: {
          'Сценарий': [9, 2],
        },
      );
      db.save(original);
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        Future<void> tap(String text) async {
          final finder = find.text(text).last;
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await tap('Сериал');
        await tap('Редактировать');
        await tap('Автозаполнение');
        await tap('Выбранный сериал');
        await tap('Отмена');
        expect(db.all().single.description, 'Мой текст');
        await tap('Автозаполнение');
        await tap('Выбранный сериал');
        await tap('Описание');
        await tap('Подставить');
        expect(db.all().single.year, '2016');
        await tap('Сохранить');
        final e = db.all().single;
        expect(
          [
            e.id,
            e.title,
            e.year,
            e.genres,
            e.description,
            e.notes,
            e.score,
            e.progress,
            e.total,
            e.favorite,
            e.tags,
            e.status,
            e.calculated,
          ],
          [
            original.id,
            'Выбранный сериал',
            '2017',
            'Детектив',
            'Мой текст',
            'Отзыв',
            9.1,
            3,
            8,
            true,
            'Дом',
            1,
            9.0,
          ],
        );
        expect(db.history(e.id).length, 1);
      }, createHttpClient: (_) => _Client());
    },
  );

  test('Language-specific genre translation and exact ID matching', () async {
    expect(
      russianCredits('Germany, United States  ·  56 min  ·  Louis Hofmann', {
        'Louis Hofmann': 'Луис Хофманн',
      }),
      'Германия, США  ·  56 мин  ·  Луис Хофманн',
    );
    const hit = Hit(
      'Interstellar',
      0,
      '2014',
      '',
      source: 'Cinemeta',
      id: 'tt0816692',
    );
    expect(
      hit.matches(
        Entry(
          title: 'Интерстеллар',
          source: 'Cinemeta · tt0816692 · Wikipedia',
        ),
      ),
      isTrue,
    );
    expect(
      russianGenres('Action, Adventure, Sci-Fi, Mystery, Drama'),
      'Боевик, Приключения, Научная фантастика, Детектив, Драма',
    );
    await HttpOverrides.runZoned(() async {
      final original = await enrich(hit, 'en');
      expect(original.genres, 'Mystery');
    }, createHttpClient: (_) => _Client());
  });

  testWidgets(
    'Choose records, resolve ambiguous hit, retry failed only from report',
    (tester) async {
      configureStorage();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 840);
      addTearDown(tester.view.reset);
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      for (final title in ['Twin', 'Retry', 'Ignore']) {
        db.save(Entry(title: title, notes: 'kept'));
      }
      _Response.failRetry = true;
      addTearDown(() => _Response.failRetry = false);
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(Scorate(db, Directory.systemTemp));
        await tester.pumpAndSettle();
        Future<void> tap(String text) async {
          final f = find.text(text).last;
          await tester.ensureVisible(f);
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await tap('Редактирование');
        await tap('Twin');
        await tap('Retry');
        await tap('Автозаполнение');
        expect(find.text('Выбрать записи'), findsNothing);
        expect(find.text('Выбрано · 2 / 3'), findsOneWidget);
        await tap('Снять все');
        await tap('Год выпуска');
        await tap('Начать');
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('Повторить ошибки (1)'), findsOneWidget);
        await tap('Выбрать произведение');
        await tap('2020  ·  Фильмы');
        await tap('Обновить');
        expect(find.text('Выбрать произведение'), findsNothing);
        _Response.failRetry = false;
        await tap('Повторить ошибки (1)');
        expect(find.textContaining('Требуют проверки'), findsNothing);
        await tap('Закрыть');
        expect(
          {for (final e in db.all()) e.title: e.year},
          {'Twin': '2020', 'Retry': '2024', 'Ignore': ''},
        );
        expect(
          db.all().every((e) => e.notes == 'kept' && e.description.isEmpty),
          isTrue,
        );
      }, createHttpClient: (_) => _Client());
    },
  );
}
