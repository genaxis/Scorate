import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:scorate/tag_store.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3, SqliteException;

void main() {
  configureStorage();
  late Library db;
  late Preferences prefs;
  late CollectionStore groups;
  TagIndex index() => TagIndex(groups, db.all());
  setUp(() {
    db = Library(sqlite3.openInMemory());
    prefs = Preferences(db);
    groups = CollectionStore(db.db);
    db.save(
      Entry(
        id: 'a',
        title: 'Орбита',
        tags: 'Sci-Fi, космос, SCI-FI, Фантастика',
        notes: 'sci-fi',
        score: 9,
      ),
    );
    db.save(Entry(id: 'b', title: 'Спутник', tags: 'sci-fi', score: 8));
    db.save(Entry(id: 'c', title: 'Город', tags: 'Фантастика, лето'));
    db.save(Entry(id: 'd', title: 'Архив', tags: 'sci-fi'));
    db.deleteEntries(['d']);
    prefs.setSavedFilters({
      'Мои': const FilterPreset(
        tags: {'sci-fi', 'фантастика'},
        query: 'sci-fi',
        minScore: 7,
        sort: 1,
      ),
    });
    groups.saveRule(
      'Подборка',
      const FilterPreset(tags: {'sci-fi'}, minScore: 8),
    );
  });
  tearDown(() {
    prefs.dispose();
    db.db.dispose();
  });

  test('Merge updates filters, smart collections and distinct tags only', () {
    final old = db.find('c')!.updated;
    final snapshot = index();
    final tag = snapshot.tags['sci-fi']!;
    expect(tag.entries, 2);
    expect(tag.filters, 1);
    expect(tag.groups, 1);
    expect(snapshot.rename('SCI-Fi', ' фантастика '), isTrue);
    prefs.reload();
    expect(db.find('a')!.tags, 'Фантастика, космос');
    expect(db.find('a')!.notes, 'sci-fi');
    expect(db.find('b')!.tags, 'Фантастика');
    expect(db.find('c')!.updated, old);
    expect(db.trash().single.tags, 'sci-fi');
    expect(db.history('a'), hasLength(1));
    final saved = prefs.savedFilters['Мои']!;
    expect(saved.tags, {'фантастика'});
    expect(saved.query, 'sci-fi');
    expect(saved.minScore, 7);
    expect(saved.sort, 1);
    final group = groups.all().single;
    expect(group.rule!.tags, {'фантастика'});
    expect(
      groups.entriesFor(group, db.all()).map((e) => e.id),
      unorderedEquals(['a', 'b']),
    );
    expect(index().tags['фантастика']!.entries, 3);
  });

  test('Rename preserves unknown fields, rejects empty and multiple tags', () {
    final fields = db.find('a')!.fields..['extra'] = 'preserve';
    db.db.execute("UPDATE entries SET data=? WHERE id='a'", [
      jsonEncode(fields),
    ]);
    final snapshot = index();
    for (final invalid in ['', '  ', 'одно,два']) {
      expect(() => snapshot.rename('sci-fi', invalid), throwsArgumentError);
    }
    expect(snapshot.rename('sci-fi', 'Научная фантастика'), isTrue);
    expect(
      jsonDecode(
        db.db.select("SELECT data FROM entries WHERE id='a'").single['data'],
      )['extra'],
      'preserve',
    );
    expect(db.find('a')!.tags, 'Научная фантастика, космос, Фантастика');
    expect(groups.all().single.rule!.tags, {'научная фантастика'});
    expect(index().rename('космос', 'Космос'), isTrue);
    expect(db.find('a')!.tags, contains('Космос'));
  });

  test('Stale preview or write failure cannot partially replace tags', () {
    final stale = index();
    db.toggleFavorite('a');
    expect(stale.rename('sci-fi', 'новое'), isFalse);
    final changed = index();
    groups.updateRule(
      groups.all().single.id,
      const FilterPreset(tags: {'sci-fi'}, sort: 1),
    );
    expect(changed.rename('sci-fi', 'новое'), isFalse);
    final snapshot = index();
    db.db.execute(
      "CREATE TRIGGER fail_tags BEFORE UPDATE ON collection_rules BEGIN SELECT RAISE(ABORT,'error'); END",
    );
    expect(
      () => snapshot.rename('sci-fi', 'новое'),
      throwsA(isA<SqliteException>()),
    );
    prefs.reload();
    expect(db.find('b')!.tags, 'sci-fi');
    expect(prefs.savedFilters['Мои']!.tags, contains('sci-fi'));
    expect(groups.all().single.rule!.tags, contains('sci-fi'));
  });

  testWidgets(
    'Find entries and merge through the active tag on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(Scorate(db, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Future<void> open() async {
        await tap(find.byTooltip('Инструменты библиотеки'));
        await tap(find.text('Менеджер тегов'));
      }

      await open();
      await tester.enterText(find.byKey(const ValueKey('tag-search')), 'SCI');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('edit-tag-лето')), findsNothing);
      await tap(find.byKey(const ValueKey('tag-sci-fi')));
      expect(find.text('Показано: 2 из 3'), findsOneWidget);
      await open();
      await tap(find.byKey(const ValueKey('edit-tag-sci-fi')));
      await tap(find.text('Отмена'));
      expect(db.find('b')!.tags, 'sci-fi');
      await tap(find.byKey(const ValueKey('edit-tag-sci-fi')));
      await tester.enterText(
        find.byKey(const ValueKey('tag-name')),
        'фантастика',
      );
      await tester.pumpAndSettle();
      await tap(find.text('Объединить'));
      expect(db.find('b')!.tags, 'Фантастика');
      expect(find.text('Записей: 3'), findsOneWidget);
      expect(find.text('Город'), findsOneWidget);
    },
  );
}
