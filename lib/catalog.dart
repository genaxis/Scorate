import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'library.dart';
import 'preferences.dart';
part 'russian.dart';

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
  final String title, year, detail, poster, id, description, genres, source;
  final int category;
  const Hit(
    this.title,
    this.category,
    this.year,
    this.detail, {
    this.poster = '',
    this.id = '',
    this.description = '',
    this.genres = '',
    this.source = '',
  });
  Entry get entry => Entry(
    title: title,
    category: category,
    year: year,
    credits: detail,
    description: description,
    genres: genres,
    source: source,
  );
  bool matches(Entry e) =>
      (id.isNotEmpty &&
          source == 'Cinemeta' &&
          e.source.split(' · ').contains(id)) ||
      e.category == category &&
          e.title.toLowerCase() == title.toLowerCase() &&
          (year.isEmpty || e.year.isEmpty || year == e.year);
}

Future<Uint8List> fetch(Uri uri, {int limit = 12582912}) async {
  final client = HttpClient()
    ..userAgent = 'Scorate/0.5 (personal desktop library)';
  Future<Uint8List> read() async {
    final response = await (await client.getUrl(uri)).close();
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

Future<Uint8List?> downloadCover(String url) async {
  if (!url.startsWith('https://')) return null;
  try {
    final bytes = await fetch(Uri.parse(url));
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 600,
      allowUpscaling: false,
    );
    final frame = await codec.getNextFrame();
    frame.image.dispose();
    codec.dispose();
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
  if (fields.first == 'Cinemeta' &&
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

Future<List<Hit>> lookup(String q, int type, String lang) async =>
    localizedHits(await _search(q, type, lang), lang);
Future<List<Hit>> _search(String q, int type, String lang) async {
  if (cinema.contains(type)) {
    final kind = series(type) ? 'series' : 'movie';
    final data = await api(
      Uri.https('v3-cinemeta.strem.io', '/catalog/$kind/top/search=$q.json'),
    );
    return [
      for (final m in (data['metas'] as List).take(30))
        if (m['name'] != null)
          Hit(
            m['name'],
            type,
            release(m['releaseInfo']),
            '',
            id: m['id'] ?? '',
            poster: m['poster'] ?? '',
            source: 'Cinemeta',
          ),
    ];
  }
  if (type == 15) {
    final data = await api(
      Uri.https('api.deezer.com', '/search', {'q': q, 'limit': '30'}),
    );
    return [
      for (final m in data['data'])
        Hit(
          "${m['artist']['name']} — ${m['title']}",
          15,
          '',
          m['album']['title'] ?? '',
          id: "${m['album']['id']}",
          poster: m['album']['cover_big'] ?? m['album']['cover_medium'] ?? '',
          source: 'Deezer',
        ),
    ];
  }
  if (type == 7) {
    final data = await api(
      Uri.https('store.steampowered.com', '/api/storesearch/', {
        'term': q,
        'l': lang == 'ru' ? 'russian' : 'english',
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
      Uri.https('openlibrary.org', '/search.json', {
        'q': q,
        'limit': '25',
        'lang': lang,
        'fields': 'key,title,author_name,first_publish_year,cover_i,subject',
      }),
    );
    return [
      for (final m in data['docs'])
        Hit(
          m['title'],
          9,
          release(m['first_publish_year']),
          names(m['author_name']),
          genres: names(m['subject']),
          id: m['key'] ?? '',
          poster: m['cover_i'] == null
              ? ''
              : 'https://covers.openlibrary.org/b/id/${m["cover_i"]}-M.jpg?default=false',
          source: 'Open Library',
        ),
    ];
  }
  final data = await api(
    Uri.https('www.wikidata.org', '/w/api.php', {
      'action': 'wbsearchentities',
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
  if (rows.isNotEmpty) {
    try {
      final entities = await api(
        Uri.https('www.wikidata.org', '/w/api.php', {
          'action': 'wbgetentities',
          'ids': rows.map((m) => m['id']).join('|'),
          'props': 'sitelinks',
          'sitefilter': '${lang}wiki',
          'format': 'json',
        }),
      );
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
    } catch (_) {}
  }
  return [
    for (final m in rows)
      Hit(
        m['label'],
        type < 0 ? 14 : type,
        release(m['description']),
        m['description'] ?? '',
        poster: pages[m['id']]?['thumbnail']?['source'] ?? '',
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
      return Hit(
        lang == 'en' ? m['name'] ?? h.title : h.title,
        h.category,
        h.year.isEmpty ? release(m['year'] ?? m['released']) : h.year,
        join([
          m['director'] ?? m['writer'],
          m['country'],
          m['runtime'],
          m['cast'],
        ]),
        description: clean(m['description']),
        genres: names(m['genre'] ?? m['genres']),
        poster: m['poster'] ?? h.poster,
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
      return Hit(
        m['name'] ?? h.title,
        7,
        release(m['release_date']?['date']),
        join([m['developers'], m['publishers']]),
        description: clean(m['short_description']),
        genres: names(
          (m['genres'] as List? ?? []).map((e) => e['description']).toList(),
        ),
        poster: m['header_image'] ?? h.poster,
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
  final Hit hit;
  final VoidCallback select;
  final bool existing, compact, selected, showCategory;
  const HitRow(
    this.hit,
    this.select, {
    super.key,
    this.existing = false,
    this.selected = false,
    this.compact = false,
    this.showCategory = true,
  });
  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(child: Icon(Icons.image_outlined, color: context.muted)),
    );
    final subtitle = join([
      hit.year,
      if (showCategory) context.types[hit.category],
      hit.detail,
    ]);
    return InkWell(
      onTap: select,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 5 : 12),
        child: Row(
          children: [
            SizedBox(
              width: compact ? 42 : 78,
              height: compact ? 58 : 104,
              child: hit.poster.isEmpty
                  ? placeholder
                  : Image.network(
                      hit.poster,
                      cacheWidth: 180,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => placeholder,
                    ),
            ),
            SizedBox(width: compact ? 10 : 20),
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
            Tooltip(
              message: selected
                  ? t("Выбрано", "Selected")
                  : existing
                  ? t('В библиотеке', 'In library')
                  : t('Выбрать', 'Select'),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  existing || selected ? Icons.check : Icons.add,
                  color: context.accent,
                ),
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
};
const picks = [
  Hit(
    'Interstellar',
    0,
    '2014',
    'Christopher Nolan',
    source: 'Cinemeta',
    id: 'tt0816692',
    poster: 'https://images.metahub.space/poster/small/tt0816692/img',
  ),
  Hit(
    'Arrival',
    0,
    '2016',
    'Denis Villeneuve',
    source: 'Cinemeta',
    id: 'tt2543164',
    poster: 'https://images.metahub.space/poster/small/tt2543164/img',
  ),
  Hit(
    'Perfect Days',
    0,
    '2023',
    'Wim Wenders',
    source: 'Cinemeta',
    id: 'tt27503384',
    poster: 'https://images.metahub.space/poster/small/tt27503384/img',
  ),
  Hit(
    'In the Mood for Love',
    0,
    '2000',
    'Wong Kar-wai',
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
    source: 'Cinemeta',
    id: 'tt5753856',
    poster: 'https://images.metahub.space/poster/small/tt5753856/img',
  ),
  Hit(
    'Severance',
    1,
    '2022',
    'Dan Erickson',
    source: 'Cinemeta',
    id: 'tt11280740',
    poster: 'https://images.metahub.space/poster/small/tt11280740/img',
  ),
  Hit(
    'Twin Peaks',
    1,
    '1990',
    'David Lynch · Mark Frost',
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
];

class Catalog extends StatefulWidget {
  final List<Entry> items;
  final Future<void> Function(Entry, [Hit?]) edit;
  const Catalog(this.items, this.edit, {super.key});
  @override
  State<Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<Catalog> {
  final query = TextEditingController();
  int type = 0, serial = 0;
  bool busy = false, failed = false;
  List<Hit>? hits;
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> run() async {
    final id = ++serial, q = query.text.trim();
    setState(() {
      failed = false;
      busy = q.isNotEmpty;
      hits = null;
    });
    if (!busy) return;
    try {
      final found = await lookup(
        q,
        type,
        Localizations.localeOf(context).languageCode,
      );
      if (mounted && id == serial) {
        setState(() {
          hits = found;
          busy = false;
        });
      }
    } catch (_) {
      if (mounted && id == serial) {
        setState(() {
          failed = true;
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final data =
        hits ??
        picks.where((e) => type == -1 || type == e.category).map((e) {
          final title = context.tr(pickNames[e.title] ?? e.title, e.title);
          return Hit(
            title,
            e.category,
            e.year,
            e.detail,
            id: e.id,
            poster: e.poster,
            source: e.source,
          );
        }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            children: [
              for (final k in sources.keys)
                TextButton(
                  onPressed: () {
                    type = k;
                    run();
                  },
                  style: ButtonStyle(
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
        ),
        const SizedBox(height: 14),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: TextField(
                controller: query,
                onSubmitted: (_) => run(),
                decoration: InputDecoration(
                  hintText: t('Название или автор', 'Title or artist'),
                  suffixIcon: IconButton(
                    onPressed: () {
                      query.clear();
                      run();
                    },
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ),
              ),
            ),
            FilledButton(
              onPressed: busy ? null : run,
              child: Text(t('Найти', 'Search')),
            ),
          ],
        ),
        if (!busy && !failed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              '${hits == null ? t("Подборка офлайн", "Offline picks") : t("Найдено", "Results")}: ${data.length}',
              style: TextStyle(color: context.muted),
            ),
          ),
        if (busy)
          const LinearProgressIndicator()
        else if (failed)
          Text(
            t(
              'Каталог недоступен. Проверьте подключение и повторите поиск.',
              'Service unavailable. Check your connection and retry.',
            ),
          )
        else if (data.isEmpty)
          Text(
            t(
              'Совпадений нет. Попробуйте оригинальное название или раздел «Другие».',
              'No matches. Try the original title or More.',
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              key: ValueKey(serial),
              itemCount: data.length,
              separatorBuilder: (_, i) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final h = data[i];
                final existing = widget.items.where(h.matches).firstOrNull;
                return HitRow(
                  h,
                  () => widget.edit(
                    existing ?? h.entry,
                    existing == null ? h : null,
                  ),
                  existing: existing != null,
                  showCategory: false,
                );
              },
            ),
          ),
      ],
    );
  }
}
