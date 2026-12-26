import 'package:flutter_test/flutter_test.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/library_management.dart';
import 'package:scorate/rankings_store.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  configureStorage();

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
}
