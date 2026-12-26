import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'preferences.dart';

String progressUnit(BuildContext context, int category) => switch (category) {
  1 || 3 || 4 || 6 => context.tr('Серии', 'Episodes'),
  7 => context.tr('Часы', 'Hours'),
  9 => context.tr('Страницы', 'Pages'),
  10 || 11 || 12 || 13 => context.tr('Главы', 'Chapters'),
  _ => context.tr('Прогресс', 'Progress'),
};

String progressLabel(BuildContext context, int category, Tracking value) {
  final count = value.total > 0
      ? '${value.progress}/${value.total}'
      : '${value.progress}';
  return [
    if (value.season > 0) '${context.tr('Сезон', 'Season')} ${value.season}',
    '${progressUnit(context, category)}: $count',
  ].join(' · ');
}

Future<bool> editProgress(
  BuildContext context,
  Library library,
  Entry item,
) async {
  final value = await showDialog<Tracking>(
    context: context,
    builder: (_) => _ProgressDialog(item),
  );
  if (value == null || !context.mounted) return false;
  final t = context.tr;
  String message;
  try {
    if (library.updateTracking(item, value)) return true;
    message = t(
      'Запись изменилась. Откройте прогресс снова.',
      'This entry changed. Open the progress dialog again.',
    );
  } catch (_) {
    message = t('Не удалось сохранить прогресс', 'Could not save progress');
  }
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  return true; // Refresh stale data as well as successful saves.
}

class _ProgressDialog extends StatefulWidget {
  const _ProgressDialog(this.item);
  final Entry item;

  @override
  State<_ProgressDialog> createState() => _ProgressDialogState();
}

class _ProgressDialogState extends State<_ProgressDialog> {
  late int status = widget.item.status;
  late final progress = TextEditingController(text: '${widget.item.progress}');
  late final total = TextEditingController(
    text: widget.item.total == 0 ? '' : '${widget.item.total}',
  );
  late final season = TextEditingController(
    text: widget.item.season == 0 ? '' : '${widget.item.season}',
  );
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
    decoration: InputDecoration(labelText: label),
    keyboardType: TextInputType.number,
  );

  void save() {
    final value = (
      status: status,
      season: number(season) ?? -1,
      progress: number(progress) ?? -1,
      total: number(total) ?? -1,
    );
    if (!validTracking(widget.item.category, value)) {
      setState(() {
        error = context.tr(
          'Проверьте сезон, прогресс и общее количество.',
          'Check the season, progress and total.',
        );
      });
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final item = widget.item;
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
            Text(item.title),
            DropdownButtonFormField<int>(
              key: ValueKey(status),
              initialValue: status,
              decoration: InputDecoration(labelText: t('Статус', 'Status')),
              items: [
                for (final (index, label) in context.states.indexed)
                  DropdownMenuItem(value: index, child: Text(label)),
              ],
              onChanged: (value) => setState(() => status = value!),
            ),
            if (tracksSeasons(item.category)) ...[
              field(t('Сезон (необязательно)', 'Season (optional)'), season),
              if (item.season > 0 &&
                  item.season < 0x7fffffffffffffff &&
                  item.status != 2)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () {
                      season.text = '${item.season + 1}';
                      progress.text = '0';
                      total.clear();
                    },
                    child: Text(t('Следующий сезон', 'Next season')),
                  ),
                ),
            ],
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: field(progressUnit(context, item.category), progress),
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
                      progress.text = '${current + 1}';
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
                  onPressed: () => setState(() {
                    status = 5;
                    progress.text = '0';
                    if (item.season > 0) {
                      season.text = '1';
                      if (item.season != 1) total.clear();
                    }
                  }),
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
        FilledButton(onPressed: save, child: Text(t('Сохранить', 'Save'))),
      ],
    );
  }
}

class EntryDiary extends StatelessWidget {
  const EntryDiary(this.events, {super.key});
  final List<DiaryEvent> events;

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final dates = MaterialLocalizations.of(context);
    DateTime? started, completed;
    for (final event in events) {
      final status = event.tracking.status;
      if (status == event.previousStatus) continue;
      if (status == 0) {
        started = null;
        completed = null;
      } else if ((status == 5 &&
              (completed != null ||
                  event.previousStatus == 2 ||
                  event.previousStatus == 1)) ||
          (status == 1 && completed != null)) {
        started = event.time;
        completed = null;
      } else if (status == 1 || status == 5) {
        started ??= event.time;
      } else if (status == 2) {
        completed = event.time;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        if (started != null)
          Text('${t('Начало', 'Started')}: ${dates.formatMediumDate(started)}'),
        if (completed != null)
          Text(
            '${t('Завершение', 'Finished')}: ${dates.formatMediumDate(completed)}',
          ),
        if (events.isEmpty)
          Text(
            t(
              'Изменения прогресса и статуса появятся здесь.',
              'Progress and status changes will appear here.',
            ),
          ),
        for (final event in events.reversed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              '${dates.formatMediumDate(event.time)} · '
              '${dates.formatTimeOfDay(TimeOfDay.fromDateTime(event.time))} · '
              '${context.states[event.tracking.status]}',
            ),
            subtitle: Text(
              progressLabel(context, event.category, event.tracking),
            ),
          ),
      ],
    );
  }
}
