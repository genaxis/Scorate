part of 'csv_import.dart';

class _Film {
  _Film(this.title, this.year, this.original)
    : id = original?.id ?? Entry(title: title).id;
  final String id, title, year;
  final Entry? original;
  final tags = <String>{};
  final views = <ImportedView>[];

  Entry result() {
    if (original != null) return original!;
    return Entry(
      id: id,
      title: title,
      year: year,
      status: 2,
      source:
          views.map((v) => v.uri).where((url) => url.isNotEmpty).firstOrNull ??
          'Letterboxd',
      score: views.reversed.map((v) => v.score).nonNulls.firstOrNull,
      tags: tags.join(', '),
    );
  }
}

String _filmName(String text) => searchKey(_key(text));

CsvPlan _letterboxdPlan(
  CsvSheet sheet,
  Iterable<Entry> existing,
  CsvPolicy policy,
  Database? db,
) {
  final columns = {
    for (final (i, label) in sheet.headers.indexed) _key(label): i,
  };
  if (!columns.keys.toSet().containsAll({'name', 'watched date'}) ||
      columns.length != sheet.headers.length) {
    throw const FormatException('Letterboxd headers');
  }
  final versions = <String, int>{};
  final byId = <String, Entry>{};
  final names = <String, Set<Entry>>{};
  final links = <String, Set<Entry>>{};
  for (final entry in existing) {
    versions[entry.id] = entry.updated;
    if (entry.category != 0) continue;
    byId[entry.id] = entry;
    for (final name in [entry.title, ...entry.alternateTitles.split('\n')]) {
      if (name.trim().isNotEmpty) (names[_filmName(name)] ??= {}).add(entry);
    }
    if (entry.source.startsWith('https://boxd.it/') ||
        entry.source.startsWith('https://letterboxd.com/')) {
      (links[entry.source] ??= {}).add(entry);
    }
  }
  final known = <(String, String, String, bool)>{};
  final manual = <(String, String)>{};
  if (db != null && byId.isNotEmpty) {
    for (final row in db.select(
      '''SELECT d.entry_id,d.changed,v.watched,v.uri,v.rewatch
       FROM entry_diary d LEFT JOIN letterboxd_views v
       ON v.entry_id=d.entry_id AND v.changed=d.changed
       WHERE d.status=2 AND d.previous_status!=2''',
    )) {
      final item = byId[row['entry_id']];
      if (item == null) continue;
      if (row['watched'] == null) {
        manual.add((
          item.id,
          calendarDay(DateTime.fromMicrosecondsSinceEpoch(row['changed'])),
        ));
      } else {
        final uri = row['uri'] as String;
        if (uri.isNotEmpty) (links[uri] ??= {}).add(item);
        known.add((
          item.id,
          row['watched'] as String,
          uri,
          row['rewatch'] == 1,
        ));
      }
    }
  }
  final films = <(String, String), _Film>{};
  final selected = <String, _Film>{};
  final pending = <(int, _Film, ImportedView)>[];
  final rows = List<CsvRow?>.filled(sheet.rows.length, null);
  final today = calendarDay(DateTime.now());
  for (final (index, cells) in sheet.rows.indexed) {
    String read(String key) =>
        columns[key] == null ? '' : cells[columns[key]!].trim();
    var title = '';
    try {
      if (cells.length != sheet.headers.length) throw CsvError.columns;
      title = read('name');
      if (title.isEmpty) throw CsvError.title;
      final year = read('year');
      if (year.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(year)) {
        throw CsvError.filmYear;
      }
      final day = read('watched date');
      try {
        readCalendarDay(day);
      } on FormatException {
        throw CsvError.watchedDate;
      }
      if (day.compareTo(today) > 0) throw CsvError.watchedDate;
      final stars = read('rating').replaceAll(',', '.');
      final rating = double.tryParse(stars);
      if (stars.isNotEmpty &&
          (rating == null ||
              !rating.isFinite ||
              rating < .5 ||
              rating > 5 ||
              rating * 2 != (rating * 2).round())) {
        throw CsvError.stars;
      }
      final rewatch = switch (read('rewatch').toLowerCase()) {
        'yes' || '1' || 'true' => true,
        '' || 'no' || '0' || 'false' => false,
        _ => throw CsvError.rewatch,
      };
      final note = read('review');
      if (note.length > 500) throw CsvError.review;
      final uri = read('letterboxd uri');
      final view = (
        day: day,
        uri: uri,
        rewatch: rewatch,
        score: rating == null ? null : rating * 2,
        note: note,
      );
      final name = _filmName(title);
      final candidates = links[uri] ?? names[name] ?? const <Entry>{};
      final matches = candidates
          .where((e) => year.isEmpty || e.year.isEmpty || e.year == year)
          .toList();
      if (matches.length > 1) throw CsvError.ambiguous;
      final old = matches.firstOrNull;
      if (old != null && policy == CsvPolicy.skip) {
        rows[index] = CsvRow(title, CsvAction.skip, original: old, view: view);
        continue;
      }
      final film = old == null
          ? films.putIfAbsent((name, year), () => _Film(title, year, null))
          : selected.putIfAbsent(old.id, () => _Film(title, year, old));
      if (manual.contains((film.id, day)) ||
          !known.add((film.id, day, uri, rewatch))) {
        rows[index] = CsvRow(
          title,
          CsvAction.unchanged,
          original: old,
          view: view,
        );
        continue;
      }
      film.tags.addAll(
        read('tags').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
      );
      film.views.add(view);
      pending.add((index, film, view));
    } on CsvError catch (error) {
      rows[index] = CsvRow(title, CsvAction.invalid, error: error);
    }
  }
  final views = <String, List<ImportedView>>{};
  final items = <String, Entry>{};
  for (final film in [...films.values, ...selected.values]) {
    if (film.views.isEmpty) continue;
    film.views.sort((a, b) {
      final order = a.day.compareTo(b.day);
      if (order != 0 || a.rewatch == b.rewatch) return order;
      return a.rewatch ? 1 : -1;
    });
    items[film.id] = film.result();
    views[film.id] = film.views;
  }
  for (final (index, film, view) in pending) {
    rows[index] = CsvRow(
      film.title,
      film.original == null ? CsvAction.add : CsvAction.update,
      original: film.original,
      item: items[film.id],
      view: view,
    );
  }
  return CsvPlan(rows.cast<CsvRow>(), versions, views: views, letterboxd: true);
}
