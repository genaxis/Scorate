part of 'catalog.dart';

const _filmGenres = [
  'Action',
  'Adventure',
  'Animation',
  'Biography',
  'Comedy',
  'Crime',
  'Documentary',
  'Drama',
  'Family',
  'Fantasy',
  'History',
  'Horror',
  'Music',
  'Musical',
  'Mystery',
  'Romance',
  'Sci-Fi',
  'Sport',
  'Thriller',
  'War',
  'Western',
];
const _gameGenres = {
  'Action': 19,
  'Adventure': 21,
  'Strategy': 9,
  'RPG': 122,
  'Simulation': 599,
  'Indie': 492,
  'Casual': 597,
  'Sports': 701,
  'Horror': 1667,
  'Fantasy': 1684,
  'Sci-Fi': 3942,
  'Racing': 699,
  'Shooter': 1774,
  'Puzzle': 1664,
};
const _musicGenres = {
  'Pop': 132,
  'Rock': 152,
  'Jazz': 129,
  'Electronic': 106,
  'Classical': 98,
  'Metal': 464,
  'Dance': 113,
  'Hip Hop': 116,
  'Alternative': 85,
  'Blues': 153,
};
const _animeGenres = {
  'Action': 1,
  'Adventure': 2,
  'Comedy': 4,
  'Mystery': 7,
  'Drama': 8,
  'Fantasy': 10,
  'Horror': 14,
  'Romance': 22,
  'Sci-Fi': 24,
  'Sports': 30,
  'Thriller': 41,
};

String? _genre(String text, int type) {
  final query = text.trim().toLowerCase();
  if (query.isEmpty) return null;
  final options = _genresFor(type);
  if (query == 'фантастика' && options.contains('Sci-Fi')) return 'Sci-Fi';
  if (query == 'экшен' && options.contains('Action')) return 'Action';
  if (query == 'романтика' && options.contains('Romance')) return 'Romance';
  for (final g in options) {
    if (g.toLowerCase() == query || russianGenres(g).toLowerCase() == query) {
      return g;
    }
  }
  return null;
}

Iterable<String> _genresFor(int type) => switch (type) {
  7 => _gameGenres.keys,
  15 => _musicGenres.keys,
  -1 || 4 || 10 || 11 || 12 || 13 => _animeGenres.keys,
  9 => [
    'Fiction',
    'Fantasy',
    'Science Fiction',
    'Mystery',
    'Romance',
    'Horror',
    'Biography',
    'History',
    'Poetry',
    'Adventure',
    'Classics',
  ],
  _ => _filmGenres,
};

Future<List<Hit>> _tvMaze(String q, {bool webOnly = false}) async {
  try {
    final rows = await api(
      Uri.https('api.tvmaze.com', '/search/shows', {'q': q}),
    ).timeout(const Duration(seconds: 5));
    return [
      for (final row in rows)
        if (row['show'] case final Map m
            when !webOnly ||
                const {
                  'YouTube',
                  'Vimeo',
                  'Newgrounds',
                  'Rooster Teeth',
                }.contains(m['webChannel']?['name']))
          Hit(
            m['name'],
            webOnly ? 6 : 1,
            release(m['premiered']),
            clean(m['network']?['name'] ?? m['webChannel']?['name']),
            id: m['externals']?['imdb'] ?? '',
            poster: m['image']?['medium'] ?? '',
            genres: names(m['genres']),
            description: clean(m['summary']),
            source: [
              'TVmaze',
              m['id'],
              ?m['externals']?['imdb'],
              m['url'],
              'CC BY-SA',
            ].join(' · '),
          ),
    ];
  } catch (_) {
    return [];
  }
}

Future<List<Hit>> _seriesSearch(String q, String lang) async {
  final extra = _tvMaze(q);
  List<Hit> primary;
  try {
    primary = await _primary(q, 1, lang, null);
  } catch (_) {
    final other = await extra;
    if (other.isEmpty) rethrow;
    return other;
  }
  final shows = await extra;
  final byId = {
    for (final h in shows)
      if (h.id.isNotEmpty) h.id: h,
  };
  final merged = <Hit>[];
  for (final h in primary) {
    final tv = byId.remove(h.id);
    merged.add(
      tv == null
          ? h
          : Hit(
              h.title,
              h.category,
              h.year.isEmpty ? tv.year : h.year,
              h.detail,
              source: h.source,
              id: h.id,
              poster: h.poster.isEmpty ? tv.poster : h.poster,
              genres: h.genres.isEmpty ? tv.genres : h.genres,
              alternateTitles: h.alternateTitles,
            ),
    );
  }
  for (final tv in shows) {
    if (tv.id.isNotEmpty && !byId.containsKey(tv.id)) continue;
    if (merged.any((h) => h.title == tv.title && h.year == tv.year)) continue;
    merged.add(tv);
  }
  return merged;
}

Future<List<Hit>> _illustrated(
  String q,
  int type,
  String lang,
  String? genre, {
  int batch = 0,
}) async {
  final code = _animeGenres[genre];
  const fields =
      'id name russian genres{name russian} poster{originalUrl} airedOn{year} kind description';
  final arg = q.isEmpty
      ? 'order:popularity'
      : code == null
      ? r'search:$term'
      : r'genre:$term';
  final signature = q.isEmpty ? 'query' : r'query($term:String!)';
  final query =
      '$signature{animes($arg,page:${batch + 1},limit:12){$fields} mangas($arg,page:${batch + 1},limit:8){$fields}}';
  final hits = <Hit>[];
  try {
    final body = await fetch(
      Uri.https('shikimori.io', '/api/graphql'),
      jsonBody: {
        'query': query,
        if (q.isNotEmpty) 'variables': {'term': code?.toString() ?? q},
      },
    ).timeout(const Duration(seconds: 6));
    final data = jsonDecode(utf8.decode(body))['data'];
    for (final kind in ['animes', 'mangas']) {
      for (final m in data[kind] as List) {
        final category = kind == 'animes'
            ? 4
            : switch (m['kind']) {
                'manhwa' => 11,
                'light_novel' || 'novel' => 12,
                'manhua' => 13,
                _ => 10,
              };
        if (type >= 0 && category != type) continue;
        final ru = clean(m['russian']);
        final title = lang == 'ru' && ru.isNotEmpty ? ru : clean(m['name']);
        if (title.isEmpty) continue;
        final poster = clean(m['poster']?['originalUrl']);
        final genres = [
          for (final g in m['genres'] ?? [])
            lang == 'ru' ? g['russian'] ?? g['name'] : g['name'],
        ];
        hits.add(
          Hit(
            title,
            category,
            release(m['airedOn']?['year']),
            '',
            id: '${m['id']}',
            source: 'Shikimori · $kind/${m['id']}',
            alternateTitles: alternateNames(title, [ru, clean(m['name'])]),
            genres: names(genres),
            poster: poster,
            description: lang == 'ru'
                ? clean(
                    m['description'],
                  ).replaceAll(RegExp(r'\[/?[^\]]+\]'), '')
                : '',
          ),
        );
      }
    }
  } catch (_) {
    if (type == 4) return _primary(q, type, lang, genre, batch: batch);
    if (code != null || q.isEmpty) rethrow;
    return _wikiSearch(q, type, lang, batch: batch);
  }
  if (q.isEmpty) return hits;
  String key(String s) => searchKey(s).replaceAll(RegExp(r'[\s-]+'), '');
  final term = key(q);
  int rank(Hit h) =>
      [h.title, ...h.alternateTitles.split('\n')].any((s) => key(s) == term)
      ? 0
      : 1;
  hits.sort((a, b) {
    final order = rank(a).compareTo(rank(b));
    if (order != 0) return order;
    if (rank(a) == 0) {
      final date = (int.tryParse(a.year) ?? 9999).compareTo(
        int.tryParse(b.year) ?? 9999,
      );
      if (date != 0) return date;
    }
    return a.title.length.compareTo(b.title.length);
  });
  if (type != -1 || code != null) return hits;
  try {
    final wiki = await _wikiSearch(
      q,
      type,
      lang,
      batch: batch,
    ).timeout(const Duration(seconds: 5));
    return [
      ...hits,
      ...wiki.where(
        (w) =>
            !hits.any((h) => key(h.title) == key(w.title) && h.year == w.year),
      ),
    ];
  } catch (_) {
    if (hits.isEmpty) rethrow;
    return hits;
  }
}

final _steamTags = <String, Map<int, String>>{};
Future<Map<int, String>> _tagNames(String language) async {
  if (_steamTags.containsKey(language)) return _steamTags[language]!;
  try {
    final data = await api(
      Uri.https('api.steampowered.com', '/IStoreService/GetTagList/v1/', {
        'language': language,
      }),
    );
    return _steamTags[language] = {
      for (final tag in data['response']['tags'])
        tag['tagid'] as int: tag['name'] as String,
    };
  } catch (_) {
    return {};
  }
}

Future<List<Hit>> _steamInfo(List<Hit> hits, String lang) async {
  if (hits.isEmpty) return hits;
  final language = lang == 'ru' ? 'russian' : 'english';
  try {
    final tags = _tagNames(language);
    final data = await api(
      Uri.https('api.steampowered.com', '/IStoreBrowseService/GetItems/v1/', {
        'input_json': jsonEncode({
          'ids': [
            for (final hit in hits) {'appid': int.parse(hit.id)},
          ],
          'context': {'language': language, 'country_code': 'US'},
          'data_request': {
            'include_assets': true,
            'include_basic_info': true,
            'include_release': true,
            'include_tag_count': 5,
          },
        }),
      }),
    ).timeout(const Duration(seconds: 6));
    final byId = {
      for (final row in data['response']['store_items']) '${row['id']}': row,
    };
    final labels = await tags.timeout(
      const Duration(seconds: 2),
      onTimeout: () => <int, String>{},
    );
    return hits.map((h) {
      final row = byId[h.id];
      if (row == null) return h;
      final assets = row['assets'];
      final file = assets?['library_capsule'];
      final format = assets?['asset_url_format'];
      final poster = file is String && format is String
          ? 'https://shared.akamai.steamstatic.com/store_item_assets/${format.replaceAll(r'${FILENAME}', file)}'
          : h.poster;
      final date = row['release']?['steam_release_date'];
      final year = date is int && date > 0
          ? '${DateTime.fromMillisecondsSinceEpoch(date * 1000, isUtc: true).year}'
          : h.year;
      final ids = List<int>.from(row['tagids'] ?? []);
      final ordered = [
        ...ids.where(_gameGenres.containsValue),
        ...ids.where((id) => !_gameGenres.containsValue(id)),
      ];
      final genres = ordered
          .map((id) => labels[id])
          .nonNulls
          .take(3)
          .join(', ');
      return Hit(
        h.title,
        7,
        year,
        names([
          for (final dev in row['basic_info']?['developers'] ?? []) dev['name'],
        ]),
        poster: poster,
        id: h.id,
        source: h.source,
        genres: genres.isEmpty ? h.genres : genres,
      );
    }).toList();
  } catch (_) {
    return hits;
  }
}
