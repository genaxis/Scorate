import 'library.dart';

// Indices are stored in saved filters and smart collections. Append new sorts.
enum LibrarySort {
  recent,
  scoreDown,
  scoreUp,
  titleUp,
  yearDown,
  titleDown,
  yearUp,
  oldest,
  statusUp,
  statusDown,
  progressDown,
  progressUp;

  int compare(Entry a, Entry b) {
    final order = switch (this) {
      recent => b.updated.compareTo(a.updated),
      oldest => a.updated.compareTo(b.updated),
      scoreDown => (b.score ?? -1).compareTo(a.score ?? -1),
      scoreUp => (a.score ?? 11).compareTo(b.score ?? 11),
      titleUp => a.sortableTitle.compareTo(b.sortableTitle),
      titleDown => b.sortableTitle.compareTo(a.sortableTitle),
      yearDown => b.year.compareTo(a.year),
      yearUp =>
        a.year.isEmpty != b.year.isEmpty
            ? (a.year.isEmpty ? 1 : -1)
            : a.year.compareTo(b.year),
      statusUp => a.status.compareTo(b.status),
      statusDown => b.status.compareTo(a.status),
      progressDown => b.progress.compareTo(a.progress),
      progressUp => a.progress.compareTo(b.progress),
    };
    if (order != 0) return order;
    final title = a.sortableTitle.compareTo(b.sortableTitle);
    return title != 0 ? title : a.id.compareTo(b.id);
  }
}

class Filters {
  static const continuing = -2;
  bool favorite = false;
  int status = -1, sort = 0;
  double? minScore;
  int? addedDays, idleDays;
  final tags = <String>{};

  bool get active =>
      favorite ||
      status != -1 ||
      tags.isNotEmpty ||
      minScore != null ||
      addedDays != null ||
      idleDays != null;

  void clear() {
    favorite = false;
    status = -1;
    minScore = null;
    addedDays = idleDays = null;
    tags.clear();
  }

  FilterPreset snapshot(int category, String query) => FilterPreset(
    category: category,
    query: query.trim(),
    favorite: favorite,
    status: status,
    sort: sort,
    tags: tags.toSet(),
    minScore: minScore,
    addedDays: addedDays,
    idleDays: idleDays,
  );

  List<Entry> apply(List<Entry> items, int category, String query) =>
      snapshot(category, query).apply(items);

  void load(FilterPreset preset) {
    favorite = preset.favorite;
    status = preset.status;
    sort = preset.sort;
    minScore = preset.minScore;
    addedDays = preset.addedDays;
    idleDays = preset.idleDays;
    tags
      ..clear()
      ..addAll(preset.tags);
  }
}

class FilterPreset {
  const FilterPreset({
    this.category = -1,
    this.query = '',
    this.favorite = false,
    this.status = -1,
    this.sort = 0,
    this.tags = const {},
    this.minScore,
    this.addedDays,
    this.idleDays,
  });

  final int category, status, sort;
  final String query;
  final bool favorite;
  final Set<String> tags;
  final double? minScore;
  final int? addedDays, idleDays;
  static const maxDays = 36500;
  bool get usesDates => addedDays != null || idleDays != null;

  Map<String, Object> get data => {
    'category': category,
    'query': query,
    'favorite': favorite,
    'status': status,
    'sort': sort,
    'tags': tags.toList(),
    'minScore': ?minScore,
    'addedDays': ?addedDays,
    'idleDays': ?idleDays,
  };

  factory FilterPreset.read(Map<String, dynamic> data) {
    final category = data['category'] as int;
    final status = data['status'] as int;
    final sort = data['sort'] as int;
    final score = data['minScore'];
    int? days(String key) {
      final value = data[key];
      if (value == null) return null;
      if (value is int && value >= 1 && value <= maxDays) return value;
      throw const FormatException('Invalid filter period');
    }

    if (score != null &&
        (score is! num || !score.isFinite || score < 0 || score > 10)) {
      throw const FormatException('Invalid minimum rating');
    }
    if (category < -1 ||
        category >= categories.length ||
        status < Filters.continuing ||
        status >= statuses.length ||
        sort < 0 ||
        sort >= LibrarySort.values.length) {
      throw const FormatException('Invalid filter');
    }
    return FilterPreset(
      category: category,
      query: data['query'] as String,
      favorite: data['favorite'] as bool,
      status: status,
      sort: sort,
      tags: Set<String>.from(data['tags'] as List),
      minScore: (score as num?)?.toDouble(),
      addedDays: days('addedDays'),
      idleDays: days('idleDays'),
    );
  }

  bool sameAs(FilterPreset other) =>
      category == other.category &&
      query == other.query &&
      favorite == other.favorite &&
      status == other.status &&
      sort == other.sort &&
      minScore == other.minScore &&
      addedDays == other.addedDays &&
      idleDays == other.idleDays &&
      tags.length == other.tags.length &&
      tags.containsAll(other.tags);

  Iterable<Entry> matching(
    List<Entry> items, {
    DateTime? now,
    bool looseTitles = false,
  }) {
    final q = searchKey(query);
    final compact = looseTitles ? titleKey(q) : '';
    if (category < 0 &&
        minScore == null &&
        !usesDates &&
        !favorite &&
        status == -1 &&
        tags.isEmpty &&
        q.isEmpty) {
      return items;
    }
    // Calendar boundaries, including today, even across daylight saving changes.
    final date = now ?? DateTime.now();
    int start(int days) => DateTime(
      date.year,
      date.month,
      date.day + 1 - days,
    ).microsecondsSinceEpoch;
    final addedSince = addedDays == null ? null : start(addedDays!);
    final tomorrow = addedSince == null ? null : start(0);
    final idleBefore = idleDays == null ? null : start(idleDays!);
    return items.where(
      (e) =>
          (category < 0 || category == e.category) &&
          (!favorite || e.favorite) &&
          (minScore == null || (e.score != null && e.score! >= minScore!)) &&
          (addedSince == null ||
              (e.created >= addedSince && e.created < tomorrow!)) &&
          (idleBefore == null || (e.updated > 0 && e.updated < idleBefore)) &&
          (status == -1 ||
              (status == Filters.continuing
                  ? e.inProgress
                  : e.status == status)) &&
          (tags.isEmpty || e.tagSet.containsAll(tags)) &&
          (q.isEmpty || e.matchesSearch(q, compact: compact)),
    );
  }

  List<Entry> apply(
    List<Entry> items, {
    bool alreadyRecent = false,
    bool looseTitles = false,
    DateTime? now,
  }) {
    final filtered = matching(items, now: now, looseTitles: looseTitles);
    if (alreadyRecent && sort == 0 && identical(filtered, items)) return items;
    final matches = filtered.toList();
    if (!alreadyRecent || sort != 0) {
      matches.sort(LibrarySort.values[sort].compare);
    }
    return matches;
  }
}
