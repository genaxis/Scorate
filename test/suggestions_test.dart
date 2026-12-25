import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/catalog.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

class _Client extends Fake implements HttpClient {
  @override
  set userAgent(String? value) {}
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Request(url);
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
  @override
  int get statusCode =>
      failRetry && url.path.contains('search=Retry') ? 503 : 200;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final json = url.path.contains('search=Twin')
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

        await tap('Выделение');
        await tap('Выбрать все');
        await tap('Автозаполнение');
        await tap('Выбрать записи');
        await tap('Снять все');
        await tap('Выбрать все');
        await tap('Ignore');
        await tap('Применить');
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
