import 'dart:io';
import 'dart:math';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'appearance.dart';
import 'batch_picker.dart';
import 'library.dart';
import 'preferences.dart';
import 'rankings_store.dart';

class TierLists extends StatefulWidget {
  const TierLists(this.store, this.items, this.cover, this.onOpen, {super.key});
  final RankingsStore store;
  final List<Entry> items;
  final Uint8List? Function(String) cover;
  final ValueChanged<Entry> onOpen;

  @override
  State<TierLists> createState() => _TierListsState();
}

class _TierListsState extends State<TierLists> {
  int? active;
  final canvas = GlobalKey();
  final exportCovers = <String, Uint8List>{};
  bool exporting = false;

  RankingsStore get store => widget.store;

  void report(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void changeBoard(int id, void Function(TierBoard) update) {
    try {
      store.editBoard(id, update);
      setState(() {});
    } catch (_) {
      report(
        context.tr('Не удалось сохранить тир-лист', 'Could not save tier list'),
      );
    }
  }

  Future<String?> askName(String title, [String initial = '']) {
    var name = initial;
    return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 360,
            child: TextFormField(
              autofocus: true,
              initialValue: initial,
              maxLength: 80,
              onChanged: (value) => update(() => name = value),
              onFieldSubmitted: (_) {
                if (name.trim().isNotEmpty) Navigator.pop(context, name.trim());
              },
              decoration: InputDecoration(
                labelText: context.tr('Название', 'Name'),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: name.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, name.trim()),
              child: Text(context.tr('Сохранить', 'Save')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> create() async {
    final title = await askName(context.tr('Новый тир-лист', 'New tier list'));
    if (!mounted || title == null) return;
    try {
      final id = store.createBoard(title);
      setState(() => active = id);
    } catch (_) {
      report(
        context.tr('Не удалось создать тир-лист', 'Could not create tier list'),
      );
    }
  }

  Future<void> choose(TierBoard board) async {
    final changed = await showDialog<Set<String>>(
      context: context,
      builder: (_) => EntryPicker(widget.items, board.entries.toSet()),
    );
    if (!mounted || changed == null) return;
    final available = widget.items.map((entry) => entry.id).toSet();
    changeBoard(board.id, (current) => current.setEntries(available, changed));
  }

  Future<void> editRank(TierBoard board, [TierRank? rank]) async {
    var name = rank?.name ?? '';
    var colour = rank?.colour ?? RankingsStore.rankColours.first;
    final result = await showDialog<(String, int)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            rank == null
                ? context.tr('Добавить ранг', 'Add tier')
                : context.tr('Изменить ранг', 'Edit tier'),
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                TextFormField(
                  autofocus: true,
                  initialValue: name,
                  maxLength: 24,
                  decoration: InputDecoration(
                    labelText: context.tr('Название ранга', 'Tier name'),
                  ),
                  onChanged: (value) => update(() => name = value),
                ),
                Wrap(
                  children: [
                    for (int i = 0; i < RankingsStore.rankColours.length; i++)
                      IconButton(
                        tooltip: context.tr('Цвет ${i + 1}', 'Colour ${i + 1}'),
                        isSelected: colour == RankingsStore.rankColours[i],
                        icon: const Icon(Icons.square),
                        selectedIcon: const Icon(Icons.check_box),
                        color: Color(RankingsStore.rankColours[i]),
                        onPressed: () =>
                            update(() => colour = RankingsStore.rankColours[i]),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            if (rank != null)
              TextButton(
                onPressed: () => Navigator.pop(context, ('', colour)),
                child: Text(context.tr('Убрать ранг', 'Remove tier')),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: name.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, (name.trim(), colour)),
              child: Text(context.tr('Сохранить', 'Save')),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    changeBoard(board.id, (current) {
      if (rank == null) {
        current.ranks.add(
          TierRank(const Uuid().v4(), result.$1, result.$2, []),
        );
        return;
      }
      final existing = current.ranks
          .where((row) => row.id == rank.id)
          .firstOrNull;
      if (existing == null) return;
      if (result.$1.isEmpty) {
        current.pool.addAll(existing.entries);
        current.ranks.remove(existing);
      } else {
        existing.name = result.$1;
        existing.colour = result.$2;
      }
    });
  }

  Future<void> remove(TierBoard board) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Удалить тир-лист?', 'Delete tier list?')),
        content: Text(
          context.tr(
            '«${board.name}» будет удалён. Записи останутся в библиотеке.',
            '“${board.name}” will be deleted. Its entries will stay in the library.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Отмена', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('Удалить', 'Delete')),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      store.deleteBoard(board.id);
      setState(() => active = null);
    } catch (_) {
      report(
        context.tr('Не удалось удалить тир-лист', 'Could not delete tier list'),
      );
    }
  }

  Future<void> exportPng(TierBoard board) async {
    final t = context.tr;
    setState(() => exporting = true);
    try {
      final path = await const MethodChannel(
        'scorate/files',
      ).invokeMethod<String>('saveTierPng');
      if (!mounted || path == null) return;
      final available = widget.items.map((entry) => entry.id).toSet();
      for (final entry
          in board.ranks
              .expand((rank) => rank.entries)
              .where(available.contains)) {
        final bytes = widget.cover(entry);
        if (bytes != null) {
          exportCovers[entry] = bytes;
          await precacheImage(
            ResizeImage.resizeIfNeeded(160, null, MemoryImage(bytes)),
            context,
          );
          if (!mounted) return;
        }
      }
      setState(() {});
      final visible = canvas.currentContext;
      if (visible == null || !visible.mounted) return;
      await Scrollable.ensureVisible(visible);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary =
          canvas.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null || !boundary.hasSize) return;
      final edge = max(boundary.size.width, boundary.size.height);
      final image = await boundary.toImage(pixelRatio: min(2, 8192 / edge));
      try {
        final bytes = await image.toByteData(format: ImageByteFormat.png);
        if (bytes == null) throw StateError('Cannot encode tier list');
        await File(path).writeAsBytes(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          flush: true,
        );
      } finally {
        image.dispose();
      }
      if (mounted) {
        report(t('Тир-лист сохранён в PNG', 'Tier list saved as PNG'));
      }
    } catch (_) {
      if (mounted) report(t('Не удалось сохранить PNG', 'Could not save PNG'));
    } finally {
      exportCovers.clear();
      if (mounted) setState(() => exporting = false);
    }
  }

  Widget tile(Entry item) {
    final placeholder = Icon(
      categoryIcon(item.category),
      size: 26,
      color: context.muted,
    );
    final image = exportCovers[item.id] ?? widget.cover(item.id);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 74,
      child: Column(
        children: [
          ClipRRect(
            borderRadius: controlRadius,
            child: SizedBox(
              width: 74,
              height: 91,
              child: ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: image == null
                    ? placeholder
                    : Image.memory(
                        image,
                        fit: BoxFit.cover,
                        cacheWidth: 160,
                        errorBuilder: (_, _, _) => placeholder,
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              item.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget bucket(TierBoard board, TierRank? rank, Map<String, Entry> available) {
    final scheme = Theme.of(context).colorScheme;
    final entries = rank?.entries ?? board.pool;
    final cards = [for (final id in entries) ?available[id]];
    final tint = rank == null ? scheme.primary : Color(rank.colour);
    Widget target({String? before, required Widget Function(bool) builder}) =>
        exporting
        ? builder(false)
        : DragTarget<String>(
            onAcceptWithDetails: (drag) => changeBoard(
              board.id,
              (current) => current.move(drag.data, rank?.id, before: before),
            ),
            builder: (_, candidates, _) => builder(candidates.isNotEmpty),
          );
    return target(
      builder: (hover) => AnimatedContainer(
        duration: exporting ? Duration.zero : motion(context, 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: panelRadius,
          color: Color.alphaBlend(
            (hover ? scheme.primary : tint).withValues(
              alpha: hover
                  ? .14
                  : rank == null
                  ? 0
                  : .05,
            ),
            scheme.surfaceContainerLow,
          ),
          border: Border.all(
            color: hover ? scheme.primary : scheme.outlineVariant,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              spacing: 8,
              children: [
                if (rank != null)
                  Container(
                    width: 6,
                    height: 24,
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: controlRadius,
                    ),
                  ),
                Expanded(
                  child: Text(
                    rank?.name ?? context.tr('Без ранга', 'Unranked'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text('${cards.length}', style: TextStyle(color: context.muted)),
                if (rank != null && !exporting)
                  IconButton(
                    tooltip: context.tr('Изменить ранг', 'Edit tier'),
                    onPressed: () => editRank(board, rank),
                    icon: const Icon(Icons.edit_outlined),
                  ),
              ],
            ),
            if (cards.isEmpty && !exporting)
              Text(
                context.tr('Перетащите сюда записи', 'Drop entries here'),
                style: TextStyle(color: context.muted),
              ),
            if (cards.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final item in cards)
                    if (exporting)
                      tile(item)
                    else
                      target(
                        before: item.id,
                        builder: (insert) => DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: insert
                                    ? scheme.primary
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Draggable<String>(
                            data: item.id,
                            maxSimultaneousDrags: 1,
                            feedback: Material(
                              color: scheme.surface,
                              elevation: 3,
                              child: tile(item),
                            ),
                            childWhenDragging: Opacity(
                              opacity: .35,
                              child: tile(item),
                            ),
                            child: Tooltip(
                              message: item.title,
                              child: Material(
                                type: MaterialType.transparency,
                                child: InkWell(
                                  borderRadius: controlRadius,
                                  mouseCursor: SystemMouseCursors.grab,
                                  onTap: () => widget.onOpen(item),
                                  child: tile(item),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final theme = Theme.of(context);
    final board = active == null ? null : store.board(active!);
    if (board == null) {
      final boards = store.boards();
      return ListView(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: create,
              icon: const Icon(Icons.add),
              label: Text(t('Новый тир-лист', 'New tier list')),
            ),
          ),
          const SizedBox(height: 8),
          if (boards.isEmpty)
            Text(
              t(
                'Создайте первый тир-лист и выберите записи из библиотеки.',
                'Create your first tier list and choose entries from your library.',
              ),
            ),
          for (final item in boards)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RowCard(
                child: ListTile(
                  leading: Icon(
                    Icons.view_list_outlined,
                    color: context.accent,
                  ),
                  title: Text(item.name, style: theme.textTheme.titleMedium),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(() => active = item.id),
                ),
              ),
            ),
        ],
      );
    }

    final available = {for (final entry in widget.items) entry.id: entry};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            IconButton(
              tooltip: t('К тир-листам', 'Back to tier lists'),
              onPressed: exporting
                  ? null
                  : () => setState(() {
                      active = null;
                    }),
              icon: const Icon(Icons.arrow_back),
            ),
            TextButton.icon(
              onPressed: exporting ? null : () => choose(board),
              icon: const Icon(Icons.checklist),
              label: Text(t('Выбрать записи', 'Choose entries')),
            ),
            TextButton.icon(
              onPressed: exporting ? null : () => editRank(board),
              icon: const Icon(Icons.add),
              label: Text(t('Добавить ранг', 'Add tier')),
            ),
            TextButton.icon(
              onPressed: exporting || board.ranks.isEmpty
                  ? null
                  : () async => exportPng(board),
              icon: const Icon(Icons.download_outlined),
              label: Text(t('Сохранить PNG', 'Save PNG')),
            ),
            IconButton(
              tooltip: t('Переименовать тир-лист', 'Rename tier list'),
              onPressed: exporting
                  ? null
                  : () async {
                      final name = await askName(
                        t('Переименовать тир-лист', 'Rename tier list'),
                        board.name,
                      );
                      if (mounted && name != null) {
                        changeBoard(board.id, (current) => current.name = name);
                      }
                    },
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: t('Удалить тир-лист', 'Delete tier list'),
              onPressed: exporting ? null : () => remove(board),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                RepaintBoundary(
                  key: canvas,
                  child: ColoredBox(
                    color: theme.colorScheme.surface,
                    child: Padding(
                      padding: exporting
                          ? const EdgeInsets.all(12)
                          : EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          Text(
                            board.name,
                            style: theme.textTheme.headlineSmall,
                          ),
                          for (final rank in board.ranks)
                            bucket(board, rank, available),
                        ],
                      ),
                    ),
                  ),
                ),
                bucket(board, null, available),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
