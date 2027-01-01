import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/library_transfer.dart';
import 'package:scorate/library_data_actions.dart';
import 'package:scorate/preferences.dart';
import 'package:scorate/rankings_store.dart';
import 'package:scorate/timeline.dart';
import 'package:scorate/watch_queue.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  configureStorage();
  late Directory root;
  late Directory workspace;
  late Library library;
  late LibraryTransfer transfer;

  setUp(() {
    root = Directory.systemTemp.createTempSync('scorate-transfer-');
    workspace = Directory('${root.path}/live')..createSync();
    transfer = LibraryTransfer(workspace);
    library = Library(sqlite3.open(transfer.databasePath));
  });

  tearDown(() {
    library.db.dispose();
    root.deleteSync(recursive: true);
  });

  test(
    'Integrity check is read-only and distinguishes invalid records and missing links',
    () async {
      final item = Entry(title: 'Проверяемая запись', score: 9);
      library.save(item);
      final raw = File(transfer.databasePath);
      final original = raw.readAsBytesSync();
      expect(await transfer.checkIntegrity(), LibraryCheck.healthy);
      expect(raw.readAsBytesSync(), original);

      library.db.execute('INSERT INTO history VALUES(?,?,?)', [
        'missing',
        1,
        8,
      ]);
      expect(await transfer.checkIntegrity(), LibraryCheck.links);
      library.db.execute('UPDATE entries SET data=? WHERE id=?', [
        'bad json',
        item.id,
      ]);
      expect(await transfer.checkIntegrity(), LibraryCheck.records);
    },
  );

  test(
    'Full backup restores covers, history, settings and rankings with a recovery copy',
    () async {
      final first = Entry(
        title: 'Оригинал',
        score: 9,
        category: 1,
        status: 1,
        season: specials,
        otherSeasons: const {
          1: (progress: 10, total: 10),
          2: (progress: 3, total: 8),
        },
        progress: 3,
      );
      final second = Entry(title: 'Продолжение', score: 8);
      final cover = Uint8List.fromList([1, 2, 3]);
      library.save(first, image: cover, backdrop: cover);
      library.saveEventNote(library.timeline().single, 'Второй сезон');
      library.save(second);
      final preferences = Preferences(library);
      addTearDown(preferences.dispose);
      preferences.set('mode', 'light');
      preferences.setSavedFilters({'Сериалы': const FilterPreset(category: 1)});

      final groups = CollectionStore(library.db);
      final group = groups.save(
        name: 'Избранное кино',
        description: '',
        franchise: false,
        cover: cover,
      );
      groups.addMembers(group, [first.id, second.id]);
      groups.saveComment(group, first.id, 'Сначала пролог');
      groups.saveRule(
        'Сериалы',
        const FilterPreset(category: 1, minScore: 8, addedDays: 30),
      );
      final rankings = RankingsStore(library.db);
      final tier = rankings.createBoard('Топ');
      rankings.editBoard(tier, (board) => board.pool.add(first.id));
      rankings.vote(first.id, second.id);
      expect(library.saveQueue([], [first.id]), isTrue);

      final backup = '${root.path}/portable.sqlite';
      await transfer.export(backup, LibraryExport.sqlite);
      expect(library.saveQueue([first.id], []), isTrue);
      library.saveEventNote(library.timeline(notesOnly: true).single, '');
      library.save(Entry(id: first.id, title: 'Новый вариант', score: 6));
      preferences.set('mode', 'dark');
      groups.remove(group);
      rankings.deleteBoard(tier);

      final prepared = await transfer.prepareRestore(backup);
      addTearDown(() async {
        if (File(prepared.path).existsSync()) await prepared.discard();
      });
      expect(prepared.entries, 2);
      expect(prepared.collections, 2);
      expect(prepared.tierLists, 1);
      expect(library.find(first.id)?.title, 'Новый вариант');

      final recovery = await transfer.restore(prepared);
      await prepared.discard();
      preferences.reload();
      expect(library.queueIds, [first.id]);
      expect(preferences.mode, 'light');
      expect(preferences.savedFilters['Сериалы']?.category, 1);
      expect(library.find(first.id)?.title, 'Оригинал');
      expect(library.cover(first.id), cover);
      expect(library.backdrop(first.id), cover);
      expect(library.history(first.id).single['score'], 9);
      expect(library.find(first.id)?.tracking, first.tracking);
      expect(library.find(first.id)?.otherSeasons, first.otherSeasons);
      expect(library.diary(first.id).single.tracking, first.tracking);
      expect(library.timeline(notesOnly: true).single.note, 'Второй сезон');
      expect(groups.cover(group), cover);
      expect(groups.members(group), [first.id, second.id]);
      expect(groups.comments(group), {first.id: 'Сначала пролог'});
      expect(
        groups
            .all()
            .singleWhere((group) => group.rule != null)
            .rule!
            .apply(library.all())
            .map((entry) => entry.id),
        [first.id],
      );
      expect(rankings.board(tier)?.pool, [first.id]);
      expect(rankings.duels().standings[first.id]?.wins, 1);
      final previous = sqlite3.open(recovery, mode: OpenMode.readOnly);
      try {
        final old = previous.select(
          'SELECT id,updated,created,data FROM entries WHERE id=?',
          [first.id],
        ).single;
        expect(Entry.read(old).title, 'Новый вариант');
        expect(
          previous.select('SELECT score FROM history WHERE id=?', [first.id]),
          hasLength(2),
        );
      } finally {
        previous.dispose();
      }
    },
  );

  test(
    'Old backups are supported and invalid files leave the current database alone',
    () async {
      final current = Entry(title: 'Моя запись');
      library.save(current);
      final oldFile = '${root.path}/old.sqlite';
      final old = sqlite3.open(oldFile);
      old.execute(
        'CREATE TABLE entries(id TEXT PRIMARY KEY,updated INTEGER NOT NULL,deleted INTEGER NOT NULL DEFAULT 0,data TEXT NOT NULL,cover BLOB)',
      );
      old.execute('CREATE TABLE history(id TEXT,changed INTEGER,score REAL)');
      final item = Entry(id: 'old', title: 'Старая запись');
      old.execute('INSERT INTO entries(id,updated,data) VALUES(?,?,?)', [
        item.id,
        100,
        jsonEncode(item.fields),
      ]);
      old.dispose();

      final bad = File('${root.path}/not-a-library.sqlite')
        ..writeAsStringSync('not a SQLite database');
      await expectLater(
        transfer.prepareRestore(bad.path),
        throwsA(anyOf(isA<SqliteException>(), isA<FormatException>())),
      );
      await expectLater(
        transfer.export(transfer.databasePath, LibraryExport.sqlite),
        throwsA(isA<LiveLibraryFile>()),
      );
      expect(library.all().single.id, current.id);
      expect(workspace.listSync().whereType<Directory>(), isEmpty);

      final prepared = await transfer.prepareRestore(oldFile);
      expect(prepared.entries, 1);
      await transfer.restore(prepared);
      await prepared.discard();
      expect(library.find(item.id)?.title, item.title);
      expect(library.find(item.id)?.created, 100);
      expect(library.find(item.id)?.season, 0);
      expect(library.diary(item.id), isEmpty);
      expect(library.find(current.id), isNull);
    },
  );

  test(
    'JSON and spreadsheet-safe CSV export active records and preserve text',
    () async {
      final saved = Entry(
        title: '=SUM(1,2)',
        notes: 'Первая строка\n"Вторая"',
        score: 8,
        category: 1,
        season: 2,
        progress: 4,
      );
      final deleted = Entry(title: 'Скрытая запись');
      library.save(saved);
      library.saveEventNote(library.timeline().single, 'Отличная серия');
      library.save(deleted);
      library.setDeleted(deleted.id, true);

      final json = File('${root.path}/export.json');
      final csv = File('${root.path}/export.csv');
      await transfer.export(json.path, LibraryExport.json);
      await transfer.export(csv.path, LibraryExport.csv);

      final entries = (jsonDecode(json.readAsStringSync())['entries'] as List);
      expect(entries, hasLength(1));
      expect(entries.single['title'], saved.title);
      expect(entries.single['notes'], saved.notes);
      expect(entries.single['ratingHistory'].single['score'], 8);
      expect(entries.single['diary'].single['season'], 2);
      expect(entries.single['diaryNotes'].single['note'], 'Отличная серия');
      final bytes = csv.readAsBytesSync();
      expect(bytes.take(3), [239, 187, 191]);
      final text = utf8.decode(bytes);
      expect(text, contains('"\'=SUM(1,2)"'));
      expect(text, contains('"Первая строка\n""Вторая"""'));
      expect(text, isNot(contains(deleted.title)));
    },
  );

  testWidgets(
    'Restore waits for confirmation and Cancel leaves the library intact',
    (tester) async {
      final old = Entry(title: 'Из копии');
      library.save(old);
      final path = '${root.path}/restorable.sqlite';
      await tester.runAsync(() => transfer.export(path, LibraryExport.sqlite));
      library.save(Entry(id: old.id, title: 'Текущая версия'));
      var restored = false;
      const channel = MethodChannel('scorate/files');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: LibraryDataActions(workspace, () => restored = true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Восстановить из копии'));
        final confirm = find.text('Заменить текущую библиотеку?');
        for (
          var attempt = 0;
          attempt < 50 && confirm.evaluate().isEmpty;
          attempt++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.pumpAndSettle();
        expect(confirm, findsOneWidget);
        expect(
          find.text('Записей: 1 · Подборок: 0 · Тир-листов: 0'),
          findsOneWidget,
        );
        expect(library.find(old.id)?.title, 'Текущая версия');
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        bool staged() => workspace.listSync().whereType<Directory>().any(
          (folder) => folder.uri.pathSegments.any(
            (segment) => segment.startsWith('Scorate-Restore-'),
          ),
        );
        for (var attempt = 0; attempt < 50 && staged(); attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump();
        }
        expect(staged(), isFalse);
      });
      expect(restored, isFalse);
      expect(library.find(old.id)?.title, 'Текущая версия');
    },
  );

  test(
    'A restore error after replacing rows rolls back the transaction',
    () async {
      final original = Entry(title: 'Рабочая запись', score: 8);
      library.save(original);
      final backup = '${root.path}/backup.sqlite';
      await transfer.export(backup, LibraryExport.sqlite);
      final prepared = await transfer.prepareRestore(backup);
      try {
        final staged = sqlite3.open(prepared.path);
        staged.execute('UPDATE entries SET data=?', [
          jsonEncode(Entry(title: 'Ошибка', category: 999).fields),
        ]);
        staged.dispose();
        await expectLater(transfer.restore(prepared), throwsFormatException);
        expect(library.find(original.id)?.title, original.title);
        expect(library.history(original.id).single['score'], 8);
      } finally {
        await prepared.discard();
      }
    },
  );
}
