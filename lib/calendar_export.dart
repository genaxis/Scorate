part of 'release_calendar.dart';

String calendarIcs(
  Iterable<PlanEvent> events, {
  required String release,
  required String reminder,
  required DateTime generated,
}) {
  final out = StringBuffer();
  // RFC 5545 limits physical lines to 75 octets, including continuation space.
  void line(String text) {
    var bytes = 0;
    for (final rune in text.runes) {
      final size = rune < 128
          ? 1
          : rune < 2048
          ? 2
          : rune < 65536
          ? 3
          : 4;
      if (bytes + size > 75) {
        out.write('\r\n ');
        bytes = 1;
      }
      out.writeCharCode(rune);
      bytes += size;
    }
    out.write('\r\n');
  }

  String escape(String text) => text
      .replaceAll('\\', r'\\')
      .replaceAll(RegExp(r'\r\n?|\n'), r'\n')
      .replaceAll(RegExp(r'[\x00-\x08\x0b-\x1f\x7f]'), '')
      .replaceAll(',', r'\,')
      .replaceAll(';', r'\;');
  final stamp = generated
      .toUtc()
      .toIso8601String()
      .split('.')
      .first
      .replaceAll(RegExp('[-:]'), '');
  line('BEGIN:VCALENDAR');
  line('VERSION:2.0');
  line('PRODID:-//Scorate//Release Calendar//EN');
  for (final event in events) {
    final id = base64Url.encode(utf8.encode(event.entry.id));
    final kind = event.reminder ? 'reminder' : 'release';
    final summary = escape(
      '${event.reminder ? reminder : release}: ${event.entry.title}',
    );
    line('BEGIN:VEVENT');
    line('UID:$id-$kind@scorate.local');
    line('DTSTAMP:${stamp}Z');
    // A DATE without DTEND is one civil day, including 9999-12-31.
    line('DTSTART;VALUE=DATE:${calendarDay(event.day).replaceAll('-', '')}');
    line('SUMMARY:$summary');
    line('TRANSP:TRANSPARENT');
    if (event.reminder) {
      line('BEGIN:VALARM');
      line('ACTION:DISPLAY');
      line('TRIGGER:PT9H');
      line('DESCRIPTION:$summary');
      line('END:VALARM');
    }
    line('END:VEVENT');
  }
  line('END:VCALENDAR');
  return out.toString();
}

enum _Range { day, month, upcoming, all }

class _CalendarExport extends StatefulWidget {
  const _CalendarExport(this.events, this.month, this.day, this.today);
  final List<PlanEvent> events;
  final DateTime month, today;
  final DateTime? day;

  @override
  State<_CalendarExport> createState() => _CalendarExportState();
}

class _CalendarExportState extends State<_CalendarExport> {
  late _Range range;
  late List<PlanEvent> visible;
  late Set<PlanEvent> chosen;
  bool busy = false;
  String? error;
  int? saved;

  @override
  void initState() {
    super.initState();
    select(widget.day == null ? _Range.month : _Range.day);
  }

  void select(_Range value) {
    range = value;
    visible = widget.events
        .where(
          (e) => switch (value) {
            _Range.day => DateUtils.isSameDay(e.day, widget.day),
            _Range.month => DateUtils.isSameMonth(e.day, widget.month),
            _Range.upcoming => !e.day.isBefore(widget.today),
            _Range.all => true,
          },
        )
        .toList();
    chosen = visible.toSet();
    error = null;
  }

  Future<void> save() async {
    final t = context.tr;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final path = await const MethodChannel(
        'scorate/files',
      ).invokeMethod<String>('saveCalendar');
      if (path == null || !mounted) return;
      if (!path.toLowerCase().endsWith('.ics')) throw const FormatException();
      final data = calendarIcs(
        visible.where(chosen.contains),
        release: t('Выход', 'Release'),
        reminder: t('Напоминание', 'Reminder'),
        generated: DateTime.now(),
      );
      final output = File(path);
      final dir = await output.parent.createTemp('Scorate-export-');
      try {
        final file = await File(
          '${dir.path}/calendar.ics',
        ).writeAsString(data, flush: true);
        await file.rename(path);
      } finally {
        await dir.delete(recursive: true);
      }
      if (mounted) setState(() => saved = chosen.length);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Не удалось сохранить .ics. Проверьте папку и расширение файла.',
            'Could not save .ics. Check the folder and extension.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final dates = MaterialLocalizations.of(context);
    final ranges = {
      if (widget.day != null) _Range.day: dates.formatShortDate(widget.day!),
      _Range.month: dates.formatMonthYear(widget.month),
      _Range.upcoming: t('С сегодняшнего дня', 'From today'),
      _Range.all: t('Все даты', 'All dates'),
    };
    final done = saved != null;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(12),
        title: Text(t('Экспорт календаря', 'Export calendar')),
        content: done
            ? Text(
                t(
                  'Сохранено событий: $saved. Откройте файл .ics в календаре.',
                  'Saved $saved events. Open the .ics file in your calendar.',
                ),
              )
            : widget.events.isEmpty
            ? Text(
                t(
                  'Укажите дату выхода или напоминание в планах.',
                  'Set a release date or reminder for a planned entry.',
                ),
              )
            : SizedBox(
                width: 510,
                height: 470,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ControlMenu<_Range>(
                      key: const ValueKey('calendar-range'),
                      tooltip: t('Период', 'Period'),
                      fieldWidth: 320,
                      selected: range,
                      enabled: !busy,
                      options: [
                        for (final e in ranges.entries) (e.key, e.value),
                      ],
                      onSelected: (value) => setState(() => select(value)),
                    ),
                    CheckboxListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        t(
                          'Выбрано: ${chosen.length} из ${visible.length}',
                          'Selected: ${chosen.length} of ${visible.length}',
                        ),
                      ),
                      tristate: true,
                      value: chosen.isEmpty
                          ? false
                          : chosen.length == visible.length
                          ? true
                          : null,
                      onChanged: busy || visible.isEmpty
                          ? null
                          : (_) => setState(() {
                              if (chosen.length == visible.length) {
                                chosen.clear();
                              } else {
                                chosen.addAll(visible);
                              }
                            }),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: visible.isEmpty
                          ? Center(
                              child: Text(
                                t(
                                  'Нет событий за этот период',
                                  'No events in this period',
                                ),
                              ),
                            )
                          : ListView.builder(
                              key: ValueKey(range),
                              itemCount: visible.length,
                              itemBuilder: (_, index) {
                                final event = visible[index];
                                final label = event.reminder
                                    ? t('Напоминание', 'Reminder')
                                    : t('Выход', 'Release');
                                return CheckboxListTile(
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  title: Text(
                                    event.entry.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${dates.formatShortDate(event.day)} · $label',
                                  ),
                                  value: chosen.contains(event),
                                  onChanged: busy
                                      ? null
                                      : (value) => setState(() {
                                          if (value!) {
                                            chosen.add(event);
                                          } else {
                                            chosen.remove(event);
                                          }
                                        }),
                                );
                              },
                            ),
                    ),
                    if (busy) const LinearProgressIndicator(),
                    Text(
                      error ??
                          t(
                            'События на весь день. Для напоминаний задан сигнал на 09:00, если календарь его поддерживает.',
                            'All-day events. Reminder alerts are set for 09:00 where supported.',
                          ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: error == null
                            ? null
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ),
              ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(
              done || widget.events.isEmpty
                  ? t('Закрыть', 'Close')
                  : t('Отмена', 'Cancel'),
            ),
          ),
          if (!done && widget.events.isNotEmpty)
            FilledButton(
              onPressed: busy || chosen.isEmpty ? null : save,
              child: Text(t('Сохранить .ics', 'Save .ics')),
            ),
        ],
      ),
    );
  }
}
