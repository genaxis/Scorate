import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'appearance.dart';
import 'preferences.dart';
import 'completion_dialog.dart';

String progressUnit(BuildContext context, int category) => switch (category) {
  1 || 3 || 4 || 6 => context.tr('Серии', 'Episodes'),
  7 => context.tr('Часы', 'Hours'),
  9 => context.tr('Страницы', 'Pages'),
  10 || 11 || 12 || 13 => context.tr('Главы', 'Chapters'),
  _ => context.tr('Прогресс', 'Progress'),
};

String seasonLabel(BuildContext context, int number) => switch (number) {
  specials => context.tr('Спецвыпуски', 'Specials'),
  0 => context.tr('Без сезона', 'Unnumbered'),
  _ => '${context.tr('Сезон', 'Season')} $number',
};

String counterLabel(BuildContext context, int key, Episodes count) =>
    '${seasonLabel(context, key)} · ${count.progress}${count.total == 0 ? '' : '/${count.total}'}';

String progressLabel(BuildContext context, int category, Tracking value) {
  final count = value.total > 0
      ? '${value.progress}/${value.total}'
      : '${value.progress}';
  final n = value.total > 0 ? value.total : value.progress;
  String unit(String one, String few, String many, String english) {
    final ru = switch (n % 100) {
      >= 11 && <= 14 => many,
      _ => switch (n % 10) {
        1 => one,
        2 || 3 || 4 => few,
        _ => many,
      },
    };
    return context.tr(ru, n == 1 ? english : '${english}s');
  }

  final suffix = switch (category) {
    1 || 3 || 4 || 6 => unit('серия', 'серии', 'серий', 'episode'),
    7 => unit('час', 'часа', 'часов', 'hour'),
    9 => unit('страница', 'страницы', 'страниц', 'page'),
    10 || 11 || 12 || 13 => unit('глава', 'главы', 'глав', 'chapter'),
    _ => null,
  };
  return [
    if (value.season != 0) seasonLabel(context, value.season),
    if (value.season == specials)
      count
    else if (suffix != null)
      '$count $suffix'
    else
      '${progressUnit(context, category)}: $count',
  ].join(' · ');
}

typedef ProgressEdit = ({Tracking tracking, bool restart});
typedef ProgressAction = void Function(Tracking value, {bool restart});

Future<ProgressEdit?> editProgress(
  BuildContext context,
  int category,
  Tracking initial,
  Seasons saved, {
  bool startRepeat = false,
}) => showDialog<ProgressEdit>(
  context: context,
  builder: (_) => _ProgressDialog(category, initial, saved, startRepeat),
);

class _ProgressDialog extends StatefulWidget {
  const _ProgressDialog(
    this.category,
    this.initial,
    this.saved,
    this.startRepeat,
  );
  final bool startRepeat;
  final Seasons saved;
  final int category;
  final Tracking initial;

  @override
  State<_ProgressDialog> createState() => _ProgressDialogState();
}

class _ProgressDialogState extends State<_ProgressDialog> {
  late int status = widget.initial.status;
  late final progress = TextEditingController(
    text: '${widget.initial.progress}',
  );
  late final total = TextEditingController(
    text: widget.initial.total == 0 ? '' : '${widget.initial.total}',
  );
  late final season = TextEditingController(
    text: widget.initial.season <= 0 ? '' : '${widget.initial.season}',
  );
  late bool special = widget.initial.season == specials;
  bool restart = false;
  @override
  void initState() {
    super.initState();
    if (widget.startRepeat && widget.initial.status == 2) beginRepeat();
  }

  void beginRepeat() {
    status = 5;
    restart = true;
    special = false;
    progress.text = '0';
    if (widget.initial.season != 0) {
      season.text = '1';
      if (widget.initial.season != 1) total.clear();
    }
  }

  late final Seasons counters = {
    ...widget.saved,
    widget.initial.season: (
      progress: widget.initial.progress,
      total: widget.initial.total,
    ),
  };
  bool get edited {
    final key = special ? specials : number(season);
    if (key == null || (!special && key < 0)) return false;
    final count = restart ? null : counters[key];
    return number(progress) != (count?.progress ?? 0) ||
        number(total) != (count?.total ?? 0);
  }

  void loadCount(int key) {
    final count = restart ? null : counters[key];
    progress.text = '${count?.progress ?? 0}';
    total.text = count == null || count.total == 0 ? '' : '${count.total}';
  }

  void select(int key) {
    setState(() {
      error = null;
      special = key == specials;
      season.text = key > 0 ? '$key' : '';
      loadCount(key);
    });
  }

  String? error;

  @override
  void dispose() {
    progress.dispose();
    total.dispose();
    season.dispose();
    super.dispose();
  }

  int? number(TextEditingController field) =>
      int.tryParse(field.text.trim().isEmpty ? '0' : field.text.trim());

  Widget field(String label, TextEditingController controller) => TextField(
    controller: controller,
    readOnly: controller == season && edited,
    onChanged: (_) {
      if (controller == season) {
        final key = number(season);
        if (key == null || key < 0) return;
        loadCount(key);
      }
      setState(() => error = null);
    },
    autofocus: controller == progress,
    onSubmitted: (_) => save(),
    decoration: InputDecoration(labelText: label),
    keyboardType: TextInputType.number,
  );

  void save() {
    final value = (
      status: status,
      season: special ? specials : (number(season) ?? -2),
      progress: number(progress) ?? -1,
      total: number(total) ?? -1,
    );
    if ((!special && value.season < 0) ||
        !validTracking(widget.category, value)) {
      setState(() {
        error = context.tr(
          'Проверьте сезон, прогресс и общее количество.',
          'Check the season, progress and total.',
        );
      });
      return;
    }
    Navigator.pop(context, (tracking: value, restart: restart));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final item = widget.initial;
    return AlertDialog(
      title: Text(t('Обновить прогресс', 'Update progress')),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            ControlMenu<int>(
              key: ValueKey(status),
              fieldWidth: 320,
              selected: status,
              label: context.states[status],
              tooltip: t('Статус', 'Status'),
              options: [
                for (final (index, label) in context.states.indexed)
                  (index, label),
              ],
              onSelected: (value) => setState(() {
                status = value;
                if (restart && status != 5) {
                  restart = false;
                  select(item.season);
                }
              }),
            ),
            if (tracksSeasons(widget.category)) ...[
              if (!special)
                field(t('Сезон (необязательно)', 'Season (optional)'), season)
              else
                Text(
                  t('Спецвыпуски', 'Specials'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              if (edited)
                Text(
                  t(
                    'Примените изменения перед сменой сезона.',
                    'Apply changes before switching seasons.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                Wrap(
                  spacing: 4,
                  children: [
                    if (!restart &&
                        (widget.saved.isNotEmpty ||
                            special ||
                            item.season == specials))
                      for (final key in (counters.keys.toList()..sort()))
                        TextButton(
                          onPressed: () => select(key),
                          child: Text(
                            counterLabel(context, key, counters[key]!),
                          ),
                        ),
                    if (!special &&
                        (!counters.containsKey(specials) || restart))
                      TextButton(
                        onPressed: () => select(specials),
                        child: Text(seasonLabel(context, specials)),
                      ),
                    if (item.season < 0x7fffffffffffffff)
                      TextButton(
                        onPressed: () => select(
                          item.season > 0 && !restart ? item.season + 1 : 1,
                        ),
                        child: Text(
                          item.season > 0 && !restart
                              ? t('Следующий сезон', 'Next season')
                              : seasonLabel(context, 1),
                        ),
                      ),
                  ],
                ),
            ],
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: field(
                    progressUnit(context, widget.category),
                    progress,
                  ),
                ),
                IconButton(
                  tooltip: t('Прибавить 1', 'Add 1'),
                  icon: const Icon(Icons.add),
                  onPressed: () {
                    final current = number(progress);
                    final limit = number(total);
                    if (current != null &&
                        current >= 0 &&
                        current < 0x7fffffffffffffff &&
                        (limit == 0 || (limit != null && current < limit))) {
                      setState(() => progress.text = '${current + 1}');
                    }
                  },
                ),
                Expanded(child: field(t('Всего', 'Total'), total)),
              ],
            ),
            if (item.status == 2 && status != 5)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.replay),
                  label: Text(t('Начать повторно с нуля', 'Restart from zero')),
                  onPressed: () => setState(beginRepeat),
                ),
              ),
            if (restart && tracksSeasons(widget.category))
              Text(
                t(
                  'Счётчики всех сезонов будут сброшены. История останется в дневнике.',
                  'All season counters will reset. Diary history will be kept.',
                ),
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Отмена', 'Cancel')),
        ),
        FilledButton(onPressed: save, child: Text(t('Применить', 'Apply'))),
      ],
    );
  }
}

Future<void> saveQuickProgress(
  BuildContext context,
  Library library,
  Entry entry,
  Tracking value,
  VoidCallback onChanged, {
  int undoSeconds = 10,
  bool restart = false,
}) async {
  final t = context.tr;
  final messenger = ScaffoldMessenger.of(context);
  void notice(String message) {
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  if (value == entry.tracking) return;
  try {
    final change = library.setTracking(entry, value, restart: restart);
    onChanged();
    if (change == null) {
      notice(
        t(
          'Запись уже изменилась. Повторите действие.',
          'The entry changed. Try again.',
        ),
      );
      return;
    }
    _offerUndo(messenger, t, library, change, onChanged, undoSeconds, notice);
  } catch (_) {
    notice(t('Не удалось сохранить прогресс', 'Could not save progress'));
  }
}

Future<void> completeAndRate(
  BuildContext context,
  Library library,
  Entry entry,
  VoidCallback onChanged,
  int undoSeconds,
) async {
  final change = await showDialog<TrackingChange>(
    context: context,
    builder: (_) => CompletionDialog(
      library,
      entry,
      progress: entry.total > 0 || entry.progress > 0 || entry.season != 0
          ? progressLabel(context, entry.category, completedTracking(entry))
          : null,
    ),
  );
  if (change == null || !context.mounted) return;
  final t = context.tr;
  final messenger = ScaffoldMessenger.of(context);
  onChanged();
  _offerUndo(messenger, t, library, change, onChanged, undoSeconds, (message) {
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  });
}

void _offerUndo(
  ScaffoldMessengerState messenger,
  String Function(String, String) t,
  Library library,
  TrackingChange change,
  VoidCallback onChanged,
  int undoSeconds,
  ValueChanged<String> notice,
) {
  final conflict = t(
    'Запись уже изменилась. Отмена недоступна.',
    'The entry changed. Cannot undo.',
  );
  final failure = t('Не удалось отменить изменение', 'Could not undo change');
  messenger.removeCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      duration: Duration(seconds: undoSeconds),
      content: Text(
        change.completion == null
            ? t('Прогресс сохранён', 'Progress saved')
            : t('Завершение записано в дневник', 'Completion saved to diary'),
      ),
      action: SnackBarAction(
        label: t('Отменить', 'Undo'),
        onPressed: () {
          try {
            final restored = library.undoTracking(change);
            onChanged();
            if (!restored) {
              notice(conflict);
            }
          } catch (_) {
            notice(failure);
          }
        },
      ),
    ),
  );
}

class QuickProgress extends StatelessWidget {
  const QuickProgress({
    super.key,
    required this.entry,
    required this.onChanged,
    this.onComplete,
    this.compact = false,
  });

  final Entry entry;
  final ProgressAction onChanged;
  final VoidCallback? onComplete;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final item = entry;
    final canAdd =
        item.status != 2 &&
        item.progress < 0x7fffffffffffffff &&
        (item.total == 0 || item.progress < item.total);
    void add() => onChanged((
      status: item.status == 5 ? 5 : 1,
      season: item.season,
      progress: item.progress + 1,
      total: item.total,
    ));
    Future<void> edit({bool startRepeat = false}) async {
      final value = await editProgress(
        context,
        item.category,
        item.tracking,
        item.otherSeasons,
        startRepeat: startRepeat,
      );
      if (context.mounted && value != null) {
        onChanged(value.tracking, restart: value.restart);
      }
    }

    final increment = switch (item.category) {
      1 || 3 || 4 || 6 => t('+1 серия', '+1 episode'),
      10 || 11 || 12 || 13 => t('+1 глава', '+1 chapter'),
      _ => null,
    };
    final update = t('Обновить прогресс', 'Update progress');
    final addLabel = t('Прибавить 1', 'Add 1');
    final primaryAdd = increment != null && canAdd;
    final primaryLabel = primaryAdd
        ? increment
        : switch (item.category) {
            7 => t('Записать часы', 'Log hours'),
            9 => t('Обновить страницы', 'Update pages'),
            _ => update,
          };
    final primaryStyle = FilledButton.styleFrom(
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
    );
    final actions = Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Tooltip(
          message: primaryAdd ? addLabel : update,
          child: compact
              ? FilledButton.tonal(
                  style: primaryStyle,
                  onPressed: primaryAdd ? add : edit,
                  child: Text(primaryLabel),
                )
              : FilledButton(
                  style: primaryStyle,
                  onPressed: primaryAdd ? add : edit,
                  child: Text(primaryLabel),
                ),
        ),
        if (!compact && item.status == 2)
          OutlinedButton.icon(
            icon: const Icon(Icons.replay),
            label: Text(t('Начать повтор', 'Start again')),
            onPressed: () => edit(startRepeat: true),
          ),
        if (!primaryAdd && (canAdd || (!compact && item.status != 2)))
          IconButton(
            tooltip: addLabel,
            onPressed: canAdd ? add : null,
            icon: const Icon(Icons.add),
          ),
        if (primaryAdd)
          IconButton(
            tooltip: update,
            onPressed: edit,
            icon: const Icon(Icons.edit_calendar_outlined),
          ),
        if (!compact &&
            item.status != 2 &&
            item.season > 0 &&
            item.season < 0x7fffffffffffffff &&
            item.total > 0 &&
            item.progress == item.total)
          OutlinedButton.icon(
            icon: const Icon(Icons.skip_next_outlined),
            label: Text(t('Следующий сезон', 'Next season')),
            onPressed: () {
              final next = item.season + 1;
              final count = item.otherSeasons[next];
              onChanged((
                status: item.status,
                season: next,
                progress: count?.progress ?? 0,
                total: count?.total ?? 0,
              ));
            },
          ),
        if (!compact && item.status != 2)
          TextButton(
            onPressed: () => onChanged(completedTracking(item)),
            child: Text(t('Завершить', 'Complete')),
          ),
        if (item.status != 2 && onComplete != null)
          if (compact)
            IconButton(
              tooltip: t('Завершить и оценить', 'Complete and rate'),
              onPressed: onComplete,
              icon: const Icon(Icons.task_alt),
            )
          else
            TextButton.icon(
              icon: const Icon(Icons.task_alt),
              onPressed: onComplete,
              label: Text(t('Завершить и оценить', 'Complete and rate')),
            ),
      ],
    );
    if (compact || item.otherSeasons.isEmpty) return actions;
    final counters = {
      ...item.otherSeasons,
      item.season: (progress: item.progress, total: item.total),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        actions,
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final key in (counters.keys.toList()..sort()))
              ChoiceChip(
                selected: key == item.season,
                label: Text(counterLabel(context, key, counters[key]!)),
                onSelected: (selected) {
                  if (selected) {
                    onChanged((
                      status: item.status,
                      season: key,
                      progress: counters[key]!.progress,
                      total: counters[key]!.total,
                    ));
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}

class EntryDiary extends StatelessWidget {
  const EntryDiary(
    this.events, {
    super.key,
    this.notes = const {},
    this.created,
    this.started,
    this.finished,
  });
  final List<DiaryEvent> events;
  final Map<int, String> notes;
  final int? created;
  final DateTime? started, finished;

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final dates = MaterialLocalizations.of(context);
    final completed = finished;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        if (started != null)
          Text(
            '${t('Начало', 'Started')}: ${dates.formatMediumDate(started!)}',
          ),
        if (completed != null)
          Text(
            '${t('Завершение', 'Finished')}: ${dates.formatMediumDate(completed)}',
          ),
        if (events.isEmpty && notes.isEmpty)
          Text(
            t(
              'Изменения прогресса и статуса появятся здесь.',
              'Progress and status changes will appear here.',
            ),
          ),
        for (final event in events.reversed)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            dense: true,
            title: Text(
              '${dates.formatMediumDate(event.time)} · '
              '${event.imported ? 'Letterboxd' : dates.formatTimeOfDay(TimeOfDay.fromDateTime(event.time))} · '
              '${context.states[event.tracking.status]}',
            ),
            subtitle: Text(
              [
                progressLabel(context, event.category, event.tracking),
                ?notes[event.time.microsecondsSinceEpoch],
              ].join('\n'),
            ),
          ),
        if (created != null &&
            notes.containsKey(created) &&
            !events.any(
              (event) => event.time.microsecondsSinceEpoch == created,
            ))
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            dense: true,
            title: Text(
              '${dates.formatMediumDate(DateTime.fromMicrosecondsSinceEpoch(created!))} · ${t('Добавлено в библиотеку', 'Added to library')}',
            ),
            subtitle: Text(notes[created]!),
          ),
      ],
    );
  }
}
