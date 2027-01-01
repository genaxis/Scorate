import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'appearance.dart';
import 'library_filters.dart';
import 'preferences.dart';

Future<String?> askLibraryName(
  BuildContext context,
  String title, {
  String initial = '',
}) {
  var name = initial.trim();
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          autofocus: true,
          initialValue: initial,
          decoration: InputDecoration(
            labelText: context.tr('Название', 'Name'),
          ),
          onChanged: (value) => update(() => name = value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Отмена', 'Cancel')),
          ),
          FilledButton(
            onPressed: name.isEmpty ? null : () => Navigator.pop(context, name),
            child: Text(context.tr('Сохранить', 'Save')),
          ),
        ],
      ),
    ),
  );
}

String minimumLabel(BuildContext context, double score) {
  final value = score.toString().replaceFirst(RegExp(r'\.0$'), '');
  return context.tr('Оценка от $value', 'Rating ≥ $value');
}

String addedLabel(BuildContext context, int days) =>
    context.tr('Добавлено за $days дн.', 'Added in last $days days');

String idleLabel(BuildContext context, int days) =>
    context.tr('Без изменений ≥ $days дн.', 'Unchanged ≥ $days days');

List<String> sortLabels(BuildContext context) {
  final t = context.tr;
  return [
    t('Недавно изменённые', 'Recently updated'),
    t('Оценка ↓', 'Rating ↓'),
    t('Оценка ↑', 'Rating ↑'),
    t('Название', 'Title'),
    t('Год ↓', 'Year ↓'),
    t('Название ↓', 'Title ↓'),
    t('Год ↑', 'Year ↑'),
    t('Давно изменённые', 'Least recently updated'),
    t('Статус ↑', 'Status ↑'),
    t('Статус ↓', 'Status ↓'),
    t('Прогресс ↓', 'Progress ↓'),
    t('Прогресс ↑', 'Progress ↑'),
  ];
}

String filterSummary(BuildContext context, FilterPreset preset) {
  final parts = <String>[];
  if (preset.category >= 0) parts.add(context.types[preset.category]);
  if (preset.query.isNotEmpty) parts.add('“${preset.query}”');
  if (preset.favorite) parts.add(context.tr('Избранное', 'Favourites'));
  if (preset.status == Filters.continuing) {
    parts.add(
      context.tr('В процессе или повторно', 'In progress or revisiting'),
    );
  } else if (preset.status >= 0 && preset.status < context.states.length) {
    parts.add(context.states[preset.status]);
  }
  if (preset.tags.isNotEmpty) parts.add(preset.tags.join(', '));
  if (preset.minScore != null) {
    parts.add(minimumLabel(context, preset.minScore!));
  }
  if (preset.addedDays != null) {
    parts.add(addedLabel(context, preset.addedDays!));
  }
  if (preset.idleDays != null) parts.add(idleLabel(context, preset.idleDays!));
  if (preset.sort != 0) {
    parts.add(sortLabels(context)[preset.sort]);
  }
  return parts.isEmpty
      ? context.tr('Без условий', 'No conditions')
      : parts.join(' · ');
}

Future<FilterPreset?> manageSavedFilters(
  BuildContext context,
  Preferences prefs,
  FilterPreset current,
) => showDialog<FilterPreset>(
  context: context,
  builder: (context) => StatefulBuilder(
    builder: (context, update) {
      final t = context.tr;
      final filters = prefs.savedFilters;
      return AlertDialog(
        title: Text(t('Сохранённые фильтры', 'Saved filters')),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (filters.isEmpty)
                Text(
                  t('Сохранённых фильтров пока нет.', 'No saved filters yet.'),
                ),
              for (final entry in filters.entries)
                ListTile(
                  title: Row(
                    children: [
                      Expanded(child: Text(entry.key)),
                      if (entry.value.sameAs(current))
                        Tooltip(
                          message: t('Точное совпадение', 'Exact match'),
                          child: Icon(
                            Icons.check_circle,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                  subtitle: Text(filterSummary(context, entry.value)),
                  onTap: () => Navigator.pop(context, entry.value),
                  trailing: Wrap(
                    spacing: 0,
                    children: [
                      IconButton(
                        tooltip: t('Переименовать фильтр', 'Rename filter'),
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () async {
                          final name = await askLibraryName(
                            context,
                            t('Переименовать фильтр', 'Rename filter'),
                            initial: entry.key,
                          );
                          if (name == null ||
                              !context.mounted ||
                              name == entry.key) {
                            return;
                          }
                          if (prefs.savedFilters.containsKey(name)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  t(
                                    'Такое название уже есть',
                                    'That name already exists',
                                  ),
                                ),
                              ),
                            );
                            return;
                          }
                          final renamed = {...prefs.savedFilters}
                            ..remove(entry.key);
                          renamed[name] = entry.value;
                          update(() => prefs.setSavedFilters(renamed));
                        },
                      ),
                      IconButton(
                        tooltip: t(
                          'Обновить текущими условиями',
                          'Update with current conditions',
                        ),
                        icon: const Icon(Icons.sync),
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (dialogContext) => AlertDialog(
                              title: Text(
                                t('Обновить фильтр?', 'Update filter?'),
                              ),
                              content: Text(
                                t(
                                  'Текущие условия заменят сохранённые для «${entry.key}».',
                                  'Current conditions will replace the saved ones for “${entry.key}”.',
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(dialogContext, false),
                                  child: Text(t('Отмена', 'Cancel')),
                                ),
                                FilledButton(
                                  onPressed: () =>
                                      Navigator.pop(dialogContext, true),
                                  child: Text(t('Обновить', 'Update')),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true && context.mounted) {
                            update(
                              () => prefs.setSavedFilters({
                                ...prefs.savedFilters,
                                entry.key: current,
                              }),
                            );
                          }
                        },
                      ),
                      IconButton(
                        tooltip: t('Удалить фильтр', 'Delete filter'),
                        onPressed: () => update(
                          () => prefs.setSavedFilters(
                            {...prefs.savedFilters}..remove(entry.key),
                          ),
                        ),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Закрыть', 'Close')),
          ),
          FilledButton(
            onPressed: () async {
              final name = await askLibraryName(
                context,
                t('Сохранить текущий фильтр', 'Save current filter'),
              );
              if (name != null && context.mounted) {
                if (prefs.savedFilters.containsKey(name)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        t(
                          'Такое название уже есть',
                          'That name already exists',
                        ),
                      ),
                    ),
                  );
                  return;
                }
                update(
                  () => prefs.setSavedFilters({
                    ...prefs.savedFilters,
                    name: current,
                  }),
                );
              }
            },
            child: Text(t('Сохранить текущий', 'Save current')),
          ),
        ],
      );
    },
  ),
);

Future<void> showTrash(
  BuildContext context,
  Library library,
  VoidCallback reload, {
  int retentionDays = 0,
}) => showDialog<void>(
  context: context,
  builder: (context) => StatefulBuilder(
    builder: (context, update) {
      final t = context.tr;
      final entries = library.trash();
      return AlertDialog(
        title: Text(t('Корзина', 'Trash')),
        content: SizedBox(
          width: 460,
          child: entries.isEmpty
              ? Text(t('Корзина пуста.', 'Trash is empty.'))
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: entries.length,
                  itemBuilder: (_, index) {
                    final item = entries[index];
                    final expiry = retentionDays == 0
                        ? null
                        : DateTime.fromMicrosecondsSinceEpoch(
                            item.updated,
                          ).add(Duration(days: retentionDays));
                    final date = expiry == null
                        ? null
                        : MaterialLocalizations.of(
                            context,
                          ).formatShortDate(expiry);
                    return ListTile(
                      title: Text(item.title),
                      subtitle: Text(
                        [
                          _entryLabel(context, item),
                          if (date != null)
                            t('Очистится с $date', 'Expires on $date'),
                        ].join(' · '),
                      ),
                      trailing: IconButton(
                        tooltip: t('Восстановить запись', 'Restore entry'),
                        icon: const Icon(Icons.restore),
                        onPressed: () {
                          try {
                            library.restoreEntries({item.id: item.updated});
                            reload();
                            update(() {});
                          } catch (_) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  t(
                                    'Не удалось восстановить запись',
                                    'Could not restore entry',
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Закрыть', 'Close')),
          ),
        ],
      );
    },
  ),
);

typedef SelectedChanges = ({
  int? status,
  bool? favorite,
  Set<String> add,
  Set<String> remove,
});

Future<SelectedChanges?> editSelected(BuildContext context, int count) {
  int? status;
  bool? favorite;
  var added = '', removed = '';
  Set<String> tags(String text) => text
      .split(',')
      .map((tag) => tag.trim())
      .where((tag) => tag.isNotEmpty)
      .toSet();
  return showDialog<SelectedChanges>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final t = context.tr;
        final unchanged = t('Без изменений', 'Leave unchanged');
        return AlertDialog(
          title: Text(t('Изменить выбранные: $count', 'Edit selected: $count')),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                ControlMenu<int>(
                  fieldWidth: 320,
                  selected: status ?? -1,
                  tooltip: t('Статус', 'Status'),
                  options: [
                    (-1, unchanged),
                    for (final (index, label) in context.states.indexed)
                      (index, label),
                  ],
                  onSelected: (value) =>
                      update(() => status = value == -1 ? null : value),
                ),
                ControlMenu<int>(
                  fieldWidth: 320,
                  selected: favorite == null
                      ? -1
                      : favorite == true
                      ? 1
                      : 0,
                  tooltip: t('Избранное', 'Favourites'),
                  options: [
                    (-1, unchanged),
                    (1, t('Добавить', 'Add')),
                    (0, t('Убрать', 'Remove')),
                  ],
                  onSelected: (value) =>
                      update(() => favorite = value == -1 ? null : value == 1),
                ),
                TextField(
                  decoration: InputDecoration(
                    labelText: t(
                      'Добавить теги через запятую',
                      'Add comma-separated tags',
                    ),
                  ),
                  onChanged: (value) => update(() => added = value),
                ),
                TextField(
                  decoration: InputDecoration(
                    labelText: t(
                      'Убрать теги через запятую',
                      'Remove comma-separated tags',
                    ),
                  ),
                  onChanged: (value) => update(() => removed = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed:
                  status == null &&
                      favorite == null &&
                      tags(added).isEmpty &&
                      tags(removed).isEmpty
                  ? null
                  : () => Navigator.pop(context, (
                      status: status,
                      favorite: favorite,
                      add: tags(added),
                      remove: tags(removed),
                    )),
              child: Text(t('Применить', 'Apply')),
            ),
          ],
        );
      },
    ),
  );
}

String _entryLabel(BuildContext context, Entry entry) => [
  context.types[entry.category],
  if (entry.year.isNotEmpty) entry.year,
  context.states[entry.status],
  if (entry.score != null) entry.score!.toStringAsFixed(1),
].join(' · ');

Future<(Entry, Entry)?> chooseDuplicates(
  BuildContext context,
  List<List<Entry>> groups,
) async {
  final group = await showDialog<List<Entry>>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Возможные дубликаты', 'Possible duplicates')),
      content: SizedBox(
        width: 460,
        child: groups.isEmpty
            ? Text(
                context.tr(
                  'Похожих названий в одной категории нет.',
                  'No matching titles in the same category.',
                ),
              )
            : ListView.builder(
                shrinkWrap: true,
                itemCount: groups.length,
                itemBuilder: (_, index) {
                  final group = groups[index];
                  return ListTile(
                    title: Text(group.first.title),
                    subtitle: Text(
                      '${context.types[group.first.category]} · ${group.length}',
                    ),
                    onTap: () => Navigator.pop(context, group),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Закрыть', 'Close')),
        ),
      ],
    ),
  );
  if (group == null || !context.mounted) return null;
  Entry? kept, removed;
  return showDialog<(Entry, Entry)>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final t = context.tr;
        Widget picker(
          String label,
          Entry? value,
          ValueChanged<Entry?> changed,
        ) => ControlMenu<Entry>(
          fieldWidth: 320,
          selected: value,
          tooltip: label,
          options: [
            for (final (index, item) in group.indexed)
              (
                item,
                '${index + 1}. ${item.title} · ${_entryLabel(context, item)}',
              ),
          ],
          onSelected: (entry) => update(() => changed(entry)),
        );
        return AlertDialog(
          title: Text(t('Объединить записи', 'Merge entries')),
          scrollable: true,
          content: SizedBox(
            width: 520,
            child: Column(
              spacing: 12,
              mainAxisSize: MainAxisSize.min,
              children: [
                picker(
                  t('Оставить в библиотеке', 'Keep in library'),
                  kept,
                  (v) => kept = v,
                ),
                picker(
                  t('Переместить в корзину', 'Move to trash'),
                  removed,
                  (v) => removed = v,
                ),
                Text(
                  t(
                    'Подборки, тир-листы и дуэли будут перенесены в основную запись. У каждой записи сохранятся собственные прогресс и дневник. Перед объединением будет создана копия базы.',
                    'Collection memberships, tier lists and duels move to the kept entry. Each entry retains its own progress and diary. A backup will be created before merging.',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: kept == null || removed == null || kept == removed
                  ? null
                  : () => Navigator.pop(context, (kept!, removed!)),
              child: Text(t('Объединить', 'Merge')),
            ),
          ],
        );
      },
    ),
  );
}
