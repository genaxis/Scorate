import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' show Database, sqlite3;
import 'library.dart';
import 'appearance.dart';
import 'preferences.dart';
import 'entry_indicators.dart';
part 'russian.dart';
part 'catalog_links.dart';
part 'catalog_card.dart';
part 'catalog_cache.dart';
part 'catalog_providers.dart';
part 'catalog_extra.dart';

const sources = {
  0: 'Cinemeta',
  1: 'Cinemeta',
  15: 'Deezer',
  9: 'Open Library',
  7: 'Steam',
  -1: 'Wikidata',
};
const cinema = {0, 1, 2, 3, 4, 5, 6};
bool series(int type) => const {1, 3, 6}.contains(type);
String release(dynamic text) =>
    RegExp(r'(1[0-9]{3}|20[0-9]{2})').firstMatch('$text')?.group(0) ?? '';
String clean(dynamic value) => (value ?? '')
    .toString()
    .replaceAll(RegExp('<[^>]+>'), ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
String names(dynamic value) =>
    value is List ? value.take(6).join(', ') : clean(value);
String join(List<dynamic> parts) =>
    parts.map(names).where((p) => p.isNotEmpty).join('  ·  ');

class Hit {
  final String alternateTitles;
  final String title, year, detail, poster, id, description, genres, source;
  final int category;
  const Hit(
    this.title,
    this.category,
    this.year,
    this.detail, {
    this.poster = '',
    this.alternateTitles = '',
    this.id = '',
    this.description = '',
    this.genres = '',
    this.source = '',
  });
  Entry get entry => Entry(
    title: title,
    alternateTitles: alternateTitles,
    category: category,
    year: year,
    credits: detail,
    description: description,
    genres: genres,
    source: storedSource,
  );
  String get storedSource =>
      id.isNotEmpty &&
          const {'Steam', 'Cinemeta', 'Open Library', 'Deezer'}.contains(source)
      ? '$source · $id'
      : source;
  bool matches(Entry e) => catalogMatch([e], this) != null;
  Hit withPoster(String url) => Hit(
    title,
    category,
    year,
    detail,
    poster: url,
    alternateTitles: alternateTitles,
    id: id,
    description: description,
    genres: genres,
    source: source,
  );
}

Future<Uint8List> fetch(
  Uri uri, {
  int limit = 12582912,
  Map<String, Object>? jsonBody,
}) async {
  final client = HttpClient()
    ..userAgent = 'Scorate (https://github.com/genaxis/Scorate)';
  Future<Uint8List> read() async {
    final request = jsonBody == null
        ? await client.getUrl(uri)
        : await client.postUrl(uri);
    if (jsonBody != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(jsonBody)));
    }
    final response = await request.close();
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > limit) {
        throw const FormatException('Too large');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  try {
    return await read().timeout(const Duration(seconds: 12));
  } finally {
    client.close(force: true);
  }
}

Future<dynamic> api(Uri url) async {
  final data = jsonDecode(utf8.decode(await fetch(url)));
  if (data is Map && data.containsKey('error')) {
    throw const FormatException();
  }
  return data;
}

String _posterUrl(String url) {
  final value = url.trim();
  if (value.startsWith('//')) return 'https:$value';
  return value.replaceFirst(
    RegExp('^http://', caseSensitive: false),
    'https://',
  );
}

Future<Uint8List?> downloadCover(String url) async {
  final uri = Uri.tryParse(_posterUrl(url));
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  try {
    return await _verifiedCover(await fetch(uri));
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> _verifiedCover(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 600,
      allowUpscaling: false,
    );
    try {
      final frame = await codec.getNextFrame();
      frame.image.dispose();
    } finally {
      codec.dispose();
    }
    return bytes;
  } catch (_) {
    return null;
  }
}

Hit? linkedHit(
  String source,
  int category,
  String title,
  String year,
  String credits,
) {
  final fields = source.split(' · ');
  if (fields.length < 2) return null;
  final id = fields[1];
  if ((fields.first == 'Cinemeta' || fields.first == 'IMDb') &&
      RegExp(r'^tt[0-9]+$').hasMatch(id) &&
      cinema.contains(category)) {
    return Hit(
      title,
      category,
      '',
      '',
      id: id,
      source: 'Cinemeta',
      poster: 'https://images.metahub.space/poster/small/$id/img',
    );
  }
  if (fields.first == 'Steam' &&
      category == 7 &&
      RegExp(r'^[0-9]+$').hasMatch(id)) {
    return Hit(title, category, year, credits, id: id, source: 'Steam');
  }
  return null;
}

Future<List<Hit>> batchMatches(Entry item, String lang) async {
  final known = linkedHit(
    item.source,
    item.category,
    item.title,
    item.year,
    item.credits,
  );
  if (known != null) return [known];
  final query = item.category == 15
      ? item.title.replaceAll(' — ', ' ')
      : item.title;
  final hits = await _search(query, item.category, lang);
  final localized = await localizedHits(hits, lang);
  String normalize(String s) => s
      .toLowerCase()
      .trim()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'\s+'), ' ');
  final title = normalize(item.title);
  final results = <Hit>[];
  for (int i = 0; i < hits.length; i++) {
    final h = hits[i];
    final sameBook =
        h.source == 'Open Library' &&
        h.id.isNotEmpty &&
        item.source.split(' · ').contains(h.id);
    if (sameBook) return [localized[i]];
    if (normalize(h.title) != title && normalize(localized[i].title) != title) {
      continue;
    }
    if (item.year.isNotEmpty && h.year.isNotEmpty && h.year != item.year) {
      continue;
    }
    if (h.source == 'Deezer' &&
        item.source.startsWith('Deezer · ') &&
        !item.source.split(' · ').contains(h.id)) {
      continue;
    }
    results.add(localized[i]);
  }
  return results;
}

Future<List<Hit>> lookup(
  String q,
  int type,
  String lang, {
  int batch = 0,
}) async {
  final literal = q.length > 2 && q.startsWith('"') && q.endsWith('"');
  final term = literal ? q.substring(1, q.length - 1) : q;
  final supplement =
      term.isNotEmpty &&
          (literal || _genre(q, type) == null) &&
          !looksLikeLink(term)
      ? _extraSearch(term, type, lang, batch)
      : null;
  List<Hit> hits;
  try {
    hits = await _search(q, type, lang, batch: batch);
  } catch (_) {
    final other = await supplement;
    if (other == null || other.isEmpty) rethrow;
    return _rankTitles(await localizedHits(other, lang), term);
  }
  if (supplement != null) hits = _mergeHits(hits, await supplement);
  final results = await localizedHits(
    type == 7 ? await _steamInfo(hits, lang) : hits,
    lang,
  );
  return supplement == null ? results : _rankTitles(results, term);
}

Future<List<Hit>> _search(
  String q,
  int type,
  String lang, {
  int batch = 0,
}) async {
  final featured = q.isEmpty;
  final literal = q.length > 2 && q.startsWith('"') && q.endsWith('"');
  final genre = literal ? null : _genre(q, type);
  if (literal) q = q.substring(1, q.length - 1);
  if (type == 7 && (_gameGenres[genre] != null || batch > 0)) {
    final games = await api(
      Uri.https('store.steampowered.com', '/search/results/', {
        'json': '1',
        if (genre != null)
          'tags': '${_gameGenres[genre]}'
        else if (q.isNotEmpty)
          'term': q
        else
          'filter': 'topsellers',
        'start': '${25 * (genre == null ? batch - 1 : batch)}',
        'count': '25',
        'category1': '998',
      }),
    );
    final app = RegExp(r'/apps/(\d+)/');
    return [
      for (final m in games['items'])
        if (app.firstMatch(m['logo'] ?? '') case final match?)
          Hit(
            m['name'],
            7,
            '',
            '',
            id: match[1]!,
            source: 'Steam',
            poster: m['logo'],
            genres: genre ?? '',
          ),
    ];
  }
  if (type == -1 || !featured && (type == 4 || type >= 10 && type <= 13)) {
    return _illustrated(q, type, lang, genre, batch: batch);
  }
  if (type == 1 && !featured && genre == null && batch == 0) {
    return _seriesSearch(q, lang);
  }
  return _primary(q, type, lang, genre, batch: batch);
}

Future<List<Hit>> _primary(
  String q,
  int type,
  String lang,
  String? genre, {
  int batch = 0,
}) async {
  final featured = q.isEmpty;
  if (cinema.contains(type)) {
    final kind = series(type) ? 'series' : 'movie';
    final params = [
      if (genre != null) 'genre=$genre' else if (!featured) 'search=$q',
      if (batch > 0) 'skip=${batch * (featured || genre != null ? 50 : 20)}',
    ];
    final data = await api(
      Uri.https(
        'v3-cinemeta.strem.io',
        '/catalog/$kind/top${params.isEmpty ? '' : '/${params.join('&')}'}.json',
      ),
    );
    return [
      for (final m in data['metas'])
        if (m['name'] != null)
          Hit(
            m['name'],
            type,
            release(m['releaseInfo'] ?? m['year'] ?? m['released']),
            featured || genre != null ? names(m['director'] ?? m['cast']) : '',
            id: m['id'] ?? m['imdb_id'] ?? '',
            genres: names(m['genre'] ?? m['genres']),
            poster: m['poster'] ?? '',
            source: 'Cinemeta',
          ),
    ];
  }
  if (type == 15) {
    final data = await api(
      featured || _musicGenres[genre] != null
          ? Uri.https(
              'api.deezer.com',
              '/chart/${_musicGenres[genre] ?? 0}/tracks',
              {'index': '${30 * batch}', 'limit': '30'},
            )
          : Uri.https('api.deezer.com', '/search', {
              'q': q,
              'limit': '30',
              'index': '${30 * batch}',
            }),
    );
    return [
      for (final m in data['data'])
        Hit(
          "${m['artist']['name']} — ${m['title']}",
          15,
          '',
          m['album']['title'] ?? '',
          id: "${m['album']['id']}",
          genres: _musicGenres[genre] != null ? genre! : '',
          poster: m['album']['cover_big'] ?? m['album']['cover_medium'] ?? '',
          source: 'Deezer',
        ),
    ];
  }
  if (type == 7) {
    final language = lang == 'ru' ? 'russian' : 'english';
    if (featured) {
      final data = await api(
        Uri.https('store.steampowered.com', '/api/featured/', {
          'cc': 'us',
          'l': language,
        }),
      );
      return [
        for (final m in data['featured_win'] as List)
          if (m['type'] == 0 && m['name'] != null && m['id'] != null)
            Hit(
              m['name'],
              7,
              '',
              '',
              id: '${m['id']}',
              poster: m['header_image'] ?? m['large_capsule_image'] ?? '',
              source: 'Steam',
            ),
      ];
    }
    final data = await api(
      Uri.https('store.steampowered.com', '/api/storesearch/', {
        'term': q,
        'l': language,
        'cc': 'us',
      }),
    );
    return [
      for (final m in data['items'])
        if (m['type'] == 'app')
          Hit(
            m['name'],
            7,
            '',
            '',
            id: "${m['id']}",
            poster: m['tiny_image'] ?? '',
            source: 'Steam',
          ),
    ];
  }
  if (type == 9) {
    final data = await api(
      featured
          ? Uri.https('openlibrary.org', '/trending/daily.json', {
              'page': '${batch + 1}',
              'limit': '20',
            })
          : Uri.https('openlibrary.org', '/search.json', {
              'page': '${batch + 1}',
              'q': genre == null ? q : 'subject:"$genre"',
              'limit': '25',
              'lang': lang,
              'fields':
                  'key,title,author_name,first_publish_year,cover_i,subject,isbn',
            }),
    );
    return [
      for (final m in data[featured ? 'works' : 'docs'])
        Hit(
          m['title'],
          9,
          release(m['first_publish_year']),
          names(m['author_name']),
          genres: names(m['subject']),
          id: m['key'] ?? '',
          poster: m['cover_i'] == null
              ? (m['isbn'] as List?)?.firstOrNull == null
                    ? ''
                    : 'https://covers.openlibrary.org/b/isbn/${m["isbn"].first}-M.jpg?default=false'
              : 'https://covers.openlibrary.org/b/id/${m["cover_i"]}-M.jpg?default=false',
          source: 'Open Library',
        ),
    ];
  }
  return _wikiSearch(q, type, lang);
}

Future<List<Hit>> _wikiSearch(
  String q,
  int type,
  String lang, {
  int batch = 0,
}) async {
  final data = await api(
    Uri.https('www.wikidata.org', '/w/api.php', {
      'action': 'wbsearchentities',
      if (batch > 0) 'continue': '${batch * 20}',
      'search': q,
      'language': lang,
      'uselang': lang,
      'format': 'json',
      'limit': '20',
    }),
  );
  final rows = (data['search'] as List)
      .where((e) => e['label'] != null)
      .toList();
  Map pages = {};
  final commons = <String, String>{};
  if (rows.isNotEmpty) {
    try {
      final entities = await api(
        Uri.https('www.wikidata.org', '/w/api.php', {
          'action': 'wbgetentities',
          'ids': rows.map((m) => m['id']).join('|'),
          'props': 'sitelinks|claims',
          'sitefilter': {'${lang}wiki', 'enwiki'}.join('|'),
          'format': 'json',
        }),
      );
      for (final entity in entities['entities'].values) {
        final file = (entity['claims']?['P18'] as List?)
            ?.firstOrNull?['mainsnak']?['datavalue']?['value'];
        if (file is String) {
          commons[entity['id']] =
              'https://commons.wikimedia.org/wiki/Special:FilePath/${Uri.encodeComponent(file)}?width=400';
        }
      }
      final titles = [
        for (final m in entities['entities'].values)
          m['sitelinks']?['${lang}wiki']?['title'],
      ].whereType<String>().toList();
      if (titles.isNotEmpty) {
        final wiki = await api(
          Uri.https('$lang.wikipedia.org', '/w/api.php', {
            'action': 'query',
            'titles': titles.join('|'),
            'prop': 'pageimages|extracts',
            'pithumbsize': '350',
            'pilicense': 'any',
            'exintro': '1',
            'explaintext': '1',
            'exsentences': '3',
            'exlimit': '20',
            'pilimit': '20',
            'format': 'json',
          }),
        );
        final byTitle = {
          for (final p in wiki['query']['pages'].values) p['title']: p,
        };
        pages = {
          for (final m in entities['entities'].values)
            m['id']: byTitle[m['sitelinks']?['${lang}wiki']?['title']],
        };
      }
      if (lang != 'en') {
        final missing = <String, String>{
          for (final m in entities['entities'].values)
            if (pages[m['id']]?['thumbnail'] == null &&
                !commons.containsKey(m['id']) &&
                m['sitelinks']?['enwiki']?['title'] != null)
              m['id']: m['sitelinks']['enwiki']['title'],
        };
        if (missing.isNotEmpty) {
          final english = await api(
            Uri.https('en.wikipedia.org', '/w/api.php', {
              'action': 'query',
              'titles': missing.values.join('|'),
              'prop': 'pageimages',
              'pithumbsize': '350',
              'pilicense': 'any',
              'pilimit': '20',
              'format': 'json',
            }),
          );
          final byTitle = {
            for (final p in english['query']['pages'].values)
              p['title']: p['thumbnail']?['source'],
          };
          for (final e in missing.entries) {
            if (byTitle[e.value] case final String url) commons[e.key] = url;
          }
        }
      }
    } catch (_) {}
  }
  return [
    for (final m in rows)
      Hit(
        m['label'],
        type < 0 ? 14 : type,
        release(m['description']),
        m['description'] ?? '',
        poster:
            pages[m['id']]?['thumbnail']?['source'] ?? commons[m['id']] ?? '',
        description: pages[m['id']]?['extract'] ?? '',
        source: 'Wikidata · ${m["id"]} · Wikipedia (CC BY-SA)',
      ),
  ];
}

Future<Hit> _details(Hit h, String lang, {bool strict = false}) async {
  try {
    if (h.source.isEmpty) {
      final found = await lookup(
        h.category == 15 ? h.title.replaceAll(' — ', ' ') : h.title,
        h.category,
        lang,
      );
      final match = found
          .where(
            (x) =>
                x.matches(h.entry) ||
                (h.category == 9 &&
                    x.title.toLowerCase() == h.title.toLowerCase() &&
                    x.detail.toLowerCase().contains(h.detail.toLowerCase())),
          )
          .firstOrNull;
      return match == null ? h : await enrich(match, lang);
    }
    if (h.id.isEmpty) return h;
    if (h.source == 'Cinemeta') {
      final kind = series(h.category) ? 'series' : 'movie';
      final m = (await api(
        Uri.https('v3-cinemeta.strem.io', '/meta/$kind/${h.id}.json'),
      ))['meta'];
      if (m == null || (m['id'] != null && m['id'] != h.id)) {
        throw const FormatException();
      }
      return Hit(
        lang == 'en' ? m['name'] ?? h.title : h.title,
        h.category,
        h.year.isEmpty
            ? release(m['year'] ?? m['releaseInfo'] ?? m['released'])
            : h.year,
        join([
          m['director'] ?? m['writer'],
          m['country'],
          m['runtime'],
          m['cast'],
        ]),
        alternateTitles: alternateNames(h.title, [
          h.alternateTitles,
          clean(m['name']),
        ]),
        description: clean(m['description']),
        genres: names(m['genre'] ?? m['genres']),
        poster: clean(m['poster']).isEmpty ? h.poster : m['poster'],
        id: h.id,
        source: 'Cinemeta · ${h.id}',
      );
    }
    if (h.source == 'Open Library') {
      final work = await api(Uri.https('openlibrary.org', '${h.id}.json'));
      final desc = work['description'];
      return Hit(
        h.title,
        9,
        h.year,
        h.detail,
        poster: h.poster,
        description: clean(desc is Map ? desc['value'] : desc),
        genres: names(work['subjects'] ?? h.genres),
        source: 'Open Library · ${h.id}',
      );
    }
    if (h.source == 'Deezer') {
      final album = await api(Uri.https('api.deezer.com', '/album/${h.id}'));
      return Hit(
        h.title,
        15,
        release(album['release_date']),
        join([h.detail, album['label']]),
        genres: names(
          (album['genres']?['data'] as List? ?? [])
              .map((e) => e['name'])
              .toList(),
        ),
        poster: h.poster,
        source: 'Deezer · ${h.id}',
      );
    }
    if (h.source == 'Steam') {
      final m = (await api(
        Uri.https('store.steampowered.com', '/api/appdetails', {
          'appids': h.id,
          'l': lang == 'ru' ? 'russian' : 'english',
        }),
      ))[h.id]['data'];
      if (m == null ||
          (m['steam_appid'] != null && '${m['steam_appid']}' != h.id)) {
        throw const FormatException();
      }
      return Hit(
        m['name'] ?? h.title,
        7,
        release(m['release_date']?['date']).isEmpty
            ? h.year
            : release(m['release_date']?['date']),
        join([m['developers'], m['publishers']]),
        description: clean(m['short_description']),
        genres: names(
          (m['genres'] as List? ?? []).map((e) => e['description']).toList(),
        ),
        poster: clean(m['header_image']).isEmpty ? h.poster : m['header_image'],
        id: h.id,
        source: 'Steam · ${h.id}',
      );
    }
  } catch (_) {
    if (strict) rethrow;
    return h;
  }
  return h;
}

class HitRow extends StatelessWidget {
  final CatalogCache? cache;
  final Hit hit;
  final VoidCallback select;
  final bool existing, compact, selected, showCategory;
  const HitRow(
    this.hit,
    this.select, {
    this.cache,
    super.key,
    this.existing = false,
    this.selected = false,
    this.compact = false,
    this.showCategory = true,
  });
  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final subtitle = join([
      hit.year,
      if (showCategory) context.types[hit.category],
      hit.genres,
      hit.detail,
    ]);
    return InkWell(
      borderRadius: controlRadius,
      onTap: select,
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: compact ? 5 : 12,
          horizontal: compact ? 0 : 12,
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: controlRadius,
              child: SizedBox(
                width: compact ? 42 : 64,
                height: compact ? 58 : 96,
                child: _Poster(hit, compact: true, cache: cache),
              ),
            ),
            SizedBox(width: compact ? 10 : 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hit.title,
                    style: TextStyle(
                      fontSize: compact ? 15 : 19,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: context.muted,
                        fontSize: compact ? 12 : 14,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (!selected && !existing)
              Tooltip(
                message: t('Выбрать', 'Select'),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.add, color: context.accent),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const pickNames = {
  'Interstellar': 'Интерстеллар',
  'Arrival': 'Прибытие',
  'Perfect Days': 'Идеальные дни',
  'In the Mood for Love': 'Любовное настроение',
  'Dark': 'Тьма',
  'Severance': 'Разделение',
  'Twin Peaks': 'Твин Пикс',
  'Dune': 'Дюна',
  'The Left Hand of Darkness': 'Левая рука тьмы',
  'The Amazing Digital Circus': 'Удивительный цифровой цирк',
  'Murder Drones': 'Дроны-убийцы',
  'Helluva Boss': 'Адский босс',
  'The Guild': 'Гильдия',
};
const picks = [
  Hit(
    'Interstellar',
    0,
    '2014',
    'Christopher Nolan',
    genres: 'Adventure, Drama, Sci-Fi',
    source: 'Cinemeta',
    id: 'tt0816692',
    poster: 'https://images.metahub.space/poster/small/tt0816692/img',
  ),
  Hit(
    'Arrival',
    0,
    '2016',
    'Denis Villeneuve',
    genres: 'Drama, Mystery, Sci-Fi',
    source: 'Cinemeta',
    id: 'tt2543164',
    poster: 'https://images.metahub.space/poster/small/tt2543164/img',
  ),
  Hit(
    'Perfect Days',
    0,
    '2023',
    'Wim Wenders',
    genres: 'Drama',
    source: 'Cinemeta',
    id: 'tt27503384',
    poster: 'https://images.metahub.space/poster/small/tt27503384/img',
  ),
  Hit(
    'In the Mood for Love',
    0,
    '2000',
    'Wong Kar-wai',
    genres: 'Drama, Romance',
    source: 'Cinemeta',
    id: 'tt0118694',
    poster: 'https://images.metahub.space/poster/small/tt0118694/img',
  ),
  Hit('Massive Attack — Teardrop', 15, '1998', 'Mezzanine'),
  Hit('Björk — Jóga', 15, '1997', 'Homogenic'),
  Hit('David Bowie — Heroes', 15, '1977', 'Heroes'),
  Hit(
    'Dark',
    1,
    '2017',
    'Baran bo Odar · Jantje Friese',
    genres: 'Drama, Mystery, Sci-Fi',
    source: 'Cinemeta',
    id: 'tt5753856',
    poster: 'https://images.metahub.space/poster/small/tt5753856/img',
  ),
  Hit(
    'Severance',
    1,
    '2022',
    'Dan Erickson',
    genres: 'Drama, Mystery, Sci-Fi',
    source: 'Cinemeta',
    id: 'tt11280740',
    poster: 'https://images.metahub.space/poster/small/tt11280740/img',
  ),
  Hit(
    'Twin Peaks',
    1,
    '1990',
    'David Lynch · Mark Frost',
    genres: 'Drama, Mystery, Crime',
    source: 'Cinemeta',
    id: 'tt0098936',
    poster: 'https://images.metahub.space/poster/small/tt0098936/img',
  ),
  Hit('Солярис', 9, '1961', 'Станислав Лем'),
  Hit('Dune', 9, '1965', 'Frank Herbert'),
  Hit('The Left Hand of Darkness', 9, '1969', 'Ursula K. Le Guin'),
  Hit('Disco Elysium', 7, '2019', 'ZA/UM'),
  Hit('Outer Wilds', 7, '2019', 'Mobius Digital'),
  Hit('Hades', 7, '2020', 'Supergiant Games'),
  Hit(
    'The Amazing Digital Circus',
    6,
    '2023',
    'Glitch Productions',
    id: 'tt27610198',
    alternateTitles: 'Цифровой цирк\nDigital Circus\nTADC',
    genres: 'Comedy, Horror',
    source:
        'TVmaze · 72128 · tt27610198 · https://www.tvmaze.com/shows/72128/the-amazing-digital-circus · CC BY-SA',
    poster:
        'https://static.tvmaze.com/uploads/images/medium_portrait/483/1207540.jpg',
  ),
  Hit(
    'Murder Drones',
    6,
    '2021',
    'Glitch Productions',
    id: 'tt15599734',
    source:
        'TVmaze · 65399 · tt15599734 · https://www.tvmaze.com/shows/65399/murder-drones · CC BY-SA',
    poster:
        'https://static.tvmaze.com/uploads/images/medium_portrait/432/1080092.jpg',
  ),
  Hit(
    'Helluva Boss',
    6,
    '2019',
    'SpindleHorse',
    id: 'tt10691770',
    genres: 'Comedy, Fantasy, Horror',
    source:
        'TVmaze · 45397 · tt10691770 · https://www.tvmaze.com/shows/45397/helluva-boss · CC BY-SA',
    poster:
        'https://static.tvmaze.com/uploads/images/medium_portrait/515/1288260.jpg',
  ),
  Hit(
    'The Guild',
    6,
    '2007',
    'Felicia Day',
    id: 'tt1138475',
    genres: 'Comedy, Fantasy',
    source:
        'TVmaze · 4171 · tt1138475 · https://www.tvmaze.com/shows/4171/the-guild · CC BY-SA',
    poster:
        'https://static.tvmaze.com/uploads/images/medium_portrait/20/50302.jpg',
  ),
];

List<Hit> _localPicks(int type, String lang, {String query = ''}) {
  final key = titleKey(query);
  if (query.isNotEmpty && key.length < 3) return [];
  final matches = <Hit>[];
  for (final h in picks) {
    if (type != -1 && type != h.category) continue;
    final ru = pickNames[h.title] ?? h.title;
    final names = [ru, h.title, ...h.alternateTitles.split('\n')];
    if (key.isNotEmpty && !names.any((s) => titleKey(s).contains(key))) {
      continue;
    }
    final title = lang == 'ru' ? ru : h.title;
    matches.add(
      Hit(
        title,
        h.category,
        h.year,
        h.detail,
        alternateTitles: alternateNames(title, names),
        id: h.id,
        genres: lang == 'ru' ? russianGenres(h.genres) : h.genres,
        poster: h.poster,
        source: h.source,
      ),
    );
  }
  return matches;
}

class Catalog extends StatefulWidget {
  final Preferences prefs;
  final CatalogCache cache;
  final FocusNode searchFocus;
  final List<Entry> items;
  final Uint8List? Function(String) cover;
  final Future<void> Function(Entry, Hit?, bool) edit;
  final ValueChanged<Entry> open;
  final Future<void> Function(Hit, bool) plan;
  final Future<void> Function(Entry, Hit, Hit) saveCover;
  const Catalog(
    this.items,
    this.edit, {
    super.key,
    required this.open,
    required this.plan,
    required this.saveCover,
    required this.cache,
    required this.prefs,
    required this.searchFocus,
    required this.cover,
  });
  @override
  State<Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<Catalog> {
  final query = TextEditingController();
  FocusNode get focus => widget.searchFocus;
  late int type = widget.cache.category;
  int serial = 0;
  int listGeneration = 0;
  bool busy = false, failed = false;
  String? linkMessage;
  List<Hit>? hits;
  String? language;
  bool cached = false, invalid = false;
  String? lastSearch;
  bool hideOwned = false;
  Timer? debounce;
  bool pending = false;
  bool composing = false;
  @override
  void initState() {
    super.initState();
    query.addListener(compositionChanged);
  }

  // An IME may commit a composition without changing the displayed text.
  void compositionChanged() {
    final wasComposing = composing;
    composing = !query.value.composing.isCollapsed;
    if (wasComposing && !composing && pending) scheduleSearch();
  }

  void scheduleSearch() {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 420), () {
      if (mounted && !composing && pending) run();
    });
  }

  void clearSearch() {
    query.clear();
    focus.requestFocus();
    run();
  }

  int get pageSize => widget.prefs.catalogSize;
  int chunks = 1;
  int page = 0, batch = 0;
  bool loadingMore = false, hasMore = false, moreFailed = false;
  void resetPages() {
    batch = page = 0;
    chunks = 1;
    loadingMore = moreFailed = hasMore = false;
  }

  bool canContinue(String q, int count) {
    if (count == 0 || looksLikeLink(q)) return false;
    return switch (type) {
      0 || 1 => q.isEmpty || _genre(q, type) != null || count >= 20,
      7 => batch == 0 || count >= 25,
      9 => count >= 20,
      15 => count >= 20,
      _ => count >= 8,
    };
  }

  Future<void> more() async {
    if (loadingMore || busy || cached || !hasMore || hits == null) return;
    final id = serial, lang = language!, q = query.text.trim();
    final current = hits!;
    setState(() {
      loadingMore = true;
      moreFailed = false;
    });
    try {
      final next = await lookup(q, type, lang, batch: batch + 1);
      if (!mounted || id != serial) return;
      final seen = current.map(_identity).toSet();
      final added = next.where((h) => seen.add(_identity(h))).toList();
      setState(() {
        batch++;
        hasMore = added.isNotEmpty && canContinue(q, next.length);
        loadingMore = false;
        if (added.isEmpty) return;
        hits = [...current, ...added];
        widget.cache.save(
          '$lang:$type:${q.isEmpty ? 'featured' : 'search'}',
          q,
          hits!,
        );
      });
    } catch (_) {
      if (mounted && id == serial) {
        setState(() {
          moreFailed = true;
          loadingMore = false;
        });
      }
    }
  }

  _CatalogIndex? index;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = Localizations.localeOf(context).languageCode;
    if (lang != language) {
      language = lang;
      run();
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    super.dispose();
  }

  void restoreSearch() {
    final text = lastSearch!;
    final saved = widget.cache.read('$language:$type:search', text);
    if (saved == null) {
      setState(() => lastSearch = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Не удалось открыть сохранённый поиск.',
              'Could not open saved search.',
            ),
          ),
        ),
      );
      return;
    }
    query.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    run();
  }

  Future<void> run() async {
    debounce?.cancel();
    pending = false;
    final id = ++serial, q = query.text.trim();
    listGeneration = id;
    final lang = language!;
    final featured = q.isEmpty;
    if (featured) lastSearch = widget.cache.lastSearch(lang, type);
    final link = catalogLink(q);
    final slot = link != null
        ? '$lang:link:${link.provider}'
        : '$lang:$type:${featured ? 'featured' : 'search'}';
    final keyText = link != null ? '${link.provider}:${link.id}' : q;
    final saved = looksLikeLink(q) && link == null
        ? null
        : widget.cache.read(slot, keyText);
    setState(() {
      resetPages();
      failed = false;
      invalid = false;
      linkMessage = null;
      busy = true;
      hits = saved;
      cached = saved != null;
    });
    try {
      List<Hit> found;
      var local = false;
      if (looksLikeLink(q)) {
        final key = link;
        if (key == null) {
          setState(() {
            busy = false;
            failed = true;
            invalid = true;
            linkMessage = linkError(context, invalid: true);
          });
          return;
        }
        final existing = widget.items
            .where((e) => catalogId(e.source) == key)
            .firstOrNull;
        local = existing != null;
        final hit = existing == null
            ? await resolveCatalogLink(key, lang)
            : Hit(
                existing.title,
                existing.category,
                existing.year,
                existing.credits,
                source: existing.source,
                id: key.id,
                description: existing.description,
                genres: existing.genres,
              );
        found = [hit];
        if (mounted && id == serial) {
          type = widget.cache.category = sources.containsKey(hit.category)
              ? hit.category
              : -1;
        }
      } else {
        found = await lookup(q, type, lang);
        if (!mounted || id != serial) return;
        if (type == -1 && !featured && _genre(q, type) == null) {
          final localSeries = _localPicks(6, lang, query: q);
          if (localSeries.isNotEmpty) {
            found = _rankTitles(_mergeHits(found, localSeries), q);
          }
        }
        if (saved != null) {
          final previous = {
            for (final h in saved)
              if (h.id.isNotEmpty)
                _identity(h): widget.cache._replacement[h] ?? h.poster,
          };
          found = [
            for (final h in found)
              if (previous[_identity(h)] case final String url
                  when h.poster.isEmpty && url.isNotEmpty)
                h.withPoster(url)
              else
                h,
          ];
        }
      }
      if (mounted && id == serial) {
        if (featured && found.isEmpty) {
          throw const FormatException('Empty feed');
        }
        if (!local) widget.cache.save(slot, keyText, found);
        setState(() {
          hits = found;
          hasMore = canContinue(q, found.length);
          cached = false;
          busy = false;
        });
      }
    } catch (_) {
      if (mounted && id == serial) {
        setState(() {
          failed = true;
          if (looksLikeLink(q)) linkMessage = linkError(context);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final featured = query.text.trim().isEmpty;
    final localOnly = cached || failed;
    final results =
        hits ??
        (failed && !looksLikeLink(query.text)
            ? _localPicks(type, language!, query: query.text.trim())
            : const <Hit>[]);
    if (results.isNotEmpty && !identical(index?.items, widget.items)) {
      index = _CatalogIndex(widget.items);
    }
    final canFilter = !looksLikeLink(query.text) && widget.items.isNotEmpty;
    final filtering = canFilter && hideOwned;
    final data = [for (final h in results) (h, index!.match(h))];
    if (filtering) data.removeWhere((row) => row.$2 != null);
    final paged = widget.prefs.catalogPages;
    final last = data.isEmpty ? 0 : (data.length - 1) ~/ pageSize;
    final active = paged ? page.clamp(0, last) : 0;
    // Providers return uneven batches. Fill the next page ahead of navigation,
    // after filtering and deduplication, without moving the current page.
    final target = (paged ? active + 2 : chunks) * pageSize;
    if (hasMore && !loadingMore && !moreFailed && data.length < target) {
      final request = serial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && serial == request && !moreFailed) {
          more();
        }
      });
    }
    final visible = paged
        ? data.skip(active * pageSize).take(pageSize).toList()
        : data.take(target).toList();
    final canExtend = visible.length < data.length || hasMore;
    void extend() {
      if (loadingMore || !canExtend) return;
      if (moreFailed) {
        more();
        return;
      }
      if (visible.length == target && chunks * pageSize == target) {
        setState(() => chunks++);
      }
    }

    final pages = t('Страницы', 'Pages'),
        scroll = t('Бесконечная прокрутка', 'Infinite scroll');
    final nextLabel = moreFailed
        ? t('Повторить', 'Retry')
        : t('Загрузить ещё', 'Load more');
    void filter(bool value) => setState(() {
      page = 0;
      chunks = 1;
      hideOwned = value;
    });
    final filterLabel = t('Вне библиотеки', 'Not in library');
    final genres = _genresFor(type);
    final genreOptions = [for (final g in genres) (g, t(russianGenres(g), g))]
      ..sort((a, b) => a.$2.compareTo(b.$2));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          focus.requestFocus();
          query.selection = TextSelection(
            baseOffset: 0,
            extentOffset: query.text.length,
          );
        },
        const SingleActivator(LogicalKeyboardKey.f5): () {
          if (!busy) run();
        },
        if (query.text.isNotEmpty && !composing)
          const SingleActivator(LogicalKeyboardKey.escape): clearSearch,
        if (paged && active > 0)
          const SingleActivator(LogicalKeyboardKey.pageUp): () =>
              setState(() => page = active - 1),
        if (paged && active < last)
          const SingleActivator(LogicalKeyboardKey.pageDown): () =>
              setState(() => page = active + 1),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: MediaQuery.sizeOf(context).width < 540 ? 1 : 4,
            children: [
              for (final k in sources.keys)
                TextButton(
                  onPressed: k == type
                      ? null
                      : () {
                          type = widget.cache.category = k;
                          if (looksLikeLink(query.text)) query.clear();
                          run();
                        },
                  style: ButtonStyle(
                    minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(
                        horizontal: MediaQuery.sizeOf(context).width < 540
                            ? 5
                            : 13,
                      ),
                    ),
                    backgroundColor: k == type
                        ? WidgetStatePropertyAll(
                            context.accent.withValues(alpha: .10),
                          )
                        : null,
                    foregroundColor: WidgetStatePropertyAll(
                      k == type ? context.accent : context.muted,
                    ),
                  ),
                  child: Text(k < 0 ? t('Другие', 'More') : context.types[k]),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('catalog-query'),
                  autofocus: true,
                  focusNode: focus,
                  controller: query,
                  onEditingComplete: () {},
                  onSubmitted: (_) {
                    if (!busy && !composing) run();
                  },
                  onChanged: (value) {
                    debounce?.cancel();
                    if (value.trim().isEmpty) {
                      run();
                      return;
                    }
                    setState(() {
                      serial++;
                      loadingMore = moreFailed = hasMore = false;
                      pending = true;
                      busy = false;
                      failed = false;
                    });
                    scheduleSearch();
                  },
                  decoration: InputDecoration(
                    suffixIconConstraints: const BoxConstraints.tightFor(
                      width: 42,
                      height: 32,
                    ),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ControlMenu<String>(
                        tooltip: t('Поиск по жанру', 'Search by genre'),
                        icon: Icons.category_outlined,
                        options: genreOptions,
                        selected: _genre(query.text, type),
                        onSelected: (genre) {
                          query.text = t(russianGenres(genre), genre);
                          run();
                        },
                      ),
                    ),
                    hintText: MediaQuery.sizeOf(context).width < 540
                        ? t('Название, жанр', 'Title, genre')
                        : t(
                            'Название, жанр, автор или ссылка',
                            'Title, genre, artist or link',
                          ),
                    suffixIcon: query.text.isEmpty && lastSearch == null
                        ? null
                        : Center(
                            child: IconButtonTheme(
                              data: IconButtonThemeData(
                                style: IconButton.styleFrom(
                                  shape: const CircleBorder(),
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size.square(30),
                                  fixedSize: const Size.square(30),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                              ),
                              child: query.text.isEmpty
                                  ? lastSearch == null
                                        ? const SizedBox.shrink()
                                        : IconButton(
                                            tooltip: t(
                                              'Последний поиск: $lastSearch',
                                              'Last search: $lastSearch',
                                            ),
                                            onPressed: restoreSearch,
                                            icon: const Icon(
                                              Icons.history,
                                              size: 20,
                                            ),
                                          )
                                  : IconButton(
                                      tooltip: t(
                                        'Очистить поиск',
                                        'Clear search',
                                      ),
                                      onPressed: clearSearch,
                                      icon: const Icon(Icons.close, size: 18),
                                    ),
                            ),
                          ),
                  ),
                ),
              ),
              FilledButton(
                onPressed: busy || featured ? null : run,
                child: Text(t('Найти', 'Search')),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 3,
            child: busy ? const LinearProgressIndicator() : null,
          ),
          if (results.isEmpty && (busy || pending))
            Expanded(child: _CatalogLoading(featured: featured)),
          if (failed)
            Row(
              children: [
                Expanded(
                  child: Text(
                    linkMessage ??
                        (results.isNotEmpty
                            ? t(
                                'Не удалось обновить данные.',
                                'Could not refresh results.',
                              )
                            : featured
                            ? t(
                                'Не удалось обновить подборку.',
                                'Could not update picks.',
                              )
                            : t(
                                'Не удалось выполнить поиск. Проверьте подключение.',
                                'Search failed. Check your connection.',
                              )),
                  ),
                ),
                if (!invalid)
                  TextButton.icon(
                    onPressed: run,
                    icon: const Icon(Icons.refresh),
                    label: Text(t('Повторить', 'Retry')),
                  ),
              ],
            ),
          if (results.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        if (pending)
                          t('Предыдущие результаты', 'Previous results')
                        else if (cached)
                          t('Сохранённая выдача', 'Saved results')
                        else if (hits == null)
                          t('Подборка Scorate', 'Scorate picks')
                        else if (featured)
                          type == 7
                              ? t('Рекомендуемое', 'Featured')
                              : t('Популярное', 'Popular')
                        else
                          t('Найдено', 'Results'),
                        if (!pending &&
                            hits != null &&
                            !looksLikeLink(query.text))
                          if (!featured || type == -1)
                            ...{
                              for (final hit in results)
                                hit.source.split(' · ').first,
                            }.where((s) => s.isNotEmpty)
                          else
                            sources[type]!,
                        if (filtering)
                          t(
                            '${data.length} из ${results.length}',
                            '${data.length} of ${results.length}',
                          )
                        else
                          '${data.length}',
                      ].join(' · '),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  ControlMenu<bool>(
                    tooltip: t('Режим каталога', 'Catalogue navigation'),
                    selected: paged,
                    options: [(true, pages), (false, scroll)],
                    icon: paged
                        ? Icons.auto_stories_outlined
                        : Icons.all_inclusive,
                    onSelected: (v) {
                      if (v == paged) return;
                      setState(() {
                        page = 0;
                        chunks = 1;
                      });
                      widget.prefs.set(
                        'catalogNavigation',
                        v ? 'pages' : 'scroll',
                      );
                    },
                  ),
                  ControlMenu<int>(
                    tooltip: t('Записей за раз', 'Entries per load'),
                    label: '$pageSize',
                    selected: pageSize,
                    menuWidth: 68,
                    options: [
                      for (final size in Preferences.catalogSizes)
                        (size, '$size'),
                    ],
                    onSelected: (size) {
                      if (size == pageSize) return;
                      setState(() {
                        page = 0;
                        chunks = 1;
                      });
                      widget.prefs.set('catalogSize', '$size');
                    },
                  ),
                  if (canFilter)
                    if (MediaQuery.sizeOf(context).width < 620)
                      IconButton(
                        tooltip: filterLabel,
                        isSelected: filtering,
                        selectedIcon: Icon(
                          Icons.filter_alt,
                          color: context.accent,
                        ),
                        icon: const Icon(Icons.filter_alt_outlined),
                        onPressed: () => filter(!hideOwned),
                      )
                    else
                      FilterChip(
                        label: Text(filterLabel),
                        selected: filtering,
                        onSelected: filter,
                      ),
                  if (!busy && !failed && featured) const SizedBox(width: 8),
                  if (!busy && !failed && featured)
                    IconButton(
                      style: IconButton.styleFrom(
                        fixedSize: const Size.square(32),
                        padding: EdgeInsets.zero,
                        minimumSize: const Size.square(32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      tooltip: t('Обновить подборку', 'Refresh picks'),
                      icon: const Icon(Icons.refresh, size: 20),
                      onPressed: run,
                    ),
                ],
              ),
            ),
          if (results.isNotEmpty && data.isEmpty)
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  t(
                    'Все произведения уже в библиотеке.',
                    'Everything here is in your library.',
                  ),
                ),
                TextButton(
                  onPressed: () => filter(false),
                  child: Text(t('Показать все', 'Show all')),
                ),
              ],
            ),
          if (!failed && !pending && !busy && results.isEmpty && hits != null)
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 32),
                child: Center(
                  child: Column(
                    spacing: 10,
                    children: [
                      Icon(
                        Icons.search_off_rounded,
                        size: 36,
                        color: context.muted,
                      ),
                      Text(
                        t('Совпадений нет', 'No matches'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        t(
                          'Проверьте название или попробуйте другой раздел.',
                          'Check the title or try a different section.',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.muted),
                      ),
                      Wrap(
                        spacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          if (type != -1 && !looksLikeLink(query.text))
                            OutlinedButton.icon(
                              icon: const Icon(Icons.search, size: 18),
                              label: Text(
                                t('Искать в «Других»', 'Search in More'),
                              ),
                              onPressed: () {
                                type = widget.cache.category = -1;
                                run();
                              },
                            ),
                          TextButton(
                            onPressed: clearSearch,
                            child: Text(t('Сбросить запрос', 'Reset query')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (data.isNotEmpty)
            Expanded(
              child: IgnorePointer(
                ignoring: pending,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (!paged &&
                        !moreFailed &&
                        n.depth == 0 &&
                        n.metrics.axis == Axis.vertical &&
                        n.metrics.extentAfter < 360 &&
                        n is ScrollUpdateNotification &&
                        (n.scrollDelta ?? 0) > 0) {
                      extend();
                    }
                    return false;
                  },
                  child: ListView.separated(
                    key: ValueKey((
                      listGeneration,
                      active,
                      paged,
                      filtering,
                      pageSize,
                    )),
                    itemCount: visible.length + (!paged && canExtend ? 1 : 0),
                    separatorBuilder: (_, i) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      if (i == visible.length) {
                        return Center(
                          child: loadingMore
                              ? const LinearProgressIndicator()
                              : TextButton(
                                  onPressed: extend,
                                  child: Text(nextLabel),
                                ),
                        );
                      }
                      final (h, existing) = visible[i];
                      return _CatalogCard(
                        cache: widget.cache,
                        localOnly: localOnly,
                        key: ValueKey((listGeneration, h, i)),
                        hit: h,
                        existing: existing,
                        cover: existing == null
                            ? null
                            : widget.cover(existing.id),
                        onOpen: () => existing == null
                            ? widget.edit(h.entry, h, localOnly)
                            : widget.open(existing),
                        onPlan: () => widget.plan(h, localOnly),
                        onSaveCover: (entry, data) =>
                            widget.saveCover(entry, h, data),
                        onEdit: () => widget.edit(
                          existing ?? h.entry,
                          existing == null ? h : null,
                          localOnly,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          if (paged && (last > 0 || hasMore))
            Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                children: [
                  IconButton(
                    tooltip: t('Предыдущая страница', 'Previous page'),
                    icon: const Icon(Icons.chevron_left),
                    onPressed: active == 0
                        ? null
                        : () => setState(() => page = active - 1),
                  ),
                  Text(t('Страница ${active + 1}', 'Page ${active + 1}')),
                  if (loadingMore && active == last)
                    const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  if (moreFailed)
                    TextButton(onPressed: more, child: Text(nextLabel)),
                  IconButton(
                    tooltip: t('Следующая страница', 'Next page'),
                    icon: const Icon(Icons.chevron_right),
                    onPressed: active < last
                        ? () => setState(() => page = active + 1)
                        : null,
                  ),
                ],
              ),
            )
          else if (data.isEmpty && hasMore)
            TextButton(
              onPressed: loadingMore ? null : more,
              child: Text(nextLabel),
            ),
        ],
      ),
    );
  }
}

class _CatalogLoading extends StatelessWidget {
  const _CatalogLoading({required this.featured});
  final bool featured;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurface.withValues(alpha: .065);
    Widget bar(double width, double height) => FractionallySizedBox(
      widthFactor: width,
      child: Container(
        height: height,
        decoration: BoxDecoration(color: color, borderRadius: controlRadius),
      ),
    );
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              featured
                  ? context.tr('Загружаем подборку…', 'Loading picks…')
                  : context.tr('Ищем произведения…', 'Searching…'),
              style: theme.textTheme.titleSmall?.copyWith(color: context.muted),
            ),
          ),
          Expanded(
            child: ExcludeSemantics(
              child: ListView.separated(
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 6,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) => RowCard(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      spacing: 14,
                      children: [
                        Container(
                          width: 80,
                          height: 116,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: controlRadius,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 12,
                            children: [
                              bar(i.isEven ? .56 : .4, 16),
                              bar(.26, 11),
                              bar(.36, 11),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
