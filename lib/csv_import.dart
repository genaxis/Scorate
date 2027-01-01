import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';

import 'library.dart';
import 'preferences.dart';

part 'letterboxd.dart';

enum CsvField {
  ignore('Пропустить', 'Ignore'),
  title('Название', 'Title', ['name', 'наименование', 'произведение']),
  alternateTitles('Альтернативные названия', 'Alternative titles', [
    'alternate_titles',
    'aliases',
    'original_title',
  ]),
  category('Категория', 'Category', ['тип', 'type']),
  status('Статус', 'Status'),
  score('Оценка', 'Rating', ['личная оценка']),
  year('Год', 'Year', ['год выпуска']),
  genres('Жанры', 'Genres', ['жанр', 'genre']),
  credits('Авторы', 'Credits', ['автор', 'author', 'authors']),
  description('Описание', 'Description'),
  notes('Заметки', 'Notes', ['комментарий', 'заметка', 'note']),
  tags('Теги', 'Tags'),
  favorite('Избранное', 'Favourite', ['избранное', 'избранный']),
  progress('Прогресс', 'Progress'),
  total('Всего', 'Total'),
  season('Сезон', 'Season'),
  otherSeasons('Остальные сезоны', 'Other seasons', ['other_seasons']),
  minutes('Длительность (мин)', 'Duration (min)', ['duration_minutes']),
  source('Источник', 'Source');

  const CsvField(this.ru, this.en, [this.aliases = const []]);
  final String ru, en;
  final List<String> aliases;

  static CsvField detect(String header) {
    final key = header.trim().toLowerCase();
    return values.firstWhere(
      (field) => [
        field.name,
        field.ru.toLowerCase(),
        field.en.toLowerCase(),
        ...field.aliases,
      ].contains(key),
      orElse: () => ignore,
    );
  }
}

enum CsvPolicy { skip, update, copy }

enum CsvAction { add, update, skip, copy, invalid, unchanged }

enum CsvError {
  columns,
  title,
  category,
  status,
  score,
  favorite,
  progress,
  minutes,
  ambiguous,
  repeated,
  watchedDate,
  filmYear,
  stars,
  rewatch,
  review,
}

class CsvSheet {
  CsvSheet(this.headers, this.rows);
  final List<String> headers;
  final List<List<String>> rows;
  bool get letterboxd {
    final names = headers.map(_key).toSet();
    return names.containsAll({'name', 'watched date'}) &&
        (names.contains('letterboxd uri') || names.contains('rewatch'));
  }

  static Future<CsvSheet> read(String path) => Isolate.run(() {
    final file = File(path);
    if (file.lengthSync() > 32 * 1024 * 1024) {
      throw const FormatException('size');
    }
    return parse(file.readAsStringSync());
  });

  static CsvSheet parse(String input) {
    if (input.contains('\x00')) throw const FormatException('encoding');
    final text = input.startsWith('\uFEFF') ? input.substring(1) : input;
    final records = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var quoted = false, closed = false;
    String? separator;
    void finishField() {
      if (row.length >= 256) throw const FormatException('size');
      row.add(field.toString());
      field.clear();
      closed = false;
    }

    // Detect the first unquoted delimiter in the header. Preserve line breaks
    // and escaped double quotes inside the text exported by spreadsheets.
    for (var i = 0; i <= text.length; i++) {
      final char = i == text.length ? '\n' : text[i];
      if (quoted) {
        if (char != '"') {
          field.write(char);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
          closed = true;
        }
        continue;
      }
      if (separator == null && records.isEmpty && ',;\t'.contains(char)) {
        separator = char;
      }
      if (char == separator) {
        finishField();
      } else if (char == '\r' || char == '\n') {
        if (char == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        finishField();
        if (row.any((value) => value.trim().isNotEmpty)) {
          records.add(row);
          if (records.length > 50001) throw const FormatException('size');
        }
        row = [];
      } else if (char == '"' && field.isEmpty && !closed) {
        quoted = true;
      } else if (closed || char == '"') {
        throw const FormatException('quotes');
      } else {
        field.write(char);
      }
    }
    if (quoted || records.length < 2) throw const FormatException('csv');
    return CsvSheet(records.first, records.sublist(1));
  }
}

class CsvRow {
  CsvRow(
    this.title,
    this.action, {
    this.item,
    this.error,
    this.original,
    this.view,
  });
  final ImportedView? view;
  final String title;
  final CsvAction action;
  final Entry? item, original;
  final CsvError? error;
}

class CsvPlan {
  CsvPlan(
    this.rows,
    this.versions, {
    this.views = const {},
    this.letterboxd = false,
  });
  final Map<String, List<ImportedView>> views;
  final bool letterboxd;
  int get viewCount => views.values.fold(0, (sum, list) => sum + list.length);
  final List<CsvRow> rows;
  final Map<String, int> versions;
  late final changes = {
    for (final item in rows.map((r) => r.item).nonNulls) item.id: item,
  }.values.toList();

  Future<void> commit(String path) => Isolate.run(() {
    configureStorage();
    final db = sqlite3.open(path, mode: OpenMode.readWrite);
    try {
      Library(db).importEntries(changes, versions, () {
        final backups = Directory('${File(path).parent.path}/Backups')
          ..createSync(recursive: true);
        writeSnapshots(path, [
          '${backups.path}/before-csv-${DateTime.now().microsecondsSinceEpoch}-$pid.sqlite',
        ]);
      }, views: views);
    } finally {
      db.dispose();
    }
  });
}

String _key(String text) =>
    text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

int _choice(
  String text,
  List<String> labels,
  List<String> english,
  CsvError error,
) {
  final key = _key(text);
  for (var i = 0; i < labels.length; i++) {
    if (_key(labels[i]) == key || _key(english[i]) == key || '$i' == key) {
      return i;
    }
  }
  throw error;
}

class CsvImport {
  CsvImport(
    this.sheet,
    this.mapping,
    this.policy,
    this.defaultCategory, {
    bool? letterboxd,
  }) : letterboxd = letterboxd ?? sheet.letterboxd;
  final bool letterboxd;
  final CsvSheet sheet;
  final List<CsvField> mapping;
  final CsvPolicy policy;
  final int defaultCategory;

  Future<CsvPlan> preview(String path) => Isolate.run(() {
    configureStorage();
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      db.execute('BEGIN');
      return plan(
        db
            .select(
              'SELECT id,data,updated,created FROM entries WHERE deleted=0',
            )
            .map(Entry.read),
        db: db,
      );
    } finally {
      db.dispose();
    }
  });

  CsvPlan plan(Iterable<Entry> existing, {Database? db}) {
    if (letterboxd) {
      return _letterboxdPlan(sheet, existing, policy, db);
    }
    final fields = mapping.where((f) => f != CsvField.ignore);
    if (!fields.contains(CsvField.title) ||
        fields.toSet().length != fields.length ||
        mapping.length != sheet.headers.length) {
      throw const FormatException('mapping');
    }
    final versions = <String, int>{};
    final index = <(String, int), List<Entry>>{};
    for (final item in existing) {
      versions[item.id] = item.updated;
      (index[(_key(item.title), item.category)] ??= []).add(item);
    }
    final used = <(String, int, String)>{};
    final targets = <String>{};
    final rows = <CsvRow>[];
    final scorate =
        sheet.headers.contains('weighted_score') &&
        sheet.headers.contains('created_at');
    for (final cells in sheet.rows) {
      var title = '';
      try {
        if (cells.length != mapping.length) throw CsvError.columns;
        final data = <CsvField, String>{};
        for (final (i, field) in mapping.indexed) {
          if (field == CsvField.ignore || cells[i].trim().isEmpty) continue;
          var value = cells[i];
          if (scorate &&
              RegExp(r"^'(?:[\s\uFEFF]*[=+@-]|[\t\r\n])").hasMatch(value)) {
            value = value.substring(1);
          }
          data[field] = value;
        }
        title = data[CsvField.title]?.trim() ?? '';
        if (title.isEmpty) throw CsvError.title;
        final category = data[CsvField.category] == null
            ? defaultCategory
            : _choice(
                data[CsvField.category]!,
                categories,
                englishCategories,
                CsvError.category,
              );
        final year = data[CsvField.year]?.trim() ?? '';
        final name = _key(title);
        final candidates = (index[(name, category)] ?? const <Entry>[])
            .where(
              (e) =>
                  year.isEmpty ||
                  e.year.trim().isEmpty ||
                  e.year.trim() == year,
            )
            .toList();
        if (candidates.length > 1 && policy == CsvPolicy.update) {
          throw CsvError.ambiguous;
        }
        final match = candidates.firstOrNull;
        final old = policy == CsvPolicy.update ? match : null;
        final item = _entry(data, title, category, year, old);
        if (!used.add((name, category, year)) ||
            (old != null && !targets.add(old.id))) {
          throw CsvError.repeated;
        }
        final action = match == null
            ? CsvAction.add
            : policy == CsvPolicy.skip
            ? CsvAction.skip
            : policy == CsvPolicy.copy
            ? CsvAction.copy
            : jsonEncode(item.fields) == jsonEncode(old!.fields)
            ? CsvAction.unchanged
            : CsvAction.update;
        rows.add(
          CsvRow(
            title,
            action,
            original: match,
            item: action == CsvAction.skip || action == CsvAction.unchanged
                ? null
                : item,
          ),
        );
      } on CsvError catch (error) {
        rows.add(CsvRow(title, CsvAction.invalid, error: error));
      }
    }
    return CsvPlan(rows, versions);
  }

  Entry _entry(
    Map<CsvField, String> data,
    String title,
    int category,
    String year,
    Entry? old,
  ) {
    int number(CsvField field, int? previous) {
      final value = data[field]?.trim();
      if (value == null) return previous ?? 0;
      if (!RegExp(r'^\d+$').hasMatch(value) || int.tryParse(value) == null) {
        throw field == CsvField.minutes ? CsvError.minutes : CsvError.progress;
      }
      return int.parse(value);
    }

    final status = data[CsvField.status] == null
        ? old?.status ?? 0
        : _choice(
            data[CsvField.status]!,
            statuses,
            englishStatuses,
            CsvError.status,
          );
    final rating = data[CsvField.score]?.trim().replaceAll(',', '.');
    final score = rating == null ? old?.score : double.tryParse(rating);
    if (rating != null &&
        (score == null || !score.isFinite || score < 0 || score > 10)) {
      throw CsvError.score;
    }
    final favorite = switch (data[CsvField.favorite]?.trim().toLowerCase()) {
      null => old?.favorite ?? false,
      '1' || 'да' || 'true' || 'yes' => true,
      '0' || 'нет' || 'false' || 'no' => false,
      _ => throw CsvError.favorite,
    };
    final season = switch (data[CsvField.season]?.trim().toLowerCase()) {
      'specials' || 'спецвыпуски' => specials,
      _ => number(CsvField.season, old?.season),
    };
    final previous = old?.season == season
        ? (progress: old!.progress, total: old.total)
        : old?.otherSeasons[season];
    final progress = number(CsvField.progress, previous?.progress);
    final total = number(CsvField.total, previous?.total);
    final Seasons saved = old == null
        ? {}
        : {
            ...switchSeason(old.otherSeasons, old.tracking, (
              season: season,
              status: status,
              progress: progress,
              total: total,
            )),
          };
    final encoded = data[CsvField.otherSeasons];
    if (encoded != null) {
      try {
        final raw = jsonDecode(encoded);
        if (raw is! Map) throw CsvError.progress;
        saved.addAll(decodeSeasons(raw, category, season));
      } on FormatException {
        throw CsvError.progress;
      }
    }
    final item = Entry(
      id: old?.id,
      title: title,
      alternateTitles: alternateNames(title, [
        data[CsvField.alternateTitles] ?? old?.alternateTitles ?? '',
      ]),
      category: category,
      status: status,
      score: score,
      year: year.isEmpty ? old?.year ?? '' : year,
      releaseDate: old?.releaseDate,
      reminderDate: old?.reminderDate,
      genres: data[CsvField.genres] ?? old?.genres ?? '',
      credits: data[CsvField.credits] ?? old?.credits ?? '',
      description: data[CsvField.description] ?? old?.description ?? '',
      notes: data[CsvField.notes] ?? old?.notes ?? '',
      tags: data[CsvField.tags] ?? old?.tags ?? '',
      source: data[CsvField.source] ?? old?.source ?? '',
      favorite: favorite,
      criteria: old?.criteria ?? const {},
      progress: progress,
      total: total,
      season: season,
      otherSeasons: saved,
      minutes: number(CsvField.minutes, old?.minutes),
    );
    if (!validTracking(category, item.tracking)) throw CsvError.progress;
    if (item.minutes > 10080) throw CsvError.minutes;
    return item;
  }
}
