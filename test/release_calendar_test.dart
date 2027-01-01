import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/library.dart';
import 'package:scorate/main.dart';
import 'package:scorate/preferences.dart';
import 'package:scorate/release_calendar.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  configureStorage();
  late Library library;
  setUp(() => library = Library(sqlite3.openInMemory()));
  tearDown(() => library.db.dispose());

  test(
    'iCalendar keeps civil dates, stable separate IDs and folded UTF-8 text',
    () {
      final day = DateTime(2024, 2, 29);
      final item = Entry(
        title: '${'Север 🎬' * 12}, часть; 2\\3\r\nBEGIN:VEVENT',
        notes: 'private',
        releaseDate: day,
        reminderDate: day,
      );
      String export(DateTime when) => calendarIcs(
        planEvents([item], DateTime(2024), DateTime(2025)),
        release: 'Выход',
        reminder: 'Напоминание',
        generated: when,
      );
      final text = export(DateTime.utc(2026, 1, 1, 0, 1, 2));
      expect(text, endsWith('END:VCALENDAR\r\n'));
      expect(text, contains('DTSTAMP:20260101T000102Z'));
      expect(text, isNot(contains('private')));
      final lines = text.split('\r\n');
      expect(lines.every((l) => utf8.encode(l).length <= 75), isTrue);
      expect(lines.where((l) => l == 'BEGIN:VEVENT'), hasLength(2));
      expect(
        lines.where((l) => l == 'DTSTART;VALUE=DATE:20240229'),
        hasLength(2),
      );
      expect(lines.where((l) => l == 'TRIGGER:PT9H'), hasLength(1));
      expect(
        text.replaceAll('\r\n ', ''),
        contains(r'\, часть\; 2\\3\nBEGIN:VEVENT'),
      );
      Set<String> ids(String value) =>
          value.split('\r\n').where((l) => l.startsWith('UID:')).toSet();
      expect(ids(text), hasLength(2));
      expect(ids(export(DateTime.now())), ids(text));
    },
  );

  testWidgets(
    'Narrow calendar exports only checked events; cancel and retry are safe',
    (tester) async {
      tester.view.physicalSize = const Size(390, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final today = DateUtils.dateOnly(DateTime.now());
      final other = DateTime(today.year, today.month + 1, 1);
      final dir = Directory.systemTemp.createTempSync('scorate-ics-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/Планы.ics');
      String? destination;
      const channel = MethodChannel('scorate/files');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'saveCalendar');
        return destination;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: ReleaseCalendar([
              Entry(title: 'Маяк', releaseDate: today, reminderDate: today),
              Entry(title: 'Юг', releaseDate: other),
              Entry(title: 'Скрыто', status: 2, releaseDate: today),
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Экспорт .ics'));
      expect(find.text('Выбрано: 2 из 2'), findsOneWidget);
      await tap(
        find.descendant(
          of: find.byKey(const ValueKey('calendar-range')),
          matching: find.byType(OutlinedButton),
        ),
      );
      await tap(find.text('Все даты').last);
      await tap(find.text('Выбрано: 3 из 3'));
      final save = find.widgetWithText(FilledButton, 'Сохранить .ics');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tap(find.widgetWithText(CheckboxListTile, 'Маяк').first);
      Future<void> submit() async {
        final callback =
            tester.widget<FilledButton>(save).onPressed
                as Future<void> Function();
        await tester.runAsync(callback);
        await tester.pumpAndSettle();
      }

      await submit();
      expect(find.text('Выбрано: 1 из 3'), findsOneWidget);
      destination = '${dir.path}/other.txt';
      await submit();
      expect(find.textContaining('Не удалось сохранить'), findsOneWidget);
      expect(dir.listSync(), isEmpty);
      destination = file.path;
      await submit();
      expect(find.textContaining('Сохранено событий: 1'), findsOneWidget);
      final text = file.readAsStringSync();
      expect(text, contains('SUMMARY:Напоминание: Маяк'));
      expect(text, isNot(contains('Выход:')));
      expect(text, isNot(contains('Юг')));
      expect(dir.listSync(), hasLength(1));
    },
  );

  test(
    'Week crosses years; only active plans appear and both dates survive status changes',
    () {
      final monday = DateTime(2025, 12, 29), sunday = DateTime(2026, 1, 4);
      final item = Entry(
        title: 'Север',
        releaseDate: sunday,
        reminderDate: monday,
      );
      library.save(item);
      library.save(
        Entry(
          title: 'За границей',
          releaseDate: DateTime(2025, 12, 28),
          reminderDate: DateTime(2026, 1, 5),
        ),
      );
      final trash = Entry(title: 'Удалено', releaseDate: sunday);
      library.save(trash);
      library.deleteEntries([trash.id]);
      List<PlanEvent> week() =>
          weekEvents(library.all(), DateTime(2026, 1, 1, 21));
      expect(week().map((e) => e.day), [monday, sunday]);
      expect(week().map((e) => e.reminder), [true, false]);
      final change = library.setTracking(library.find(item.id)!, (
        status: 1,
        season: 0,
        progress: 0,
        total: 0,
      ))!;
      expect(week(), isEmpty);
      expect(library.undoTracking(change), isTrue);
      expect(week(), hasLength(2));
      expect(readCalendarDay('2024-02-29'), DateTime(2024, 2, 29));
      expect(() => readCalendarDay('2025-02-29'), throwsFormatException);
    },
  );

  testWidgets(
    'Reminder opens calendar; narrow month navigation, filters and details',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final today = DateUtils.dateOnly(DateTime.now());
      final next = DateTime(today.year, today.month + 1, 2);
      library.save(
        Entry(title: 'Север', releaseDate: today, reminderDate: today),
      );
      library.save(Entry(title: 'Юг', releaseDate: next));
      final prefs = Preferences(library)..set('startPage', 'dashboard');
      addTearDown(prefs.dispose);
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.text('Напоминание: Север'), findsOneWidget);
      await tap(find.text('Календарь'));
      Finder inside(Finder f) =>
          find.descendant(of: find.byType(ReleaseCalendar), matching: f);
      expect(inside(find.byType(PlanTile)), findsNWidgets(2));
      await tap(find.byTooltip('Следующий месяц'));
      expect(inside(find.text('Юг')), findsOneWidget);
      await tap(inside(find.text('3')));
      expect(inside(find.byType(PlanTile)), findsNothing);
      await tap(find.text('Весь месяц'));
      await tap(inside(find.text('Юг')));
      expect(find.text('Запись библиотеки'), findsOneWidget);
      await tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tap(find.text('Календарь релизов'));
      expect(inside(find.byType(PlanTile)), findsNWidgets(2));
    },
  );

  testWidgets(
    'Editor saves two independent dates and clears only the selected one',
    (tester) async {
      final item = Entry(title: 'Маяк');
      library.save(item);
      await tester.pumpWidget(Scorate(library, Directory.systemTemp));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Редактирование'));
      Future<void> edit() async {
        await tap(find.text('Маяк').first);
        await tap(find.byTooltip('Редактировать запись'));
      }

      await edit();
      for (final (label, day) in [('Дата выхода', 4), ('Напомнить', 2)]) {
        await tap(find.text(label));
        Navigator.pop(
          tester.element(find.byType(DatePickerDialog)),
          DateTime(2030, 5, day),
        );
        await tester.pumpAndSettle();
      }
      await tap(find.text('Сохранить'));
      expect(library.find(item.id)!.releaseDate, DateTime(2030, 5, 4));
      expect(library.find(item.id)!.reminderDate, DateTime(2030, 5, 2));
      await edit();
      await tap(find.byTooltip('Убрать: Напомнить'));
      await tap(find.text('Сохранить'));
      expect(library.find(item.id)!.releaseDate, DateTime(2030, 5, 4));
      expect(library.find(item.id)!.reminderDate, isNull);
    },
  );
}
