part of 'catalog.dart';

String _compactTitle(String title) =>
    searchKey(title).replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

// Keep provider ordering inside each group, including popularity for ties.
List<Hit> _rankTitles(List<Hit> hits, String term) {
  final query = _compactTitle(term);
  if (query.isEmpty) return hits;
  final groups = List.generate(5, (_) => <Hit>[]);
  for (final h in hits) {
    var rank = 4;
    for (final title in [h.title, ...h.alternateTitles.split('\n')]) {
      final name = _compactTitle(title);
      final score = name == query
          ? 0
          : name.startsWith(query)
          ? 2
          : name.contains(query)
          ? 3
          : 4;
      if (score < rank) rank = score;
    }
    // A web series and its print adaptation can share the same name.
    if (rank == 0 && h.category != 6) rank = 1;
    groups[rank].add(h);
  }
  return groups.expand((g) => g).toList();
}

Future<List<Hit>> _articleTitles(String q, String lang) async {
  Future<dynamic> search(String text, {bool exact = false}) async {
    final response = await api(
      Uri.https('$lang.wikipedia.org', '/w/api.php', {
        'action': 'query',
        'format': 'json',
        if (exact) ...{
          'titles': text,
          'redirects': '1',
        } else ...{
          'generator': 'search',
          'gsrsearch': text,
          'gsrlimit': '3',
          'gsrinfo': 'suggestion',
        },
        'prop': 'extracts|pageimages|pageprops',
        'exintro': '1',
        'explaintext': '1',
        'exsentences': '2',
        'exlimit': '3',
        'pilicense': 'any',
        'pithumbsize': '400',
        'ppprop': 'wikibase_item',
      }),
    );
    return response['query'];
  }

  final term = _compactTitle(q);
  if (term.length < 4) return [];
  dynamic results;
  try {
    results = await search(q);
    final suggestion = results?['searchinfo']?['suggestion'];
    if (suggestion is String &&
        suggestion != q &&
        _compactTitle(suggestion) == term) {
      results = await search(suggestion, exact: true);
    }
  } catch (_) {
    // The full-text index can be busy even when page lookups still work.
  }
  if (results?['pages'] == null) {
    final data = await api(
      Uri.https('$lang.wikipedia.org', '/w/api.php', {
        'action': 'query',
        'list': 'search',
        'srsearch': q,
        'format': 'json',
        'srlimit': '5',
        'srinfo': 'suggestion|rewrittenquery',
      }),
    );
    final match = (data['query']['search'] as List)
        .map((m) => m['title'] as String)
        .where((title) => _compactTitle(title).contains(term))
        .firstOrNull;
    final text = match ?? data['query']['searchinfo']?['suggestion'];
    if (text is! String || !_compactTitle(text).contains(term)) return [];
    results = await search(text, exact: true);
  }
  final hits = <Hit>[];
  for (final m in results?['pages']?.values ?? []) {
    if (m['missing'] != null) continue;
    final title = clean(m['title']);
    if (!_compactTitle(title).contains(term)) continue;
    final description = clean(m['extract']);
    final intro = description.split(' — ').last;
    final aliases = RegExp('«([^»]+)»')
        .allMatches(description.split(' — ').first)
        .map((match) => match[1]!.replaceAll('\u0301', ''))
        .toList();
    final web = RegExp(
      r'веб[- ](?:мульт)?сериал|web (?:animated )?series',
      caseSensitive: false,
    ).hasMatch(intro);
    final id = m['pageprops']?['wikibase_item'] ?? '${m['pageid']}';
    hits.add(
      Hit(
        title,
        web ? 6 : 14,
        '',
        '',
        id: id,
        description: description,
        alternateTitles: alternateNames(title, aliases),
        source: 'Wikipedia · $id · CC BY-SA',
        poster: clean(m['thumbnail']?['source']),
      ),
    );
  }
  return hits;
}

String _identity(Hit h) {
  if (h.id.isNotEmpty && h.category != 15) return '${h.category}:${h.id}';
  if (h.category == 15) {
    return '15:${searchKey(h.title)}:${searchKey(h.detail)}';
  }
  return '${h.category}:${searchKey(h.title)}:${h.year}:${h.source}';
}

List<Hit> _mergeHits(List<Hit> primary, List<Hit> extra) {
  final merged = [...primary];
  for (final h in extra) {
    final i = merged.indexWhere(
      (m) =>
          _identity(m) == _identity(h) ||
          (m.category == h.category &&
              m.year.isNotEmpty &&
              m.year == h.year &&
              searchKey(m.title) == searchKey(h.title) &&
              (h.category != 9 || searchKey(m.detail) == searchKey(h.detail))),
    );
    if (i < 0) {
      merged.add(h);
    } else if (merged[i].poster.isEmpty && h.poster.isNotEmpty) {
      merged[i] = merged[i].withPoster(h.poster);
    }
  }
  return merged;
}

Future<List<Hit>> _extraSearch(
  String q,
  int type,
  String lang,
  int batch,
) async {
  Future<List<Hit>> optional(Future<List<Hit>> Function() request) async {
    try {
      return await request().timeout(const Duration(seconds: 4));
    } catch (_) {
      return [];
    }
  }

  if (type == 0 || type == 1) {
    if (batch > 0) return [];
    return optional(() async {
      final term = q.toLowerCase().replaceAll(RegExp(r'\s+'), '_');
      final data = await api(
        Uri.https(
          'v3.sg.media-imdb.com',
          '/suggestion/${term.characters.first}/$term.json',
        ),
      );
      return [
        for (final m in data['d'])
          if ((type == 0
                  ? m['qid'] == 'movie'
                  : ['tvSeries', 'tvMiniSeries'].contains(m['qid'])) &&
              RegExp(r'^tt\d+$').hasMatch('${m['id']}') &&
              searchKey(clean(m['l'])).contains(searchKey(q)))
            Hit(
              m['l'],
              type,
              release(m['y']),
              clean(m['s']),
              id: m['id'],
              source: 'Cinemeta',
              poster: clean(m['i']?['imageUrl']),
            ),
      ];
    });
  }
  if (type == 9 || type == 15) {
    final music = type == 15;
    return optional(() async {
      final data = await api(
        Uri.https('itunes.apple.com', '/search', {
          'media': music ? 'music' : 'ebook',
          'term': q,
          'limit': '20',
          'offset': '${batch * 20}',
          'country': lang == 'ru' ? 'RU' : 'US',
        }),
      );
      return [
        for (final m in data['results'])
          if (m['trackName'] != null &&
              m['trackId'] != null &&
              (music ? m['kind'] == 'song' : m['kind'] == 'ebook'))
            Hit(
              music ? "${m['artistName']} — ${m['trackName']}" : m['trackName'],
              type,
              release(m['releaseDate']),
              clean(m[music ? 'collectionName' : 'artistName']),
              source: "${music ? 'iTunes' : 'Apple Books'} · ${m['trackId']}",
              id: '${m['trackId']}',
              poster: clean(
                m['artworkUrl100'],
              ).replaceFirst('100x100bb', '400x400bb'),
              genres: clean(m['primaryGenreName']),
              description: clean(m['description']),
            ),
      ];
    });
  }
  if (type == 7 && batch == 0) {
    return optional(() async {
      final data = await api(
        Uri.https('www.cheapshark.com', '/api/1.0/games', {
          'title': q,
          'limit': '15',
        }),
      );
      return [
        for (final m in data)
          if (m['external'] != null &&
              RegExp(r'^\d+$').hasMatch('${m['steamAppID']}'))
            Hit(
              m['external'],
              7,
              '',
              '',
              source: 'Steam',
              id: '${m['steamAppID']}',
              poster: clean(m['thumb']),
            ),
      ];
    });
  }
  if (type != -1) return [];
  final local = batch == 0 ? _localPicks(6, lang, query: q) : const <Hit>[];
  final mazeQuery = local.length == 1
      ? picks.firstWhere((pick) => pick.id == local.single.id).title
      : q;
  final groups = await Future.wait([
    if (batch == 0) optional(() => _articleTitles(q, lang)),
    if (batch == 0) optional(() => _tvMaze(mazeQuery, webOnly: true)),
    optional(() async {
      final data = await api(
        Uri.https('kitsu.io', '/api/edge/anime', {
          'filter[text]': q,
          'page[limit]': '10',
          'page[offset]': '${10 * batch}',
        }),
      );
      return [
        for (final m in data['data'])
          if (m['attributes'] case final Map a)
            Hit(
              a['canonicalTitle'],
              4,
              release(a['startDate']),
              '',
              source: "Kitsu · ${m['id']}",
              id: "kitsu:${m['id']}",
              poster: clean(a['posterImage']?['medium']),
              description: clean(a['synopsis']),
            ),
      ];
    }),
    optional(() async {
      final data = await api(
        Uri.https('api.mangadex.org', '/manga', {
          'title': q,
          'includes[]': 'cover_art',
          'limit': '10',
          'offset': '${10 * batch}',
        }),
      );
      final hits = <Hit>[];
      for (final m in data['data']) {
        final a = m['attributes'];
        final file = (m['relationships'] as List)
            .where((r) => r['type'] == 'cover_art')
            .firstOrNull?['attributes']?['fileName'];
        final title =
            a['title'][lang] ??
            (a['altTitles'] as List).map((v) => v[lang]).nonNulls.firstOrNull ??
            a['title']['en'] ??
            a['title'].values.first;
        hits.add(
          Hit(
            title,
            switch (a['originalLanguage']) {
              'ko' => 11,
              'zh' || 'zh-hk' => 13,
              _ => 10,
            },
            release(a['year']),
            '',
            source: "MangaDex · ${m['id']}",
            id: m['id'],
            description: clean(
              a['description']?[lang] ?? a['description']?['en'],
            ),
            poster: file == null
                ? ''
                : "https://uploads.mangadex.org/covers/${m['id']}/$file.256.jpg",
            genres: names([
              for (final tag in a['tags'])
                if (tag['attributes']['group'] == 'genre')
                  tag['attributes']['name']['en'],
            ]),
          ),
        );
      }
      return hits;
    }),
  ]);
  final remote = groups.expand((g) => g).toList();
  if (local.isEmpty) return remote;
  // Keep the translated title and aliases when the network returns
  // the original name. Prefer a localised description if available.
  final extra = <Hit>[];
  for (final pick in local) {
    bool same(Hit hit) =>
        hit.category == pick.category &&
        (hit.id == pick.id ||
            (hit.source.startsWith('Wikipedia · ') &&
                titleKey(hit.title) == titleKey(pick.title)));
    final match = remote.where(same).firstOrNull;
    if (match == null) continue;
    remote.removeWhere(same);
    extra.add(
      Hit(
        pick.title,
        pick.category,
        pick.year,
        pick.detail,
        source: match.source == pick.source
            ? pick.source
            : '${pick.source} · ${match.source}',
        id: pick.id,
        poster: pick.poster,
        genres: pick.genres,
        alternateTitles: pick.alternateTitles,
        description: match.description,
      ),
    );
  }
  return [...extra, ...remote];
}

Future<String?> _alternativePoster(Hit hit) async {
  if (hit.source == 'Cinemeta' && RegExp(r'^tt\d+$').hasMatch(hit.id)) {
    final data = await api(
      Uri.https('v3.sg.media-imdb.com', '/suggestion/t/${hit.id}.json'),
    );
    return (data['d'] as List)
        .where((m) => m['id'] == hit.id)
        .firstOrNull?['i']?['imageUrl'];
  }
  if (hit.source == 'Steam' && RegExp(r'^\d+$').hasMatch(hit.id)) {
    return 'https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/${hit.id}/header.jpg';
  }
  if (hit.source == 'Open Library' &&
      RegExp(r'^/works/OL\d+W$').hasMatch(hit.id)) {
    final work = await api(Uri.https('openlibrary.org', '${hit.id}.json'));
    final cover = (work['covers'] as List?)
        ?.whereType<int>()
        .where((n) => n > 0)
        .firstOrNull;
    if (cover != null) {
      return 'https://covers.openlibrary.org/b/id/$cover-L.jpg?default=false';
    }
  }
  if (hit.source == 'Deezer' && RegExp(r'^\d+$').hasMatch(hit.id)) {
    return 'https://api.deezer.com/album/${hit.id}/image?size=big';
  }
  return null;
}
