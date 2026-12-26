import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:sqlite3/sqlite3.dart' show sqlite3;

import 'editor.dart';
import 'entry_details.dart';
import 'dashboard.dart';
import 'collection_store.dart';
import 'collections_page.dart';
import 'cover_cache.dart';
import 'statistics.dart';
import 'appearance.dart';
import 'rankings_page.dart';
import 'rankings_store.dart';
import 'preferences.dart';
import 'catalog.dart';
import 'batch.dart';
import 'library.dart';
import 'library_card.dart';
import 'library_data_actions.dart';
import 'library_filters.dart';
import 'library_management.dart';
import 'library_tools.dart';
import 'recommendations.dart';

export 'library_filters.dart' show Filters;

enum _LibraryTool { filters, smart, duplicates, trash, recommend }

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache
    ..maximumSize = 128
    ..maximumSizeBytes = 48 * 1024 * 1024;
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

ThemeData design(
  Brightness brightness, {
  Color? accent,
  VisualPalette palette = VisualPalette.classic,
}) {
  final dark = brightness == Brightness.dark;
  final defaultAccent = palette.accent(dark);
  Color surface(int night, int day) => Color.alphaBlend(
    defaultAccent.withValues(
      alpha: palette == VisualPalette.classic
          ? 0
          : dark
          ? .075
          : .06,
    ),
    Color(dark ? night : day),
  );
  final base = surface(0xff121416, 0xfff8f6f0);
  final ink = Color(dark ? 0xfff3efe7 : 0xff252521);
  final seeded = ColorScheme.fromSeed(
    seedColor: accent ?? defaultAccent,
    brightness: brightness,
  );
  final signal = accent == null ? defaultAccent : seeded.primary;
  const panelShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
  );
  final scheme = seeded.copyWith(
    surface: base,
    onSurface: ink,
    primary: signal,
    onPrimary: accent == null
        ? Color(dark ? 0xff17191c : 0xffffffff)
        : seeded.onPrimary,
    onSurfaceVariant: Color(dark ? 0xffb4b6b5 : 0xff62635e),
    surfaceContainerLow: surface(0xff202325, 0xfffdfbf6),
    surfaceContainer: surface(0xff25282a, 0xfff0ede6),
    surfaceContainerHighest: surface(0xff2e3234, 0xffeae7df),
    outlineVariant: Color(dark ? 0xff3d4143 : 0xffd6d2c8),
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: controlRadius,
    borderSide: BorderSide(color: scheme.outlineVariant),
  );
  final overlay = controlOverlay(signal, scheme.onSurface);
  final controls = ButtonStyle(
    shape: const WidgetStatePropertyAll(controlShape),
    overlayColor: overlay,
    animationDuration: const Duration(milliseconds: 115),
  );
  final outline = WidgetStateProperty.resolveWith<BorderSide?>((states) {
    if (states.contains(WidgetState.disabled)) return null;
    return BorderSide(
      color: states.contains(WidgetState.hovered)
          ? Color.alphaBlend(
              signal.withValues(alpha: .40),
              scheme.outlineVariant,
            )
          : scheme.outlineVariant,
    );
  });
  return ThemeData(
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: base,
    fontFamily: 'Segoe UI',
    fontFamilyFallback: const ['Segoe UI'],
    hoverColor: scheme.onSurface.withValues(alpha: .085),
    focusColor: scheme.primary.withValues(alpha: .13),
    splashFactory: NoSplash.splashFactory,
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 650),
      showDuration: const Duration(milliseconds: 1800),
      preferBelow: false,
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: controlRadius,
      ),
      textStyle: TextStyle(color: scheme.onInverseSurface, fontSize: 12),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.windows: ScoratePageTransitions()},
    ),
    dialogTheme: DialogThemeData(
      shape: panelShape,
      backgroundColor: scheme.surfaceContainerLow,
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: controlShape,
      color: scheme.surfaceContainerLow,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: controls.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
        overlayColor: controlOverlay(scheme.onPrimary, scheme.onPrimary),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: controls),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: controls.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
        side: outline,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: controls.copyWith(iconSize: const WidgetStatePropertyAll(19)),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      activeTrackColor: signal,
      inactiveTrackColor: scheme.outlineVariant,
      thumbColor: signal,
      overlayColor: signal.withValues(alpha: .15),
      trackShape: const RoundedRectSliderTrackShape(),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 13),
      tickMarkShape: SliderTickMarkShape.noTickMark,
    ),
    switchTheme: SwitchThemeData(
      overlayColor: overlay,
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.onPrimary
            : scheme.onSurfaceVariant,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? signal
            : scheme.surfaceContainerHighest,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.transparent
            : scheme.outlineVariant,
      ),
      trackOutlineWidth: const WidgetStatePropertyAll(1),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: controls.copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? scheme.surfaceContainerHighest
              : null,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? scheme.primary
              : null,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
      ),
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
  late final focus = FocusManager.instance;
  late final previousFocusStrategy = focus.highlightStrategy;
  @override
  void initState() {
    super.initState();
    final previous = previousFocusStrategy;
    if (previous != FocusHighlightStrategy.alwaysTraditional) {
      focus.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    }
    HardwareKeyboard.instance.addHandler(showKeyboardFocus);
  }

  bool showKeyboardFocus(KeyEvent event) {
    if (event is KeyDownEvent) {
      focus.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(showKeyboardFocus);
    focus.highlightStrategy = previousFocusStrategy;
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
      theme: design(
        Brightness.light,
        accent: prefs.accent,
        palette: prefs.palette,
      ),
      darkTheme: design(
        Brightness.dark,
        accent: prefs.accent,
        palette: prefs.palette,
      ),
      themeMode: ThemeMode.values.byName(prefs.mode),
      scrollBehavior: const ScorateScrollBehavior(),
      builder: (_, child) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) =>
            focus.highlightStrategy = FocusHighlightStrategy.alwaysTouch,
        child: child,
      ),
      home: Home(widget.library, widget.folder, prefs),
    ),
  );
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
  static const dashboardPage = 4;
  static const collectionsPage = 5;
  static const rankingsPage = 6;
  late final db = widget.library;
  late final collections = CollectionStore(db.db);
  late final rankings = RankingsStore(db.db);
  late final snapshots = Snapshots(widget.folder);
  late List<Entry> items = db.all();
  late int dataVersion;
  late final covers = CoverCache(db.cover);
  Map<String, int>? recentRatings;
  ({List<Entry> source, FilterPreset filter, List<Entry> entries})? libraryView;
  final filters = Filters();
  final selectedIds = <String>{};
  bool editingLibrary = false;
  late int page = prefs.startOnDashboard ? dashboardPage : 0;
  int category = -1;
  final search = TextEditingController();
  final searchFocus = FocusNode();
  final scroll = ScrollController();
  Preferences get prefs => widget.prefs;
  Timer? timer;
  bool copying = false, failed = false;
  @override
  void initState() {
    super.initState();
    dataVersion = db.dataVersion;
    if (File('${widget.folder.path}/library.sqlite').existsSync()) {
      timer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => maintainLibrary(),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) maintainLibrary();
      });
    }
  }

  Future<void> maintainLibrary() async {
    await backup();
    if (!mounted || prefs.trashDays == 0) return;
    try {
      purgeTrash(
        db,
        rankings,
        DateTime.now().subtract(Duration(days: prefs.trashDays)),
      );
    } catch (_) {
      // A locked database can be retried on the next maintenance pass.
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    searchFocus.dispose();
    search.dispose();
    scroll.dispose();
    covers.clear();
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
      if (value != 0) {
        editingLibrary = false;
        selectedIds.clear();
      }
      if (value == 0) {
        category = type;
        search.clear();
      }
    });
  }

  void reload() {
    final currentVersion = db.dataVersion;
    if (currentVersion != dataVersion) covers.clear();
    dataVersion = currentVersion;
    setState(() {
      items = db.all();
      libraryView = null;
      recentRatings = null;
      if (selectedIds.isNotEmpty) {
        selectedIds.retainAll(items.map((e) => e.id).toSet());
      }
    });
  }

  void reloadEntry(String id, {bool ratingChanged = false}) {
    if (db.dataVersion != dataVersion) {
      reload();
      return;
    }
    final fresh = db.find(id);
    setState(() {
      final next = items.where((entry) => entry.id != id).toList();
      if (fresh == null) {
        selectedIds.remove(id);
      } else {
        final index = next.indexWhere(
          (entry) =>
              entry.updated < fresh.updated ||
              (entry.updated == fresh.updated &&
                  entry.id.compareTo(fresh.id) > 0),
        );
        next.insert(index == -1 ? next.length : index, fresh);
      }
      items = next;
      libraryView = null;
      if (ratingChanged || fresh == null) recentRatings = null;
    });
  }

  List<Entry> visibleEntries() {
    final current = filters.snapshot(category, search.text);
    final previous = libraryView;
    if (previous != null &&
        identical(previous.source, items) &&
        previous.filter.sameAs(current)) {
      return previous.entries;
    }
    final entries = current.apply(items, alreadyRecent: true);
    libraryView = (source: items, filter: current, entries: entries);
    return entries;
  }

  void openContinuing() {
    resetScroll();
    setState(() {
      page = 0;
      category = -1;
      search.clear();
      filters
        ..clear()
        ..sort = 0
        ..status = Filters.continuing;
    });
  }

  Future<void> edit([Entry? entry, Hit? hit]) async {
    final fromDashboard = page == dashboardPage;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Editor(
        entry ??
            Entry(
              title: '',
              category: fromDashboard || category < 0 ? 0 : category,
              status: fromDashboard || filters.status < 0 ? 0 : filters.status,
              favorite: !fromDashboard && filters.favorite,
              tags: fromDashboard ? '' : filters.tags.join(', '),
            ),
        db,
        prefs,
        hit: hit,
        mixed: entry == null && (fromDashboard || category < 0),
        onDelete: entry == null
            ? null
            : () {
                final current = db.find(entry.id);
                return current == null ? Future.value(true) : remove([current]);
              },
      ),
    );
    if (result == true && mounted) {
      if (entry == null) {
        reload();
      } else {
        covers.invalidate(entry.id);
        reloadEntry(entry.id, ratingChanged: true);
      }
      if (entry == null && !fromDashboard) {
        filters.clear();
        navigate(0, category);
      }
      if (page == 1) {
        notify(context.tr('Сохранено в библиотеке', 'Saved to library'));
      }
    }
  }

  Future<void> showEntry(Entry item) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => EntryDetails(
        id: item.id,
        library: db,
        prefs: prefs,
        onEdit: edit,
        related: (entry) => similarEntries(entry, items),
        onOpenRelated: showEntry,
      ),
    ),
  );

  Future<void> recommend() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => RecommendationsPage(() => items, showEntry),
    ),
  );

  void rate(Entry item, double? score) {
    final t = context.tr;
    try {
      final saved = db.setScore(item.id, item.score, score);
      reloadEntry(item.id, ratingChanged: true);
      if (!saved) {
        notify(
          t(
            'Оценка уже изменилась. Откройте её снова.',
            'The rating changed. Open it again.',
          ),
        );
      }
    } catch (_) {
      notify(t('Не удалось сохранить оценку', 'Could not save rating'));
    }
  }

  Future<bool> remove(List<Entry> entries) async {
    final t = context.tr;
    final single = entries.length == 1;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          single
              ? t('Удалить запись?', 'Delete entry?')
              : t('Удалить выбранные записи?', 'Delete selected entries?'),
        ),
        content: Text(
          single
              ? entries.single.title
              : t(
                  'Будет удалено: ${entries.length}',
                  'Entries to delete: ${entries.length}',
                ),
        ),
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
    if (yes != true || !mounted) return false;
    final Map<String, int> removed;
    try {
      removed = db.deleteEntries(entries.map((entry) => entry.id));
    } catch (_) {
      notify(t('Не удалось удалить записи', 'Could not delete entries'));
      return false;
    }
    reload();
    if (removed.isEmpty) return true;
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
          message: removed.length == 1
              ? t('Запись удалена', 'Entry deleted')
              : t(
                  'Удалено записей: ${removed.length}',
                  'Entries deleted: ${removed.length}',
                ),
          close: messenger.removeCurrentSnackBar,
          undo: () {
            try {
              db.restoreEntries(removed);
              reload();
            } catch (_) {
              notify(
                t('Не удалось вернуть записи', 'Could not restore entries'),
              );
            }
          },
        ),
      ),
    );
    return true;
  }

  Future<void> batchFill() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          BatchDialog(db, snapshots, initialIds: selectedIds.toSet()),
    );
    if (mounted) {
      covers.clear();
      reload();
    }
  }

  Future<void> collectSelected() async {
    final ids = items
        .where((entry) => selectedIds.contains(entry.id))
        .map((entry) => entry.id)
        .toList();
    final groups = collections
        .all()
        .where((group) => group.rule == null)
        .toList();
    final t = context.tr;
    final choice = groups.isEmpty
        ? 0
        : await showDialog<int>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(t('Добавить в подборку', 'Add to collection')),
              children: [
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, 0),
                  child: Text(t('Создать подборку', 'New collection')),
                ),
                for (final group in groups)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, group.id),
                    child: Text(group.name),
                  ),
              ],
            ),
          );
    if (!mounted || choice == null) return;
    final target = choice == 0
        ? await editCollection(context, collections)
        : choice;
    if (!mounted || target == null) return;
    try {
      collections.addMembers(target, ids);
      notify(t('Записи добавлены в подборку', 'Entries added to collection'));
    } catch (_) {
      notify(
        t(
          'Не удалось добавить записи в подборку',
          'Could not add entries to collection',
        ),
      );
    }
  }

  Future<void> changeSelected() async {
    final ids = selectedIds.toSet();
    final change = await editSelected(context, ids.length);
    if (!mounted || change == null) return;
    try {
      db.updateSelected(
        ids,
        status: change.status,
        favorite: change.favorite,
        addTags: change.add,
        removeTags: change.remove,
      );
      reload();
    } catch (_) {
      notify(
        context.tr('Не удалось изменить записи', 'Could not edit entries'),
      );
    }
  }

  Future<void> useLibraryTool(_LibraryTool tool) async {
    final t = context.tr;
    final current = filters.snapshot(category, search.text);
    switch (tool) {
      case _LibraryTool.filters:
        final chosen = await manageSavedFilters(context, prefs, current);
        if (!mounted || chosen == null) return;
        resetScroll();
        setState(() {
          category = chosen.category;
          search.text = chosen.query;
          filters.load(chosen);
        });
      case _LibraryTool.smart:
        final groups = collections.all().where((group) => group.rule != null);
        final choice = await showDialog<int>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(
              t('Сохранить текущие условия', 'Save the current conditions'),
            ),
            children: [
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, 0),
                child: Text(
                  t(
                    'Создать автоматическую подборку',
                    'Create smart collection',
                  ),
                ),
              ),
              for (final group in groups)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, group.id),
                  child: Text(
                    t(
                      'Заменить условия: ${group.name}',
                      'Replace conditions: ${group.name}',
                    ),
                  ),
                ),
            ],
          ),
        );
        if (!mounted || choice == null) return;
        try {
          if (choice == 0) {
            final name = await askLibraryName(
              context,
              t('Автоматическая подборка', 'Smart collection'),
            );
            if (!mounted || name == null) return;
            collections.saveRule(name, current);
          } else {
            collections.updateRule(choice, current);
          }
          navigate(collectionsPage);
        } catch (_) {
          notify(
            t('Не удалось сохранить подборку', 'Could not save collection'),
          );
        }
      case _LibraryTool.duplicates:
        final pair = await chooseDuplicates(context, duplicateGroups(items));
        if (!mounted || pair == null) return;
        try {
          await snapshots.run(manual: true);
          if (!mounted) return;
          final (kept, removed) = pair;
          final merged = mergeEntries(db, rankings, kept, removed);
          covers.invalidate(kept.id);
          reload();
          notify(
            merged
                ? t('Записи объединены', 'Entries merged')
                : t(
                    'Записи изменились. Повторите поиск.',
                    'Entries changed. Search again.',
                  ),
          );
        } catch (_) {
          if (mounted) {
            notify(
              t('Не удалось объединить записи', 'Could not merge entries'),
            );
          }
        }
      case _LibraryTool.trash:
        await showTrash(context, db, reload, retentionDays: prefs.trashDays);
      case _LibraryTool.recommend:
        await recommend();
    }
  }

  String statusLabel(int status) => switch (status) {
    -1 => context.tr('Все статусы', 'All statuses'),
    Filters.continuing => context.tr(
      'В процессе или повторно',
      'In progress or revisiting',
    ),
    _ => context.states[status],
  };

  void filterDialog() {
    final t = context.tr;
    final tags = {...items.expand((e) => e.tagSet), ...filters.tags}.toList()
      ..sort();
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
                  borderRadius: controlRadius,
                  isExpanded: true,
                  value: status,
                  items: [
                    for (final i in [
                      -1,
                      Filters.continuing,
                      ...List.generate(statuses.length, (i) => i),
                    ])
                      DropdownMenuItem(value: i, child: Text(statusLabel(i))),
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

  Widget navigation(bool narrow) {
    final t = context.tr;
    final labels = [
      t('Библиотека', 'Library'),
      t('Каталог', 'Catalogue'),
      t('Статистика', 'Statistics'),
      t('Настройки', 'Settings'),
      t('Главная', 'Home'),
      t('Коллекции', 'Collections'),
      t('Топы', 'Rankings'),
    ];
    const icons = [
      Icons.collections_bookmark_outlined,
      Icons.explore_outlined,
      Icons.bar_chart_outlined,
      Icons.settings_outlined,
      Icons.home_outlined,
      Icons.folder_copy_outlined,
      Icons.leaderboard_outlined,
    ];
    final scheme = Theme.of(context).colorScheme;
    Widget destination(int i) {
      final selected = page == i;
      final color = selected ? scheme.primary : scheme.onSurfaceVariant;
      return Semantics(
        key: ValueKey('navigation-$i'),
        selected: selected,
        child: TooltipVisibility(
          visible: narrow,
          child: Tooltip(
            message: labels[i],
            excludeFromSemantics: !narrow,
            child: TextButton(
              onPressed: () => navigate(i, category),
              style: ButtonStyle(
                minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: narrow ? 10 : 16),
                ),
                foregroundColor: enabledColour(color),
                backgroundColor: selected
                    ? WidgetStatePropertyAll(
                        scheme.primary.withValues(alpha: .09),
                      )
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (narrow) Icon(icons[i], size: 19),
                  if (!narrow)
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
        ),
      );
    }

    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final i in [
                dashboardPage,
                0,
                collectionsPage,
                1,
                rankingsPage,
                2,
                3,
              ])
                Flexible(
                  child: AnimatedContainer(
                    duration: motion(context, 180),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 2,
                          color: page == i
                              ? scheme.primary
                              : Colors.transparent,
                        ),
                      ),
                    ),
                    child: destination(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget pageHeading(bool narrow) {
    final t = context.tr;
    final (title, subtitle) = switch (page) {
      1 => (
        t('Каталог', 'Catalogue'),
        t(
          'Найдите произведение и добавьте его в библиотеку.',
          'Find something new and add it to your library.',
        ),
      ),
      2 => (
        t('Статистика библиотеки', 'Library statistics'),
        t('Ваши оценки и статусы записей.', 'Your ratings and entry statuses.'),
      ),
      collectionsPage => (
        t('Коллекции и франшизы', 'Collections and franchises'),
        t(
          'Собирай связанные произведения и выбирай их порядок.',
          'Group related entries and choose their order.',
        ),
      ),
      rankingsPage => (
        t('Тир-листы и дуэли', 'Tier lists and duels'),
        t(
          'Расставь произведения по рангам или сравни их попарно.',
          'Arrange entries into tiers or compare them head to head.',
        ),
      ),
      _ => (
        t('Параметры приложения', 'App preferences'),
        t(
          'Оформление, язык и резервные копии.',
          'Appearance, language and backups.',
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
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: narrow ? 8 : 13),
          ),
          backgroundColor: active
              ? enabledColour(context.accent.withValues(alpha: .10))
              : null,
          foregroundColor: enabledColour(
            active ? context.accent : context.muted,
          ),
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
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        for (final i in primary) tab(i),
        ControlMenu<int>(
          tooltip: t('Все категории', 'All categories'),
          selected: category,
          label: primary.contains(category)
              ? t('Ещё', 'More')
              : context.types[category],
          active: !primary.contains(category),
          onSelected: choose,
          options: [
            for (var i = 0; i < categories.length; i++)
              if (!primary.contains(i)) (i, context.types[i]),
          ],
        ),
      ],
    );
  }

  Widget card(Entry item, {required bool row, required double width}) =>
      LibraryCard(
        key: ValueKey(item.id),
        item: item,
        image: covers.read(item.id),
        coverPixels: (width * MediaQuery.devicePixelRatioOf(context))
            .round()
            .clamp(48, 640),
        prefs: prefs,
        row: row,
        selected: editingLibrary && selectedIds.contains(item.id),
        onSelected: editingLibrary
            ? (selected) => setState(() {
                if (selected) {
                  selectedIds.add(item.id);
                } else {
                  selectedIds.remove(item.id);
                }
              })
            : null,
        onOpen: () => showEntry(item),
        onRate: editingLibrary ? (score) => rate(item, score) : null,
        onEdit: () => edit(item),
        onToggleFavorite: () {
          db.toggleFavorite(item.id);
          reloadEntry(item.id);
        },
      );

  void zoomCards(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        !HardwareKeyboard.instance.isControlPressed ||
        event.scrollDelta.dy == 0) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final step = event.scrollDelta.dy < 0 ? 1 : -1;
      final index = (prefs.cardSize.index + step).clamp(
        0,
        CardSize.values.length - 1,
      );
      prefs.set('cardSize', CardSize.values[index].name);
    });
  }

  Widget library(bool narrow, bool rowOnly) {
    final t = context.tr;
    final shown = visibleEntries();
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
      if (filters.status != -1) statusLabel(filters.status),
      ...filters.tags,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Row(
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
          ),
        ),
        const SizedBox(height: 10),
        categoriesBar(narrow),
        Wrap(
          alignment: WrapAlignment.center,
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
            ControlMenu<_LibraryTool>(
              tooltip: t('Инструменты библиотеки', 'Library tools'),
              onSelected: useLibraryTool,
              options: [
                (
                  _LibraryTool.filters,
                  t('Сохранённые фильтры', 'Saved filters'),
                ),
                (
                  _LibraryTool.smart,
                  t('Автоматические подборки', 'Smart collections'),
                ),
                (
                  _LibraryTool.duplicates,
                  t('Найти дубликаты', 'Find duplicates'),
                ),
                (_LibraryTool.trash, t('Корзина', 'Trash')),
                (
                  _LibraryTool.recommend,
                  t('Что выбрать сегодня?', 'What to pick today?'),
                ),
              ],
            ),
            ControlMenu<int>(
              tooltip: t('Сортировка', 'Sort'),
              selected: filters.sort,
              icon: Icons.sort,
              label: narrow && filters.sort == 0
                  ? t('Недавние', 'Recent')
                  : choices[filters.sort],
              onSelected: (v) {
                resetScroll();
                setState(() => filters.sort = v);
              },
              options: [
                for (int i = 0; i < choices.length; i++) (i, choices[i]),
              ],
            ),
            if (!rowOnly)
              IconButton(
                tooltip: row ? t('Обложки', 'Covers') : t('Список', 'List'),
                onPressed: () => prefs.set('view', row ? 'grid' : 'list'),
                icon: Icon(row ? Icons.grid_view : Icons.view_list_outlined),
              ),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(t('Просмотр', 'Browse')),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(t('Редактирование', 'Editing')),
                ),
              ],
              selected: {editingLibrary},
              onSelectionChanged: (mode) => setState(() {
                editingLibrary = mode.single;
                if (!editingLibrary) selectedIds.clear();
              }),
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
            textAlign: TextAlign.center,
            style: TextStyle(color: context.accent),
          ),
        AnimatedSize(
          duration: motion(context, 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: editingLibrary ? selectionBar(shown) : const SizedBox.shrink(),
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
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomScrollView(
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
                                      t('Найти в каталоге', 'Browse catalogue'),
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => edit(),
                                    child: Text(
                                      t('Первая запись', 'First entry'),
                                    ),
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
                      itemBuilder: (_, i) =>
                          card(shown[i], row: true, width: 48),
                      separatorBuilder: (_, i) =>
                          SizedBox(height: prefs.cardSpacing.toDouble()),
                    )
                  else
                    SliverLayoutBuilder(
                      builder: (_, constraints) {
                        final width = constraints.crossAxisExtent;
                        final gap = prefs.cardSpacing.toDouble();
                        final columns =
                            ((width + gap) / (prefs.cardSize.width + gap))
                                .round()
                                .clamp(2, 8);
                        final tileWidth =
                            (width - (columns - 1) * gap) / columns;
                        final posterHeight = (tileWidth * 1.5).clamp(
                          0.0,
                          380.0,
                        );
                        return SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                mainAxisExtent:
                                    posterHeight + LibraryCard.captionHeight,
                                crossAxisSpacing: gap,
                                mainAxisSpacing: gap,
                              ),
                          itemCount: shown.length,
                          itemBuilder: (_, i) =>
                              card(shown[i], row: false, width: tileWidth),
                        );
                      },
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),
                ],
              ),
              // Observe wheel events before the scroll view without blocking taps.
              if (!row)
                Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerSignal: zoomCards,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget selectionBar(List<Entry> shown) {
    final t = context.tr;
    final hidden =
        selectedIds.length -
        shown.where((entry) => selectedIds.contains(entry.id)).length;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        Text(
          [
            t(
              'Выбрано: ${selectedIds.length}',
              'Selected: ${selectedIds.length}',
            ),
            if (hidden > 0)
              t('из них скрыто: $hidden', 'hidden by filters: $hidden'),
          ].join(' · '),
        ),
        TextButton(
          onPressed: selectedIds.length == items.length
              ? null
              : () => setState(
                  () => selectedIds.addAll(items.map((entry) => entry.id)),
                ),
          child: Text(t('Выбрать все', 'Select all')),
        ),
        if (shown.isNotEmpty && shown.length != items.length)
          TextButton(
            onPressed: shown.every((entry) => selectedIds.contains(entry.id))
                ? null
                : () => setState(
                    () => selectedIds.addAll(shown.map((entry) => entry.id)),
                  ),
            child: Text(t('Выбрать показанные', 'Select visible')),
          ),
        TextButton(
          onPressed: selectedIds.isEmpty
              ? null
              : () => setState(selectedIds.clear),
          child: Text(t('Снять выделение', 'Clear selection')),
        ),
        TextButton.icon(
          onPressed: selectedIds.isEmpty ? null : batchFill,
          icon: const Icon(Icons.auto_fix_high_outlined, size: 17),
          label: Text(t('Автозаполнение', 'Autofill')),
        ),
        TextButton.icon(
          onPressed: selectedIds.isEmpty ? null : collectSelected,
          icon: const Icon(Icons.playlist_add, size: 17),
          label: Text(t('В подборку', 'Add to collection')),
        ),
        TextButton.icon(
          onPressed: selectedIds.isEmpty ? null : changeSelected,
          icon: const Icon(Icons.edit_note, size: 17),
          label: Text(t('Изменить выбранные', 'Edit selected')),
        ),
        TextButton.icon(
          onPressed: selectedIds.isEmpty
              ? null
              : () => remove(
                  items
                      .where((entry) => selectedIds.contains(entry.id))
                      .toList(),
                ),
          style: ButtonStyle(
            foregroundColor: enabledColour(Theme.of(context).colorScheme.error),
          ),
          icon: const Icon(Icons.delete_outline, size: 17),
          label: Text(t('Удалить выбранные', 'Delete selected')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width < 700 || size.height < 500;
    final content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: switch (page) {
            0 || dashboardPage => 1320,
            1 || collectionsPage || rankingsPage => 940,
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
              if (page != 0 && page != dashboardPage) pageHeading(narrow),
              Expanded(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(page),
                  tween: Tween(begin: 0, end: 1),
                  duration: motion(context, 145),
                  curve: Curves.easeOutCubic,
                  builder: (_, progress, child) => Opacity(
                    opacity: .72 + progress * .28,
                    child: Transform.translate(
                      offset: Offset(0, (1 - progress) * 3),
                      child: child,
                    ),
                  ),
                  child: switch (page) {
                    1 => Catalog(items, edit),
                    2 => StatisticsPage(db, items, prefs),
                    3 => Settings(
                      prefs,
                      snapshots,
                      copying ? null : () => backup(manual: true),
                      failed,
                      dataActions: LibraryDataActions(widget.folder, () {
                        prefs.reload();
                        covers.clear();
                        filters.clear();
                        selectedIds.clear();
                        reload();
                      }),
                    ),
                    dashboardPage => Dashboard(
                      items: items,
                      ratingDates: recentRatings ??= db.ratingDates(),
                      prefs: prefs,
                      cover: covers.read,
                      onOpen: showEntry,
                      onDiscover: () => navigate(1),
                      onContinue: openContinuing,
                      onRecommend: recommend,
                    ),
                    collectionsPage => CollectionsPage(
                      collections,
                      items,
                      showEntry,
                    ),
                    rankingsPage => RankingsPage(
                      rankings,
                      items,
                      covers.read,
                      prefs,
                      showEntry,
                    ),
                    _ => library(narrow, size.width < 500),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        if (page == 0 || page == dashboardPage)
          const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
              edit(),
        if (page == 0) ...{
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
            searchFocus.requestFocus();
            search.selection = TextSelection(
              baseOffset: 0,
              extentOffset: search.text.length,
            );
          },
          const SingleActivator(LogicalKeyboardKey.keyL, control: true):
              filterDialog,
        },
        for (int i = 0; i <= rankingsPage; i++)
          SingleActivator(
            [
              LogicalKeyboardKey.digit1,
              LogicalKeyboardKey.digit2,
              LogicalKeyboardKey.digit3,
              LogicalKeyboardKey.digit4,
              LogicalKeyboardKey.digit5,
              LogicalKeyboardKey.digit6,
              LogicalKeyboardKey.digit7,
            ][i],
            control: true,
          ): () =>
              navigate(i, category),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                navigation(size.width < 720),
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
  final String message;
  final VoidCallback close, undo;
  const UndoNotice({
    required this.seconds,
    required this.message,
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
      Expanded(child: Text(widget.message)),
      Text(
        '$remaining ${context.tr("с", "s")}',
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
      TextButton(
        onPressed: () {
          widget.close();
          widget.undo();
        },
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(
            DefaultTextStyle.of(context).style.color,
          ),
        ),
        child: Text(context.tr('Вернуть', 'Undo')),
      ),
    ],
  );
}
