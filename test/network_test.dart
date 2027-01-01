import 'dart:io';

import 'package:scorate/batch.dart';
import 'package:scorate/library.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:flutter_test/flutter_test.dart';
import 'package:scorate/catalog.dart';

void main() {
  test(
    'Live web series outranks partial matches and the manga even with a missing space',
    () async {
      for (final q in [
        'удивительныйцифровой цирк',
        'цифровой цирк',
        'удивительный цифровой цирк',
      ]) {
        final hits = await lookup(q, -1, 'ru');
        expect(hits.first.title, 'Удивительный цифровой цирк', reason: q);
        expect(hits.first.category, 6, reason: '$q: ${hits.first.source}');
        expect(hits.first.poster, isNotEmpty);
      }
    },
    skip: !const bool.fromEnvironment('LIVE'),
    timeout: const Timeout(Duration(minutes: 2)),
  );
  test(
    'Live catalogue loads distinct batches and recovers a missing poster by ID',
    () async {
      await Future.wait(
        [0, 1, 7, 9, 15, -1].map((type) async {
          final first = await lookup('', type, 'en');
          final next = await lookup('', type, 'en', batch: 1);
          final names = first.map((h) => h.title).toSet();
          expect(
            next.any((h) => !names.contains(h.title)),
            isTrue,
            reason: 'category $type',
          );
        }),
      );
      final cache = CatalogCache();
      addTearDown(cache.close);
      const hit = Hit(
        'Interstellar',
        0,
        '2014',
        '',
        source: 'Cinemeta',
        id: 'tt0816692',
      );
      expect(await cache.posterFor(hit), isNotNull);
      expect(await cache.forEntry(hit, hit, localOnly: true), isNotNull);
    },
    skip: !const bool.fromEnvironment('LIVE'),
    timeout: const Timeout(Duration(minutes: 2)),
  );
  test(
    'Live Shikimori: Cyrillic search returns illustrated anime and manga',
    () async {
      final hits = await lookup('Ван пис', -1, 'ru');
      for (final id in ['animes/21', 'mangas/13']) {
        final h = hits.firstWhere((h) => h.source == 'Shikimori · $id');
        expect(h.title, contains('Ван-Пис'));
        expect(h.genres, isNotEmpty);
        expect(await downloadCover(h.poster), isNotNull, reason: h.poster);
      }
    },
    skip: !const bool.fromEnvironment('LIVE'),
    timeout: const Timeout(Duration(minutes: 1)),
  );
  test(
    'Live genre catalogues and TVmaze',
    () async {
      final movies = await lookup('Ужасы', 0, 'en');
      expect(movies.first.genres, contains('Horror'));
      final games = await lookup('Стратегия', 7, 'en');
      final game = games.firstWhere(
        (g) => g.poster.contains('library_') && g.year.isNotEmpty,
      );
      expect(game.genres, isNotEmpty);
      expect(await downloadCover(game.poster), isNotNull, reason: game.poster);
      final shows = await lookup('Dark', 1, 'en');
      expect(shows.firstWhere((h) => h.id == 'tt5753856').genres, isNotEmpty);
    },
    skip: !const bool.fromEnvironment('LIVE'),
    timeout: const Timeout(Duration(minutes: 1)),
  );
  test(
    'Live featured pages and covers survive offline cache reopen',
    () async {
      configureStorage();
      final folder = Directory.systemTemp.createTempSync('scorate-live-cache-');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = '${folder.path}/cache.sqlite';
      await Future.wait(
        [0, 1, 7, 9, 15].map((type) async {
          final page = await lookup('', type, 'en');
          expect(page, isNotEmpty, reason: sources[type]);
          final first = page.firstWhere((h) => h.poster.isNotEmpty);
          expect(first.id, isNotEmpty);
          final details = await enrich(first, 'en', strict: true);
          final cache = CatalogCache(path);
          try {
            cache.save('$type', '', page);
            cache.rememberDetails(first, details);
            expect(
              await cache.load(first.poster),
              isNotNull,
              reason: first.title,
            );
          } finally {
            cache.close();
          }
          final offline = CatalogCache(path);
          try {
            final saved = offline.read('$type', '')!;
            expect(saved.first.title, page.first.title);
            final result = saved[page.indexOf(first)];
            final restored = offline.detailsFor(result)!;
            expect(restored.storedSource, details.storedSource);
            expect(restored.description, details.description);
            expect(restored.detail, details.detail);
            final bytes = await HttpOverrides.runZoned(
              () => offline.forEntry(result, restored, localOnly: true),
              createHttpClient: (_) => throw StateError('offline'),
            );
            expect(bytes, isNotNull);
            final db = Library(sqlite3.openInMemory());
            try {
              final item = restored.entry;
              db.save(item, image: bytes);
              expect(db.cover(item.id), bytes);
            } finally {
              db.db.dispose();
            }
          } finally {
            offline.close();
          }
        }),
      );
    },
    skip: !const bool.fromEnvironment('LIVE'),
    timeout: const Timeout(Duration(minutes: 2)),
  );
  test(
    'Live links resolve exact film, series and game with covers',
    () async {
      for (final (link, title, category, year) in [
        ('https://www.imdb.com/title/tt0816692/', 'Interstellar', 0, '2014'),
        ('https://www.imdb.com/title/tt5753856/', 'Dark', 1, '2017'),
        (
          'https://store.steampowered.com/app/1145360/Hades/',
          'Hades',
          7,
          '2020',
        ),
      ]) {
        final h = await resolveCatalogLink(catalogLink(link)!, 'en');
        expect([h.title, h.category, h.year], [title, category, year]);
        expect(await downloadCover(h.poster), isNotNull, reason: title);
      }
    },
    skip: !const bool.fromEnvironment('LIVE'),
    timeout: const Timeout(Duration(minutes: 2)),
  );
  for (final request in [
    (0, 'Inception'),
    (0, 'Дюна'),
    (7, 'Hades'),
    (15, 'Queen'),
    (9, 'Dune'),
    (1, 'Dark'),
  ]) {
    test('Live metadata ${request.$2}', () async {
      final results = await lookup(request.$2, request.$1, 'ru');
      expect(results, isNotEmpty);
      final h = await enrich(results.first, 'ru');
      expect(h.poster, isNotEmpty);
      expect(h.year, isNotEmpty);
      expect(h.genres, isNotEmpty);
      if (request.$1 == 0 || request.$1 == 1) {
        expect(h.title, matches(RegExp('[А-Яа-яЁё]')));
        expect(h.description, matches(RegExp('[А-Яа-яЁё]')));
        expect(h.genres, matches(RegExp('[А-Яа-яЁё]')));
      }
      expect(await downloadCover(h.poster), isNotNull);
    }, skip: !const bool.fromEnvironment('LIVE'));
  }
  test(
    'Live batch uses a saved ID and an exact title, persists Russian data',
    () async {
      configureStorage();
      final db = Library(sqlite3.openInMemory());
      addTearDown(db.db.dispose);
      db.save(
        Entry(
          title: 'Interstellar',
          source: 'Cinemeta · tt0816692',
          notes: 'test',
        ),
      );
      db.save(Entry(title: 'Dune', year: '2021', score: 8));
      final job = BatchRun(
        db,
        db.all(),
        {'title', 'genres', 'description'},
        false,
        'ru',
      );
      await job.run(() {});
      expect(job.updated, 2, reason: job.report.toString());
      expect(
        db.all().map((e) => e.title),
        containsAll(['Интерстеллар', 'Дюна']),
      );
      expect(
        db.all().every((e) => e.description.isNotEmpty && e.genres.isNotEmpty),
        isTrue,
      );
    },
    skip: !const bool.fromEnvironment('LIVE'),
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
