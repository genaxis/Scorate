import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'appearance.dart';
import 'batch_picker.dart';
import 'library.dart';
import 'preferences.dart';

const queueLimit = 20;

extension WatchQueue on Library {
  List<String> get queueIds => db
      .select('SELECT entry_id FROM watch_queue ORDER BY position,entry_id')
      .map((row) => row['entry_id'] as String)
      .toList();

  // Keep the stored position while an entry is completed or in the trash.
  // Undo can then reveal it again without writing a second queue change.
  List<Entry> queued(Iterable<Entry> items) {
    final order = queueIds;
    if (order.isEmpty) return [];
    final wanted = order.toSet();
    final available = {
      for (final e in items)
        if (e.status != 2 && wanted.contains(e.id)) e.id: e,
    };
    return [for (final id in order) ?available[id]];
  }

  bool saveQueue(List<String> expected, List<String> ids) {
    if (ids.length > queueLimit || ids.toSet().length != ids.length) {
      throw ArgumentError('Invalid queue');
    }
    db.execute('BEGIN IMMEDIATE');
    try {
      if (!listEquals(expected, queueIds) ||
          ids.any((id) {
            final item = find(id);
            return item == null || item.status == 2;
          })) {
        db.execute('ROLLBACK');
        return false;
      }
      db.execute('DELETE FROM watch_queue');
      for (final (i, id) in ids.indexed) {
        db.execute('INSERT INTO watch_queue(entry_id,position) VALUES(?,?)', [
          id,
          i,
        ]);
      }
      db.execute('COMMIT');
      return true;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }
}

Future<List<Entry>?> _pick(
  BuildContext context,
  List<Entry> candidates,
  List<Entry> queue,
) async {
  final ids = queue.map((e) => e.id).toSet();
  final available = candidates
      .where((e) => e.status != 2 && !ids.contains(e.id))
      .toList();
  if (available.isEmpty || queue.length >= queueLimit) return [];
  final selected = await showDialog<Set<String>>(
    context: context,
    builder: (_) => EntryPicker(
      available,
      const {},
      title: context.tr('Добавить в очередь', 'Add to queue'),
      limit: queueLimit - queue.length,
    ),
  );
  if (selected == null) return null;
  return available.where((e) => selected.contains(e.id)).toList();
}

Future<bool> manageQueue(
  BuildContext context,
  Library library,
  List<Entry> items, {
  List<Entry>? source,
}) async {
  final original = library.queueIds;
  final queue = library.queued(items);
  String? hint;
  if (source != null) {
    final added = await _pick(context, source, queue);
    if (!context.mounted || added == null) return false;
    if (added.isEmpty && queue.length < queueLimit) {
      hint = context.tr(
        'Все доступные записи уже в очереди или завершены.',
        'All available entries are queued or completed.',
      );
    }
    queue.addAll(added);
  }
  if (!context.mounted) return false;
  final plans = items.where((e) => e.status == 0).toList();
  return await showDialog<bool>(
        context: context,
        builder: (_) => StatefulBuilder(
          builder: (context, update) {
            final t = context.tr;
            return AlertDialog(
              insetPadding: const EdgeInsets.all(14),
              title: Text(t('Смотреть дальше', 'Up next')),
              content: SizedBox(
                width: 500,
                height: 430,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Text(
                      t(
                        'В очереди: ${queue.length} / $queueLimit',
                        'In queue: ${queue.length} / $queueLimit',
                      ),
                      style: TextStyle(color: context.accent),
                    ),
                    if (hint != null) Text(hint!),
                    if (queue.length == queueLimit)
                      Text(
                        t(
                          'Уберите запись, чтобы освободить место.',
                          'Remove an entry to make room.',
                        ),
                      ),
                    Expanded(
                      child: queue.isEmpty
                          ? Center(
                              child: Text(
                                t(
                                  'Добавьте записи из планов, рекомендаций или подборок.',
                                  'Add entries from plans, recommendations or collections.',
                                ),
                              ),
                            )
                          : ReorderableListView.builder(
                              itemCount: queue.length,
                              buildDefaultDragHandles: false,
                              onReorderItem: (from, to) => update(
                                () => queue.insert(to, queue.removeAt(from)),
                              ),
                              itemBuilder: (context, i) {
                                final e = queue[i];
                                return ListTile(
                                  key: ValueKey('queue-${e.id}'),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  leading: ReorderableDragStartListener(
                                    index: i,
                                    child: MouseRegion(
                                      cursor: SystemMouseCursors.grab,
                                      child: Tooltip(
                                        message: t(
                                          'Перетащить',
                                          'Drag to reorder',
                                        ),
                                        child: const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Icon(Icons.drag_handle),
                                        ),
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    e.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    [
                                      if (i == 0) t('Далее', 'Next'),
                                      context.types[e.category],
                                      if (e.year.isNotEmpty) e.year,
                                    ].join(' · '),
                                  ),
                                  selected: i == 0,
                                  shape: controlShape,
                                  selectedTileColor: context.accent.withValues(
                                    alpha: .08,
                                  ),
                                  trailing: IconButton(
                                    tooltip: t(
                                      'Убрать из очереди',
                                      'Remove from queue',
                                    ),
                                    icon: const Icon(Icons.close),
                                    onPressed: () => update(() {
                                      queue.removeAt(i);
                                      hint = null;
                                    }),
                                  ),
                                );
                              },
                            ),
                    ),
                    if (plans.isNotEmpty)
                      TextButton.icon(
                        onPressed: queue.length >= queueLimit
                            ? null
                            : () async {
                                final added = await _pick(
                                  context,
                                  plans,
                                  queue,
                                );
                                if (context.mounted && added != null) {
                                  update(() {
                                    queue.addAll(added);
                                    hint = added.isEmpty
                                        ? t(
                                            'Все планы уже в очереди.',
                                            'All plans are already queued.',
                                          )
                                        : null;
                                  });
                                }
                              },
                        icon: const Icon(Icons.playlist_add),
                        label: Text(t('Добавить из планов', 'Add from plans')),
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
                  onPressed: () {
                    try {
                      if (library.saveQueue(
                        original,
                        queue.map((e) => e.id).toList(),
                      )) {
                        Navigator.pop(context, true);
                      } else {
                        update(
                          () => hint = t(
                            'Очередь изменилась. Откройте её заново.',
                            'Queue changed. Reopen it.',
                          ),
                        );
                      }
                    } catch (_) {
                      update(
                        () => hint = t(
                          'Не удалось сохранить очередь',
                          'Could not save queue',
                        ),
                      );
                    }
                  },
                  child: Text(t('Сохранить', 'Save')),
                ),
              ],
            );
          },
        ),
      ) ??
      false;
}
