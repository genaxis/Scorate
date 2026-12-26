import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'library_filters.dart';
import 'preferences.dart';

Future<String?> askLibraryName(BuildContext context, String title) {
  var name = '';
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(title),
        content: TextField(
          autofocus: true,
          decoration: InputDecoration(
            labelText: context.tr('Название', 'Name'),
          ),
          onChanged: (value) => update(() => name = value.trim()),
          onSubmitted: (_) {
            if (name.isNotEmpty) Navigator.pop(context, name);
          },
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
                  title: Text(entry.key),
                  onTap: () => Navigator.pop(context, entry.value),
                  trailing: IconButton(
                    tooltip: t('Удалить фильтр', 'Delete filter'),
                    onPressed: () => update(
                      () => prefs.setSavedFilters(filters..remove(entry.key)),
                    ),
                    icon: const Icon(Icons.delete_outline),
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
                DropdownButtonFormField<int>(
                  initialValue: -1,
                  decoration: InputDecoration(labelText: t('Статус', 'Status')),
                  items: [
                    DropdownMenuItem(value: -1, child: Text(unchanged)),
                    for (final (index, label) in context.states.indexed)
                      DropdownMenuItem(value: index, child: Text(label)),
                  ],
                  onChanged: (value) =>
                      update(() => status = value == -1 ? null : value),
                ),
                DropdownButtonFormField<int>(
                  initialValue: -1,
                  decoration: InputDecoration(
                    labelText: t('Избранное', 'Favourites'),
                  ),
                  items: [
                    DropdownMenuItem(value: -1, child: Text(unchanged)),
                    DropdownMenuItem(
                      value: 1,
                      child: Text(t('Добавить', 'Add')),
                    ),
                    DropdownMenuItem(
                      value: 0,
                      child: Text(t('Убрать', 'Remove')),
                    ),
                  ],
                  onChanged: (value) =>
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
        ) => DropdownButtonFormField<Entry>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final (index, item) in group.indexed)
              DropdownMenuItem(
                value: item,
                child: Text(
                  '${index + 1}. ${item.title} · ${_entryLabel(context, item)}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (entry) => update(() => changed(entry)),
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
