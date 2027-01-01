import 'dart:io';
import 'dart:isolate';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:sqlite3/sqlite3.dart' show sqlite3, OpenMode;
import 'library.dart';
import 'library_filters.dart';
import 'appearance.dart';
import 'collection_store.dart';

part 'criteria_templates.dart';

extension Language on BuildContext {
  String tr(String ru, String en) =>
      Localizations.localeOf(this).languageCode == 'en' ? en : ru;
  List<String> get types =>
      tr('ru', 'en') == 'ru' ? categories : englishCategories;
  List<String> get states =>
      tr('ru', 'en') == 'ru' ? statuses : englishStatuses;
  Color get accent => Theme.of(this).colorScheme.primary;
  Color get muted => Theme.of(this).colorScheme.onSurfaceVariant;
}

const englishCategories = [
  'Films',
  'TV shows',
  'Animated films',
  'Animated series',
  'Anime',
  'Web films',
  'Web series',
  'Games',
  'Apps',
  'Books',
  'Manga',
  'Manhwa',
  'Light novels',
  'Manhua',
  'Other',
  'Music',
];
const englishStatuses = [
  'Planned',
  'In progress',
  'Completed',
  'On hold',
  'Dropped',
  'Revisiting',
];

class RatingRange {
  const RatingRange(this.end, this.tone, {this.name = '', this.hex = ''});
  final int end, tone;
  final String name, hex;

  Map<String, Object> get data => {
    'end': end,
    'tone': tone,
    'name': name,
    'hex': hex,
  };
}

const defaultRatingRanges = [
  RatingRange(20, 0),
  RatingRange(60, 1),
  RatingRange(99, 2),
  RatingRange(100, 3),
];

int ratingRangeIndex(List<RatingRange> scale, double score) {
  final point = (score * 10).round().clamp(0, 100);
  return scale.indexWhere((range) => point <= range.end);
}

int band(double score) => ratingRangeIndex(defaultRatingRanges, score);

String ratingRangeText(int start, int end) {
  final first = (start / 10).toStringAsFixed(1);
  return start == end ? first : '$first – ${(end / 10).toStringAsFixed(1)}';
}

enum CardSize {
  small(174),
  medium(210),
  large(265);

  const CardSize(this.width);
  final double width;
}

enum DashboardSection {
  pinned,
  goals,
  inProgress,
  thisWeek,
  queue,
  planned,
  recentlyAdded,
  recentlyRated,
  favourites;

  String label(BuildContext context) => switch (this) {
    pinned => context.tr('Закреплённая подборка', 'Pinned collection'),
    goals => context.tr('Цели', 'Goals'),
    inProgress => context.tr('Продолжить', 'Continue'),
    thisWeek => context.tr('На этой неделе', 'This week'),
    queue => context.tr('Смотреть дальше', 'Up next'),
    planned => context.tr('В планах', 'Planned'),
    recentlyAdded => context.tr('Недавно добавленные', 'Recently added'),
    recentlyRated => context.tr('Недавно оценённые', 'Recently rated'),
    favourites => context.tr('Избранное', 'Favourites'),
  };

  String get preferenceKey => 'dashboard_$name';

  IconData get icon => switch (this) {
    pinned => Icons.push_pin_outlined,
    goals => Icons.flag_outlined,
    inProgress => Icons.play_circle_outline,
    thisWeek => Icons.date_range_outlined,
    queue => Icons.playlist_play,
    planned => Icons.bookmark_border,
    recentlyAdded => Icons.history,
    recentlyRated => Icons.star_outline,
    favourites => Icons.favorite_border,
  };
}

class Preferences extends ChangeNotifier {
  final Library library;
  final values = <String, String>{};
  Preferences(this.library) {
    library.db.execute(
      'CREATE TABLE IF NOT EXISTS preferences (name TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
    _readValues();
  }
  late List<RatingRange> _ratingRanges = loadRatingRanges();
  List<RatingRange> get ratingRanges => _ratingRanges;

  void _readValues() {
    values
      ..clear()
      ..addAll({
        for (final row in library.db.select(
          'SELECT name,value FROM preferences',
        ))
          row['name'] as String: row['value'] as String,
      });
  }

  void reload() {
    _readValues();
    _ratingRanges = loadRatingRanges();
    notifyListeners();
  }

  List<RatingRange> loadRatingRanges({bool defaultsOnly = false}) {
    final stored = values['ratingRanges'];
    if (stored != null && !defaultsOnly) {
      try {
        final ranges = (jsonDecode(stored) as List).map((range) {
          final row = range as Map<String, dynamic>;
          return RatingRange(
            row['end'] as int,
            row['tone'] as int,
            name: row['name'] as String,
            hex: row['hex'] as String,
          );
        }).toList();
        if (validRatingRanges(ranges)) return List.unmodifiable(ranges);
      } on FormatException {
        // Fall back to the original ranges if the preference is malformed.
      } on TypeError {
        // Older versions do not store range objects.
      }
    }
    return List.unmodifiable([
      for (final range in defaultRatingRanges)
        RatingRange(
          range.end,
          range.tone,
          hex: values['color${range.tone}'] ?? '',
        ),
    ]);
  }

  bool validRatingRanges(List<RatingRange> ranges) {
    var previous = -1;
    for (final range in ranges) {
      if (range.end <= previous ||
          range.end > 100 ||
          range.tone < 0 ||
          range.tone > 3) {
        return false;
      }
      previous = range.end;
    }
    return previous == 100;
  }

  void setRatingRanges(List<RatingRange> ranges) {
    if (!validRatingRanges(ranges)) {
      throw ArgumentError('Invalid rating ranges');
    }
    final stored = jsonEncode(ranges.map((range) => range.data).toList());
    if (values['ratingRanges'] == stored) return;
    library.db.execute('INSERT OR REPLACE INTO preferences VALUES (?,?)', [
      'ratingRanges',
      stored,
    ]);
    values['ratingRanges'] = stored;
    _ratingRanges = List.unmodifiable(ranges);
    notifyListeners();
  }

  int ratingIndex(double score) => ratingRangeIndex(ratingRanges, score);
  String ratingLabel(int index) {
    final range = ratingRanges[index];
    final start = index == 0 ? 0 : ratingRanges[index - 1].end + 1;
    final text = ratingRangeText(start, range.end);
    return range.name.isEmpty ? text : '${range.name} · $text';
  }

  String get lang => values['lang'] ?? 'ru';
  String get mode => values['mode'] ?? 'dark';
  bool get startOnDashboard => values['startPage'] == 'dashboard';
  bool get compactMenu => values['compactMenu'] == 'true';
  bool get catalogPages => values['catalogNavigation'] == 'pages';
  static const catalogSizes = [5, 10, 20, 30, 50];
  int get catalogSize {
    final size = int.tryParse(values['catalogSize'] ?? '');
    return catalogSizes.contains(size) ? size! : 10;
  }

  int get undoSeconds =>
      (int.tryParse(values['undoSeconds'] ?? '') ?? 10).clamp(1, 60);
  String get libraryView => switch (values['view']) {
    'list' => 'list',
    'table' => 'table',
    _ => 'grid',
  };
  bool get list => libraryView == 'list';
  bool get ratingOnRight => values['ratingOnRight'] == 'true';
  BoxFit get coverFit => switch (values['coverFit']) {
    'contain' => BoxFit.contain,
    'fill' => BoxFit.fill,
    _ => BoxFit.cover,
  };
  CardSize get cardSize => switch (values['cardSize']) {
    'small' => CardSize.small,
    'large' => CardSize.large,
    _ => CardSize.medium,
  };
  int get cardSpacing =>
      (int.tryParse(values['cardSpacing'] ?? '') ?? 16).clamp(8, 24);
  bool get showYear => values['showYear'] != 'false';
  bool get showStatus => values['showStatus'] != 'false';
  bool get animateCards => values['animateCards'] != 'false';
  static const textSizes = [90, 100, 110, 120];
  int get textPercent {
    final size = int.tryParse(values['textPercent'] ?? '');
    return textSizes.contains(size) ? size! : 100;
  }

  InterfaceDensity get density =>
      InterfaceDensity.values
          .where((d) => d.name == values['density'])
          .firstOrNull ??
      InterfaceDensity.normal;
  LibraryCardStyle get cardStyle =>
      LibraryCardStyle.values
          .where((s) => s.name == values['cardStyle'])
          .firstOrNull ??
      LibraryCardStyle.rounded;
  VisualPalette get palette =>
      VisualPalette.values
          .where((palette) => palette.name == values['palette'])
          .firstOrNull ??
      VisualPalette.classic;
  static const trashPeriods = [0, 1, 7, 30, 90];
  int get trashDays {
    final stored = int.tryParse(values['trashDays'] ?? '');
    return trashPeriods.contains(stored) ? stored! : 0;
  }

  bool get dashboardSummary => values['dashboardSummary'] != 'false';
  int get dashboardLimit =>
      (int.tryParse(values['dashboardLimit'] ?? '') ?? 3).clamp(1, 6);
  int? get pinnedGroup => int.tryParse(values['dashboardPinnedGroup'] ?? '');
  void pinGroup(int? id) => set('dashboardPinnedGroup', id?.toString() ?? '');

  List<DashboardSection> get dashboardOrder {
    final stored = (values['dashboardOrder'] ?? '').split(',');
    final byName = {
      for (final section in DashboardSection.values) section.name: section,
    };
    return <DashboardSection>{
      if (!stored.contains(DashboardSection.pinned.name))
        DashboardSection.pinned,
      for (final name in stored) ?byName[name],
      ...DashboardSection.values,
    }.toList();
  }

  Map<String, FilterPreset> get savedFilters {
    try {
      final stored =
          jsonDecode(values['savedFilters'] ?? '{}') as Map<String, dynamic>;
      return stored.map(
        (name, data) =>
            MapEntry(name, FilterPreset.read(data as Map<String, dynamic>)),
      );
    } on FormatException {
      return {};
    } on TypeError {
      return {};
    }
  }

  void setSavedFilters(Map<String, FilterPreset> filters) => set(
    'savedFilters',
    jsonEncode(filters.map((name, filter) => MapEntry(name, filter.data))),
  );
  bool showDashboardSection(DashboardSection section) =>
      section == DashboardSection.pinned
      ? pinnedGroup != null
      : (values[section.preferenceKey] ??
                (section == DashboardSection.favourites ? 'false' : 'true')) ==
            'true';
  Color? get accent => readColor('accent');

  Color? readColor(String key) => parseColour(values[key]);

  static Color? parseColour(String? hex) {
    if (hex == null || !RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(hex)) return null;
    return Color(0xff000000 | int.parse(hex, radix: 16));
  }

  void set(String key, String value) {
    if (values[key] == value) return;
    library.db.execute('INSERT OR REPLACE INTO preferences VALUES (?,?)', [
      key,
      value,
    ]);
    values[key] = value;
    notifyListeners();
  }

  void saveDashboard(Map<String, String> changes) => saveAll(changes);

  void saveAll(Map<String, String> changes) {
    final db = library.db;
    db.execute('BEGIN IMMEDIATE');
    try {
      for (final entry in changes.entries) {
        db.execute('INSERT OR REPLACE INTO preferences VALUES (?,?)', [
          entry.key,
          entry.value,
        ]);
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    values.addAll(changes);
    notifyListeners();
  }

  Color shade(BuildContext context, int group, {bool onCover = false}) {
    return rangeShade(context, ratingRanges[group], onCover: onCover);
  }

  Color rangeShade(
    BuildContext context,
    RatingRange range, {
    bool onCover = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final custom = parseColour(range.hex);
    if (custom != null) return custom;
    final light = !onCover && scheme.brightness == Brightness.light;
    return [
      Color(light ? 0xffbe3027 : 0xffff665e),
      onCover ? const Color(0xfff3efe7) : scheme.onSurface,
      Color(light ? 0xff13754b : 0xff56ce8a),
      Color(light ? 0xff956200 : 0xffffce4d),
    ][range.tone];
  }

  Color score(BuildContext context, double value, {bool onCover = false}) =>
      shade(context, ratingIndex(value), onCover: onCover);
}

const periods = [10, 60, 180];

class Snapshots {
  final Directory folder;
  Snapshots(this.folder);
  Directory get output => Directory('${folder.path}/Backups');
  File slot(int minutes) => File('${output.path}/auto-$minutes.sqlite');
  Future<void> run({bool manual = false, DateTime? time}) async {
    final now = time ?? DateTime.now();
    final paths = manual
        ? ['${output.path}/Scorate-${now.microsecondsSinceEpoch}.sqlite']
        : [
            for (final minutes in periods)
              if (due(slot(minutes), minutes, now)) slot(minutes).path,
          ];
    if (paths.isEmpty) return;
    final source = '${folder.path}/library.sqlite';
    await output.create(recursive: true);
    await Isolate.run(() => writeSnapshots(source, paths));
  }

  bool due(File file, int minutes, DateTime now) {
    if (!file.existsSync()) return true;
    final elapsed = now.difference(file.lastModifiedSync());
    return elapsed.isNegative || elapsed.inMinutes >= minutes;
  }
}

void writeSnapshots(String source, List<String> paths) {
  configureStorage();
  final db = sqlite3.open(source, mode: OpenMode.readOnly);
  final staged = File(
    '${paths.first}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
  );
  try {
    db.execute('PRAGMA busy_timeout=5000');
    db.execute('VACUUM INTO ?', [staged.path]);
    for (final path in paths.skip(1)) {
      final temp = File('$path.$pid.tmp');
      try {
        staged.copySync(temp.path).renameSync(path);
      } finally {
        if (temp.existsSync()) temp.deleteSync();
      }
    }
    staged.renameSync(paths.first);
  } finally {
    db.dispose();
    if (staged.existsSync()) staged.deleteSync();
  }
}

class Settings extends StatelessWidget {
  final Preferences prefs;
  final Snapshots snapshots;
  final VoidCallback? manual;
  final bool failed;
  final Widget dataActions;
  final FocusNode searchFocus;
  const Settings(
    this.prefs,
    this.snapshots,
    this.manual,
    this.failed, {
    super.key,
    required this.dataActions,
    required this.searchFocus,
  });

  static Future<void> customizeHome(
    BuildContext context,
    Preferences prefs,
  ) async {
    final order = prefs.dashboardOrder;
    final t = context.tr;
    final groups = CollectionStore(prefs.library.db).all();
    int pinned = groups.any((g) => g.id == prefs.pinnedGroup)
        ? prefs.pinnedGroup!
        : 0;
    var summary = prefs.dashboardSummary;
    var limit = prefs.dashboardLimit;
    final visible = {
      for (final section in order) section: prefs.showDashboardSection(section),
    };
    String? error;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          insetPadding: const EdgeInsets.all(14),
          title: Text(t('Настроить главную', 'Customize Home')),
          content: SizedBox(
            width: 460,
            height: 530,
            child: ReorderableListView.builder(
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    hoverColor: Colors.transparent,
                    title: Text(t('Сводка библиотеки', 'Library at a glance')),
                    value: summary,
                    onChanged: (value) => update(() => summary = value),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            t('Записей в блоке', 'Entries per section'),
                          ),
                        ),
                        ControlMenu<int>(
                          tooltip: t('Записей в блоке', 'Entries per section'),
                          label: '$limit',
                          selected: limit,
                          menuWidth: 64,
                          options: [for (var n = 1; n <= 6; n++) (n, '$n')],
                          onSelected: (value) => update(() => limit = value),
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Text(
                    t(
                      'Перетащите блок за ручку справа, чтобы изменить порядок.',
                      'Drag the handles on the right to reorder sections.',
                    ),
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: context.muted),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
              buildDefaultDragHandles: false,
              itemCount: order.length,
              onReorderItem: (from, to) =>
                  update(() => order.insert(to, order.removeAt(from))),
              itemBuilder: (_, index) {
                final section = order[index];
                return Material(
                  key: ValueKey(section),
                  type: MaterialType.transparency,
                  child: Row(
                    children: [
                      Expanded(
                        child: section == DashboardSection.pinned
                            ? ControlMenu<int>(
                                tooltip: section.label(context),
                                selected: pinned,
                                fieldWidth: 320,
                                options: [
                                  (0, t('Не закреплять', 'None')),
                                  for (final group in groups)
                                    (group.id, group.name),
                                ],
                                onSelected: (value) =>
                                    update(() => pinned = value),
                              )
                            : CheckboxListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                dense: true,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: Text(section.label(context)),
                                value: visible[section],
                                onChanged: (value) =>
                                    update(() => visible[section] = value!),
                              ),
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: const MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: Padding(
                            padding: EdgeInsets.all(10),
                            child: Icon(Icons.drag_handle),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          actions: [
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            TextButton(
              onPressed: () => update(() {
                order
                  ..clear()
                  ..addAll(DashboardSection.values);
                for (final section in order) {
                  visible[section] = section != DashboardSection.favourites;
                }
                pinned = 0;
                summary = true;
                limit = 3;
              }),
              child: Text(t('Сбросить', 'Reset')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                try {
                  prefs.saveDashboard({
                    'dashboardOrder': order
                        .map((section) => section.name)
                        .join(','),
                    'dashboardSummary': '$summary',
                    'dashboardLimit': '$limit',
                    'dashboardPinnedGroup': pinned == 0 ? '' : '$pinned',
                    for (final section in order)
                      if (section != DashboardSection.pinned)
                        section.preferenceKey: '${visible[section]}',
                  });
                  Navigator.pop(context);
                } catch (_) {
                  update(
                    () => error = t(
                      'Не удалось сохранить настройки',
                      'Could not save settings',
                    ),
                  );
                }
              },
              child: Text(t('Сохранить', 'Save')),
            ),
          ],
        ),
      ),
    );
  }

  String hex(Color color) => color
      .toARGB32()
      .toRadixString(16)
      .padLeft(8, '0')
      .substring(2)
      .toUpperCase();
  Future<String?> chooseColor(
    BuildContext context,
    String title,
    Color color,
  ) async {
    final initial = hex(color);
    var hexValue = initial;
    var paletteSelection = 0;
    return showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final valid = RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(hexValue);
          return AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 330,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 18,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final hex in [
                          'F65047',
                          'D43424',
                          'E78541',
                          'FFCC40',
                          'F2F1EE',
                          '92999E',
                          '53CA80',
                          '007A53',
                          '5FBAE5',
                          '427BE9',
                          'AF89EE',
                          'EC72A4',
                        ])
                          InkWell(
                            onTap: () => update(() {
                              hexValue = hex;
                              paletteSelection++;
                            }),
                            child: Container(
                              width: 40,
                              height: 32,
                              color: Color(int.parse('ff$hex', radix: 16)),
                            ),
                          ),
                      ],
                    ),
                    TextFormField(
                      key: ValueKey(paletteSelection),
                      initialValue: hexValue,
                      onChanged: (value) => update(() => hexValue = value),
                      decoration: InputDecoration(
                        labelText: 'HEX',
                        prefixText: '#',
                        suffixIcon: valid
                            ? Icon(
                                Icons.square,
                                color: Color(
                                  int.parse('ff$hexValue', radix: 16),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, ''),
                child: Text(c.tr('По умолчанию', 'Default')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(c.tr('Отмена', 'Cancel')),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(c, hexValue) : null,
                child: Text(c.tr('Применить', 'Apply')),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> editRange(
    BuildContext context,
    List<RatingRange> draft,
    int index,
  ) async {
    final range = draft[index];
    final start = index == 0 ? 0 : draft[index - 1].end + 1;
    final last = index == draft.length - 1;
    final maxEnd = last ? 100 : draft[index + 1].end - 1;
    var upper = (range.end / 10).toStringAsFixed(1);
    var name = range.name;
    var hex = range.hex;
    final result = await showDialog<RatingRange>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final t = context.tr;
          final decimal = double.tryParse(upper.trim().replaceAll(',', '.'));
          final valid =
              last ||
              (decimal != null &&
                  RegExp(r'^\d{1,2}([.,]\d)?$').hasMatch(upper.trim()) &&
                  decimal >= start / 10 &&
                  decimal <= maxEnd / 10);
          final edited = RatingRange(
            range.end,
            range.tone,
            name: name,
            hex: hex,
          );
          return AlertDialog(
            title: Text(t('Настройка диапазона', 'Edit rating range')),
            content: SizedBox(
              width: 340,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    TextFormField(
                      initialValue: name,
                      maxLength: 32,
                      onChanged: (value) => name = value,
                      decoration: InputDecoration(
                        labelText: t(
                          'Название (необязательно)',
                          'Name (optional)',
                        ),
                      ),
                    ),
                    TextFormField(
                      initialValue: upper,
                      enabled: !last,
                      onChanged: (value) => update(() => upper = value),
                      decoration: InputDecoration(
                        labelText: t(
                          'Верхняя граница включительно',
                          'Upper bound, inclusive',
                        ),
                        helperText: last
                            ? t(
                                'Последний диапазон заканчивается на 10.0',
                                'The final range ends at 10.0',
                              )
                            : ratingRangeText(start, maxEnd),
                      ),
                    ),
                    OutlinedButton.icon(
                      icon: Icon(
                        Icons.square,
                        color: prefs.rangeShade(context, edited),
                      ),
                      label: Text(t('Цвет оценки', 'Rating colour')),
                      onPressed: () async {
                        final colour = await chooseColor(
                          context,
                          t('Цвет оценки', 'Rating colour'),
                          prefs.rangeShade(context, edited),
                        );
                        if (context.mounted && colour != null) {
                          update(() => hex = colour);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(t('Отмена', 'Cancel')),
              ),
              FilledButton(
                onPressed: valid
                    ? () => Navigator.pop(
                        context,
                        RatingRange(
                          last ? 100 : (decimal! * 10).round(),
                          range.tone,
                          name: name.trim(),
                          hex: hex,
                        ),
                      )
                    : null,
                child: Text(t('Применить', 'Apply')),
              ),
            ],
          );
        },
      ),
    );
    if (result != null) draft[index] = result;
  }

  Future<void> editRatingScale(BuildContext context) async {
    final draft = [...prefs.ratingRanges];
    final result = await showDialog<List<RatingRange>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final t = context.tr;
          return AlertDialog(
            insetPadding: const EdgeInsets.all(14),
            title: Text(t('Диапазоны оценок', 'Rating ranges')),
            content: SizedBox(
              width: 510,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      t(
                        'Шкала остаётся от 0 до 10. Разделяй диапазоны, чтобы добавить свои, и настрой границы, цвета и названия.',
                        'The scale remains 0 to 10. Split ranges to add your own, then set the bounds, colours and names.',
                      ),
                    ),
                    const Divider(),
                    for (int i = 0; i < draft.length; i++)
                      Builder(
                        builder: (context) {
                          final range = draft[i];
                          final start = i == 0 ? 0 : draft[i - 1].end + 1;
                          final interval = ratingRangeText(start, range.end);
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                            ),
                            leading: Icon(
                              Icons.square,
                              color: prefs.rangeShade(context, range),
                            ),
                            title: Text(
                              range.name.isEmpty ? interval : range.name,
                            ),
                            subtitle: range.name.isEmpty
                                ? null
                                : Text(interval),
                            onTap: () async {
                              await editRange(context, draft, i);
                              if (context.mounted) update(() {});
                            },
                            trailing: Wrap(
                              children: [
                                IconButton(
                                  tooltip: t(
                                    'Разделить диапазон',
                                    'Split range',
                                  ),
                                  onPressed: start == range.end
                                      ? null
                                      : () => update(() {
                                          draft.insert(
                                            i,
                                            RatingRange(
                                              (start + range.end) ~/ 2,
                                              range.tone,
                                              hex: range.hex,
                                            ),
                                          );
                                        }),
                                  icon: const Icon(Icons.add),
                                ),
                                IconButton(
                                  tooltip: t(
                                    'Удалить диапазон',
                                    'Remove range',
                                  ),
                                  onPressed: draft.length == 1
                                      ? null
                                      : () => update(() {
                                          draft.removeAt(i);
                                          if (i == draft.length) {
                                            final previous = draft.last;
                                            draft[i - 1] = RatingRange(
                                              100,
                                              previous.tone,
                                              name: previous.name,
                                              hex: previous.hex,
                                            );
                                          }
                                        }),
                                  icon: const Icon(Icons.remove),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => update(
                  () => draft
                    ..clear()
                    ..addAll(defaultRatingRanges),
                ),
                child: Text(t('Стандартные', 'Defaults')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(t('Отмена', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, draft),
                child: Text(t('Сохранить', 'Save')),
              ),
            ],
          );
        },
      ),
    );
    if (context.mounted && result != null) prefs.setRatingRanges(result);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    _SettingGroup section(
      IconData icon,
      String name,
      List<Widget> children, {
      String keywords = '',
    }) => _SettingGroup(icon, name, children, keywords);
    Widget option(
      String name,
      String key,
      String value,
      Map<String, String> labels,
    ) => _Setting(
      '$name ${labels.values.join(" ")}',
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          spacing: 12,
          children: [
            Expanded(child: Text(name)),
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: 226,
                  child: ControlMenu<String>(
                    fieldWidth: 226,
                    showCaption: false,
                    tooltip: name,
                    label: labels[value],
                    selected: value,
                    options: [for (final e in labels.entries) (e.key, e.value)],
                    onSelected: (v) => prefs.set(key, v),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    Widget toggle(String name, String key, bool value) => _Setting(
      name,
      SwitchListTile(
        contentPadding: const EdgeInsets.only(right: 6),
        hoverColor: Colors.transparent,
        dense: true,
        title: Text(name, style: Theme.of(context).textTheme.bodyMedium),
        value: value,
        onChanged: (enabled) => prefs.set(key, enabled.toString()),
      ),
    );
    return _SettingsSections(searchFocus, [
      section(Icons.palette_outlined, t('Интерфейс', 'Interface'), [
        option(
          t('Каталог', 'Catalogue'),
          'catalogNavigation',
          prefs.catalogPages ? 'pages' : 'scroll',
          {
            'pages': t('Страницы', 'Pages'),
            'scroll': t('Бесконечная прокрутка', 'Infinite scroll'),
          },
        ),
        option(
          t('Записей за раз', 'Entries per load'),
          'catalogSize',
          '${prefs.catalogSize}',
          {for (final n in Preferences.catalogSizes) '$n': '$n'},
        ),
        option(t('Тема', 'Theme'), 'mode', prefs.mode, {
          'dark': t('Тёмная', 'Dark'),
          'light': t('Светлая', 'Light'),
          'system': t('Системная', 'System'),
        }),
        _Setting(
          '${t("Палитра оформления цвет", "Colour palette color")} ${VisualPalette.values.map((p) => p.label(prefs.lang == "ru")).join(" ")}',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              Text(t('Палитра оформления', 'Colour palette')),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final palette in VisualPalette.values)
                      ChoiceChip(
                        key: ValueKey(palette),
                        label: Text(palette.label(prefs.lang == 'ru')),
                        avatar: Icon(
                          Icons.circle,
                          size: 18,
                          color: palette.accent(
                            Theme.of(context).brightness == Brightness.dark,
                          ),
                        ),
                        selected: prefs.palette == palette,
                        onSelected: (_) => prefs.set('palette', palette.name),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        option(
          t('Размер текста', 'Text size'),
          'textPercent',
          '${prefs.textPercent}',
          {for (final size in Preferences.textSizes) '$size': '$size%'},
        ),
        option(
          t('Плотность интерфейса', 'Interface density'),
          'density',
          prefs.density.name,
          {
            'compact': t('Компактная', 'Compact'),
            'normal': t('Обычная', 'Normal'),
            'spacious': t('Свободная', 'Spacious'),
          },
        ),
        option(t('Язык', 'Language'), 'lang', prefs.lang, {
          'ru': 'Русский',
          'en': 'English',
        }),
        option(
          t('Экран при запуске', 'Startup screen'),
          'startPage',
          prefs.startOnDashboard ? 'dashboard' : 'library',
          {
            'library': t('Библиотека', 'Library'),
            'dashboard': t('Главная', 'Home'),
          },
        ),
        _Setting(
          t('Акцентный цвет', 'Accent colour color'),
          Row(
            children: [
              Expanded(child: Text(t('Акцентный цвет', 'Accent colour'))),
              Tooltip(
                message: t('Акцентный цвет', 'Accent colour'),
                child: TextButton(
                  onPressed: () async {
                    final picked = await chooseColor(
                      context,
                      t('Акцентный цвет', 'Accent colour'),
                      prefs.accent ?? context.accent,
                    );
                    if (context.mounted && picked != null) {
                      prefs.set('accent', picked);
                    }
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 18,
                        color: prefs.accent ?? context.accent,
                      ),
                      Text(
                        '#${hex(prefs.accent ?? context.accent)}',
                        style: Theme.of(
                          context,
                        ).textTheme.labelMedium?.copyWith(color: context.muted),
                      ),
                      Icon(Icons.chevron_right, size: 16, color: context.muted),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ]),
      section(
        Icons.delete_outline,
        t('Удаление и корзина', 'Deletion and trash'),
        [
          Row(
            children: [
              Expanded(
                child: Text(
                  t('Время отмены удаления', 'Time to undo deletion'),
                ),
              ),
              Text(
                '${prefs.undoSeconds} ${t("с", "s")}',
                style: TextStyle(
                  color: context.accent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          Slider(
            min: 1,
            max: 60,
            divisions: 59,
            value: prefs.undoSeconds.toDouble(),
            label: '${prefs.undoSeconds}',
            onChanged: (v) => prefs.set('undoSeconds', v.round().toString()),
          ),
          option(
            t('Очищать корзину через', 'Clear trash after'),
            'trashDays',
            '${prefs.trashDays}',
            {
              '0': t('Никогда', 'Never'),
              '1': t('1 день', '1 day'),
              '7': t('7 дней', '7 days'),
              '30': t('30 дней', '30 days'),
              '90': t('90 дней', '90 days'),
            },
          ),
          if (prefs.trashDays > 0)
            Text(
              t(
                'Когда Scorate открыт, просроченные записи удаляются из корзины без возможности восстановления из неё.',
                'While Scorate is open, expired entries are permanently removed from Trash.',
              ),
              style: TextStyle(color: context.muted),
            ),
        ],
        keywords: t(
          'время отмены удаления очищать корзину',
          'time undo deletion clear trash',
        ),
      ),
      section(
        Icons.grid_view,
        t('Внешний вид библиотеки', 'Library appearance'),
        [
          option(
            t('Вид библиотеки', 'Library view'),
            'view',
            prefs.libraryView,
            {
              'grid': t('Обложки', 'Covers'),
              'list': t('Список', 'List'),
              'table': t('Таблица', 'Table'),
            },
          ),
          toggle(
            t('Поменять оценку и сердце местами', 'Swap rating and heart'),
            'ratingOnRight',
            prefs.ratingOnRight,
          ),
          option(
            t('Подгонка обложек', 'Cover fit'),
            'coverFit',
            prefs.coverFit.name,
            {
              'cover': t('Заполнить', 'Fill frame'),
              'contain': t('Вписать', 'Fit inside'),
              'fill': t('Растянуть', 'Stretch'),
            },
          ),
          option(
            t('Размер карточек', 'Card size'),
            'cardSize',
            prefs.cardSize.name,
            {
              'small': t('Маленький', 'Small'),
              'medium': t('Средний', 'Medium'),
              'large': t('Большой', 'Large'),
            },
          ),
          option(
            t('Стиль карточек', 'Card style'),
            'cardStyle',
            prefs.cardStyle.name,
            {
              'rounded': t('Скруглённые', 'Rounded'),
              'square': t('Прямые углы', 'Square corners'),
              'flat': t('Без рамки', 'Borderless'),
            },
          ),
          _Setting(
            t(
              'расстояние между карточками отступы карточек',
              'card spacing gaps',
            ),
            Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        t('Расстояние между карточками', 'Card spacing'),
                      ),
                    ),
                    Text('${prefs.cardSpacing} px'),
                  ],
                ),
                Slider(
                  min: 8,
                  max: 24,
                  divisions: 8,
                  value: prefs.cardSpacing.toDouble(),
                  label: '${prefs.cardSpacing} px',
                  onChanged: (v) =>
                      prefs.set('cardSpacing', v.round().toString()),
                ),
              ],
            ),
          ),
          toggle(t('Показывать год', 'Show year'), 'showYear', prefs.showYear),
          toggle(
            t('Показывать статус', 'Show status'),
            'showStatus',
            prefs.showStatus,
          ),
          toggle(
            t('Анимации карточек', 'Card animations'),
            'animateCards',
            prefs.animateCards,
          ),
        ],
      ),
      section(
        Icons.home_outlined,
        t('Блоки главной', 'Home sections'),
        [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => customizeHome(context, prefs),
              icon: const Icon(Icons.reorder),
              label: Text(t('Настроить главную', 'Customize Home')),
            ),
          ),
          for (final section in prefs.dashboardOrder)
            if (section != DashboardSection.pinned)
              toggle(
                section.label(context),
                section.preferenceKey,
                prefs.showDashboardSection(section),
              ),
        ],
        keywords: t(
          'настроить главную порядок закрепить подборку записей в блоке сводка',
          'customize home order pin collection entries per section summary',
        ),
      ),
      section(
        Icons.star_outline,
        t('Оценки', 'Ratings'),
        [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 10),
            leading: const Icon(Icons.checklist),
            title: Text(t('Шаблоны критериев', 'Rating templates')),
            subtitle: Text(
              t(
                'Названия и веса по категориям',
                'Names and weights by category',
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => editCriteriaTemplate(context, prefs),
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 10),
            onTap: () => editRatingScale(context),
            leading: const Icon(Icons.tune),
            title: Text(
              t('Настроить диапазоны оценок', 'Configure rating ranges'),
            ),
            subtitle: Text(
              t(
                'Диапазонов: ${prefs.ratingRanges.length}',
                'Ranges: ${prefs.ratingRanges.length}',
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
          ),
        ],
        keywords: t(
          'настроить диапазоны оценок шаблоны критериев веса по категориям',
          'configure rating ranges templates criteria weights category',
        ),
      ),
      section(
        Icons.backup_outlined,
        t('Резервные копии', 'Backups'),
        [
          Text(
            t(
              'Пока приложение открыто, обновляются три отдельные копии.',
              'Three separate snapshots are updated while the app is running.',
            ),
          ),
          for (final n in periods)
            Builder(
              builder: (c) {
                final file = snapshots.slot(n);
                final stamp = file.existsSync()
                    ? file.lastModifiedSync().toString().substring(0, 16)
                    : '—';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(child: Text('$n ${t("мин", "min")}')),
                      Text(stamp, style: TextStyle(color: context.muted)),
                    ],
                  ),
                );
              },
            ),
          SelectableText(
            snapshots.output.path,
            style: TextStyle(color: context.muted),
          ),
          if (failed)
            Text(
              t(
                'Ошибка копирования. Проверьте место на диске и права доступа.',
                'Backup failed. Check disk space and permissions.',
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: manual,
                child: Text(t('Создать копию', 'Back up now')),
              ),
              OutlinedButton(
                onPressed: () async {
                  try {
                    await snapshots.output.create(recursive: true);
                    await Process.start('explorer.exe', [
                      snapshots.output.absolute.path.replaceAll('/', '\\'),
                    ]);
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            t('Не удалось открыть папку', 'Cannot open folder'),
                          ),
                        ),
                      );
                    }
                  }
                },
                child: Text(t('Открыть папку', 'Open folder')),
              ),
            ],
          ),
        ],
        keywords: t(
          'создать копию открыть папку бэкап',
          'back up now snapshots open folder',
        ),
      ),
      section(
        Icons.import_export,
        t('Перенос библиотеки', 'Library transfer'),
        [dataActions],
        keywords: t(
          'импорт экспорт восстановить базу данных файл csv json sqlite letterboxd',
          'import export restore database file csv json sqlite letterboxd',
        ),
      ),
    ]);
  }
}

class _Setting extends StatelessWidget {
  const _Setting(this.label, this.child);
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

class _SettingGroup {
  const _SettingGroup(this.icon, this.title, this.rows, this.keywords);
  final IconData icon;
  final String title, keywords;
  final List<Widget> rows;

  SectionCard? filtered(List<String> terms) {
    bool matches(String label) {
      final text = searchKey('$title $label');
      return terms.every(text.contains);
    }

    final visible = matches(keywords)
        ? rows
        : [
            for (final row in rows)
              if (row is _Setting && matches(row.label)) row,
          ];
    if (visible.isEmpty) return null;
    return SectionCard(
      title: title,
      icon: icon,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: visible,
      ),
    );
  }
}

class _SettingsSections extends StatefulWidget {
  const _SettingsSections(this.focus, this.sections);
  final FocusNode focus;
  final List<_SettingGroup> sections;
  @override
  State<_SettingsSections> createState() => _SettingsSectionsState();
}

class _SettingsSectionsState extends State<_SettingsSections> {
  final query = TextEditingController();
  final scroll = ScrollController();
  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  void refresh() {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {});
  }

  void clear() {
    query.clear();
    refresh();
    widget.focus.requestFocus();
  }

  late final anchors = List.generate(
    widget.sections.length,
    (_) => GlobalKey(),
  );
  @override
  Widget build(BuildContext context) {
    final jump = context.tr('Перейти к разделу', 'Jump to section');
    final terms = searchKey(query.text).split(RegExp(r'\s+'));
    final visible = [
      for (final (i, group) in widget.sections.indexed)
        if (group.filtered(terms) case final card?) (i, card),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: CallbackShortcuts(
                bindings: {
                  if (query.text.isNotEmpty)
                    const SingleActivator(LogicalKeyboardKey.escape): clear,
                  const SingleActivator(
                    LogicalKeyboardKey.keyF,
                    control: true,
                  ): () {
                    widget.focus.requestFocus();
                    query.selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: query.text.length,
                    );
                  },
                },
                child: TextField(
                  key: const ValueKey('settings-search'),
                  focusNode: widget.focus,
                  controller: query,
                  onChanged: (_) => refresh(),
                  decoration: InputDecoration(
                    hintText: MediaQuery.sizeOf(context).width < 540
                        ? context.tr('Поиск', 'Search')
                        : context.tr('Поиск по настройкам', 'Search settings'),
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 12,
                    ),
                    prefixIcon: const Icon(Icons.search, size: 19),
                    suffixIcon: query.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: context.tr(
                              'Очистить поиск',
                              'Clear search',
                            ),
                            onPressed: clear,
                            icon: const Icon(Icons.close, size: 18),
                          ),
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width < 540 ? 158 : 230,
              ),
              child: ControlMenu<int>(
                tooltip: jump,
                label: MediaQuery.sizeOf(context).width < 540
                    ? context.tr('Разделы', 'Sections')
                    : jump,
                icon: Icons.format_list_bulleted,
                options: [
                  for (final (i, card) in widget.sections.indexed)
                    (i, card.title),
                ],
                onSelected: (i) {
                  if (query.text.isNotEmpty) {
                    query.clear();
                    refresh();
                  }
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    final target = anchors[i].currentContext;
                    if (target != null) {
                      Scrollable.ensureVisible(
                        target,
                        duration: motion(context, 220),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  });
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: SingleChildScrollView(
            controller: scroll,
            padding: const EdgeInsets.only(bottom: 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 30),
                    child: Center(
                      child: Text(
                        context.tr(
                          'Таких настроек нет',
                          'No matching settings',
                        ),
                        style: TextStyle(color: context.muted),
                      ),
                    ),
                  ),
                for (final (i, card) in visible)
                  KeyedSubtree(key: anchors[i], child: card),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
