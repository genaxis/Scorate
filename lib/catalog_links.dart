part of 'catalog.dart';

typedef CatalogId = ({String provider, String id});

final _urlStart = RegExp(
  r'^(?:[a-z][a-z0-9+.-]*://|(?:www\.|m\.)?imdb\.com/|store\.steampowered\.com/)',
  caseSensitive: false,
);
bool looksLikeLink(String value) => _urlStart.hasMatch(value.trim());

// Only an identifier goes to the existing providers. Never fetch the pasted URL.
CatalogId? catalogLink(String value) {
  final text = value.trim();
  if (!looksLikeLink(text)) return null;
  final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) {
    return null;
  }
  final parts = uri.pathSegments;
  if (parts.length < 2) return null;
  final id = parts[1].toLowerCase();
  if (const {'imdb.com', 'www.imdb.com', 'm.imdb.com'}.contains(uri.host) &&
      parts.first == 'title' &&
      RegExp(r'^tt\d{7,10}$').hasMatch(id)) {
    return (provider: 'Cinemeta', id: id);
  }
  if (uri.host == 'store.steampowered.com' &&
      parts.first == 'app' &&
      RegExp(r'^[1-9]\d{0,9}$').hasMatch(id)) {
    return (provider: 'Steam', id: id);
  }
  return null;
}

CatalogId? catalogId(String source) {
  if (source.isEmpty) return null;
  final fields = source.split(' · ');
  if (fields.length >= 2 && fields[1].isNotEmpty) {
    if (fields.first == 'TVmaze' &&
        fields.length > 2 &&
        fields[2].startsWith('tt')) {
      return (provider: 'Cinemeta', id: fields[2]);
    }
    final provider = fields.first == 'IMDb' ? 'Cinemeta' : fields.first;
    // Deezer currently stores album IDs, shared by several tracks.
    if (const {
      'Cinemeta',
      'Steam',
      'Open Library',
      'Wikidata',
      'Shikimori',
      'TVmaze',
    }.contains(provider)) {
      return (provider: provider, id: fields[1]);
    }
  }
  return catalogLink(fields.first);
}

Set<String> _catalogTitles(String title, String aliases) =>
    {title, ...aliases.split('\n')}.map(searchKey).toSet()..remove('');

// Narrow down candidates once per library snapshot. Keep the original order
// for ambiguous aliases, just as the duplicate check does when saving.
class _CatalogIndex {
  final List<Entry> items;
  final _ids = <CatalogId, Entry>{};
  final _names = <String, List<int>>{};

  _CatalogIndex(this.items) {
    for (final (i, entry) in items.indexed) {
      final id = catalogId(entry.source);
      if (id != null) _ids.putIfAbsent(id, () => entry);
      for (final title in _catalogTitles(entry.title, entry.alternateTitles)) {
        (_names[title] ??= []).add(i);
      }
    }
  }

  Entry? match(Hit hit) {
    final exact = _ids[catalogId(hit.storedSource)];
    if (exact != null) return exact;
    final indices = <int>{
      for (final name in _catalogTitles(hit.title, hit.alternateTitles))
        ...?_names[name],
    };
    if (indices.isEmpty) return null;
    return catalogMatch((indices.toList()..sort()).map((i) => items[i]), hit);
  }
}

Entry? catalogMatch(Iterable<Entry> entries, Hit hit) {
  final key = catalogId(hit.storedSource);
  final titles = _catalogTitles(hit.title, hit.alternateTitles);
  Entry? fallback;
  for (final entry in entries) {
    if (key != null) {
      final other = catalogId(entry.source);
      if (other == key) return entry;
      if (other?.provider == key.provider) continue;
    }
    if (fallback != null ||
        entry.category != hit.category ||
        (hit.year.isNotEmpty &&
            entry.year.isNotEmpty &&
            hit.year != entry.year)) {
      continue;
    }
    if (titles.contains(searchKey(entry.title)) ||
        entry.alternateTitles
            .split('\n')
            .any((name) => titles.contains(searchKey(name)))) {
      fallback = entry;
      if (key == null) break;
    }
  }
  return fallback;
}

Future<Hit> resolveCatalogLink(CatalogId key, String lang) async {
  final Hit data;
  if (key.provider == 'Steam') {
    final game = await _details(
      Hit('', 7, '', '', source: 'Steam', id: key.id),
      lang,
      strict: true,
    );
    final art = (await _steamInfo([game], lang)).single;
    data = Hit(
      game.title,
      7,
      game.year.isEmpty ? art.year : game.year,
      game.detail,
      poster: art.poster,
      source: game.source,
      id: game.id,
      genres: game.genres.isEmpty ? art.genres : game.genres,
      description: game.description,
      alternateTitles: game.alternateTitles,
    );
  } else {
    // Cinemeta can return unrelated data when queried with the wrong media type.
    final response = await api(
      Uri.https('v3.sg.media-imdb.com', '/suggestion/t/${key.id}.json'),
    );
    final match = (response['d'] as List)
        .where((row) => row['id'] == key.id)
        .firstOrNull;
    if (match == null) throw const FormatException();
    final category = switch (match['qid']) {
      'tvSeries' || 'tvMiniSeries' || 'tvShortSeries' => 1,
      'videoGame' => 7,
      'movie' ||
      'tvMovie' ||
      'short' ||
      'tvShort' ||
      'video' ||
      'tvSpecial' => 0,
      _ => 14,
    };
    data = Hit(
      clean(match['l']),
      category,
      release(match['y']),
      clean(match['s']),
      poster: match['i']?['imageUrl'] ?? '',
      id: key.id,
      source: 'IMDb · ${key.id}',
    );
  }
  if (data.title.trim().isEmpty) throw const FormatException();
  return (await localizedHits([data], lang)).single;
}

String linkError(BuildContext context, {bool invalid = false}) => invalid
    ? context.tr(
        'Нужна ссылка на imdb.com/title/… или store.steampowered.com/app/…',
        'Use an imdb.com/title/… or store.steampowered.com/app/… link.',
      )
    : context.tr(
        'Не удалось получить данные. Проверьте ссылку и подключение.',
        'Could not load details. Check the link and connection.',
      );
