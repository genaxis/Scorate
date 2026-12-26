import 'library.dart';

class Filters {
  static const continuing = -2;
  bool favorite = false;
  int status = -1, sort = 0;
  final tags = <String>{};

  bool get active => favorite || status != -1 || tags.isNotEmpty;

  void clear() {
    favorite = false;
    status = -1;
    tags.clear();
  }

  FilterPreset snapshot(int category, String query) => FilterPreset(
    category: category,
    query: query.trim(),
    favorite: favorite,
    status: status,
    sort: sort,
    tags: tags.toSet(),
  );

  List<Entry> apply(List<Entry> items, int category, String query) =>
      snapshot(category, query).apply(items);

  void load(FilterPreset preset) {
    favorite = preset.favorite;
    status = preset.status;
    sort = preset.sort;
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
  });

  final int category, status, sort;
  final String query;
  final bool favorite;
  final Set<String> tags;

  Map<String, Object> get data => {
    'category': category,
    'query': query,
    'favorite': favorite,
    'status': status,
    'sort': sort,
    'tags': tags.toList(),
  };

  factory FilterPreset.read(Map<String, dynamic> data) {
    final category = data['category'] as int;
    final status = data['status'] as int;
    final sort = data['sort'] as int;
    if (category < -1 ||
        category >= categories.length ||
        status < Filters.continuing ||
        status >= statuses.length ||
        sort < 0 ||
        sort > 4) {
      throw const FormatException('Invalid filter');
    }
    return FilterPreset(
      category: category,
      query: data['query'] as String,
      favorite: data['favorite'] as bool,
      status: status,
      sort: sort,
      tags: Set<String>.from(data['tags'] as List),
    );
  }

  bool sameAs(FilterPreset other) =>
      category == other.category &&
      query == other.query &&
      favorite == other.favorite &&
      status == other.status &&
      sort == other.sort &&
      tags.length == other.tags.length &&
      tags.containsAll(other.tags);

  List<Entry> apply(List<Entry> items, {bool alreadyRecent = false}) {
    final q = query.toLowerCase().trim();
    if (alreadyRecent &&
        sort == 0 &&
        category < 0 &&
        !favorite &&
        status == -1 &&
        tags.isEmpty &&
        q.isEmpty) {
      return items;
    }
    final matches = items
        .where(
          (e) =>
              (category < 0 || category == e.category) &&
              (!favorite || e.favorite) &&
              (status == -1 ||
                  (status == Filters.continuing
                      ? e.inProgress
                      : e.status == status)) &&
              (tags.isEmpty || e.tagSet.containsAll(tags)) &&
              (q.isEmpty || e.matchesSearch(q)),
        )
        .toList();
    if (!alreadyRecent || sort != 0) {
      matches.sort(
        (a, b) => switch (sort) {
          1 => (b.score ?? -1).compareTo(a.score ?? -1),
          2 => (a.score ?? 11).compareTo(b.score ?? 11),
          3 => a.sortableTitle.compareTo(b.sortableTitle),
          4 => b.year.compareTo(a.year),
          _ => b.updated.compareTo(a.updated),
        },
      );
    }
    return matches;
  }
}
