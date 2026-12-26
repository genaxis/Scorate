import 'dart:io';
import 'dart:isolate';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3, OpenMode;
import 'library.dart';
import 'library_filters.dart';
import 'appearance.dart';

extension Language on BuildContext {
  String tr(String ru, String en) =>
      Localizations.localeOf(this).languageCode == 'en' ? en : ru;
  List<String> get types => tr('ru', 'en') == 'ru'
      ? categories
      : const [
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
  List<String> get states => tr('ru', 'en') == 'ru'
      ? statuses
      : const [
          'Planned',
          'In progress',
          'Completed',
          'On hold',
          'Dropped',
          'Revisiting',
        ];
  Color get accent => Theme.of(this).colorScheme.primary;
  Color get muted => Theme.of(this).colorScheme.onSurfaceVariant;
}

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
  inProgress,
  planned,
  recentlyAdded,
  recentlyRated,
  favourites;

  String label(BuildContext context) => switch (this) {
    inProgress => context.tr('В процессе', 'In progress'),
    planned => context.tr('В планах', 'Planned'),
    recentlyAdded => context.tr('Недавно добавленные', 'Recently added'),
    recentlyRated => context.tr('Недавно оценённые', 'Recently rated'),
    favourites => context.tr('Избранное', 'Favourites'),
  };

  String get preferenceKey => 'dashboard_$name';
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
  int get undoSeconds =>
      (int.tryParse(values['undoSeconds'] ?? '') ?? 10).clamp(1, 60);
  bool get list => values['view'] == 'list';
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

  List<DashboardSection> get dashboardOrder {
    final stored = (values['dashboardOrder'] ?? '').split(',');
    final byName = {
      for (final section in DashboardSection.values) section.name: section,
    };
    return <DashboardSection>{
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
      (values[section.preferenceKey] ??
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
  const Settings(
    this.prefs,
    this.snapshots,
    this.manual,
    this.failed, {
    super.key,
    required this.dataActions,
  });

  Future<void> orderHome(BuildContext context) async {
    final order = prefs.dashboardOrder;
    final t = context.tr;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(t('Порядок блоков главной', 'Home section order')),
          content: SizedBox(
            width: 410,
            height: 245,
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: order.length,
              onReorderItem: (from, to) =>
                  update(() => order.insert(to, order.removeAt(from))),
              itemBuilder: (_, index) => ListTile(
                key: ValueKey(order[index]),
                title: Text(order[index].label(context)),
                trailing: ReorderableDragStartListener(
                  index: index,
                  child: const MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(t('Сохранить', 'Save')),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && context.mounted) {
      prefs.set(
        'dashboardOrder',
        order.map((section) => section.name).join(','),
      );
    }
  }

  Future<String?> chooseColor(
    BuildContext context,
    String title,
    Color color,
  ) async {
    final initial = color
        .toARGB32()
        .toRadixString(16)
        .substring(2)
        .toUpperCase();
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
                            contentPadding: EdgeInsets.zero,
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
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 10),
      child: Text(
        text,
        style: TextStyle(
          color: context.accent,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.2,
        ),
      ),
    );
    Widget option(
      String name,
      String key,
      String value,
      Map<String, String> labels,
    ) => Row(
      children: [
        Expanded(child: Text(name)),
        ControlMenu<String>(
          tooltip: name,
          label: labels[value],
          selected: value,
          options: [for (final e in labels.entries) (e.key, e.value)],
          onSelected: (v) => prefs.set(key, v),
        ),
      ],
    );
    Widget toggle(String name, String key, bool value) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(name),
      value: value,
      onChanged: (enabled) => prefs.set(key, enabled.toString()),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        label(t('ИНТЕРФЕЙС', 'INTERFACE')),
        option(t('Тема', 'Theme'), 'mode', prefs.mode, {
          'dark': t('Тёмная', 'Dark'),
          'light': t('Светлая', 'Light'),
          'system': t('Системная', 'System'),
        }),
        option(
          t('Палитра оформления', 'Colour palette'),
          'palette',
          prefs.palette.name,
          {
            for (final palette in VisualPalette.values)
              palette.name: palette.label(prefs.lang == 'ru'),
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
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(t('Акцентный цвет', 'Accent colour')),
          trailing: Icon(Icons.square, color: prefs.accent ?? context.accent),
          onTap: () async {
            final picked = await chooseColor(
              context,
              t('Акцентный цвет', 'Accent colour'),
              prefs.accent ?? context.accent,
            );
            if (context.mounted && picked != null) prefs.set('accent', picked);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(t('Время отмены удаления', 'Time to undo deletion')),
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
        const Divider(),
        label(t('ВНЕШНИЙ ВИД БИБЛИОТЕКИ', 'LIBRARY APPEARANCE')),
        option(
          t('Вид библиотеки', 'Library view'),
          'view',
          prefs.list ? 'list' : 'grid',
          {'grid': t('Обложки', 'Covers'), 'list': t('Список', 'List')},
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
        Row(
          children: [
            Expanded(
              child: Text(t('Расстояние между карточками', 'Card spacing')),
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
          onChanged: (v) => prefs.set('cardSpacing', v.round().toString()),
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
        const Divider(),
        label(t('БЛОКИ ГЛАВНОЙ', 'HOME SECTIONS')),
        TextButton.icon(
          onPressed: () => orderHome(context),
          icon: const Icon(Icons.reorder),
          label: Text(t('Порядок блоков', 'Section order')),
        ),
        for (final section in prefs.dashboardOrder)
          toggle(
            section.label(context),
            section.preferenceKey,
            prefs.showDashboardSection(section),
          ),
        const Divider(),
        label(t('ОЦЕНКИ', 'RATINGS')),
        ListTile(
          contentPadding: EdgeInsets.zero,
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
        const Divider(),
        label(t('РЕЗЕРВНЫЕ КОПИИ', 'BACKUPS')),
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
                child: Text('$n ${t("мин", "min")}     $stamp'),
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
        const Divider(),
        label(t('ПЕРЕНОС БИБЛИОТЕКИ', 'LIBRARY TRANSFER')),
        dataActions,
      ],
    );
  }
}
