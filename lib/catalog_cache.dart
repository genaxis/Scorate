part of 'catalog.dart';

// Keep replaceable catalogue data out of library backups. A locked or
// damaged cache must never prevent browsing or saving a library entry.
class CatalogCache {
  CatalogCache([this.path]);
  final String? path;
  int category = 0;
  Database? _db;
  bool _closed = false;
  final _pending = <String, Future<Uint8List?>>{};
  final _memory = <String, Uint8List>{};
  int _size = 0;
  final _pages = <String, (String, List<Hit>)>{};
  // Details belong to a particular result, not just its ID (Deezer tracks
  // can share an album ID). Replacing a page releases its old details.
  final _opened = Expando<Hit>();
  final _genreRequests = Expando<Future<String>>();
  final _extraGenres = Expando<String>();
  final _replacement = Expando<String>();
  final _alternatives = Expando<Future<String?>>();

  Future<Uint8List?> posterFor(Hit h, {bool retry = false}) async {
    final url = _replacement[h] ?? h.poster;
    final bytes = await load(url, refresh: retry);
    if (bytes != null || _closed) return bytes;
    return _recover(h, url, retry);
  }

  Future<Uint8List?> _recover(Hit h, String url, bool retry) async {
    try {
      if (retry) _alternatives[h] = null;
      final alternative = await (_alternatives[h] ??= _alternativePoster(h));
      if (alternative == null || alternative == url || _closed) return null;
      final fallback = await load(alternative);
      if (fallback != null && !_closed) {
        _replacement[h] = alternative;
        _persistPage(h);
      }
      return fallback;
    } catch (_) {
      return null;
    }
  }

  Future<String> previewGenres(Hit hit, String lang) =>
      _genreRequests[hit] ??= _previewGenres(hit, lang);

  Future<String> _previewGenres(Hit hit, String lang) async {
    final data = await _details(hit, lang);
    final genres = lang == 'ru' ? russianGenres(data.genres) : data.genres;
    if (genres.isNotEmpty && !_closed) {
      _extraGenres[hit] = genres;
      _persistPage(hit);
    }
    return genres;
  }

  Hit? detailsFor(Hit hit) => _opened[hit];

  Hit localResult(Hit hit) {
    final genres = _extraGenres[hit];
    if (genres == null) return hit;
    return Hit(
      hit.title,
      hit.category,
      hit.year,
      hit.detail,
      genres: genres,
      poster: hit.poster,
      source: hit.source,
      id: hit.id,
      alternateTitles: hit.alternateTitles,
      description: hit.description,
    );
  }

  void rememberDetails(Hit hit, Hit details) {
    if (_closed || hit.category != details.category) return;
    _opened[hit] = details;
    _persistPage(hit);
  }

  void _persistPage(Hit hit) {
    for (final entry in _pages.entries.toList()) {
      final (query, hits) = entry.value;
      if (hits.contains(hit)) save(entry.key, query, hits);
    }
  }

  static Hit _decode(Map h) => Hit(
    h['title'],
    h['category'],
    h['year'],
    h['detail'],
    id: h['id'],
    source: h['source'],
    poster: h['poster'],
    alternateTitles: h['aliases'],
    genres: h['genres'],
    description: h['description'],
  );

  static Map<String, Object> _encode(Hit h) => {
    'title': h.title,
    'category': h.category,
    'year': h.year,
    'detail': h.detail,
    'id': h.id,
    'source': h.source,
    'poster': h.poster,
    'aliases': h.alternateTitles,
    'genres': h.genres,
    'description': h.description,
  };

  T? _disk<T>(T Function(Database db) action) {
    if (path == null || _closed) return null;
    try {
      if (_db == null) {
        final db = sqlite3.open(path!);
        _db = db;
        db.execute(
          'CREATE TABLE IF NOT EXISTS pages(slot TEXT PRIMARY KEY,query TEXT,data TEXT)',
        );
        db.execute(
          'CREATE TABLE IF NOT EXISTS images(url TEXT PRIMARY KEY,bytes BLOB)',
        );
      }
      return action(_db!);
    } catch (_) {
      return null;
    }
  }

  void close() {
    _closed = true;
    _db?.dispose();
    _memory.clear();
    _pages.clear();
  }

  String? lastSearch(String language, int category) {
    final slot = '$language:$category:search';
    return _pages[slot]?.$1 ??
        _disk<String?>(
          (db) =>
              db.select('SELECT query FROM pages WHERE slot=?', [
                    slot,
                  ]).firstOrNull?['query']
                  as String?,
        );
  }

  List<Hit>? read(String slot, String query) {
    final page = _pages[slot];
    if (page != null) return page.$1 == query ? page.$2 : null;
    return _disk<List<Hit>?>((db) {
      final row = db.select('SELECT data FROM pages WHERE slot=? AND query=?', [
        slot,
        query,
      ]).firstOrNull;
      if (row == null) return null;
      final hits = <Hit>[];
      for (final h in jsonDecode(row['data']) as List) {
        final hit = _decode(h);
        hits.add(hit);
        if (h['details'] case final Map details) {
          final data = _decode(details);
          if (data.category == hit.category) _opened[hit] = data;
        }
      }
      if (hits.isEmpty ||
          hits.any((h) => h.category < 0 || h.category >= categories.length)) {
        return null;
      }
      _pages[slot] = (query, hits);
      return hits;
    });
  }

  void save(String slot, String query, List<Hit> hits) {
    if (hits.isEmpty || _closed) return;
    _pages[slot] = (query, hits);
    _disk(
      (db) => db.execute('INSERT OR REPLACE INTO pages VALUES(?,?,?)', [
        slot,
        query,
        jsonEncode([
          for (final h in hits)
            {
              ..._encode(h),
              'poster': ?_replacement[h],
              'genres': ?_extraGenres[h],
              if (_opened[h] case final data?) 'details': _encode(data),
            },
        ]),
      ]),
    );
  }

  Future<Uint8List?> load(String raw, {bool refresh = false}) {
    final url = _posterUrl(raw);
    if (url.isEmpty || _closed) return Future.value();
    if (refresh) {
      _size -= _memory.remove(url)?.length ?? 0;
      _disk((db) => db.execute('DELETE FROM images WHERE url=?', [url]));
    }
    return _pending.putIfAbsent(
      url,
      () => _load(url).whenComplete(() {
        _pending.remove(url);
      }),
    );
  }

  Future<Uint8List?> _local(String url) async {
    final existing = _memory.remove(url);
    if (existing != null) return _memory[url] = existing;
    final cached = _disk(
      (db) =>
          db.select('SELECT bytes FROM images WHERE url=?', [
                url,
              ]).firstOrNull?['bytes']
              as Uint8List?,
    );
    return cached == null ? null : await _verifiedCover(cached);
  }

  Future<Uint8List?> _load(String url) async {
    final valid = await _local(url);
    if (_closed || valid != null && _memory.containsKey(url)) return valid;
    final bytes = valid ?? await downloadCover(url);
    if (bytes == null || _closed) return bytes;
    while (_memory.isNotEmpty && _size + bytes.length > 24 * 1024 * 1024) {
      _size -= _memory.remove(_memory.keys.first)!.length;
    }
    _memory[url] = bytes;
    _size += bytes.length;
    if (valid == null) {
      _disk((db) {
        db.execute('INSERT OR REPLACE INTO images VALUES(?,?)', [url, bytes]);
        db.execute('''DELETE FROM images WHERE rowid IN (
          SELECT rowid FROM (SELECT rowid,sum(length(bytes)) OVER (ORDER BY rowid DESC) AS total FROM images)
          WHERE total>50331648)''');
      });
    }
    return bytes;
  }

  Future<Uint8List?> forEntry(
    Hit original,
    Hit details, {
    bool localOnly = false,
  }) async {
    // Keep an already displayed poster even if the details endpoint
    // replaces it with an empty, expired or inaccessible URL.
    final urls = original.category == 7 && !original.poster.contains('library_')
        ? {details.poster, original.poster}
        : {original.poster, details.poster};
    for (final url in {
      ...[_replacement[original]].nonNulls,
      ...urls,
    }) {
      if (url.trim().isEmpty) continue;
      // A pending preview may still be waiting for a network timeout.
      final bytes = localOnly ? await _local(_posterUrl(url)) : await load(url);
      if (bytes != null) return bytes;
    }
    if (localOnly || _closed) return null;
    return _recover(original, original.poster, false);
  }
}

final suggestionCovers = CatalogCache();

class _Poster extends StatefulWidget {
  const _Poster(
    this.hit, {
    this.onRecovered,
    this.cache,
    this.local,
    this.compact = false,
    this.localOnly = false,
  });
  final Hit hit;
  final CatalogCache? cache;
  final Uint8List? local;
  final bool compact, localOnly;
  final VoidCallback? onRecovered;
  @override
  State<_Poster> createState() => _PosterState();
}

class _PosterState extends State<_Poster> {
  CatalogCache get cache => widget.cache ?? suggestionCovers;
  Future<Uint8List?>? future;
  bool localOnly = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(_Poster old) {
    super.didUpdateWidget(old);
    if (widget.local != old.local ||
        widget.localOnly != old.localOnly ||
        widget.hit.id != old.hit.id ||
        widget.hit.poster != old.hit.poster ||
        widget.cache != old.cache) {
      load();
    }
  }

  void load({bool retry = false}) {
    final refresh = retry && !localOnly;
    localOnly = widget.localOnly && !retry;
    future = (!retry && widget.local != null)
        ? null
        : localOnly
        ? cache._local(
            _posterUrl(cache._replacement[widget.hit] ?? widget.hit.poster),
          )
        : cache.posterFor(widget.hit, retry: refresh);
    final hit = widget.hit;
    if (hit.poster.isEmpty && widget.onRecovered != null) {
      future?.then((bytes) {
        if (mounted &&
            widget.hit == hit &&
            bytes != null &&
            cache._replacement[hit] != null) {
          widget.onRecovered?.call();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    Widget missing() => Tooltip(
      message: t('Нет обложки', 'No cover'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            categoryIcon(widget.hit.category),
            size: widget.compact ? 20 : 30,
            color: context.muted,
          ),
          if (!widget.compact)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(5, 4, 5, 0),
                child: Text(
                  t('Нет обложки', 'No cover'),
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(color: context.muted),
                ),
              ),
            ),
        ],
      ),
    );
    Widget failure() => widget.hit.poster.isEmpty
        ? missing()
        : IconButton(
            tooltip: localOnly
                ? t('Загрузить обложку', 'Download cover')
                : t(
                    'Не удалось загрузить обложку. Повторить',
                    'Cover download failed. Retry',
                  ),
            icon: Icon(localOnly ? Icons.download_outlined : Icons.refresh),
            onPressed: () => setState(() => load(retry: true)),
          );
    Widget image(Uint8List bytes) => Image.memory(
      bytes,
      fit: BoxFit.cover,
      cacheWidth: 240,
      errorBuilder: (_, _, _) => failure(),
    );
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: widget.local != null && future == null
          ? image(widget.local!)
          : future == null
          ? Center(child: missing())
          : FutureBuilder<Uint8List?>(
              future: future,
              builder: (_, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                }
                return snapshot.data == null
                    ? Center(child: failure())
                    : image(snapshot.data!);
              },
            ),
    );
  }
}
