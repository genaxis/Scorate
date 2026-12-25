import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  test('Colour boundaries', () {
    expect(<double>[0, 2, 2.1, 6, 6.1, 9.9, 10].map(band), [
      0,
      0,
      1,
      1,
      2,
      2,
      3,
    ]);
  });
  test('Tags, favourite, category and status combine', () {
    final filters = Filters()
      ..favorite = true
      ..status = 2
      ..tags.addAll(['кино', 'a']);
    final items = [
      Entry(title: 'A', tags: 'КИНО, a', favorite: true, status: 2),
      Entry(title: 'B', tags: 'кино, b', favorite: true, status: 2),
      Entry(title: 'C', tags: 'кино, a', status: 2),
      Entry(
        title: 'D',
        category: 1,
        tags: 'кино, a',
        favorite: true,
        status: 2,
      ),
    ];
    expect(filters.apply(items, 0, '').single.title, 'A');
    filters.clear();
    expect(filters.apply(items, -1, '').length, 4);
  });
  test('Automatic slots are independent and manual backups survive', () async {
    final dir = Directory.systemTemp.createTempSync('scorate-autotest');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = Library(sqlite3.open('${dir.path}/library.sqlite'));
    addTearDown(db.db.dispose);
    final copies = Snapshots(dir);
    db.save(Entry(title: 'A'));
    await copies.run();
    expect(copies.output.listSync().length, 3);
    int records(int minutes) {
      final saved = sqlite3.open(copies.slot(minutes).path);
      try {
        return saved.select('SELECT id FROM entries').length;
      } finally {
        saved.dispose();
      }
    }

    db.save(Entry(title: 'B'));
    for (final m in [11, 61, 181]) {
      await copies.run(time: DateTime.now().add(Duration(minutes: m)));
      for (final p in periods) {
        expect(records(p), p < m ? 2 : 1);
      }
    }
    await copies.run(manual: true);
    expect(copies.output.listSync().length, 4);
  });
  testWidgets('Browse, import, filter, switch theme and language', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.tap(find.text(text).first);
      await tester.pumpAndSettle();
    }

    await tap('Каталог');
    await tap('Интерстеллар');
    await tap('Сохранить');
    expect(db.all().single.year, '2014');
    await tap('Библиотека');
    await tap('Фильтры');
    await tap('Только избранное');
    await tap('Применить');
    expect(find.text('Нет совпадений'), findsOneWidget);
    await tap('Настройки');
    await tap('Тёмная');
    await tester.tap(find.text('Светлая').last);
    await tester.pumpAndSettle();
    await tap('Русский');
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    expect(Preferences(db).lang, 'en');
    expect(Preferences(db).mode, 'light');
  });
}
