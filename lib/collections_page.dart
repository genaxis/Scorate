import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'batch_picker.dart';
import 'appearance.dart';
import 'collection_store.dart';
import 'collection_export.dart';
import 'library.dart';
import 'library_tools.dart';
import 'local_cover.dart';
import 'preferences.dart';

Future<int?> editCollection(
  BuildContext context,
  CollectionStore store, [
  CollectionGroup? group,
]) => showDialog<int>(
  context: context,
  builder: (_) => _CollectionEditor(store, group),
);

class CollectionsPage extends StatefulWidget {
  const CollectionsPage(
    this.store,
    this.items,
    this.onOpen, {
    super.key,
    this.initialGroup,
    this.onEditRule,
    required this.onQueue,
    required this.prefs,
  });
  final int? initialGroup;
  final ValueChanged<CollectionGroup>? onEditRule;
  final ValueChanged<List<Entry>> onQueue;
  final CollectionStore store;
  final Preferences prefs;
  final List<Entry> items;
  final ValueChanged<Entry> onOpen;

  @override
  State<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends State<CollectionsPage> {
  late int? active = widget.initialGroup;
  CollectionStore get store => widget.store;

  String groupLabel(CollectionGroup group) => group.rule != null
      ? context.tr('Автоматическая подборка', 'Smart collection')
      : group.franchise
      ? context.tr('Франшиза', 'Franchise')
      : context.tr('Коллекция', 'Collection');

  Future<void> edit([CollectionGroup? group]) async {
    final id = await editCollection(context, store, group);
    if (mounted && id != null) setState(() => active = id);
  }

  Future<void> selectEntries(int id) async {
    final picked = await showDialog<Set<String>>(
      context: context,
      builder: (_) => EntryPicker(widget.items, store.members(id).toSet()),
    );
    if (!mounted || picked == null) return;
    store.setMembers(
      id,
      widget.items.map((entry) => entry.id).where(picked.contains),
    );
    setState(() {});
  }

  Future<void> remove(CollectionGroup group) async {
    final t = context.tr;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('Удалить подборку?', 'Delete collection?')),
        content: Text(
          t(
            '«${group.name}» и её комментарии будут удалены. Произведения останутся в библиотеке.',
            '“${group.name}” and its comments will be deleted. Entries will stay in your library.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Отмена', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('Удалить', 'Delete')),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    store.remove(group.id);
    if (widget.prefs.pinnedGroup == group.id) widget.prefs.pinGroup(null);
    setState(() => active = null);
  }

  Widget cover(CollectionGroup group, {double size = 50}) {
    final bytes = group.hasCover ? store.cover(group.id) : null;
    return ClipRRect(
      borderRadius: controlRadius,
      child: SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: bytes == null
              ? Icon(
                  group.rule != null
                      ? Icons.auto_awesome_outlined
                      : group.franchise
                      ? Icons.account_tree_outlined
                      : Icons.collections_bookmark_outlined,
                  color: context.accent,
                )
              : Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  cacheWidth: 240,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                ),
        ),
      ),
    );
  }

  Widget overview() {
    final t = context.tr;
    final groups = store.all();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: edit,
            icon: const Icon(Icons.add),
            label: Text(t('Создать подборку', 'New collection')),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: groups.isEmpty
              ? Center(
                  child: Text(
                    t(
                      'Здесь будут твои коллекции и франшизы.',
                      'Your collections and franchises will appear here.',
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: groups.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final group = groups[i];
                    final pinned = widget.prefs.pinnedGroup == group.id;
                    return RowCard(
                      highlight: pinned,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        leading: cover(group),
                        title: Text(
                          group.name,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(groupLabel(group)),
                        trailing: pinned
                            ? Tooltip(
                                message: t(
                                  'Закреплено на главной',
                                  'Pinned to Home',
                                ),
                                child: Icon(
                                  Icons.push_pin,
                                  color: context.accent,
                                  size: 20,
                                ),
                              )
                            : const Icon(Icons.chevron_right),
                        onTap: () => setState(() => active = group.id),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> editComment(
    CollectionGroup group,
    Entry entry,
    String? original,
  ) async {
    final t = context.tr;
    var text = original ?? '';
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          insetPadding: const EdgeInsets.all(14),
          scrollable: true,
          title: Text(
            entry.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Text(
                  '${groupLabel(group)} · ${group.name}',
                  style: TextStyle(color: ctx.muted),
                ),
                TextFormField(
                  key: const ValueKey('collection-comment'),
                  autofocus: true,
                  initialValue: original,
                  minLines: 4,
                  maxLines: 10,
                  decoration: InputDecoration(
                    labelText: t('Комментарий', 'Comment'),
                    alignLabelWithHint: true,
                    helperText: original == null
                        ? t(
                            'Виден только в этой подборке.',
                            'Only shown in this collection.',
                          )
                        : t(
                            'Чтобы удалить, очистите поле и сохраните.',
                            'Clear the field and save to delete.',
                          ),
                    helperMaxLines: 3,
                    errorText: error,
                    errorMaxLines: 3,
                  ),
                  onChanged: (value) => text = value,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                try {
                  store.saveComment(group.id, entry.id, text);
                } catch (_) {
                  update(
                    () => error = t(
                      'Не удалось сохранить комментарий. Попробуйте ещё раз.',
                      'Could not save comment. Try again.',
                    ),
                  );
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(t('Сохранить', 'Save')),
            ),
          ],
        ),
      ),
    );
    if (mounted && saved == true) setState(() {});
  }

  Widget detail(CollectionGroup group) {
    final t = context.tr;
    final pinned = widget.prefs.pinnedGroup == group.id;
    final rule = group.rule;
    final summary = rule == null ? null : filterSummary(context, rule);
    final dates = MaterialLocalizations.of(context);
    String date(int time) =>
        dates.formatShortDate(DateTime.fromMicrosecondsSinceEpoch(time));
    final entries = store.entriesFor(group, widget.items);
    final comments = store.comments(group.id);

    Widget tile(int index) {
      final entry = entries[index];
      final comment = comments[entry.id];
      return ListTile(
        key: ValueKey(entry.id),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: CircleAvatar(
          radius: 17,
          backgroundColor: context.accent.withValues(alpha: .1),
          child: FittedBox(
            child: Text(
              '${index + 1}',
              style: TextStyle(color: context.accent, fontSize: 14),
            ),
          ),
        ),
        title: Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Text(
              [
                context.types[entry.category],
                if (entry.year.isNotEmpty) entry.year,
                if (rule?.minScore != null)
                  '${t('Оценка', 'Rating')}: ${entry.score!.toStringAsFixed(1)}',
                if (rule?.addedDays != null)
                  '${t('Добавлено', 'Added')}: ${date(entry.created)}',
                if (rule?.idleDays != null)
                  '${t('Изменено', 'Updated')}: ${date(entry.updated)}',
              ].join(' · '),
            ),
            if (comment != null)
              Text(
                comment,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(height: 1.4),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: comment == null
                  ? t('Добавить комментарий', 'Add comment')
                  : t('Изменить комментарий', 'Edit comment'),
              icon: Icon(
                comment == null
                    ? Icons.add_comment_outlined
                    : Icons.chat_bubble_outline,
                size: 20,
                color: comment == null ? context.muted : context.accent,
              ),
              onPressed: () => editComment(group, entry, comment),
            ),
            if (!group.byYear && rule == null)
              ReorderableDragStartListener(
                index: index,
                child: Tooltip(
                  message: t(
                    'Перетащить для изменения порядка',
                    'Drag to reorder',
                  ),
                  child: const MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.drag_handle),
                    ),
                  ),
                ),
              ),
          ],
        ),
        onTap: () => widget.onOpen(entry),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            IconButton(
              tooltip: t('К коллекциям', 'Back to collections'),
              onPressed: () => setState(() => active = null),
              icon: const Icon(Icons.arrow_back),
            ),
            cover(group),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${groupLabel(group)} · ${entries.length}',
                    style: TextStyle(color: context.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (summary != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Tooltip(
              message: summary,
              child: Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        if (group.description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              group.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (group.rule != null && widget.onEditRule != null)
              TextButton.icon(
                icon: const Icon(Icons.tune),
                label: Text(t('Условия', 'Conditions')),
                onPressed: () => widget.onEditRule!(group),
              ),
            if (group.rule == null)
              TextButton.icon(
                onPressed: () => selectEntries(group.id),
                icon: const Icon(Icons.checklist),
                label: Text(t('Состав подборки', 'Manage entries')),
              ),
            if (entries.isNotEmpty)
              IconButton(
                tooltip: t('Экспорт подборки', 'Export collection'),
                icon: const Icon(Icons.download_outlined),
                onPressed: () =>
                    showCollectionExport(context, group, entries, comments),
              ),
            if (entries.isNotEmpty)
              IconButton(
                tooltip: t('Добавить в очередь', 'Add to queue'),
                icon: const Icon(Icons.playlist_add),
                onPressed: () => widget.onQueue(entries),
              ),
            IconButton(
              tooltip: pinned
                  ? t('Открепить от главной', 'Unpin from Home')
                  : t('Закрепить на главной', 'Pin to Home'),
              icon: Icon(
                pinned ? Icons.push_pin : Icons.push_pin_outlined,
                color: pinned ? context.accent : null,
              ),
              onPressed: () => widget.prefs.pinGroup(pinned ? null : group.id),
            ),
            IconButton(
              tooltip: t('Изменить подборку', 'Edit collection'),
              onPressed: () => edit(group),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: t('Удалить подборку', 'Delete collection'),
              onPressed: () => remove(group),
              icon: const Icon(Icons.delete_outline),
            ),
            if (group.rule == null)
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(t('Вручную', 'Manual')),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(t('По году выпуска', 'Release year')),
                  ),
                ],
                selected: {group.byYear},
                onSelectionChanged: (order) =>
                    setState(() => store.sortByYear(group.id, order.single)),
              ),
          ],
        ),
        const Divider(),
        Expanded(
          child: entries.isEmpty
              ? Center(
                  child: Text(
                    group.rule != null
                        ? t(
                            'Нет записей по заданному фильтру.',
                            'No entries match the filter.',
                          )
                        : t(
                            'Выберите произведения из библиотеки.',
                            'Select entries from the library.',
                          ),
                  ),
                )
              : group.byYear || group.rule != null
              ? ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (_, i) => tile(i),
                )
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: entries.length,
                  itemBuilder: (_, i) => tile(i),
                  onReorderItem: (from, to) {
                    final order = entries.map((entry) => entry.id).toList();
                    final moved = order.removeAt(from);
                    order.insert(to, moved);
                    setState(() => store.reorder(group.id, order));
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final group = active == null ? null : store.find(active!);
    return group == null ? overview() : detail(group);
  }
}

class _CollectionEditor extends StatefulWidget {
  const _CollectionEditor(this.store, this.group);
  final CollectionStore store;
  final CollectionGroup? group;

  @override
  State<_CollectionEditor> createState() => _CollectionEditorState();
}

class _CollectionEditorState extends State<_CollectionEditor> {
  late String name = widget.group?.name ?? '';
  late String description = widget.group?.description ?? '';
  late bool franchise = widget.group?.franchise ?? false;
  late Uint8List? image = widget.group == null
      ? null
      : widget.store.cover(widget.group!.id);
  bool picking = false;
  String? error;

  Future<void> pick() async {
    setState(() => picking = true);
    try {
      final bytes = await pickLocalCover();
      if (mounted && bytes != null) {
        setState(() {
          image = bytes;
          error = null;
        });
      }
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = failure is CoverTooLarge
              ? context.tr(
                  'Обложка должна быть меньше 12 МБ',
                  'Cover must be smaller than 12 MB',
                )
              : context.tr(
                  'Не удалось открыть изображение',
                  'Cannot open image',
                );
        });
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  void save() {
    try {
      final id = widget.store.save(
        id: widget.group?.id,
        name: name,
        description: description,
        franchise: franchise,
        cover: image,
      );
      Navigator.pop(context, id);
    } catch (_) {
      setState(
        () => error = context.tr(
          'Не удалось сохранить подборку',
          'Could not save collection',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: Text(
        widget.group == null
            ? t('Новая подборка', 'New collection')
            : t('Изменить подборку', 'Edit collection'),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              if (widget.group?.rule == null)
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  selected: {franchise},
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(t('Коллекция', 'Collection')),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(t('Франшиза', 'Franchise')),
                    ),
                  ],
                  onSelectionChanged: (kind) =>
                      setState(() => franchise = kind.single),
                ),
              TextFormField(
                autofocus: true,
                initialValue: name,
                maxLength: 100,
                onChanged: (value) => setState(() => name = value),
                decoration: InputDecoration(
                  labelText: t('Название подборки', 'Collection name'),
                ),
              ),
              TextFormField(
                initialValue: description,
                onChanged: (value) => description = value,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: t('Описание', 'Description'),
                ),
              ),
              if (image case final bytes?)
                SizedBox(
                  height: 90,
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    cacheWidth: 240,
                  ),
                ),
              Wrap(
                children: [
                  OutlinedButton(
                    onPressed: picking ? null : pick,
                    child: Text(t('Выбрать обложку', 'Choose cover')),
                  ),
                  if (image != null)
                    TextButton(
                      onPressed: picking
                          ? null
                          : () => setState(() => image = null),
                      child: Text(t('Убрать обложку', 'Remove cover')),
                    ),
                ],
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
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
          onPressed: name.trim().isEmpty || picking ? null : save,
          child: Text(t('Сохранить', 'Save')),
        ),
      ],
    );
  }
}
