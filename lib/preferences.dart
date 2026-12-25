import 'dart:io';
import 'dart:isolate';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3, OpenMode;
import 'library.dart';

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

int band(double score) {
  final n = (score * 10).round();
  return n <= 20
      ? 0
      : n <= 60
      ? 1
      : n < 100
      ? 2
      : 3;
}

const ranges = ['0.0 – 2.0', '2.1 – 6.0', '6.1 – 9.9', '10.0'];

class Preferences extends ChangeNotifier {
  final Library library;
  final values = <String, String>{};
  Preferences(this.library) {
    library.db.execute(
      'CREATE TABLE IF NOT EXISTS preferences (name TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
    for (final row in library.db.select('SELECT * FROM preferences')) {
      values[row['name']] = row['value'];
    }
  }
  String get lang => values['lang'] ?? 'ru';
  String get mode => values['mode'] ?? 'dark';
  int get undoSeconds =>
      (int.tryParse(values['undoSeconds'] ?? '') ?? 10).clamp(1, 60);
  bool get list => values['view'] == 'list';
  void set(String key, String value) {
    library.db.execute('INSERT OR REPLACE INTO preferences VALUES (?,?)', [
      key,
      value,
    ]);
    values[key] = value;
    notifyListeners();
  }

  Color shade(BuildContext context, int group) {
    final scheme = Theme.of(context).colorScheme;
    final rgb = int.tryParse(values['color$group'] ?? '', radix: 16);
    if (rgb != null) return Color(0xff000000 | rgb);
    final light = scheme.brightness == Brightness.light;
    return [
      Color(light ? 0xffbe3027 : 0xffff665e),
      scheme.onSurface,
      Color(light ? 0xff13754b : 0xff56ce8a),
      Color(light ? 0xff956200 : 0xffffce4d),
    ][group];
  }

  Color score(BuildContext context, double value) =>
      shade(context, band(value));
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
  const Settings(
    this.prefs,
    this.snapshots,
    this.manual,
    this.failed, {
    super.key,
  });
  Future<void> choose(BuildContext context, int index) async {
    final initial = prefs
        .shade(context, index)
        .toARGB32()
        .toRadixString(16)
        .substring(2)
        .toUpperCase();
    final input = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final valid = RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(input.text);
          return AlertDialog(
            title: Text(ranges[index]),
            content: SizedBox(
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
                          onTap: () => update(() => input.text = hex),
                          child: Container(
                            width: 40,
                            height: 32,
                            color: Color(int.parse('ff$hex', radix: 16)),
                          ),
                        ),
                    ],
                  ),
                  TextField(
                    controller: input,
                    onChanged: (_) => update(() {}),
                    decoration: InputDecoration(
                      labelText: 'HEX',
                      prefixText: '#',
                      suffixIcon: valid
                          ? Icon(
                              Icons.square,
                              color: Color(
                                int.parse('ff${input.text}', radix: 16),
                              ),
                            )
                          : null,
                    ),
                  ),
                ],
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
                onPressed: valid ? () => Navigator.pop(c, input.text) : null,
                child: Text(c.tr('Применить', 'Apply')),
              ),
            ],
          );
        },
      ),
    );
    if (result != null) prefs.set('color$index', result);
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
        DropdownButton<String>(
          value: value,
          items: [
            for (final e in labels.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) => prefs.set(key, v!),
        ),
      ],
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
        option(t('Язык', 'Language'), 'lang', prefs.lang, {
          'ru': 'Русский',
          'en': 'English',
        }),
        option(
          t('Вид библиотеки', 'Library view'),
          'view',
          prefs.list ? 'list' : 'grid',
          {'grid': t('Обложки', 'Covers'), 'list': t('Список', 'List')},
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
        const Divider(),
        label(t('ЦВЕТА ОЦЕНОК', 'RATING COLOURS')),
        for (int i = 0; i < 4; i++)
          ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: () => choose(context, i),
            leading: Icon(
              Icons.square,
              size: 18,
              color: prefs.shade(context, i),
            ),
            title: Text(
              ranges[i],
              style: TextStyle(
                color: prefs.shade(context, i),
                fontWeight: FontWeight.w600,
              ),
            ),
            trailing: Text(t('Изменить', 'Change')),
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
      ],
    );
  }
}
