import 'dart:io';
import 'package:scorate/catalog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scorate/main.dart';
import 'package:scorate/library.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

class PreviewNetwork extends HttpOverrides {}

void main() {
  testWidgets('Desktop design preview', (tester) async {
    configureStorage();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 840);
    addTearDown(tester.view.reset);
    for (final font in ['Georgia', 'Bahnschrift', 'Segoe UI']) {
      final f = File(
        'C:/Windows/Fonts/${font.toLowerCase().replaceAll(" ", "")}.ttf',
      );
      final loader = FontLoader(font)
        ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      await loader.load();
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final db = Library(sqlite3.openInMemory());
    addTearDown(db.db.dispose);
    for (final hit in picks.take(4)) {
      final i = picks.indexOf(hit);
      final cover = const bool.fromEnvironment('LIVE')
          ? await tester.runAsync(
              () => HttpOverrides.runWithHttpOverrides(
                () => downloadCover(hit.poster),
                PreviewNetwork(),
              ),
            )
          : null;
      db.save(
        Entry(
          title: pickNames[hit.title] ?? hit.title,
          category: 0,
          year: hit.year,
          score: [10.0, 8.5, 5.5, 2.0][i],
          status: 2,
        ),
        image: cover,
      );
    }
    await tester.pumpWidget(Scorate(db, Directory.systemTemp));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final context = tester.element(find.byType(Scaffold));
      for (final image in tester.widgetList<Image>(find.byType(Image))) {
        if (!context.mounted) return;
        await precacheImage(image.image, context);
      }
    });
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('../.tools/library.png'),
    );
    await tester.tap(find.text('Выделение'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выбрать все'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Автозаполнение'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(AlertDialog),
      matchesGoldenFile('../.tools/batch.png'),
    );
    await tester.tap(find.text('Выбрать записи'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Снять все').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Прибытие').last);
    await tester.tap(find.text('Интерстеллар').last);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(AlertDialog).last,
      matchesGoldenFile('../.tools/selection.png'),
    );
    await tester.tap(find.text('Отмена').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('../.tools/settings.png'),
    );
  }, skip: !const bool.fromEnvironment('PREVIEW'));
}
