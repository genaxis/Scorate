import 'package:material_ui/material_ui.dart';
import 'library.dart';
import 'preferences.dart';
import 'tag_store.dart';

typedef TagAction = ({String tag, String? renameTo});

class TagManager extends StatefulWidget {
  const TagManager(this.index, {super.key});
  final TagIndex index;
  @override
  State<TagManager> createState() => _TagManagerState();
}

class _TagManagerState extends State<TagManager> {
  String query = '';
  late final keys = widget.index.tags.keys.toList()
    ..sort((a, b) {
      final order = widget.index.tags[b]!.entries.compareTo(
        widget.index.tags[a]!.entries,
      );
      return order == 0 ? a.compareTo(b) : order;
    });

  Future<void> edit(String source) async {
    final target = await showDialog<String>(
      context: context,
      builder: (_) => _TagEditor(widget.index, source, keys),
    );
    if (mounted && target != null) {
      Navigator.pop(context, (tag: source, renameTo: target));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final match = searchKey(query);
    final visible = match.isEmpty
        ? keys
        : keys.where((s) => searchKey(s).contains(match)).toList();
    return AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: Text(t('Менеджер тегов', 'Tag manager')),
      content: SizedBox(
        width: 510,
        height: 470,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            TextField(
              autofocus: true,
              key: const ValueKey('tag-search'),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: t('Найти тег', 'Find a tag'),
              ),
              onChanged: (v) => setState(() => query = v),
            ),
            Text(
              t(
                'Тегов: ${visible.length} · Нажмите тег, чтобы открыть записи',
                'Tags: ${visible.length} · Select a tag to view entries',
              ),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: context.muted),
            ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        keys.isEmpty
                            ? t(
                                'Добавьте теги в редакторе записи.',
                                'Add tags in the entry editor.',
                              )
                            : t('Теги не найдены', 'No matching tags'),
                      ),
                    )
                  : ListView.builder(
                      key: ValueKey(match),
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final key = visible[i];
                        final info = widget.index.tags[key]!;
                        return ListTile(
                          key: ValueKey('tag-$key'),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          leading: Icon(
                            Icons.sell_outlined,
                            color: context.accent,
                          ),
                          title: Tooltip(
                            message: info.name,
                            child: Text(
                              info.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          subtitle: Text(
                            t(
                              'Записей: ${info.entries}',
                              'Entries: ${info.entries}',
                            ),
                          ),
                          onTap: () => Navigator.pop(context, (
                            tag: key,
                            renameTo: null,
                          )),
                          trailing: IconButton(
                            key: ValueKey('edit-tag-$key'),
                            tooltip: t(
                              'Переименовать или объединить',
                              'Rename or merge',
                            ),
                            onPressed: () => edit(key),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        );
                      },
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
      ],
    );
  }
}

class _TagEditor extends StatefulWidget {
  const _TagEditor(this.index, this.source, this.keys);
  final TagIndex index;
  final String source;
  final List<String> keys;
  @override
  State<_TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<_TagEditor> {
  final input = TextEditingController();
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final tags = widget.index.tags;
    final source = tags[widget.source]!;
    final name = input.text.trim();
    final key = tagKey(name);
    final same = widget.source == key;
    final target = same ? null : tags[key];
    final merge = target != null;
    final invalid = name.contains(',');
    final canSave = name.isNotEmpty && !invalid && name != source.name;
    final suggestions = widget.keys
        .where(
          (s) =>
              s != widget.source &&
              s != key &&
              searchKey(s).contains(searchKey(name)),
        )
        .take(4);
    final combined = target == null ? 0 : source.ids.union(target.ids).length;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: Text(t('Изменить тег', 'Edit tag')),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                source.name,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(color: context.accent),
              ),
              TextField(
                key: const ValueKey('tag-name'),
                controller: input,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: t(
                    'Новое имя или существующий тег',
                    'New name or existing tag',
                  ),
                  errorText: invalid
                      ? t(
                          'Введите один тег без запятых',
                          'Enter one tag without commas',
                        )
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (!merge && !invalid && suggestions.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final suggestion in suggestions)
                      ActionChip(
                        label: Text(
                          tags[suggestion]!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () =>
                            setState(() => input.text = tags[suggestion]!.name),
                      ),
                  ],
                ),
              if (target != null)
                Text(
                  t(
                    'Объединить с «${target.name}»? Записей с этим тегом станет: $combined. В каждой записи тег останется один раз.',
                    'Merge into “${target.name}”? $combined entries will share this tag. Duplicate tags will be removed.',
                  ),
                ),
              Text(
                t(
                  'Записей: ${source.entries} · Фильтров: ${same ? 0 : source.filters} · Автоподборок: ${same ? 0 : source.groups}',
                  'Entries: ${source.entries} · Filters: ${same ? 0 : source.filters} · Smart collections: ${same ? 0 : source.groups}',
                ),
              ),
              Text(
                t(
                  'Изменение применяется ко всей библиотеке, кроме корзины.',
                  'Applies across the library, excluding trash.',
                ),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: context.muted),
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
          onPressed: canSave
              ? () => Navigator.pop(context, target?.name ?? name)
              : null,
          child: Text(
            merge ? t('Объединить', 'Merge') : t('Переименовать', 'Rename'),
          ),
        ),
      ],
    );
  }
}
