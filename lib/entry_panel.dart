import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'diary_page.dart';
import 'entry_indicators.dart';
import 'library.dart';
import 'preferences.dart';
import 'progress.dart';
import 'appearance.dart';
import 'timeline.dart';

class EntryPanel extends StatefulWidget {
  const EntryPanel({
    super.key,
    required this.item,
    required this.cover,
    required this.library,
    required this.prefs,
    required this.onClose,
    required this.onOpen,
    required this.onEdit,
    required this.onRate,
    required this.onProgress,
    required this.onComplete,
  });

  final Entry item;
  final Uint8List? cover;
  final Library library;
  final Preferences prefs;
  final VoidCallback onClose, onOpen, onEdit;
  final ValueChanged<double?> onRate;
  final ProgressAction onProgress;
  final VoidCallback onComplete;

  @override
  State<EntryPanel> createState() => _EntryPanelState();
}

class _EntryPanelState extends State<EntryPanel> {
  final rating = TextEditingController();
  bool editing = false, invalid = false;
  late List<TimelineEvent> events = recent();

  List<TimelineEvent> recent() =>
      widget.library.timeline(entryId: widget.item.id, limit: 3);

  @override
  void didUpdateWidget(EntryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.item != oldWidget.item) events = recent();
    if (widget.item.score != oldWidget.item.score) editing = false;
  }

  @override
  void dispose() {
    rating.dispose();
    super.dispose();
  }

  void startRating() {
    final text = widget.item.score?.toStringAsFixed(1) ?? '';
    rating.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    setState(() {
      invalid = false;
      editing = true;
    });
  }

  void saveRating() {
    final text = rating.text.trim();
    final score = double.tryParse(text.replaceAll(',', '.'));
    if (text.isNotEmpty &&
        (score == null || !score.isFinite || score < 0 || score > 10)) {
      setState(() => invalid = true);
      return;
    }
    setState(() => editing = false);
    widget.onRate(score);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dates = MaterialLocalizations.of(context);
    final item = widget.item;
    final rateLabel = t('Изменить оценку', 'Change rating');
    void cancel() => setState(() => editing = false);
    return Material(
      color: scheme.surfaceContainerLow,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: widget.onOpen,
                      icon: const Icon(Icons.open_in_new),
                      label: Text(t('Открыть страницу', 'Full page')),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close),
                  tooltip: t('Закрыть панель', 'Close panel'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 76),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 14,
                  children: [
                    if (widget.cover != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          widget.cover!,
                          width: 90,
                          height: 135,
                          cacheWidth: 240,
                          fit: widget.prefs.coverFit,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Text(
                            [
                              context.types[item.category],
                              if (item.year.isNotEmpty) item.year,
                            ].join(' · '),
                            style: TextStyle(color: context.muted),
                          ),
                          Tooltip(
                            message: item.title,
                            child: Text(
                              item.title,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (item.alternateTitles.isNotEmpty)
                            Text(
                              item.alternateTitles,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: context.muted),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (editing)
                  CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape): cancel,
                    },
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('panel-rating'),
                            autofocus: true,
                            controller: rating,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onSubmitted: (_) => saveRating(),
                            onChanged: (_) {
                              if (invalid) setState(() => invalid = false);
                            },
                            decoration: InputDecoration(
                              labelText: t('Оценка / 10', 'Rating / 10'),
                              errorText: invalid
                                  ? t('От 0 до 10', '0 to 10')
                                  : null,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: saveRating,
                          tooltip: t('Сохранить оценку', 'Save rating'),
                          icon: const Icon(Icons.save_outlined),
                        ),
                        IconButton(
                          onPressed: cancel,
                          tooltip: t('Отмена', 'Cancel'),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  )
                else
                  InkWell(
                    borderRadius: controlRadius,
                    onTap: startRating,
                    child: Row(
                      children: [
                        Expanded(
                          child: EntryRatings(
                            item,
                            widget.prefs,
                            compact: true,
                          ),
                        ),
                        IconButton(
                          onPressed: startRating,
                          icon: const Icon(Icons.edit_outlined),
                          tooltip: rateLabel,
                        ),
                      ],
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ControlMenu<int>(
                    tooltip: t('Изменить статус', 'Change status'),
                    selected: item.status,
                    label: context.states[item.status],
                    onSelected: (status) => widget.onProgress((
                      status: status,
                      season: item.season,
                      progress: item.progress,
                      total: item.total,
                    )),
                    options: [
                      for (final (i, label) in context.states.indexed)
                        (i, label),
                    ],
                  ),
                ),
                if (entryProgress(context, item) case final progress?)
                  Text(progress),
                if (item.total > 0) ...[
                  const SizedBox(height: 8),
                  EntryProgressBar(item, height: 6),
                ],
                const SizedBox(height: 10),
                QuickProgress(
                  entry: item,
                  onChanged: widget.onProgress,
                  onComplete: widget.onComplete,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: widget.onEdit,
                    label: Text(t('Редактировать', 'Edit')),
                  ),
                ),
                const Divider(height: 26),
                Text(
                  t('Последние события', 'Recent events'),
                  style: theme.textTheme.titleMedium,
                ),
                for (final event in events) ...[
                  const SizedBox(height: 14),
                  Text(
                    '${dates.formatShortDate(event.time)} · ${dates.formatTimeOfDay(TimeOfDay.fromDateTime(event.time))}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: context.muted,
                    ),
                  ),
                  Text(describeEvent(context, event)),
                  if (event.note.isNotEmpty)
                    Text(
                      event.note,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: context.accent),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
