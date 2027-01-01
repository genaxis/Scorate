import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:sqlite3/sqlite3.dart' show sqlite3;

import 'editor.dart';
import 'entry_details.dart';
import 'entry_panel.dart';
import 'dashboard.dart';
import 'release_calendar.dart';
import 'diary_page.dart';
import 'collection_store.dart';
import 'collections_page.dart';
import 'cover_cache.dart';
import 'statistics.dart';
import 'appearance.dart';
import 'brand.dart';
import 'rankings_page.dart';
import 'rankings_store.dart';
import 'preferences.dart';
import 'catalog.dart';
import 'batch.dart';
import 'library.dart';
import 'library_card.dart';
import 'library_data_actions.dart';
import 'tag_manager.dart';
import 'tag_store.dart';
import 'watch_queue.dart';
import 'library_filters.dart';
import 'library_table.dart';
import 'progress.dart';
import 'quick_search.dart';
import 'library_management.dart';
import 'library_tools.dart';
import 'recommendations.dart';

export 'library_filters.dart' show Filters;

enum _LibraryTool {
  filters,
  smart,
  tags,
  queue,
  calendar,
  duplicates,
  trash,
  recommend,
}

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
  InterfaceDensity density = InterfaceDensity.normal,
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
    if (states.contains(WidgetState.focused)) {
      return BorderSide(color: signal, width: 1.5);
    }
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
    visualDensity: density.visual,
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: base,
    fontFamily: 'Segoe UI',
    fontFamilyFallback: const ['Segoe UI'],
    hoverColor: scheme.primary.withValues(alpha: .045),
    listTileTheme: ListTileThemeData(
      shape: controlShape,
      selectedColor: scheme.primary,
      selectedTileColor: scheme.primary.withValues(alpha: .10),
    ),
    focusColor: scheme.primary.withValues(alpha: .13),
    splashFactory: NoSplash.splashFactory,
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: .72),
      thickness: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: controlShape,
      backgroundColor: scheme.inverseSurface,
      actionTextColor: scheme.inversePrimary,
    ),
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
      shape: RoundedRectangleBorder(
        borderRadius: panelRadius,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: 'Segoe UI',
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
      backgroundColor: scheme.surfaceContainerLow,
    ),
    chipTheme: ChipThemeData(
      showCheckmark: false,
      shape: controlShape,
      selectedColor: scheme.primary.withValues(alpha: .16),
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.selected)
              ? signal.withValues(alpha: .58)
              : scheme.outlineVariant,
        ),
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: panelRadius),
        ),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainer),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
      ),
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: controls.copyWith(alignment: Alignment.centerLeft),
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
    textButtonTheme: TextButtonThemeData(
      style: controls.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: controls.copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
        side: outline,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: controls.copyWith(
        shape: const WidgetStatePropertyAll(CircleBorder()),
        minimumSize: const WidgetStatePropertyAll(Size.square(36)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(7)),
        iconSize: const WidgetStatePropertyAll(19),
      ),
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
              ? Color.alphaBlend(
                  signal.withValues(alpha: .15),
                  scheme.surfaceContainerLow,
                )
              : null,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? scheme.primary
              : states.contains(WidgetState.disabled)
              ? null
              : scheme.onSurfaceVariant,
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

class _TopRoute extends NavigatorObserver {
  Route<dynamic>? current;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    current = topRoute;
  }
}

class _ScorateState extends State<Scorate> {
  final home = GlobalKey<_HomeState>();
  final route = _TopRoute();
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
        density: prefs.density,
        accent: prefs.accent,
        palette: prefs.palette,
      ),
      darkTheme: design(
        Brightness.dark,
        density: prefs.density,
        accent: prefs.accent,
        palette: prefs.palette,
      ),
      themeMode: ThemeMode.values.byName(prefs.mode),
      scrollBehavior: const ScorateScrollBehavior(),
      navigatorObservers: [route],
      builder: (context, child) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) =>
            focus.highlightStrategy = FocusHighlightStrategy.alwaysTouch,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
              if (route.current is PageRoute) home.currentState?.quickSearch();
            },
          },
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: prefs.textPercent == 100
                  ? MediaQuery.textScalerOf(context)
                  : AppTextScaler(
                      MediaQuery.textScalerOf(context),
                      prefs.textPercent / 100,
                    ),
            ),
            child: child!,
          ),
        ),
      ),
      home: Home(widget.library, widget.folder, prefs, key: home),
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
  static const diaryPage = 7;
  late final db = widget.library;
  late final collections = CollectionStore(db.db);
  late final rankings = RankingsStore(db.db);
  late final snapshots = Snapshots(widget.folder);
  late List<Entry> items = db.all();
  late int dataVersion;
  late final covers = CoverCache(db.cover);
  final catalogFocus = FocusNode();
  final settingsFocus = FocusNode();
  CatalogCache? _catalog;
  CatalogCache get catalogCache => _catalog ??= CatalogCache(
    db.db.select('PRAGMA database_list').first['file'] == ''
        ? null
        : '${widget.folder.path}/catalog-cache.sqlite',
  );
  Map<String, int>? recentRatings;
  ({List<Entry> source, FilterPreset filter, List<Entry> entries})? libraryView;
  final filters = Filters();
  final selectedIds = <String>{};
  final cardKeys = <String, GlobalKey>{};
  String? selectionAnchor;
  bool editingLibrary = false;
  late int page = prefs.startOnDashboard ? dashboardPage : 0;
  int? initialGroup;
  Key? collectionKey;
  int category = -1;
  final search = TextEditingController();
  final searchFocus = FocusNode();
  final homeFocus = FocusNode();
  final scroll = ScrollController();
  String? panelId;
  ({int columns, double stride})? libraryLayout;
  ({String id, int index, double fraction})? returnPlace;
  bool get supportsPanel {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 1160 && size.height >= 650;
  }

  Preferences get prefs => widget.prefs;
  Timer? timer;
  DateTime lastDay = DateUtils.dateOnly(DateTime.now());
  bool copying = false, failed = false;
  @override
  void initState() {
    super.initState();
    dataVersion = db.dataVersion;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) remindToday();
    });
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

  void remindToday() {
    final due = items
        .where((e) => e.status == 0 && e.reminderDate == lastDay)
        .toList();
    if (due.isEmpty) return;
    final t = context.tr;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        content: Text(
          due.length == 1
              ? t(
                  'Напоминание: ${due.first.title}',
                  'Reminder: ${due.first.title}',
                )
              : t(
                  'Напоминаний на сегодня: ${due.length}',
                  'Reminders today: ${due.length}',
                ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        action: SnackBarAction(
          label: t('Календарь', 'Calendar'),
          onPressed: openCalendar,
        ),
      ),
    );
  }

  Future<void> maintainLibrary() async {
    final today = DateUtils.dateOnly(DateTime.now());
    if (today != lastDay) {
      lastDay = today;
      remindToday();
      libraryView = null;
      if (page == collectionsPage ||
          page == dashboardPage ||
          (page == 0 && filters.snapshot(category, search.text).usesDates)) {
        setState(() {});
      }
    }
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
    catalogFocus.dispose();
    settingsFocus.dispose();
    homeFocus.dispose();
    search.dispose();
    scroll.dispose();
    covers.clear();
    _catalog?.close();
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
    returnPlace = null;
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  // The number of grid columns changes as the panel opens. Keep a reference
  // to a visible neighbour so that re-sorting the edited entry can't pull
  // the viewport to the top of a long library.
  ({String id, int index, double fraction})? capturePlace(String? changing) {
    final layout = libraryLayout;
    if (layout == null || !scroll.hasClients || scroll.offset <= 0) return null;
    final shown = visibleEntries();
    final position = scroll.offset / layout.stride;
    final index = position.floor() * layout.columns;
    if (index >= shown.length) return null;
    final neighbour = shown[index].id == changing && index + 1 < shown.length
        ? index + 1
        : index;
    return (
      id: shown[neighbour].id,
      index: index,
      fraction: position - position.floor(),
    );
  }

  void restorePlace(({String id, int index, double fraction})? place) {
    if (place == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final layout = libraryLayout;
      if (!mounted || page != 0 || !scroll.hasClients || layout == null) return;
      final index = visibleEntries().indexWhere(
        (entry) => entry.id == place.id,
      );
      final row = (index < 0 ? place.index : index) ~/ layout.columns;
      final offset = (row + place.fraction) * layout.stride;
      scroll.jumpTo(offset.clamp(0, scroll.position.maxScrollExtent));
    });
  }

  void openLibraryItem(Entry item) {
    if (!supportsPanel || page != 0 || editingLibrary) {
      showEntry(item);
      return;
    }
    homeFocus.requestFocus();
    if (panelId == null) {
      returnPlace = capturePlace(item.id);
      restorePlace(returnPlace);
    }
    setState(() => panelId = item.id);
  }

  void closePanel() {
    restorePlace(returnPlace ?? capturePlace(panelId));
    returnPlace = null;
    setState(() => panelId = null);
  }

  void openCollections([int? group]) {
    initialGroup = group;
    collectionKey = UniqueKey();
    navigate(collectionsPage);
  }

  void navigate(int value, [int type = -1]) {
    resetScroll();
    setState(() {
      page = value;
      panelId = null;
      if (value != collectionsPage) {
        initialGroup = null;
        collectionKey = null;
      }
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
      if (panelId != null && !items.any((item) => item.id == panelId)) {
        panelId = null;
      }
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
    final place = panelId == id ? capturePlace(id) : null;
    setState(() {
      final next = items.where((entry) => entry.id != id).toList();
      if (fresh == null) {
        if (panelId == id) panelId = null;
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
    restorePlace(place);
  }

  List<Entry> visibleEntries() {
    final current = filters.snapshot(category, search.text);
    final previous = libraryView;
    if (previous != null &&
        identical(previous.source, items) &&
        previous.filter.sameAs(current)) {
      return previous.entries;
    }
    final entries = current.apply(
      items,
      alreadyRecent: true,
      looseTitles: true,
    );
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

  Future<void> edit([Entry? entry, Hit? hit, bool cachedHit = false]) async {
    final fromDashboard = page == dashboardPage;
    final initial =
        entry ??
        Entry(
          title: '',
          category: fromDashboard || category < 0 ? 0 : category,
          status: fromDashboard || filters.status < 0 ? 0 : filters.status,
          favorite: !fromDashboard && filters.favorite,
          tags: fromDashboard ? '' : filters.tags.join(', '),
        );
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Editor(
        initial,
        db,
        prefs,
        hit: hit,
        cachedHit: cachedHit,
        catalogCache: catalogCache,
        onOpenExisting: showEntry,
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
      if ((initial.status != 0 || initial.reminderDate != lastDay) &&
          items.any(
            (e) =>
                e.id == initial.id &&
                e.status == 0 &&
                e.reminderDate == lastDay,
          )) {
        remindToday();
      }
      if (entry == null && !fromDashboard) {
        filters.clear();
        final savedCategory = items
            .where((e) => e.id == initial.id)
            .firstOrNull
            ?.category;
        navigate(0, category < 0 ? -1 : savedCategory ?? category);
      }
      if (page == 1) {
        notify(context.tr('Сохранено в библиотеке', 'Saved to library'));
      }
    }
  }

  Future<void> saveCatalogCover(Entry saved, Hit hit, Hit data) async {
    final bytes = await catalogCache.forEntry(hit, data);
    if (!mounted) return;
    if (bytes == null) {
      notify(
        context.tr('Не удалось загрузить обложку', 'Could not download cover'),
      );
    } else if (db.completeCover(
      saved.id,
      saved.updated,
      bytes,
      onlyMissing: true,
    )) {
      covers.invalidate(saved.id);
      reloadEntry(saved.id);
      notify(context.tr('Обложка сохранена', 'Cover saved'));
    } else {
      reloadEntry(saved.id);
      notify(
        context.tr(
          'Запись изменилась. Обложка не сохранена.',
          'Entry changed. Cover not saved.',
        ),
      );
    }
  }

  Future<void> planHit(Hit hit, bool cached) async {
    final lang = prefs.lang;
    try {
      final data =
          catalogCache.detailsFor(hit) ??
          (cached ? catalogCache.localResult(hit) : await enrich(hit, lang));
      if (!mounted) return;
      final cover = await catalogCache.forEntry(hit, data, localOnly: cached);
      if (!mounted) return;
      final entry = data.entry;
      db.save(
        entry,
        image: cover,
        findDuplicate: (entries) =>
            catalogMatch(entries, data) ?? catalogMatch(entries, hit),
      );
      reloadEntry(entry.id);
      if (cover == null && (hit.poster.isNotEmpty || data.poster.isNotEmpty)) {
        final saved = db.find(entry.id)!;
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(
                cached
                    ? context.tr(
                        'В планах: ${entry.title}. Обложки нет в кэше.',
                        'Planned: ${entry.title}. Cover not cached.',
                      )
                    : context.tr(
                        'В планах: ${entry.title}. Обложку загрузить не удалось.',
                        'Planned: ${entry.title}. Cover download failed.',
                      ),
              ),
              action: SnackBarAction(
                label: cached
                    ? context.tr('Загрузить', 'Download')
                    : context.tr('Повторить', 'Retry'),
                onPressed: () => saveCatalogCover(saved, hit, data),
              ),
            ),
          );
      } else {
        notify(
          context.tr('В планах: ${entry.title}', 'Planned: ${entry.title}'),
        );
      }
    } on DuplicateEntry catch (e) {
      if (!mounted) return;
      reload();
      notify(
        context.tr(
          'Уже в библиотеке: ${e.entry.title}',
          'Already in library: ${e.entry.title}',
        ),
      );
    } catch (_) {
      if (mounted) {
        notify(
          context.tr('Не удалось добавить в планы', 'Could not add to plans'),
        );
      }
    }
  }

  void finishEntry(Entry item) {
    completeAndRate(context, db, item, () {
      if (mounted) reloadEntry(item.id, ratingChanged: true);
    }, prefs.undoSeconds);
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
        onChanged: () => reloadEntry(item.id, ratingChanged: true),
      ),
    ),
  );

  Future<void> openCalendar() async {
    final item = await showDialog<Entry>(
      context: context,
      builder: (_) => ReleaseCalendar(items),
    );
    if (mounted && item != null) await showEntry(item);
  }

  Future<void> editQueue([List<Entry>? source]) async {
    final saved = await manageQueue(context, db, items, source: source);
    if (!mounted || !saved) return;
    setState(() {});
    notify(context.tr('Очередь сохранена', 'Queue saved'));
  }

  Future<void> recommend() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) =>
          RecommendationsPage(() => items, showEntry, onQueue: editQueue),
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

  Future<void> collectSelected([List<String>? entryIds]) async {
    final ids =
        entryIds ??
        items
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
    final shown = visibleEntries();
    final hidden = ids
        .difference(shown.map((entry) => entry.id).toSet())
        .length;
    final change = await editSelected(context, ids.length);
    if (!mounted || change == null) return;
    final t = context.tr;
    final confirmation = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('Применить изменения?', 'Apply changes?')),
        content: Text(
          t(
            'Будут проверены ${ids.length} записей; скрыто фильтрами: $hidden. Изменятся только поля, которые вы указали.',
            '${ids.length} entries will be checked; hidden by filters: $hidden. Only fields you specified will change.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t('Отмена', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('Применить', 'Apply')),
          ),
        ],
      ),
    );
    if (!mounted || confirmation != true) return;
    try {
      final result = db.updateSelected(
        ids,
        status: change.status,
        favorite: change.favorite,
        addTags: change.add,
        removeTags: change.remove,
      );
      reload();
      if (result.changes.isEmpty) {
        notify(t('Изменений нет', 'No changes made'));
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: prefs.undoSeconds + 1),
          content: Text(
            t(
              'Изменено записей: ${result.changes.length}${result.skipped > 0 ? ' · пропущено: ${result.skipped}' : ''}',
              'Entries changed: ${result.changes.length}${result.skipped > 0 ? ' · skipped: ${result.skipped}' : ''}',
            ),
          ),
          action: SnackBarAction(
            label: t('Отменить', 'Undo'),
            onPressed: () {
              try {
                final undone = db.undoSelected(result);
                reload();
                notify(
                  t(
                    'Отменено: ${result.changes.length - undone.skipped}${undone.skipped > 0 ? ' · пропущено: ${undone.skipped}' : ''}',
                    'Undone: ${result.changes.length - undone.skipped}${undone.skipped > 0 ? ' · skipped: ${undone.skipped}' : ''}',
                  ),
                );
              } catch (_) {
                notify(
                  t('Не удалось отменить изменения', 'Could not undo changes'),
                );
              }
            },
          ),
        ),
      );
    } catch (_) {
      notify(t('Не удалось изменить записи', 'Could not edit entries'));
    }
  }

  Future<void> manageTags() async {
    final t = context.tr;
    try {
      if (db.dataVersion != dataVersion) reload();
      final index = TagIndex(collections, items);
      final action = await showDialog<TagAction>(
        context: context,
        builder: (_) => TagManager(index),
      );
      if (!mounted || action == null) return;
      final target = action.renameTo;
      if (target == null) {
        navigate(0);
        filters.clear();
        filters.tags.add(action.tag);
        return;
      }
      final place = capturePlace(null);
      final applied = await withBusyDialog(
        context,
        t('Обновление тегов', 'Updating tags'),
        () async {
          if (db.db.select('PRAGMA database_list').first['file'] != '') {
            await snapshots.run(manual: true);
          }
          return index.rename(action.tag, target);
        },
      );
      if (!mounted) return;
      if (applied && filters.tags.remove(action.tag)) {
        filters.tags.add(tagKey(target));
      }
      prefs.reload();
      reload();
      restorePlace(place);
      notify(
        applied
            ? t('Тег обновлён: $target', 'Tag updated: $target')
            : t(
                'Библиотека изменилась. Откройте менеджер тегов заново.',
                'Library changed. Reopen the tag manager.',
              ),
      );
    } catch (_) {
      if (mounted) {
        notify(
          t(
            'Не удалось обновить теги. Проверьте базу и свободное место.',
            'Could not update tags. Check the database and free space.',
          ),
        );
      }
    }
  }

  Future<void> useLibraryTool(_LibraryTool tool) async {
    final t = context.tr;
    final current = filters.snapshot(category, search.text);
    switch (tool) {
      case _LibraryTool.calendar:
        await openCalendar();
      case _LibraryTool.queue:
        await editQueue();
      case _LibraryTool.tags:
        await manageTags();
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
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text(
                  filterSummary(context, current),
                  style: TextStyle(color: context.muted),
                ),
              ),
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

  void filterDialog([CollectionGroup? group]) {
    final t = context.tr;
    final initial = group?.rule ?? filters.snapshot(category, search.text);
    final tags = {...items.expand((e) => e.tagSet), ...initial.tags}.toList()
      ..sort();
    final draft = Filters()..load(initial);
    final selected = draft.tags;
    var rating = initial.minScore?.toString() ?? '';
    var added = initial.addedDays?.toString() ?? '';
    var idle = initial.idleDays?.toString() ?? '';
    FilterPreset snapshot() => draft.snapshot(initial.category, initial.query);
    void apply(BuildContext c) {
      if (group == null) {
        resetScroll();
        setState(() => filters.load(snapshot()));
      } else {
        try {
          collections.updateRule(group.id, snapshot());
          setState(() {});
        } catch (_) {
          notify(
            t('Не удалось сохранить подборку', 'Could not save collection'),
          );
        }
      }
      Navigator.pop(c);
    }

    showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          int? days(String input) {
            final n = int.tryParse(input, radix: 10);
            return n != null && n > 0 && n <= FilterPreset.maxDays ? n : null;
          }

          final score = double.tryParse(rating.replaceAll(',', '.'));
          draft.minScore = score != null && score >= 0 && score <= 10
              ? score
              : null;
          draft.addedDays = days(added);
          draft.idleDays = days(idle);
          final badScore = rating.isNotEmpty && draft.minScore == null;
          final badAdded = added.isNotEmpty && draft.addedDays == null;
          final badIdle = idle.isNotEmpty && draft.idleDays == null;
          final valid = !badScore && !badAdded && !badIdle;
          final count = valid
              ? snapshot().matching(items, looseTitles: group == null).length
              : null;
          Widget number(
            String label,
            String value,
            String hint,
            bool invalid,
            ValueChanged<String> change, {
            bool decimal = false,
          }) => Padding(
            padding: const EdgeInsets.only(top: 14),
            child: TextFormField(
              key: ValueKey(label),
              initialValue: value,
              decoration: InputDecoration(
                labelText: label,
                hintText: hint,
                suffixText: decimal ? '/ 10' : t('дн.', 'days'),
                errorText: invalid
                    ? (decimal
                          ? t('От 0 до 10', '0 to 10')
                          : t(
                              'Целое число от 1 до 36500',
                              'Whole number from 1 to 36500',
                            ))
                    : null,
              ),
              keyboardType: TextInputType.numberWithOptions(decimal: decimal),
              onChanged: (text) => update(() => change(text.trim())),
            ),
          );
          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 20,
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group == null ? t('Фильтры', 'Filters') : group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (count != null)
                  Text(
                    t('Совпадений: $count', 'Matches: $count'),
                    style: Theme.of(c).textTheme.bodyMedium,
                  ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (initial.category >= 0 || initial.query.isNotEmpty)
                    Text(
                      [
                        if (initial.category >= 0) c.types[initial.category],
                        if (initial.query.isNotEmpty) '«${initial.query}»',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  CheckboxListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    value: draft.favorite,
                    onChanged: (v) => update(() => draft.favorite = v!),
                    title: Text(t('Только избранное', 'Favourites only')),
                  ),
                  ControlMenu<int>(
                    fieldWidth: 320,
                    tooltip: t('Статус', 'Status'),
                    selected: draft.status,
                    options: [
                      for (final i in [
                        -1,
                        Filters.continuing,
                        ...List.generate(statuses.length, (i) => i),
                      ])
                        (i, statusLabel(i)),
                    ],
                    onSelected: (v) => update(() => draft.status = v),
                  ),
                  number(
                    t('Личная оценка от', 'Minimum rating'),
                    rating,
                    '8',
                    badScore,
                    (v) => rating = v,
                    decimal: true,
                  ),
                  number(
                    t('Добавлено за последние', 'Added in the last'),
                    added,
                    '30',
                    badAdded,
                    (v) => added = v,
                  ),
                  number(
                    t('Без изменений минимум', 'Unchanged for at least'),
                    idle,
                    '14',
                    badIdle,
                    (v) => idle = v,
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
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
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
              if (group == null)
                TextButton(
                  onPressed: () {
                    draft.clear();
                    apply(c);
                  },
                  child: Text(t('Сбросить', 'Reset')),
                ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(t('Отмена', 'Cancel')),
              ),
              FilledButton(
                onPressed: valid ? () => apply(c) : null,
                child: Text(
                  group == null
                      ? t('Применить', 'Apply')
                      : t('Сохранить', 'Save'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<String> get sectionLabels {
    final t = context.tr;
    return [
      t('Библиотека', 'Library'),
      t('Каталог', 'Catalogue'),
      t('Статистика', 'Statistics'),
      t('Настройки', 'Settings'),
      t('Главная', 'Home'),
      t('Коллекции', 'Collections'),
      t('Топы', 'Rankings'),
      t('Дневник', 'Diary'),
    ];
  }

  static const icons = [
    Icons.collections_bookmark_outlined,
    Icons.explore_outlined,
    Icons.bar_chart_outlined,
    Icons.settings_outlined,
    Icons.home_outlined,
    Icons.folder_copy_outlined,
    Icons.leaderboard_outlined,
    Icons.auto_stories_outlined,
  ];

  Future<void> quickSearch() async {
    final labels = sectionLabels;
    final t = context.tr;
    final types = context.types;
    final states = context.states;
    final destinations = [
      SearchDestination(
        t('Календарь релизов', 'Release calendar'),
        labels[dashboardPage],
        Icons.date_range_outlined,
        openCalendar,
      ),
      for (var i = 0; i < labels.length; i++)
        SearchDestination(
          labels[i],
          t('Раздел', 'Section'),
          icons[i],
          i == collectionsPage ? openCollections : () => navigate(i, category),
        ),
      for (final group in collections.all())
        SearchDestination(
          group.name,
          labels[collectionsPage],
          icons[collectionsPage],
          () => openCollections(group.id),
        ),
      SearchDestination(
        t('Менеджер тегов', 'Tag manager'),
        labels[0],
        Icons.sell_outlined,
        manageTags,
      ),
      for (final item in items)
        SearchDestination(
          item.title,
          [
            types[item.category],
            if (item.year.isNotEmpty) item.year,
            states[item.status],
            if (item.genres.isNotEmpty) item.genres,
          ].join(' · '),
          Icons.bookmark_outline,
          () => openLibraryItem(item),
          alternateTitles: [
            item.alternateTitles,
            ...item.genres.split(','),
          ].join('\n'),
        ),
    ];
    final target = await showDialog<SearchDestination>(
      context: context,
      builder: (_) => QuickSearch(destinations),
    );
    if (!mounted || target == null) return;
    Navigator.popUntil(context, (route) => route.isFirst);
    target.open();
  }

  Widget navigation({required bool side, required bool narrow}) {
    final labels = sectionLabels;
    final scheme = Theme.of(context).colorScheme;
    const destinations = [
      dashboardPage,
      0,
      diaryPage,
      collectionsPage,
      1,
      rankingsPage,
      2,
      3,
    ];
    final searchLabel = context.tr(
      'Быстрый поиск (Ctrl+K)',
      'Quick search (Ctrl+K)',
    );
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
                alignment: side && !narrow
                    ? Alignment.centerLeft
                    : Alignment.center,
                minimumSize: WidgetStatePropertyAll(Size(0, side ? 40 : 44)),
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(
                    horizontal: side
                        ? 10
                        : narrow
                        ? 6
                        : 16,
                  ),
                ),
                foregroundColor: enabledColour(color),
                backgroundColor: selected
                    ? WidgetStatePropertyAll(
                        scheme.primary.withValues(alpha: .13),
                      )
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (side || narrow) Icon(icons[i], size: 20),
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

    if (side) {
      return Material(
        color: scheme.surfaceContainerLow,
        child: SizedBox(
          width: narrow ? 64 : 184,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (!narrow)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Semantics(
                                label: 'Scorate',
                                image: true,
                                child: CustomPaint(
                                  size: const Size(120, 25.6),
                                  painter: ScorateLettering(
                                    scheme.onSurface,
                                    scheme.primary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: narrow
                          ? context.tr('Развернуть меню', 'Expand menu')
                          : context.tr('Свернуть меню', 'Collapse menu'),
                      onPressed: () => prefs.set('compactMenu', '${!narrow}'),
                      icon: Icon(narrow ? Icons.menu : Icons.menu_open),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Tooltip(
                  message: searchLabel,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: quickSearch,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 8,
                      children: [
                        const Icon(Icons.search, size: 19),
                        if (!narrow) ...[
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(context.tr('Поиск', 'Search')),
                            ),
                          ),
                          Text(
                            'Ctrl+K',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: context.muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const Divider(height: 28),
                for (final i in destinations) ...[
                  if (i == 3) ...[const Spacer(), const Divider(height: 20)],
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 44),
                      child: destination(i),
                    ),
                  ),
                ],
              ],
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
              for (final i in destinations)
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
              IconButton(
                tooltip: searchLabel,
                onPressed: quickSearch,
                icon: const Icon(Icons.search, size: 20),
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
          'Выберите жанр, введите название или вставьте ссылку.',
          'Choose a genre, enter a title or paste a link.',
        ),
      ),
      2 => (
        t('Статистика библиотеки', 'Library statistics'),
        t('Ваши оценки и статусы записей.', 'Your ratings and entry statuses.'),
      ),
      collectionsPage => (
        t('Коллекции и франшизы', 'Collections and franchises'),
        t(
          'Собирайте связанные произведения и выбирайте их порядок.',
          'Group related entries and choose their order.',
        ),
      ),
      diaryPage => (
        t('Медиадневник', 'Media diary'),
        t(
          'Ищите по названию произведения или тексту заметки.',
          'Search by title or note text.',
        ),
      ),
      rankingsPage => (
        t('Тир-листы и дуэли', 'Tier lists and duels'),
        t(
          'Расставьте произведения по рангам или сравните их попарно.',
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
      alignment: narrow ? WrapAlignment.center : WrapAlignment.start,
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

  Future<void> cardMenu(Entry entry, Offset point) async {
    final t = context.tr;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(point, point),
      Offset.zero & overlay.size,
    );
    final action = await showMenu<String>(
      context: context,
      position: position,
      items: [
        PopupMenuItem(value: 'open', child: Text(t('Открыть', 'Open'))),
        PopupMenuItem(value: 'edit', child: Text(t('Редактировать', 'Edit'))),
        PopupMenuItem(
          value: 'progress',
          child: Text(t('Обновить прогресс', 'Update progress')),
        ),
        PopupMenuItem(
          value: 'status',
          child: Text(t('Изменить статус', 'Change status')),
        ),
        PopupMenuItem(
          value: 'favorite',
          child: Text(
            entry.favorite
                ? t('Убрать из избранного', 'Remove from favourites')
                : t('Добавить в избранное', 'Add to favourites'),
          ),
        ),
        PopupMenuItem(
          value: 'collect',
          child: Text(t('Добавить в подборку', 'Add to collection')),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            t('Удалить', 'Delete'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    );
    if (!mounted || action == null) return;
    final item = db.find(entry.id);
    if (item == null) return;
    switch (action) {
      case 'open':
        await showEntry(item);
      case 'edit':
        await edit(item);
      case 'favorite':
        try {
          db.toggleFavorite(item.id);
          reloadEntry(item.id);
        } catch (_) {
          notify(t('Не удалось изменить запись', 'Could not change entry'));
        }
      case 'collect':
        await collectSelected([item.id]);
      case 'delete':
        await remove([item]);
      case 'progress':
        final value = await editProgress(
          context,
          item.category,
          item.tracking,
          item.otherSeasons,
        );
        if (mounted && value != null) {
          await saveQuickProgress(
            context,
            db,
            item,
            value.tracking,
            () => reloadEntry(item.id),
            restart: value.restart,
            undoSeconds: prefs.undoSeconds,
          );
        }
      case 'status':
        final status = await showMenu<int>(
          context: context,
          position: position,
          items: [
            for (final (index, label) in context.states.indexed)
              PopupMenuItem(
                value: index,
                height: 38,
                child: Text(
                  label,
                  style: item.status == index
                      ? TextStyle(
                          color: context.accent,
                          fontWeight: FontWeight.w600,
                        )
                      : null,
                ),
              ),
          ],
        );
        if (mounted && status != null) {
          await saveQuickProgress(
            context,
            db,
            item,
            (
              status: status,
              season: item.season,
              progress: item.progress,
              total: item.total,
            ),
            () => reloadEntry(item.id),
            undoSeconds: prefs.undoSeconds,
          );
        }
    }
  }

  Widget withEntryMenu(Entry item, Widget child) => GestureDetector(
    key: cardKeys.putIfAbsent(item.id, GlobalKey.new),
    onSecondaryTapDown: (details) => cardMenu(item, details.globalPosition),
    onLongPressStart: (details) => cardMenu(item, details.globalPosition),
    child: child,
  );

  void selectEntry(Entry item, bool selected) => setState(() {
    searchFocus.unfocus();
    final visible = visibleEntries();
    final index = visible.indexWhere((entry) => entry.id == item.id);
    final anchor = selectionAnchor == null
        ? -1
        : visible.indexWhere((entry) => entry.id == selectionAnchor);
    if (HardwareKeyboard.instance.isShiftPressed && anchor >= 0 && index >= 0) {
      final start = anchor < index ? anchor : index;
      final end = anchor > index ? anchor : index;
      selectedIds.addAll(
        visible.sublist(start, end + 1).map((entry) => entry.id),
      );
    } else {
      if (selected) {
        selectedIds.add(item.id);
      } else {
        selectedIds.remove(item.id);
      }
      selectionAnchor = item.id;
    }
  });

  Widget card(Entry item, {required bool row, required double width}) =>
      withEntryMenu(
        item,
        LibraryCard(
          key: ValueKey(item.id),
          item: item,
          image: covers.read(item.id),
          coverPixels: (width * MediaQuery.devicePixelRatioOf(context))
              .round()
              .clamp(48, 640),
          prefs: prefs,
          row: row,
          selected: editingLibrary
              ? selectedIds.contains(item.id)
              : panelId == item.id,
          onSelected: editingLibrary
              ? (selected) => selectEntry(item, selected)
              : null,
          onOpen: () => openLibraryItem(item),
          onRate: editingLibrary ? (score) => rate(item, score) : null,
          onEdit: () => edit(item),
          onToggleFavorite: () {
            db.toggleFavorite(item.id);
            reloadEntry(item.id);
          },
        ),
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

  void clearLibraryQuery() {
    resetScroll();
    setState(search.clear);
    searchFocus.requestFocus();
  }

  Widget library(bool narrow, bool rowOnly) {
    final t = context.tr;
    final shown = visibleEntries();
    final table = prefs.libraryView == 'table';
    final captionHeight = LibraryCard.captionHeight(context, prefs);
    final row = !table && (prefs.list || rowOnly);
    if (shown.isEmpty) {
      libraryLayout = null;
    } else if (table || row) {
      libraryLayout = (
        columns: 1,
        stride: table
            ? LibraryTable.rowHeight(context, prefs)
            : captionHeight + prefs.cardSpacing,
      );
    }
    void sortBy(int value) {
      resetScroll();
      setState(() => filters.sort = value);
    }

    final choices = sortLabels(context);
    void removeFilter(VoidCallback update) {
      resetScroll();
      setState(update);
    }

    final active = <(String, String, VoidCallback)>[
      if (category >= 0)
        ('category', context.types[category], () => category = -1),
      if (search.text.isNotEmpty)
        ('search', '${t('Поиск', 'Search')}: ${search.text}', search.clear),
      if (filters.favorite)
        (
          'favorite',
          t('Избранное', 'Favourites'),
          () => filters.favorite = false,
        ),
      if (filters.status != -1)
        ('status', statusLabel(filters.status), () => filters.status = -1),
      if (filters.minScore != null)
        (
          'score',
          minimumLabel(context, filters.minScore!),
          () => filters.minScore = null,
        ),
      if (filters.addedDays != null)
        (
          'added',
          addedLabel(context, filters.addedDays!),
          () => filters.addedDays = null,
        ),
      if (filters.idleDays != null)
        (
          'idle',
          idleLabel(context, filters.idleDays!),
          () => filters.idleDays = null,
        ),
      for (final tag in filters.tags)
        ('tag-$tag', tag, () => filters.tags.remove(tag)),
    ];
    final count = Text(
      shown.length == items.length
          ? t('Записей: ${items.length}', 'Entries: ${items.length}')
          : t(
              'Показано: ${shown.length} из ${items.length}',
              'Showing ${shown.length} of ${items.length}',
            ),
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: context.muted),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 10,
          children: [
            if (!narrow)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        t('Библиотека', 'Library'),
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    count,
                  ],
                ),
              ),
            Expanded(
              flex: 2,
              child: CallbackShortcuts(
                bindings: {
                  if (search.text.isNotEmpty &&
                      search.value.composing.isCollapsed)
                    const SingleActivator(LogicalKeyboardKey.escape):
                        clearLibraryQuery,
                },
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
                            tooltip: t('Очистить поиск', 'Clear search'),
                            onPressed: clearLibraryQuery,
                            icon: const Icon(Icons.close),
                          ),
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
        const SizedBox(height: 4),
        Wrap(
          alignment: narrow ? WrapAlignment.center : WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 4,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: filterDialog,
                  style: active.isEmpty
                      ? null
                      : TextButton.styleFrom(
                          backgroundColor: context.accent.withValues(
                            alpha: .11,
                          ),
                        ),
                  icon: const Icon(Icons.tune, size: 18),
                  label: Text(
                    '${t("Фильтры", "Filters")}${active.isNotEmpty ? " (${active.length})" : ""}',
                  ),
                ),
                ControlMenu<int>(
                  tooltip: t('Сортировка', 'Sort'),
                  selected: filters.sort,
                  icon: Icons.sort,
                  label: narrow && filters.sort == 0
                      ? t('Недавние', 'Recent')
                      : choices[filters.sort],
                  onSelected: sortBy,
                  options: [
                    for (int i = 0; i < choices.length; i++) (i, choices[i]),
                  ],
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
                    (_LibraryTool.tags, t('Менеджер тегов', 'Tag manager')),
                    (_LibraryTool.queue, t('Смотреть дальше', 'Up next')),
                    (
                      _LibraryTool.calendar,
                      t('Календарь релизов', 'Release calendar'),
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
              ],
            ),
            Wrap(
              alignment: narrow ? WrapAlignment.center : WrapAlignment.start,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 4,
              children: [
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 10),
                    ),
                  ),
                  segments: [
                    for (final (mode, icon, name) in [
                      if (!rowOnly)
                        ('grid', Icons.grid_view, t('Обложки', 'Covers')),
                      ('list', Icons.view_list_outlined, t('Список', 'List')),
                      (
                        'table',
                        Icons.table_rows_outlined,
                        t('Таблица', 'Table'),
                      ),
                    ])
                      ButtonSegment(
                        value: mode,
                        icon: narrow ? Icon(icon, size: 18) : null,
                        tooltip: name,
                        label: narrow ? null : Text(name),
                      ),
                  ],
                  selected: {row ? 'list' : prefs.libraryView},
                  onSelectionChanged: (modes) {
                    resetScroll();
                    prefs.set('view', modes.single);
                  },
                ),
                if (table) TableColumnsButton(prefs),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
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
                    if (editingLibrary && panelId != null) closePanel();
                    if (editingLibrary) searchFocus.unfocus();
                    if (!editingLibrary) selectedIds.clear();
                  }),
                ),
              ],
            ),
          ],
        ),
        if (active.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 100),
            child: SingleChildScrollView(
              child: Wrap(
                alignment: narrow ? WrapAlignment.center : WrapAlignment.start,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final (key, label, remove) in active)
                    InputChip(
                      key: ValueKey('filter-$key'),
                      tooltip: label,
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      onDeleted: () => removeFilter(remove),
                      deleteButtonTooltipMessage: t(
                        'Снять фильтр',
                        'Remove filter',
                      ),
                    ),
                  TextButton(
                    onPressed: () {
                      removeFilter(() {
                        filters.clear();
                        category = -1;
                        search.clear();
                      });
                    },
                    child: Text(t('Сбросить', 'Reset')),
                  ),
                ],
              ),
            ),
          ),
        AnimatedSize(
          duration: motion(context, 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: editingLibrary ? selectionBar(shown) : const SizedBox.shrink(),
        ),
        const SizedBox(height: 12),
        if (narrow)
          Padding(padding: const EdgeInsets.only(bottom: 6), child: count),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (table && shown.isNotEmpty)
                LibraryTable(
                  onRate: rate,
                  items: shown,
                  prefs: prefs,
                  scroll: scroll,
                  sort: LibrarySort.values[filters.sort],
                  onSort: sortBy,
                  selection: editingLibrary ? selectedIds : null,
                  activeId: panelId,
                  onTap: (item) {
                    if (editingLibrary) {
                      selectEntry(item, !selectedIds.contains(item.id));
                    } else {
                      openLibraryItem(item);
                    }
                  },
                  wrapRow: withEntryMenu,
                )
              else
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
                                style: Theme.of(
                                  context,
                                ).textTheme.headlineSmall,
                              ),
                              const SizedBox(height: 18),
                              if (search.text.isNotEmpty)
                                TextButton.icon(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: clearLibraryQuery,
                                  label: Text(
                                    t('Сбросить запрос', 'Reset query'),
                                  ),
                                )
                              else if (filters.active)
                                TextButton.icon(
                                  icon: const Icon(
                                    Icons.filter_alt_off_outlined,
                                    size: 18,
                                  ),
                                  onPressed: () => removeFilter(filters.clear),
                                  label: Text(
                                    t('Снять фильтры', 'Clear filters'),
                                  ),
                                )
                              else
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 10,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    FilledButton(
                                      onPressed: () => navigate(1),
                                      child: Text(
                                        t(
                                          'Найти в каталоге',
                                          'Browse catalogue',
                                        ),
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
                          libraryLayout = (
                            columns: columns,
                            stride: posterHeight + captionHeight + gap,
                          );
                          return SliverGrid.builder(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  mainAxisExtent: posterHeight + captionHeight,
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
              if (!row && !table)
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
    final side = size.width >= 1100 && size.height >= 580;
    final current = page == 0 && panelId != null
        ? items.where((entry) => entry.id == panelId).firstOrNull
        : null;
    final panel = supportsPanel ? current : null;
    if (current != null && panel == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || panelId != current.id || supportsPanel) return;
        closePanel();
        if (ModalRoute.of(context)?.isCurrent == true) showEntry(current);
      });
    }
    final narrow = size.width < 700 || size.height < 500;
    final content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: switch (page) {
            0 || dashboardPage => 1320,
            diaryPage => 1120,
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
                    1 => Catalog(
                      items,
                      edit,
                      prefs: prefs,
                      cache: catalogCache,
                      searchFocus: catalogFocus,
                      open: showEntry,
                      plan: planHit,
                      saveCover: saveCatalogCover,
                      cover: covers.read,
                    ),
                    2 => StatisticsPage(
                      db,
                      items,
                      prefs,
                      onOpen: showEntry,
                      onCollect: collectSelected,
                    ),
                    3 => Settings(
                      prefs,
                      snapshots,
                      copying ? null : () => backup(manual: true),
                      failed,
                      searchFocus: settingsFocus,
                      dataActions: LibraryDataActions(widget.folder, () {
                        prefs.reload();
                        covers.clear();
                        filters.clear();
                        selectedIds.clear();
                        reload();
                      }, onImported: reload),
                    ),
                    dashboardPage => Dashboard(
                      onCalendar: openCalendar,
                      onQueue: editQueue,
                      onComplete: finishEntry,
                      collections: collections,
                      onCollection: openCollections,
                      items: items,
                      ratingDates: recentRatings ??= db.ratingDates(),
                      prefs: prefs,
                      cover: covers.read,
                      onOpen: showEntry,
                      onDiscover: () => navigate(1),
                      onContinue: openContinuing,
                      onRecommend: recommend,
                      onProgress: (item, value, {restart = false}) =>
                          saveQuickProgress(
                            context,
                            db,
                            item,
                            value,
                            () => reloadEntry(item.id),
                            restart: restart,
                            undoSeconds: prefs.undoSeconds,
                          ),
                    ),
                    collectionsPage => CollectionsPage(
                      collections,
                      items,
                      showEntry,
                      key: collectionKey,
                      initialGroup: initialGroup,
                      onEditRule: filterDialog,
                      onQueue: editQueue,
                      prefs: prefs,
                    ),
                    diaryPage => DiaryPage(db, items, showEntry),
                    rankingsPage => RankingsPage(
                      rankings,
                      items,
                      covers.read,
                      prefs,
                      showEntry,
                    ),
                    _ => NotificationListener<UserScrollNotification>(
                      onNotification: (event) {
                        if (event.metrics.axis == Axis.vertical) {
                          returnPlace = null;
                        }
                        return false;
                      },
                      child: library(narrow || panel != null, size.width < 500),
                    ),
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
        if (panel != null)
          const SingleActivator(LogicalKeyboardKey.escape): closePanel,
        if (page == 0 && editingLibrary) ...{
          const SingleActivator(LogicalKeyboardKey.keyA, control: true): () {
            if (ModalRoute.of(context)?.isCurrent == false ||
                searchFocus.hasFocus) {
              return;
            }
            final visible = visibleEntries();
            setState(
              () => selectedIds.addAll(visible.map((entry) => entry.id)),
            );
          },
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!searchFocus.hasFocus && selectedIds.isNotEmpty) {
              setState(selectedIds.clear);
            }
          },
          const SingleActivator(LogicalKeyboardKey.delete): () {
            if (searchFocus.hasFocus) return;
            final chosen = items
                .where((entry) => selectedIds.contains(entry.id))
                .toList();
            if (chosen.isNotEmpty) remove(chosen);
          },
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): () {
            final id = selectedIds.firstOrNull ?? selectionAnchor;
            if (id == null) return;
            final item = db.find(id);
            final box = cardKeys[id]?.currentContext?.findRenderObject();
            if (item != null && box is RenderBox && box.hasSize) {
              cardMenu(item, box.localToGlobal(box.size.center(Offset.zero)));
            }
          },
        },
        if (page == 0 || page == dashboardPage)
          const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
              edit(),
        if (page == 1)
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              catalogFocus.requestFocus,
        if (page == 3)
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              settingsFocus.requestFocus,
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
        for (int i = 0; i <= diaryPage; i++)
          SingleActivator(
            [
              LogicalKeyboardKey.digit1,
              LogicalKeyboardKey.digit2,
              LogicalKeyboardKey.digit3,
              LogicalKeyboardKey.digit4,
              LogicalKeyboardKey.digit5,
              LogicalKeyboardKey.digit6,
              LogicalKeyboardKey.digit7,
              LogicalKeyboardKey.digit8,
            ][i],
            control: true,
          ): () =>
              navigate(i, category),
      },
      child: Focus(
        focusNode: homeFocus,
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: Flex(
              direction: side ? Axis.horizontal : Axis.vertical,
              children: [
                navigation(
                  side: side,
                  narrow: side ? prefs.compactMenu : size.width < 840,
                ),
                if (side)
                  const VerticalDivider(width: 1)
                else
                  const Divider(height: 1),
                Expanded(child: content),
                if (panel != null) ...[
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: (size.width * .30).clamp(360, 424),
                    child: EntryPanel(
                      key: ValueKey(panel.id),
                      item: panel,
                      library: db,
                      prefs: prefs,
                      cover: covers.read(panel.id),
                      onClose: closePanel,
                      onOpen: () => showEntry(panel),
                      onEdit: () => edit(panel),
                      onRate: (score) => rate(panel, score),
                      onComplete: () => finishEntry(panel),
                      onProgress: (value, {restart = false}) =>
                          saveQuickProgress(
                            context,
                            db,
                            panel,
                            value,
                            () => reloadEntry(panel.id),
                            restart: restart,
                            undoSeconds: prefs.undoSeconds,
                          ),
                    ),
                  ),
                ],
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
