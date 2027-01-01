import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'appearance.dart';
import 'preferences.dart';

part 'calendar_export.dart';

class PlanEvent {
  const PlanEvent(this.entry, this.day, this.reminder);
  final Entry entry;
  final DateTime day;
  final bool reminder;
}

List<PlanEvent> planEvents(
  Iterable<Entry> items,
  DateTime from,
  DateTime until,
) {
  final result = <PlanEvent>[];
  for (final entry in items) {
    if (entry.status != 0) continue;
    for (final date in [entry.releaseDate, entry.reminderDate].indexed) {
      final day = date.$2;
      if (day != null && !day.isBefore(from) && day.isBefore(until)) {
        result.add(PlanEvent(entry, day, date.$1 == 1));
      }
    }
  }
  result.sort((a, b) {
    final order = a.day.compareTo(b.day);
    if (order != 0) return order;
    if (a.reminder != b.reminder) return a.reminder ? -1 : 1;
    return a.entry.title.compareTo(b.entry.title);
  });
  return result;
}

List<PlanEvent> weekEvents(Iterable<Entry> items, DateTime today) {
  final monday = DateTime(
    today.year,
    today.month,
    today.day - today.weekday + 1,
  );
  return planEvents(
    items,
    monday,
    DateTime(monday.year, monday.month, monday.day + 7),
  );
}

class ScheduleFields extends StatelessWidget {
  const ScheduleFields({
    super.key,
    required this.release,
    required this.reminder,
    required this.planned,
    required this.onRelease,
    required this.onReminder,
  });
  final DateTime? release, reminder;
  final bool planned;
  final ValueChanged<DateTime?> onRelease, onReminder;

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    Widget field(
      String label,
      IconData icon,
      DateTime? value,
      ValueChanged<DateTime?> change,
    ) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: OutlinedButton.icon(
            icon: Icon(icon, size: 18),
            label: Text(
              value == null
                  ? label
                  : '$label · ${MaterialLocalizations.of(context).formatShortDate(value)}',
            ),
            onPressed: () async {
              final day = await showDatePicker(
                context: context,
                initialDate: value ?? release ?? DateTime.now(),
                firstDate: DateTime(1900),
                lastDate: DateTime(9999, 12, 31),
                helpText: label,
              );
              if (context.mounted && day != null) change(day);
            },
          ),
        ),
        if (value != null)
          IconButton(
            tooltip: t('Убрать: $label', 'Clear: $label'),
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => change(null),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            field(
              t('Дата выхода', 'Release date'),
              Icons.event_outlined,
              release,
              onRelease,
            ),
            field(
              t('Напомнить', 'Remind me'),
              Icons.notifications_none,
              reminder,
              onReminder,
            ),
          ],
        ),
        if (!planned || reminder != null)
          Text(
            planned
                ? t(
                    'Напоминание появится в Scorate в выбранный день.',
                    'Scorate will remind you in the app on this day.',
                  )
                : t(
                    'Даты сохранены. Календарь активен только для планов.',
                    'Dates are kept. Only planned entries appear in the calendar.',
                  ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}

class PlanTile extends StatelessWidget {
  const PlanTile(this.event, this.open, {super.key});
  final PlanEvent event;
  final ValueChanged<Entry> open;
  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final scheme = Theme.of(context).colorScheme;
    final today = DateUtils.isSameDay(event.day, DateTime.now());
    final date = MaterialLocalizations.of(context).formatMediumDate(event.day);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(
        event.reminder
            ? Icons.notifications_active_outlined
            : Icons.event_outlined,
        color: event.reminder ? scheme.tertiary : scheme.primary,
      ),
      title: Text(
        event.entry.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          if (today) t('Сегодня', 'Today'),
          date,
          event.reminder ? t('Напоминание', 'Reminder') : t('Выход', 'Release'),
        ].join(' · '),
      ),
      onTap: () => open(event.entry),
    );
  }
}

class ReleaseCalendar extends StatefulWidget {
  const ReleaseCalendar(this.items, {super.key});
  final List<Entry> items;
  @override
  State<ReleaseCalendar> createState() => _ReleaseCalendarState();
}

class _ReleaseCalendarState extends State<ReleaseCalendar> {
  final today = DateUtils.dateOnly(DateTime.now());
  late DateTime month = DateTime(today.year, today.month);
  DateTime? selected;
  void move(int offset) => setState(() {
    month = DateTime(month.year, month.month + offset);
    selected = null;
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final local = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final next = DateTime(month.year, month.month + 1);
    final events = planEvents(widget.items, month, next);
    final dates = events.map((e) => e.day).toSet();
    final visible = selected == null
        ? events
        : events.where((e) => e.day == selected).toList();
    final offset = month.weekday - 1;
    final count = DateUtils.getDaysInMonth(month.year, month.month);
    Widget cell(int number) {
      if (number < 1 || number > count) {
        return const Expanded(child: SizedBox());
      }
      final day = DateTime(month.year, month.month, number);
      final marked = dates.contains(day);
      final active = day == selected;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => selected = active ? null : day),
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: day == today ? Border.all(color: scheme.primary) : null,
              color: active ? scheme.primaryContainer : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '$number',
                  style: TextStyle(
                    color: active
                        ? scheme.onPrimaryContainer
                        : marked
                        ? scheme.primary
                        : null,
                    fontWeight: marked ? FontWeight.bold : null,
                  ),
                ),
                SizedBox(
                  height: 5,
                  child: marked
                      ? Icon(
                          Icons.circle,
                          size: 5,
                          color: active
                              ? scheme.onPrimaryContainer
                              : scheme.primary,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final grid = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: t('Предыдущий месяц', 'Previous month'),
              onPressed: month == DateTime(1900) ? null : () => move(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: TextButton(
                onPressed: () async {
                  final day = await showDatePicker(
                    context: context,
                    initialDate: selected ?? month,
                    firstDate: DateTime(1900),
                    lastDate: DateTime(9999, 12, 31),
                  );
                  if (mounted && day != null) {
                    setState(() {
                      month = DateTime(day.year, day.month);
                      selected = day;
                    });
                  }
                },
                child: Text(
                  local.formatMonthYear(month),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ),
            IconButton(
              tooltip: t('Следующий месяц', 'Next month'),
              onPressed: next.year > 9999 ? null : () => move(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (var i = 1; i <= 7; i++)
              Expanded(
                child: Center(
                  child: Text(
                    local.narrowWeekdays[i % 7],
                    style: theme.textTheme.labelMedium,
                  ),
                ),
              ),
          ],
        ),
        for (var i = 1 - offset; i <= count; i += 7)
          Row(children: [for (var j = 0; j < 7; j++) cell(i + j)]),
        Wrap(
          children: [
            TextButton(
              onPressed: () => setState(() {
                month = DateTime(today.year, today.month);
                selected = today;
              }),
              child: Text(t('Сегодня', 'Today')),
            ),
            TextButton(
              onPressed: selected == null
                  ? null
                  : () => setState(() => selected = null),
              child: Text(t('Весь месяц', 'Full month')),
            ),
          ],
        ),
      ],
    );
    final wide = MediaQuery.sizeOf(context).width >= 750;
    final list = ListView.builder(
      key: ValueKey((month, selected, wide)),
      primary: false,
      padding: EdgeInsets.zero,
      itemCount: visible.length + 1,
      itemBuilder: (_, index) => index == 0
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!wide) ...[grid, const SizedBox(height: 12)],
                Text(
                  selected == null
                      ? t('События месяца', 'Monthly events')
                      : local.formatMediumDate(selected!),
                  style: theme.textTheme.titleMedium,
                ),
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      t(
                        'Событий нет. Укажите дату выхода или напоминание при редактировании записи в планах.',
                        'No events. Edit a planned entry to set a release date or reminder.',
                      ),
                    ),
                  ),
              ],
            )
          : PlanTile(
              visible[index - 1],
              (item) => Navigator.pop(context, item),
            ),
    );
    return AlertDialog(
      insetPadding: const EdgeInsets.all(12),
      title: Text(t('Календарь релизов', 'Release calendar')),
      content: SizedBox(
        width: 760,
        height: wide ? 370 : 600,
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 24,
                children: [
                  Expanded(child: SingleChildScrollView(child: grid)),
                  Expanded(child: list),
                ],
              )
            : list,
      ),
      actions: [
        OutlinedButton.icon(
          icon: const Icon(Icons.file_download_outlined),
          label: Text(t('Экспорт .ics', 'Export .ics')),
          onPressed: () {
            final all = planEvents(
              widget.items,
              DateTime(1900),
              DateTime(10000),
            );
            showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => _CalendarExport(all, month, selected, today),
            );
          },
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Закрыть', 'Close')),
        ),
      ],
    );
  }
}
