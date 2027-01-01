import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/library_management.dart';
import 'package:scorate/rankings_store.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  configureStorage();
  test('Trash expiry works before Collections has been opened', () {
    final library = Library(sqlite3.openInMemory());
    addTearDown(library.db.dispose);
    final rankings = RankingsStore(library.db);
    final item = Entry(title: 'Удалено до первого открытия коллекций');
    library.save(item);
    library.deleteEntries([item.id]);
    final cutoff = DateTime.now().add(const Duration(seconds: 1));
    expect(purgeTrash(library, rankings, cutoff), 1);
    expect(library.trash(), isEmpty);
  });
  test(
    'Trash retention removes expired rows and links but keeps recent deletions',
    () {
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final collection = CollectionStore(library.db);
      final rankings = RankingsStore(library.db);
      final expired = Entry(title: 'Просрочено', score: 9, status: 2);
      final recent = Entry(title: 'Недавно');
      final kept = Entry(title: 'Осталось', score: 8);
      library.save(expired, backdrop: Uint8List.fromList([1, 2, 3]));
      library.save(recent);
      library.save(kept);
      final group = collection.save(
        name: 'Тест',
        description: '',
        franchise: false,
        cover: null,
      );
      collection.addMembers(group, [expired.id, kept.id]);
      collection.saveComment(group, expired.id, 'Истекает');
      collection.saveComment(group, kept.id, 'Остаётся');
      final board = rankings.createBoard('Топ');
      rankings.editBoard(
        board,
        (board) => board.pool.addAll([expired.id, kept.id]),
      );
      rankings.vote(expired.id, kept.id);
      library.deleteEntries([expired.id, recent.id]);
      final cutoff = DateTime.now().subtract(const Duration(days: 7));
      library.db.execute('UPDATE entries SET updated=? WHERE id=?', [
        cutoff.microsecondsSinceEpoch,
        expired.id,
      ]);

      expect(purgeTrash(library, rankings, cutoff), 1);
      expect(library.trash().single.id, recent.id);
      expect(library.history(expired.id), isEmpty);
      expect(library.diary(expired.id), isEmpty);
      expect(library.backdrop(expired.id), isNull);
      expect(collection.comments(group), {kept.id: 'Остаётся'});
      expect(rankings.board(board)?.pool, [kept.id]);
      expect(rankings.duels().standings, isEmpty);
      expect(
        library.db
            .select('SELECT entry_id FROM collection_entries')
            .single['entry_id'],
        kept.id,
      );
      expect(purgeTrash(library, rankings, cutoff), 0);
    },
  );

  test(
    'Merge preserves the kept progress, moves links and retains the other entry in trash',
    () {
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final collections = CollectionStore(library.db);
      final rankings = RankingsStore(library.db);
      final first = Entry(title: 'Один фильм', progress: 5, tags: 'Кино');
      final second = Entry(
        title: 'Один — фильм',
        score: 9,
        tags: 'кино, Триллер',
        notes: 'Заметка',
      );
      final other = Entry(title: 'Другой фильм', score: 8);
      for (final item in [first, second, other]) {
        library.save(item);
      }
      expect(
        duplicateGroups(library.all()).single.map((item) => item.id),
        unorderedEquals([first.id, second.id]),
      );
      final kept = library.find(first.id)!;
      final removed = library.find(second.id)!;
      final group = collections.save(
        name: 'Подборка',
        description: '',
        franchise: false,
        cover: null,
      );
      collections.addMembers(group, [second.id, other.id]);
      collections.saveComment(group, second.id, 'Второй');
      collections.saveComment(group, first.id, 'Первый');
      final board = rankings.createBoard('Топ');
      rankings.editBoard(board, (board) => board.pool.add(second.id));
      rankings.vote(second.id, first.id);
      rankings.vote(second.id, other.id);

      expect(mergeEntries(library, rankings, kept, removed), isTrue);
      expect(mergeEntries(library, rankings, kept, removed), isFalse);
      expect(library.find(first.id)?.progress, 5);
      expect(library.find(first.id)?.tags, 'Кино, Триллер');
      expect(library.find(first.id)?.notes, 'Заметка');
      expect(library.find(first.id)?.score, 9);
      expect(collections.members(group), [first.id, other.id]);
      expect(collections.comments(group), {first.id: 'Первый\n\nВторой'});
      expect(rankings.board(board)?.pool, [first.id]);
      expect(rankings.duels().standings[first.id]?.wins, 1);
      final trashed = library.trash().single;
      expect(trashed.id, second.id);
      library.restoreEntries({trashed.id: trashed.updated});
      expect(library.find(second.id)?.notes, 'Заметка');
      expect(library.history(second.id).single['score'], 9);
    },
  );

  test(
    'Batch edits update live smart membership and record status changes once',
    () {
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final item = Entry(
        title: 'Роман',
        category: 9,
        progress: 20,
        score: 9,
        tags: 'Старый',
      );
      final deleted = Entry(title: 'Удалённая', category: 9);
      library.save(item);
      library.save(deleted);
      library.deleteEntries([deleted.id]);
      const filter = FilterPreset(
        category: 9,
        status: 2,
        favorite: true,
        tags: {'книга'},
      );
      expect(filter.apply(library.all()), isEmpty);
      library.updateSelected(
        [item.id, deleted.id],
        status: 2,
        favorite: true,
        addTags: {'Книга'},
        removeTags: {'старый'},
      );
      library.updateSelected([item.id], status: 2, addTags: {'КНИГА'});
      final result = filter.apply(library.all()).single;
      expect(result.id, item.id);
      expect(result.tags, 'Книга');
      expect(result.progress, 20);
      expect(library.diary(item.id).map((event) => event.tracking.status), [
        0,
        2,
      ]);
      expect(library.trash().single.status, 0);
    },
  );
  test(
    'batch undo restores fields and removes its diary event, but skips later edits',
    () {
      final library = Library(sqlite3.openInMemory());
      addTearDown(library.db.dispose);
      final first = Entry(title: 'Первый', category: 0, status: 0);
      final second = Entry(title: 'Второй', category: 0, favorite: false);
      library.save(first);
      library.save(second);

      final update = library.updateSelected(
        [first.id, second.id],
        status: 2,
        favorite: true,
      );
      expect(update.changes, hasLength(2));
      expect(library.diary(first.id).last.tracking.status, 2);

      library.toggleFavorite(second.id);
      final undone = library.undoSelected(update);
      expect(undone.skipped, 1);
      expect(library.find(first.id)!.status, 0);
      expect(library.find(first.id)!.favorite, false);
      expect(library.diary(first.id), isEmpty);
      expect(library.find(second.id)!.status, 2);
      expect(library.find(second.id)!.favorite, false);
    },
  );
}
