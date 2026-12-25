import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:sqlite3/sqlite3.dart' show sqlite3;

import 'editor.dart';
import 'preferences.dart';
import 'catalog.dart';
import 'batch.dart';
import 'library.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  configureStorage();
  try {
    final folder = Directory('${Platform.environment['LOCALAPPDATA']}\\Scorate')
      ..createSync(recursive: true);
    final library = Library(sqlite3.open('${folder.path}\\library.sqlite'));
    runApp(Scorate(library, folder));
  } catch (e) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SelectableText('Не удалось открыть библиотеку Scorate.\n$e'),
          ),
        ),
      ),
    );
  }
}

ThemeData design(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = Color(dark ? 0xff11151f : 0xfff5f6fb);
  final ink = Color(dark ? 0xffeef0fa : 0xff1a2032);
  final signal = Color(dark ? 0xffbcb5ff : 0xff5142ad);
  const controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
  );
  const panelShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(18)),
  );
  final scheme = ColorScheme.fromSeed(seedColor: signal, brightness: brightness)
      .copyWith(
        surface: base,
        onSurface: ink,
        primary: signal,
        onPrimary: Color(dark ? 0xff21164f : 0xffffffff),
        onSurfaceVariant: Color(dark ? 0xffadb5ca : 0xff535c73),
        surfaceContainerLow: Color(dark ? 0xff161b28 : 0xffffffff),
        surfaceContainer: Color(dark ? 0xff1b2130 : 0xffeff0f8),
        surfaceContainerHighest: Color(dark ? 0xff252d40 : 0xffe8ebf6),
        outlineVariant: Color(dark ? 0xff313a50 : 0xffd6dbea),
      );
  final inputBorder = OutlineInputBorder(
    borderRadius: const BorderRadius.all(Radius.circular(10)),
    borderSide: BorderSide(color: scheme.outlineVariant),
  );
  return ThemeData(
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: base,
    fontFamily: 'Segoe UI',
    fontFamilyFallback: const ['Segoe UI'],
    dialogTheme: DialogThemeData(
      shape: panelShape,
      backgroundColor: scheme.surfaceContainerLow,
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: controlShape,
      color: scheme.surfaceContainerLow,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: controlShape,
        minimumSize: const Size(0, 40),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: controlShape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: controlShape,
        minimumSize: const Size(0, 40),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: controlShape, iconSize: 19),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      filled: true,
      fillColor: scheme.surfaceContainer,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: signal, width: 2),
      ),
    ),
  );
}

class Scorate extends StatefulWidget {
  final Library library;
  final Directory folder;
  const Scorate(this.library, this.folder, {super.key});
  @override
  State<Scorate> createState() => _ScorateState();
}

class _ScorateState extends State<Scorate> {
  late final prefs = Preferences(widget.library);
  @override
  void dispose() {
    prefs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (c, _) => MaterialApp(
      title: 'Scorate',
      debugShowCheckedModeBanner: false,
      locale: Locale(prefs.lang),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: design(Brightness.light),
      darkTheme: design(Brightness.dark),
      themeMode: ThemeMode.values.byName(prefs.mode),
      home: Home(widget.library, widget.folder, prefs),
    ),
  );
}

class Filters {
  bool favorite = false;
  int status = -1, sort = 0;
  final tags = <String>{};
  bool get active => favorite || status >= 0 || tags.isNotEmpty;
  void clear() {
    favorite = false;
    status = -1;
    tags.clear();
  }

  List<Entry> apply(List<Entry> items, int category, String query) {
    final q = query.toLowerCase().trim();
    final matches = items
        .where(
          (e) =>
              (category < 0 || category == e.category) &&
              (!favorite || e.favorite) &&
              (status < 0 || e.status == status) &&
              (tags.isEmpty || e.tagSet.containsAll(tags)) &&
              '${e.title} ${e.genres} ${e.credits} ${e.tags} ${e.year} ${e.notes}'
                  .toLowerCase()
                  .contains(q),
        )
        .toList();
    matches.sort(
      (a, b) => switch (sort) {
        1 => (b.score ?? -1).compareTo(a.score ?? -1),
        2 => (a.score ?? 11).compareTo(b.score ?? 11),
        3 => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        4 => b.year.compareTo(a.year),
        _ => b.updated.compareTo(a.updated),
      },
    );
    return matches;
  }
}

class Home extends StatefulWidget {
  final Library library;
  final Directory folder;
  final Preferences prefs;
  const Home(this.library, this.folder, this.prefs, {super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final db = widget.library;
  late final snapshots = Snapshots(widget.folder);
  late List<Entry> items = db.all();
  final filters = Filters();
  int page = 0, category = -1;
  final search = TextEditingController();
  final searchFocus = FocusNode();
  final scroll = ScrollController();
  Preferences get prefs => widget.prefs;
  Timer? timer;
  bool copying = false, failed = false;
  @override
  void initState() {
    super.initState();
    if (File('${widget.folder.path}/library.sqlite').existsSync()) {
      timer = Timer.periodic(const Duration(seconds: 30), (_) => backup());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) backup();
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    searchFocus.dispose();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void notify(String text) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: MediaQuery.sizeOf(context).width > 800 ? 340 : null,
          content: Text(text),
        ),
      );
  }

  Future<void> backup({bool manual = false}) async {
    if (copying) return;
    copying = true;
    if (manual) setState(() {});
    try {
      await snapshots.run(manual: manual);
      failed = false;
      if (mounted && manual) {
        notify(context.tr('Копия сохранена', 'Backup saved'));
      }
    } catch (_) {
      if (mounted && (!failed || manual)) {
        notify(context.tr('Не удалось создать копию', 'Backup failed'));
      }
      failed = true;
    } finally {
      copying = false;
      if (mounted && page == 3) setState(() {});
    }
  }

  void resetScroll() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void navigate(int value, [int type = -1]) {
    resetScroll();
    setState(() {
      page = value;
      if (value == 0) {
        category = type;
        search.clear();
      }
    });
  }

  void reload() {
    setState(() {
      items = db.all();
      filters.tags.retainAll(items.expand((e) => e.tagSet).toSet());
    });
  }

  Future<void> edit([Entry? entry, Hit? hit]) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Editor(
        entry ??
            Entry(
              title: '',
              category: category < 0 ? 0 : category,
              status: filters.status < 0 ? 0 : filters.status,
              favorite: filters.favorite,
              tags: filters.tags.join(', '),
            ),
        db,
        prefs,
        hit: hit,
        mixed: entry == null && category < 0,
      ),
    );
    if (result == true && mounted) {
      reload();
      if (entry == null) {
        filters.clear();
        navigate(0, category);
      }
      if (page == 1) {
        notify(context.tr('Сохранено в библиотеке', 'Saved to library'));
      }
    }
  }

  Future<void> remove(Entry item) async {
    final t = context.tr;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Удалить запись?', 'Delete entry?')),
        content: Text(item.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(t('Отмена', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('Удалить', 'Delete')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    db.setDeleted(item.id, true);
    reload();
    final messenger = ScaffoldMessenger.of(context);
    messenger.removeCurrentSnackBar();
    final seconds = prefs.undoSeconds;
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: MediaQuery.sizeOf(context).width > 540 ? 420 : null,
        duration: Duration(seconds: seconds + 1),
        content: UndoNotice(
          key: UniqueKey(),
          seconds: seconds,
          close: messenger.removeCurrentSnackBar,
          undo: () {
            db.setDeleted(item.id, false);
            reload();
          },
        ),
      ),
    );
  }

  Future<void> batchFill() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BatchDialog(db, snapshots),
    );
    if (mounted) reload();
  }

  void filterDialog() {
    final t = context.tr;
    final tags = items.expand((e) => e.tagSet).toSet().toList()..sort();
    final selected = filters.tags.toSet();
    var status = filters.status, favorite = filters.favorite;
    showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(t('Фильтры', 'Filters')),
          content: SizedBox(
            width: 390,
            child: ListView(
              shrinkWrap: true,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: favorite,
                  onChanged: (v) => update(() => favorite = v!),
                  title: Text(t('Только избранное', 'Favourites only')),
                ),
                DropdownButton<int>(
                  isExpanded: true,
                  value: status,
                  items: [
                    for (int i = -1; i < statuses.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          i < 0
                              ? t('Все статусы', 'All statuses')
                              : c.states[i],
                        ),
                      ),
                  ],
                  onChanged: (v) => update(() => status = v!),
                ),
                const SizedBox(height: 18),
                Text(
                  t(
                    'Теги · совпадают все выбранные',
                    'Tags · match all selected',
                  ),
                  style: TextStyle(color: c.muted),
                ),
                if (tags.isEmpty)
                  Text(t('В записях пока нет тегов', 'No tags yet')),
                for (final tag in tags)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: selected.contains(tag),
                    onChanged: (v) => update(() {
                      if (v!) {
                        selected.add(tag);
                      } else {
                        selected.remove(tag);
                      }
                    }),
                    title: Text(tag),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                setState(filters.clear);
                Navigator.pop(c);
              },
              child: Text(t('Сбросить', 'Reset')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(t('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                resetScroll();
                setState(() {
                  filters.favorite = favorite;
                  filters.status = status;
                  filters.tags
                    ..clear()
                    ..addAll(selected);
                });
                Navigator.pop(c);
              },
              child: Text(t('Применить', 'Apply')),
            ),
          ],
        ),
      ),
    );
  }

  Widget navigation({required bool sidebar, required bool narrow}) {
    final t = context.tr;
    final labels = [
      t('Библиотека', 'Library'),
      t('Обзор', 'Discover'),
      t('Статистика', 'Statistics'),
      t('Настройки', 'Settings'),
    ];
    const icons = [
      Icons.collections_bookmark_outlined,
      Icons.explore_outlined,
      Icons.bar_chart_outlined,
      Icons.settings_outlined,
    ];
    final scheme = Theme.of(context).colorScheme;
    Widget destination(int i) {
      final selected = page == i;
      final compact = narrow && !sidebar;
      final color = selected ? scheme.primary : scheme.onSurfaceVariant;
      return Semantics(
        selected: selected,
        child: Tooltip(
          message: labels[i],
          child: TextButton(
            onPressed: () => navigate(i, category),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14),
              foregroundColor: color,
              backgroundColor: selected
                  ? scheme.primary.withValues(alpha: .13)
                  : null,
            ),
            child: Row(
              mainAxisSize: sidebar ? MainAxisSize.max : MainAxisSize.min,
              spacing: 9,
              children: [
                Icon(icons[i], size: 20),
                if (!compact || selected)
                  Flexible(
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final destinations = List.generate(labels.length, destination);
    if (!sidebar) {
      return ColoredBox(
        color: scheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 4,
            children: [
              for (final button in destinations) Flexible(child: button),
            ],
          ),
        ),
      );
    }

    return Container(
      width: 196,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 24, 14, 16),
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 28),
            child: Row(
              spacing: 10,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.auto_awesome,
                    size: 20,
                    color: scheme.onPrimary,
                  ),
                ),
                Flexible(
                  child: Text(
                    'Scorate',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final button in destinations)
            Padding(padding: const EdgeInsets.only(bottom: 5), child: button),
        ],
      ),
    );
  }

  Widget pageHeading(bool narrow) {
    final t = context.tr;
    final (title, subtitle) = switch (page) {
      1 => (
        t('Обзор каталогов', 'Discover titles'),
        t(
          'Найдите произведение и добавьте его в библиотеку.',
          'Find something new and add it to your library.',
        ),
      ),
      2 => (
        t('Статистика библиотеки', 'Library statistics'),
        t('Ваши оценки и статусы записей.', 'Your ratings and entry statuses.'),
      ),
      3 => (
        t('Настройки Scorate', 'Scorate settings'),
        t(
          'Оформление, язык и резервные копии.',
          'Appearance, language and backups.',
        ),
      ),
      _ => (
        t('Моя библиотека', 'My library'),
        t(
          'Фильмы, игры, книги и многое другое — в одном месте.',
          'Films, games, books and more in one place.',
        ),
      ),
    };
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: narrow ? 10 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: (narrow ? theme.headlineSmall : theme.headlineMedium)
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (!narrow) Text(subtitle, style: TextStyle(color: context.muted)),
        ],
      ),
    );
  }

  Widget categoriesBar(bool narrow) {
    final t = context.tr;
    final primary = narrow ? [-1, 0, 1] : [-1, 0, 1, 7, 9, 15, 4];
    void choose(int i) {
      resetScroll();
      setState(() => category = i);
    }

    Widget tab(int i) {
      final active = category == i;
      return TextButton(
        onPressed: () => choose(i),
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding: EdgeInsets.symmetric(horizontal: narrow ? 8 : 13),
          backgroundColor: active
              ? context.accent.withValues(alpha: .14)
              : null,
          foregroundColor: active ? context.accent : context.muted,
        ),
        child: Text(
          i < 0 ? t('Все', 'All') : context.types[i],
          style: TextStyle(
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      );
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        for (final i in primary) tab(i),
        PopupMenuButton<int>(
          tooltip: t('Все категории', 'All categories'),
          initialValue: category,
          onSelected: choose,
          itemBuilder: (_) => [
            for (int i = -1; i < categories.length; i++)
              PopupMenuItem(
                value: i,
                child: Text(i < 0 ? t('Все', 'All') : context.types[i]),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  primary.contains(category)
                      ? t('Ещё', 'More')
                      : context.types[category],
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: primary.contains(category)
                        ? context.muted
                        : context.accent,
                  ),
                ),
                const Icon(Icons.arrow_drop_down, size: 18),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget stats() {
    final scores = items.map((e) => e.score).whereType<double>().toList();
    final average = scores.isEmpty
        ? null
        : scores.reduce((a, b) => a + b) / scores.length;
    final t = context.tr;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget bar(String name, int count, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        spacing: 16,
        children: [
          SizedBox(width: 118, child: Text(name)),
          Expanded(
            child: LinearProgressIndicator(
              value: items.isEmpty ? 0 : count / items.length,
              color: color,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          SizedBox(width: 42, child: Text('$count', textAlign: TextAlign.end)),
        ],
      ),
    );
    Widget section(String title, List<Widget> children) => Card(
      color: scheme.surfaceContainerLow,
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            ...children,
          ],
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        section(t('Средняя оценка', 'Average rating'), [
          Text(
            average?.toStringAsFixed(1) ?? '—',
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: average == null
                  ? context.muted
                  : prefs.score(context, average),
            ),
          ),
          Text(
            '${t("Оценено", "Rated")} ${scores.length} / ${items.length}',
            style: TextStyle(color: context.muted),
          ),
        ]),
        section(t('Распределение оценок', 'Rating distribution'), [
          for (int i = 0; i < ranges.length; i++)
            bar(
              ranges[i],
              scores.where((s) => band(s) == i).length,
              prefs.shade(context, i),
            ),
        ]),
        section(t('Статусы', 'Statuses'), [
          for (int i = 0; i < statuses.length; i++)
            bar(
              context.states[i],
              items.where((e) => e.status == i).length,
              context.accent,
            ),
        ]),
      ],
    );
  }

  Widget card(Entry item, bool row) {
    final image = db.cover(item.id);
    final t = context.tr;
    final scheme = Theme.of(context).colorScheme;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              scheme.primary.withValues(alpha: .19),
              scheme.surfaceContainerHighest,
            ),
            scheme.surfaceContainer,
          ],
        ),
      ),
      child: Center(
        child: Text(
          item.title.isEmpty ? '—' : item.title.characters.first.toUpperCase(),
          style: TextStyle(
            fontSize: row ? 23 : 62,
            fontWeight: FontWeight.w600,
            color: scheme.primary,
          ),
        ),
      ),
    );
    final cover = ColoredBox(
      color: scheme.surfaceContainer,
      child: image == null
          ? placeholder
          : Image.memory(
              image,
              fit: BoxFit.contain,
              cacheWidth: 500,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
    final details = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${item.favorite ? "♥  " : ""}${item.title}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            height: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          [
            if (row) context.types[item.category],
            if (item.year.isNotEmpty) item.year,
            context.states[item.status],
            if (item.total > 0)
              '${item.progress}/${item.total}'
            else if (item.progress > 0)
              '${item.progress}',
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: context.muted, fontSize: 12),
        ),
        if (item.tags.isNotEmpty || item.genres.isNotEmpty)
          Text(
            item.tags.isNotEmpty ? item.tags : item.genres,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.muted, fontSize: 12),
          ),
        if (item.total > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: LinearProgressIndicator(
              value: (item.progress / item.total).clamp(0, 1),
              minHeight: 2,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );
    final info = Row(
      spacing: row ? 10 : 4,
      children: [
        if (row)
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(width: 49, height: 66, child: cover),
          ),
        Expanded(child: details),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (item.score != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: prefs
                      .score(context, item.score!)
                      .withValues(alpha: .13),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  item.score!.toStringAsFixed(1),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: prefs.score(context, item.score!),
                  ),
                ),
              ),
            if (item.calculated != null)
              Tooltip(
                message: t('По критериям', 'Weighted rating'),
                child: Text(
                  'Σ ${item.calculated!.toStringAsFixed(1)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: prefs.score(context, item.calculated!),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(
          width: 28,
          child: PopupMenuButton<int>(
            tooltip: t('Действия', 'Actions'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 125),
            icon: const Icon(Icons.more_vert, size: 18),
            onSelected: (v) => v == 0 ? edit(item) : remove(item),
            itemBuilder: (_) => [
              PopupMenuItem(value: 0, child: Text(t('Изменить', 'Edit'))),
              PopupMenuItem(value: 1, child: Text(t('Удалить', 'Delete'))),
            ],
          ),
        ),
      ],
    );
    final caption = Padding(
      padding: const EdgeInsets.only(left: 12, right: 8),
      child: info,
    );
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => edit(item),
        child: row
            ? SizedBox(height: 96, child: caption)
            : Column(
                children: [
                  Expanded(child: SizedBox.expand(child: cover)),
                  SizedBox(height: 94, child: caption),
                ],
              ),
      ),
    );
  }

  Widget library(bool narrow, bool rowOnly) {
    final t = context.tr;
    final shown = filters.apply(items, category, search.text);
    final row = prefs.list || rowOnly;
    final choices = [
      t('Недавно изменённые', 'Recently updated'),
      t('Оценка ↓', 'Rating ↓'),
      t('Оценка ↑', 'Rating ↑'),
      t('Название', 'Title'),
      t('Год ↓', 'Year ↓'),
    ];
    final active = [
      if (filters.favorite) t('Избранное', 'Favourites'),
      if (filters.status >= 0) context.states[filters.status],
      ...filters.tags,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: TextField(
                controller: search,
                focusNode: searchFocus,
                onChanged: (_) {
                  resetScroll();
                  setState(() {});
                },
                decoration: InputDecoration(
                  hintText: t('Поиск по библиотеке', 'Search library'),
                  prefixIcon: const Icon(Icons.search, size: 19),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            resetScroll();
                            setState(search.clear);
                          },
                          icon: const Icon(Icons.close),
                        ),
                ),
              ),
            ),
            if (narrow)
              IconButton.filled(
                onPressed: () => edit(),
                tooltip: t('Добавить', 'Add'),
                icon: const Icon(Icons.add),
              )
            else
              FilledButton(
                onPressed: () => edit(),
                child: Text(t('+  Добавить', '+  Add entry')),
              ),
          ],
        ),
        const SizedBox(height: 10),
        categoriesBar(narrow),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            TextButton.icon(
              onPressed: filterDialog,
              icon: const Icon(Icons.tune, size: 17),
              label: Text(
                '${t("Фильтры", "Filters")}${filters.active ? " (${active.length})" : ""}',
              ),
            ),
            PopupMenuButton<int>(
              tooltip: t('Сортировка', 'Sort'),
              initialValue: filters.sort,
              onSelected: (v) {
                resetScroll();
                setState(() => filters.sort = v);
              },
              itemBuilder: (_) => [
                for (int i = 0; i < choices.length; i++)
                  PopupMenuItem(value: i, child: Text(choices[i])),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.sort, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      narrow && filters.sort == 0
                          ? t('Недавние', 'Recent')
                          : choices[filters.sort],
                      style: TextStyle(color: context.muted),
                    ),
                    const Icon(Icons.arrow_drop_down, size: 18),
                  ],
                ),
              ),
            ),
            if (!rowOnly)
              IconButton(
                tooltip: row ? t('Обложки', 'Covers') : t('Список', 'List'),
                onPressed: () => prefs.set('view', row ? 'grid' : 'list'),
                icon: Icon(row ? Icons.grid_view : Icons.view_list_outlined),
              ),
            if (items.isNotEmpty)
              if (narrow)
                IconButton(
                  onPressed: batchFill,
                  tooltip: t('Автозаполнение', 'Autofill'),
                  icon: const Icon(Icons.auto_fix_high_outlined),
                )
              else
                TextButton.icon(
                  onPressed: batchFill,
                  icon: const Icon(Icons.auto_fix_high_outlined, size: 17),
                  label: Text(t('Автозаполнение', 'Autofill')),
                ),
            if (active.isNotEmpty)
              TextButton(
                onPressed: () {
                  resetScroll();
                  setState(filters.clear);
                },
                child: Text(t('Сбросить', 'Reset')),
              ),
          ],
        ),
        if (active.isNotEmpty)
          Text(
            active.join('  /  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.accent),
          ),
        const Divider(height: 16),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            shown.length == items.length
                ? t('Записей: ${items.length}', 'Entries: ${items.length}')
                : t(
                    'Показано: ${shown.length} из ${items.length}',
                    'Showing ${shown.length} of ${items.length}',
                  ),
            style: TextStyle(color: context.muted, fontSize: 12),
          ),
        ),
        Expanded(
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              if (shown.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Icon(
                            filters.active || search.text.isNotEmpty
                                ? Icons.search_off
                                : Icons.collections_bookmark_outlined,
                            color: context.accent,
                            size: 36,
                          ),
                        ),
                        Text(
                          filters.active || search.text.isNotEmpty
                              ? t('Нет совпадений', 'No matches')
                              : t('Здесь пока пусто', 'Nothing here yet'),
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 18),
                        if (!filters.active && search.text.isEmpty)
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            alignment: WrapAlignment.center,
                            children: [
                              FilledButton(
                                onPressed: () => navigate(1),
                                child: Text(
                                  t('Найти в обзоре', 'Browse catalogue'),
                                ),
                              ),
                              OutlinedButton(
                                onPressed: () => edit(),
                                child: Text(t('Первая запись', 'First entry')),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                )
              else if (row)
                SliverList.separated(
                  itemCount: shown.length,
                  itemBuilder: (_, i) => card(shown[i], true),
                  separatorBuilder: (_, i) => const SizedBox(height: 8),
                )
              else
                SliverLayoutBuilder(
                  builder: (_, constraints) {
                    final width = constraints.crossAxisExtent;
                    final columns = ((width + 16) / 210).floor().clamp(2, 8);
                    final tileWidth = (width - (columns - 1) * 16) / columns;
                    return SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisExtent: tileWidth * 1.5 + 94,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                      ),
                      itemCount: shown.length,
                      itemBuilder: (_, i) => card(shown[i], false),
                    );
                  },
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final sidebar = size.width >= 940;
    final narrow = size.width < 700 || size.height < 500;
    final content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: switch (page) {
            0 => 1320,
            1 => 940,
            _ => 760,
          },
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            narrow ? 12 : 28,
            narrow ? 10 : 24,
            narrow ? 12 : 28,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pageHeading(narrow),
              Expanded(
                child: switch (page) {
                  1 => Catalog(items, edit),
                  2 => stats(),
                  3 => Settings(
                    prefs,
                    snapshots,
                    copying ? null : () => backup(manual: true),
                    failed,
                  ),
                  _ => library(narrow, size.width < 500),
                },
              ),
            ],
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        if (page == 0) ...{
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
            searchFocus.requestFocus();
            search.selection = TextSelection(
              baseOffset: 0,
              extentOffset: search.text.length,
            );
          },
          const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
              edit(),
          const SingleActivator(LogicalKeyboardKey.keyL, control: true):
              filterDialog,
        },
        for (int i = 0; i < 4; i++)
          SingleActivator(
            [
              LogicalKeyboardKey.digit1,
              LogicalKeyboardKey.digit2,
              LogicalKeyboardKey.digit3,
              LogicalKeyboardKey.digit4,
            ][i],
            control: true,
          ): () =>
              navigate(i, category),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: sidebar
                ? Row(
                    children: [
                      navigation(sidebar: true, narrow: false),
                      Expanded(child: content),
                    ],
                  )
                : Column(
                    children: [
                      navigation(sidebar: false, narrow: narrow),
                      const Divider(height: 1),
                      Expanded(child: content),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class UndoNotice extends StatefulWidget {
  final int seconds;
  final VoidCallback close, undo;
  const UndoNotice({
    required this.seconds,
    required this.close,
    required this.undo,
    super.key,
  });
  @override
  State<UndoNotice> createState() => _UndoNoticeState();
}

class _UndoNoticeState extends State<UndoNotice> {
  late int remaining = widget.seconds;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (timer.tick >= widget.seconds) {
        timer.cancel();
        widget.close();
      } else {
        setState(() => remaining = widget.seconds - timer.tick);
      }
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(context.tr('Запись удалена', 'Entry deleted'))),
      Text(
        '$remaining ${context.tr("с", "s")}',
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
      TextButton(
        onPressed: () {
          widget.close();
          widget.undo();
        },
        style: TextButton.styleFrom(
          foregroundColor: DefaultTextStyle.of(context).style.color,
        ),
        child: Text(context.tr('Вернуть', 'Undo')),
      ),
    ],
  );
}
