import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/csv_import.dart';
import 'package:scorate/entry_runs.dart';
import 'package:scorate/timeline.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_data_actions.dart';
import 'package:scorate/library_transfer.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3, OpenMode;

void main() {
  configureStorage();
  late Directory folder;
  late Library library;
  late String path;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('scorate-csv-');
    path = LibraryTransfer(folder).databasePath;
    library = Library(sqlite3.open(path));
  });
  tearDown(() {
    library.db.dispose();
    folder.deleteSync(recursive: true);
  });

  CsvImport parse(String text, [CsvPolicy policy = CsvPolicy.skip]) {
    final sheet = CsvSheet.parse(text);
    return CsvImport(
      sheet,
      sheet.headers.map(CsvField.detect).toList(),
      policy,
      0,
    );
  }

  const diaryHeader =
      'Date,Name,Year,Letterboxd URI,Rating,Rewatch,Tags,Watched Date\n';
  test(
    'Letterboxd uses watched dates and one film for multiple viewings; backup retains import identity',
    () async {
      const text =
          '${diaryHeader}2026-01-02,Dune,2021,https://boxd.it/a,4.5,Yes,"desert, space",2024-02-29\n'
          '2026-01-03,Dune,2021,https://boxd.it/a,3.5,,space,2022-05-01\n'
          '2026-01-03,Dune,2021,https://boxd.it/a,3.5,,space,2022-05-01\n'
          '2026-01-03,Dune,1984,https://boxd.it/b,,,,2020-06-03';
      final parser = parse(text, CsvPolicy.update);
      final plan = await parser.preview(path);
      expect(plan.letterboxd, isTrue);
      expect(plan.changes, hasLength(2));
      expect(plan.viewCount, 3);
      expect(library.all(), isEmpty);
      await plan.commit(path);
      final item = library.all().firstWhere((e) => e.year == '2021');
      expect([item.status, item.score, item.tags], [2, 9, 'desert, space']);
      final events = library.timeline(
        entryId: item.id,
        kind: TimelineKind.completed,
      );
      expect(events.map((e) => calendarDay(e.time)), [
        '2024-02-29',
        '2022-05-01',
      ]);
      expect(events.map((e) => e.score), [9, 7]);
      expect(events.first.tracking!.imported, isTrue);
      expect(library.history(item.id), hasLength(2));
      expect(
        library.activity(DateTime(2024), DateTime(2025)).map((e) => e.kind),
        unorderedEquals([ActivityKind.rated, ActivityKind.completed]),
      );
      expect((await parser.preview(path)).changes, isEmpty);
      final copy = LibraryTransfer(folder);
      final dest = '${folder.path}/copy.sqlite';
      await copy.export(dest, LibraryExport.sqlite);
      final prepared = await copy.prepareRestore(dest);
      await copy.restore(prepared);
      await prepared.discard();
      expect((await parser.preview(path)).changes, isEmpty);
      expect(await copy.checkIntegrity(), LibraryCheck.healthy);
    },
  );

  test(
    'Import by alias preserves the active run, current score, notes and cover',
    () async {
      final old = Entry(
        title: 'Город',
        alternateTitles: 'City',
        year: '2000',
        status: 1,
        score: 8.5,
        notes: 'Мои мысли',
        source: 'IMDb · tt1111111',
      );
      library.save(old, image: Uint8List.fromList([1, 2]));
      const text =
          'Name,Year,Letterboxd URI,Rewatch,Watched Date,Rating,Review\nCity,2000,https://boxd.it/c,,2022-10-01,3,"Давно,\nно помню"';
      expect((await parse(text).preview(path)).changes, isEmpty);
      final plan = await parse(text, CsvPolicy.update).preview(path);
      await plan.commit(path);
      expect(library.all().single.fields, old.fields);
      expect(library.cover(old.id), [1, 2]);
      final runs = entryRuns(library.diary(old.id, saveOrder: true), {
        for (final row in library.history(old.id))
          row['changed'] as int: row['score'] as double?,
      }, library.eventNotes(old.id));
      expect(runs.map((r) => r.score), [6, 8.5]);
      expect(runs.first.note, 'Давно,\nно помню');
      expect(runs.last.finish, isNull);
      expect(runs.last.status, 1);
      expect(library.timeline(notesOnly: true).single.note, 'Давно,\nно помню');
      expect(
        (await parse(text, CsvPolicy.update).preview(path)).changes,
        isEmpty,
      );
    },
  );

  test(
    'Invalid dates and star values are isolated; same-day rewatches survive; failed commit rolls back',
    () async {
      const text =
          '${diaryHeader}2023-01-01,A,2000,,4,,,2023-02-29\n'
          '2023-01-02,B,2001,,5.5,,,2023-02-28\n'
          '2023-01-02,C,2001,,4,,,\n'
          '2023-01-02,D,2001,,4,Yes,,2023-02-28\n'
          '2023-01-02,D,2001,,3,,,2023-02-28';
      final plan = await parse(text, CsvPolicy.update).preview(path);
      expect(plan.rows.take(3).map((r) => r.error), [
        CsvError.watchedDate,
        CsvError.stars,
        CsvError.watchedDate,
      ]);
      expect(plan.viewCount, 2);
      library.db.execute(
        "CREATE TRIGGER stop_view BEFORE INSERT ON letterboxd_views WHEN NEW.rewatch=1 BEGIN SELECT RAISE(ABORT,'test'); END",
      );
      await expectLater(plan.commit(path), throwsA(anything));
      expect(library.all(), isEmpty);
      expect(library.db.select('SELECT * FROM entry_diary'), isEmpty);
      library.db.execute('DROP TRIGGER stop_view');
      await plan.commit(path);
      expect(library.all().single.score, 8);
      expect(
        library.timeline(kind: TimelineKind.completed).map((e) => e.score),
        [8, 6],
      );
      expect((await parse(text, CsvPolicy.update).preview(path)).viewCount, 0);
    },
  );

  test('CSV parses Excel quoting, decimal commas, tabs and manual mapping', () {
    final input = parse(
      '\uFEFFЧто;Оценка;Заметки;Категория;Статус\r\n'
      '"Игра; 2";8,5;"Строка ""1""\r\nСтрока 2";Игры;В процессе\r\n',
    );
    expect(() => input.plan([]), throwsFormatException);
    input.mapping[0] = CsvField.title;
    final item = input.plan([]).changes.single;
    expect(item.title, 'Игра; 2');
    expect(item.notes, 'Строка "1"\r\nСтрока 2');
    expect(item.score, 8.5);
    expect(item.category, 7);
    expect(item.status, 1);
    expect(
      parse('Title\tCategory\nA\tBooks').plan([]).changes.single.category,
      9,
    );
    expect(() => parse('title\n"упс'), throwsFormatException);
    expect(() => parse('Title,Название\nA,B').plan([]), throwsFormatException);
  });

  test('Invalid, repeated and ambiguous rows are isolated', () {
    final plan = parse(
      'title,score,progress,total\nA,11,0,0\nB,NaN,0,0\nC,4,8,2\nD,,,'
      '\nD,,,0\nE,4\nF,4,1,2',
      CsvPolicy.update,
    ).plan([Entry(title: 'F', year: '1999'), Entry(title: 'f', year: '2001')]);
    expect(plan.changes.single.title, 'D');
    expect(plan.rows.map((r) => r.error), [
      CsvError.score,
      CsvError.score,
      CsvError.progress,
      null,
      CsvError.repeated,
      CsvError.columns,
      CsvError.ambiguous,
    ]);
  });

  test('Preview is read-only, update preserves data, diary and backup', () async {
    final first = Entry(
      title: 'Остров',
      score: 7,
      notes: 'Личное',
      category: 1,
      year: '2020',
      criteria: {
        'Музыка': [8, 1],
      },
    );
    library.save(
      first,
      image: Uint8List.fromList([1, 2]),
      backdrop: Uint8List.fromList([3]),
    );
    const text =
        'title,category,year,score,notes,progress,status\nОстров,Сериалы,2020,9,,2,В процессе\nОстров,Сериалы,2021,6,,0,В планах';
    expect(parse(text).plan(library.all()).changes, hasLength(1));
    final copies = parse(text, CsvPolicy.copy).plan(library.all()).changes;
    expect(copies.length, 2);
    expect(copies.first.id, isNot(first.id));
    final plan = await parse(text, CsvPolicy.update).preview(path);
    expect(plan.rows.first.action, CsvAction.update);
    expect(library.all().single.score, 7);
    expect(Directory('${folder.path}/Backups').existsSync(), isFalse);
    await plan.commit(path);
    expect(library.all(), hasLength(2));
    final updated = library.find(first.id)!;
    expect(updated.notes, first.notes);
    expect(updated.criteria, first.criteria);
    expect(updated.score, 9);
    expect(library.cover(first.id), [1, 2]);
    expect(library.backdrop(first.id), [3]);
    expect(library.history(first.id), hasLength(2));
    expect(library.diary(first.id).single.tracking.progress, 2);
    final backup = Directory('${folder.path}/Backups').listSync().single;
    final db = sqlite3.open(backup.path, mode: OpenMode.readOnly);
    expect(db.select('SELECT score FROM history').single['score'], 7);
    db.dispose();
    expect(parse(text, CsvPolicy.update).plan(library.all()).changes, isEmpty);
  });

  test(
    'Stale preview, backup and database failures leave library intact',
    () async {
      final plan = await parse('title,score\nA,8\nB,9').preview(path);
      expect(
        () => library.importEntries(
          plan.changes,
          plan.versions,
          () => throw StateError('backup'),
        ),
        throwsStateError,
      );
      library.db.execute(
        '''CREATE TRIGGER reject_second BEFORE INSERT ON entries
      WHEN (SELECT count(*) FROM entries)>0 BEGIN SELECT RAISE(ABORT,'test'); END''',
      );
      await expectLater(plan.commit(path), throwsA(anything));
      expect(library.all(), isEmpty);
      expect(library.db.select('SELECT * FROM history'), isEmpty);
      library.save(Entry(title: 'Изменение'));
      await expectLater(plan.commit(path), throwsStateError);
      expect(library.all().single.title, 'Изменение');
    },
  );

  test(
    'Scorate export round trips spreadsheet protection and multiline fields',
    () async {
      final item = Entry(
        title: '=ABC',
        alternateTitles: 'Original name\nВторое название',
        otherSeasons: const {
          1: (progress: 10, total: 10),
          specials: (progress: 1, total: 2),
        },
        category: 1,
        status: 1,
        year: '2011',
        favorite: true,
        score: 8.5,
        notes: 'Первая\n"Вторая"',
        season: 2,
        progress: 3,
        total: 8,
        minutes: 42,
        description: '-текст',
        genres: 'Драма, комедия',
        credits: 'A',
        tags: 'B',
        source: 'C',
      );
      library.save(item);
      final csv = '${folder.path}/export.csv';
      await LibraryTransfer(folder).export(csv, LibraryExport.csv);
      final sheet = await CsvSheet.read(csv);
      final result = CsvImport(
        sheet,
        sheet.headers.map(CsvField.detect).toList(),
        CsvPolicy.skip,
        0,
      ).plan([]);
      expect(result.changes.single.fields, item.fields);
    },
  );

  testWidgets('File picker, mapping and preview wait for confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = File('${folder.path}/test.csv')
      ..writeAsStringSync('title,score\nКнига,9\nОшибка,12');
    const files = MethodChannel('scorate/files');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(files, (call) async {
      expect(call.method, 'openLibraryCsv');
      return source.path;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(files, null));
    var changed = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: LibraryDataActions(folder, () => changed = true)),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tapAndWait(String label, String next) async {
      await tester.runAsync(() async {
        await tester.tap(find.text(label).last);
        for (var i = 0; i < 80 && find.text(next).evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(find.text(next), findsWidgets);
      });
      await tester.pumpAndSettle();
    }

    await tapAndWait('Импорт CSV', 'Предпросмотр');
    await tapAndWait('Предпросмотр', 'Предпросмотр импорта');
    expect(library.all(), isEmpty);
    expect(find.textContaining('ошибок: 1'), findsOneWidget);
    await tester.tap(find.text('Только ошибки'));
    await tester.pumpAndSettle();
    expect(find.text('2. Книга'), findsNothing);
    expect(find.text('3. Ошибка'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Отмена'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(library.all(), isEmpty);
    await tapAndWait('Импорт CSV', 'Предпросмотр');
    await tapAndWait('Предпросмотр', 'Предпросмотр импорта');
    await tapAndWait('Импортировать (1)', 'Импортировано: 1');
    expect(changed, isTrue);
    expect(library.all().single.title, 'Книга');
    source.writeAsStringSync(
      '${diaryHeader}2024-02-10,Кино,1998,,4.5,,,2020-04-15\n2024-02-10,Кино,1998,,4,Yes,,2022-01-02',
    );
    await tapAndWait('Импорт CSV', 'Распознан дневник Letterboxd');
    await tapAndWait('Предпросмотр', 'Предпросмотр импорта');
    expect(find.textContaining('Просмотров: 2'), findsOneWidget);
    expect(find.textContaining('2020-04-15'), findsOneWidget);
    expect(library.all(), hasLength(1));
    await tapAndWait(
      'Импортировать (2)',
      'Добавлено просмотров: 2 · Фильмов: 1',
    );
    expect(library.all(), hasLength(2));
  });
}
