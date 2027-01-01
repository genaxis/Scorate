part of 'catalog.dart';

const _genres = {
  'action': 'Боевик',
  'adventure': 'Приключения',
  'animation': 'Анимация',
  'biography': 'Биография',
  'comedy': 'Комедия',
  'crime': 'Криминал',
  'documentary': 'Документальный',
  'drama': 'Драма',
  'family': 'Семейный',
  'fantasy': 'Фэнтези',
  'film-noir': 'Нуар',
  'history': 'Исторический',
  'horror': 'Ужасы',
  'music': 'Музыка',
  'musical': 'Мюзикл',
  'mystery': 'Детектив',
  'romance': 'Мелодрама',
  'sci-fi': 'Научная фантастика',
  'science fiction': 'Научная фантастика',
  'science fiction films': 'Научная фантастика',
  'sport': 'Спорт',
  'thriller': 'Триллер',
  'war': 'Военный',
  'western': 'Вестерн',
  'short': 'Короткометражный',
  'reality-tv': 'Реалити-шоу',
  'talk-show': 'Ток-шоу',
  'game-show': 'Телеигра',
  'news': 'Новости',
  'adult': 'Для взрослых',
  'anime': 'Аниме',
  'fiction': 'Художественная литература',
  'novel': 'Роман',
  'novels': 'Романы',
  'fiction, science fiction, general': 'Научная фантастика',
  'science-fiction': 'Научная фантастика',
  'fantasy fiction': 'Фэнтези',
  'detective and mystery stories': 'Детектив',
  'adventure stories': 'Приключения',
  'space opera': 'Космическая опера',
  'english literature': 'Английская литература',
  'american literature': 'Американская литература',
  'classics': 'Классика',
  'nonfiction': 'Нехудожественная литература',
  'poetry': 'Поэзия',
  'rock': 'Рок',
  'pop': 'Поп',
  'alternative': 'Альтернатива',
  'indie': 'Инди',
  'alternative rock': 'Альтернативный рок',
  'hard rock': 'Хард-рок',
  'metal': 'Метал',
  'dance': 'Танцевальная музыка',
  'electronic': 'Электронная музыка',
  'electro': 'Электронная музыка',
  'classical': 'Классическая музыка',
  'hip hop': 'Хип-хоп',
  'hip hop/rap': 'Хип-хоп / рэп',
  'rap/hip hop': 'Рэп / хип-хоп',
  'jazz': 'Джаз',
  'blues': 'Блюз',
  'folk': 'Фолк',
  'reggae': 'Регги',
  'country': 'Кантри',
  'soundtracks': 'Саундтреки',
  'soundtrack': 'Саундтрек',
  'soul': 'Соул',
  'punk': 'Панк',
  'world': 'Музыка мира',
  'r&b': 'Ритм-н-блюз',
  'strategy': 'Стратегия',
  'simulation': 'Симулятор',
  'casual': 'Казуальная игра',
  'sports': 'Спорт',
  'rpg': 'Ролевая игра',
  'shooter': 'Шутер',
  'racing': 'Гонки',
  'puzzle': 'Головоломка',
  'supernatural': 'Мистика',
  'legal': 'Юридическая драма',
  'medical': 'Медицина',
};

String russianCredits(String text, [Map<String, String> people = const {}]) {
  const countries = {
    'United States': 'США',
    'USA': 'США',
    'United Kingdom': 'Великобритания',
    'UK': 'Великобритания',
    'Germany': 'Германия',
    'West Germany': 'ФРГ',
    'France': 'Франция',
    'Canada': 'Канада',
    'Australia': 'Австралия',
    'Italy': 'Италия',
    'Spain': 'Испания',
    'Japan': 'Япония',
    'Russia': 'Россия',
    'Soviet Union': 'СССР',
    'South Korea': 'Южная Корея',
    'China': 'Китай',
    'Hong Kong': 'Гонконг',
    'India': 'Индия',
    'Netherlands': 'Нидерланды',
    'Sweden': 'Швеция',
    'Denmark': 'Дания',
    'Norway': 'Норвегия',
    'Ireland': 'Ирландия',
    'New Zealand': 'Новая Зеландия',
    'Mexico': 'Мексика',
    'Brazil': 'Бразилия',
    'Poland': 'Польша',
    'Czech Republic': 'Чехия',
    'Belgium': 'Бельгия',
    'Austria': 'Австрия',
    'Switzerland': 'Швейцария',
    'Finland': 'Финляндия',
    'Turkey': 'Турция',
    'Argentina': 'Аргентина',
    'Ukraine': 'Украина',
    'Portugal': 'Португалия',
    'Hungary': 'Венгрия',
    'Taiwan': 'Тайвань',
  };
  return text
      .split('·')
      .map(
        (part) => part
            .split(',')
            .map((s) {
              final value = s.trim();
              return countries[value] ??
                  people[value] ??
                  value.replaceFirstMapped(
                    RegExp(r'^(\d+)\s*min(?:utes)?\.?$'),
                    (m) => '${m[1]} мин',
                  );
            })
            .join(', '),
      )
      .join('  ·  ');
}

// Only translate people credited on this work, never arbitrary names from
// the user's notes or another work with a similar title.
Future<String> _translatedCredits(Hit hit) async {
  if (!cinema.contains(hit.category)) return hit.detail;
  final plain = russianCredits(hit.detail);
  if (_reference(hit)?.$1 != 'P345' || !RegExp('[A-Za-z]').hasMatch(plain)) {
    return plain;
  }
  final query =
      '''SELECT DISTINCT ?en ?ru WHERE {
    ?work wdt:P345 "${hit.id}" .
    ?work (wdt:P161|wdt:P57|wdt:P58|wdt:P170) ?person .
    ?person rdfs:label ?en, ?ru .
    FILTER(LANG(?en)="en" && LANG(?ru)="ru")
  } LIMIT 120''';
  try {
    final response = await api(
      Uri.https('query.wikidata.org', '/sparql', {
        'format': 'json',
        'query': query,
      }),
    ).timeout(const Duration(seconds: 4));
    final people = <String, String>{
      for (final row in response['results']['bindings'])
        row['en']['value']: row['ru']['value'],
    };
    return russianCredits(hit.detail, people);
  } catch (_) {
    return plain;
  }
}

String russianGenres(String text) => text
    .split(',')
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .map((s) => _genres[s.toLowerCase()] ?? s)
    .toSet()
    .join(', ');

typedef _Russian = ({String name, String page, String summary});
final _translations = <String, _Russian>{};

(String, String)? _reference(Hit hit) {
  if ((hit.source.startsWith('Cinemeta') ||
          hit.source.startsWith('IMDb · ') ||
          hit.source.startsWith('TVmaze · ')) &&
      RegExp(r'^tt[0-9]+$').hasMatch(hit.id)) {
    return ('P345', hit.id);
  }
  if (hit.category == 9 && RegExp(r'^/works/OL[0-9]+W$').hasMatch(hit.id)) {
    return ('P648', hit.id.split('/').last);
  }
  if (hit.category == 7 && RegExp(r'^[0-9]+$').hasMatch(hit.id)) {
    return ('P1733', hit.id);
  }
  return null;
}

Future<void> _resolve(List<Hit> hits) async {
  final refs = hits
      .map(_reference)
      .nonNulls
      .where((r) => !_translations.containsKey(r.$2))
      .toSet();
  if (refs.isEmpty) return;
  final property = refs.first.$1;
  final ids = refs
      .where((r) => r.$1 == property)
      .map((r) => '"${r.$2}"')
      .join(' ');
  // Match by catalogue ID, never by an ambiguous translated title.
  final query =
      '''SELECT ?id ?title ?article ?summary WHERE {
 VALUES ?id { $ids }
 ?item wdt:$property ?id; rdfs:label ?title .
 FILTER(LANG(?title)="ru")
 OPTIONAL {?article schema:about ?item; schema:isPartOf <https://ru.wikipedia.org/> .}
 OPTIONAL {?item schema:description ?summary . FILTER(LANG(?summary)="ru")}
 }''';
  try {
    final data = await api(
      Uri.https('query.wikidata.org', '/sparql', {
        'format': 'json',
        'query': query,
      }),
    ).timeout(const Duration(seconds: 5));
    for (final row in data['results']['bindings']) {
      final key = row['id']['value'] as String;
      final url = row['article']?['value'] as String? ?? '';
      final page = url.startsWith('https://ru.wikipedia.org/wiki/')
          ? Uri.decodeComponent(url.split('/wiki/').last)
          : '';
      if (_translations.length >= 500) {
        _translations.remove(_translations.keys.first);
      }
      _translations[key] = (
        name: row['title']['value'] as String,
        page: page,
        summary: row['summary']?['value'] as String? ?? '',
      );
    }
  } catch (_) {
    /* Keep original metadata when the translation service is offline. */
  }
}

Future<List<Hit>> localizedHits(List<Hit> hits, String lang) async {
  if (lang != 'ru' || hits.isEmpty) return hits;
  await _resolve(hits);
  return hits.map((h) {
    final ru = _translations[_reference(h)?.$2];
    final title = ru?.name ?? h.title;
    return Hit(
      title,
      h.category,
      h.year,
      cinema.contains(h.category) ? russianCredits(h.detail) : h.detail,
      alternateTitles: alternateNames(title, [h.title, h.alternateTitles]),
      id: h.id,
      poster: h.poster,
      description: h.description,
      genres: russianGenres(h.genres),
      source: h.source,
    );
  }).toList();
}

Future<Hit> enrich(Hit hit, String lang, {bool strict = false}) async {
  final data = await _details(hit, lang, strict: strict);
  if (lang != 'ru') return data;
  final credits = _translatedCredits(data);
  await _resolve([hit]);
  final info = _translations[_reference(hit)?.$2];
  var description = data.description, source = data.storedSource;
  final cyrillic = RegExp('[А-Яа-яЁё]');
  if (info != null && !cyrillic.hasMatch(description)) {
    if (cyrillic.hasMatch(info.summary)) description = info.summary;
    if (info.page.isNotEmpty) {
      try {
        final wiki = await api(
          Uri.https('ru.wikipedia.org', '/w/api.php', {
            'action': 'query',
            'prop': 'extracts',
            'exintro': '1',
            'explaintext': '1',
            'exchars': '1300',
            'titles': info.page,
            'format': 'json',
          }),
        ).timeout(const Duration(seconds: 5));
        final extract = clean(wiki['query']['pages'].values.first['extract']);
        if (cyrillic.hasMatch(extract)) {
          description = extract;
          source +=
              ' · https://ru.wikipedia.org/wiki/${info.page} · CC BY-SA 4.0';
        }
      } catch (_) {}
    }
  }
  final title = info?.name ?? data.title;
  return Hit(
    title,
    data.category,
    data.year,
    await credits,
    alternateTitles: alternateNames(title, [
      hit.title,
      hit.alternateTitles,
      data.title,
      data.alternateTitles,
    ]),
    id: hit.id,
    poster: data.poster,
    description: description,
    genres: russianGenres(data.genres),
    source: source,
  );
}
