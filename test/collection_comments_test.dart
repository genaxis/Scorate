import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/collection_store.dart';
import 'package:scorate/library.dart';
import 'package:scorate/library_filters.dart';
import 'package:scorate/main.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library library;
  late CollectionStore store;
  late Entry item;
  late int smart;
  setUp(() {
    library = Library(sqlite3.openInMemory());
    store = CollectionStore(library.db);
    item = Entry(title: 'Маяк', score: 8, notes: 'Личная заметка');
    library.save(item);
    store.saveRule('Избранные истории', const FilterPreset(minScore: 7));
    smart = store.all().single.id;
  });
  tearDown(() => library.db.dispose());

  test('Comments are isolated and survive changes in membership', () {
    final id = store.save(
      name: 'Вечер',
      description: '',
      franchise: false,
      cover: null,
    );
    store.addMembers(id, [item.id]);
    store.saveComment(id, item.id, ' Вечерний показ ');
    store.saveComment(smart, item.id, 'Для обсуждения');
    store.setMembers(id, []);
    store.updateRule(smart, const FilterPreset(minScore: 9));
    expect(store.entriesFor(store.find(smart)!, library.all()), isEmpty);
    store.addMembers(id, [item.id]);
    store.updateRule(smart, const FilterPreset(minScore: 8));
    expect(
      store.entriesFor(store.find(smart)!, library.all()).single.id,
      item.id,
    );
    expect(store.comments(smart)[item.id], 'Для обсуждения');
    expect(store.comments(id)[item.id], 'Вечерний показ');
    store.remove(id);
    expect(store.comments(id), isEmpty);
    expect(store.comments(smart)[item.id], 'Для обсуждения');
    expect(library.find(item.id)!.notes, 'Личная заметка');
  });

  testWidgets(
    'Narrow smart collection supports adding, cancelling, editing and clearing a comment',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('navigation-5')));
      await tap(find.text('Избранные истории'));
      final field = find.byKey(const ValueKey('collection-comment'));
      await tap(find.byTooltip('Добавить комментарий'));
      const text = 'Сначала посмотреть фильм.\nЗатем обсудить финал.';
      await tester.enterText(field, text);
      await tap(find.text('Сохранить'));
      expect(find.text(text), findsOneWidget);
      await tap(find.byTooltip('Изменить комментарий'));
      await tester.enterText(field, 'Черновик');
      await tap(find.text('Отмена'));
      expect(store.comments(smart)[item.id], text);
      await tap(find.byTooltip('Изменить комментарий'));
      await tester.enterText(field, 'Обновлено');
      await tap(find.text('Сохранить'));
      expect(find.text('Обновлено'), findsOneWidget);
      await tap(find.byTooltip('Изменить комментарий'));
      await tester.enterText(field, ' ');
      await tap(find.text('Сохранить'));
      expect(store.comments(smart), isEmpty);
      expect(find.byTooltip('Добавить комментарий'), findsOneWidget);
    },
  );
}
