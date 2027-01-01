import 'dart:async';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'appearance.dart';
import 'preferences.dart';
import 'progress.dart';
import 'timeline.dart';

String describeEvent(BuildContext context, TimelineEvent event) {
  final t = context.tr;
  final diary = event.tracking;
  final previous = event.previousScore;
  return [
    if (event.added) t('Добавлено в библиотеку', 'Added to library'),
    if (diary?.imported == true)
      diary!.previousStatus == 5
          ? t('Повторный просмотр', 'Rewatch')
          : t('Просмотр', 'Watched')
    else if (diary != null) ...[
      if (diary.previousStatus != diary.tracking.status)
        event.added
            ? context.states[diary.tracking.status]
            : '${context.states[diary.previousStatus]} → ${context.states[diary.tracking.status]}',
      progressLabel(context, diary.category, diary.tracking),
    ],
    if (event.rated)
      '${t('Оценка', 'Rating')}: ${previous == null ? '' : '${previous.toStringAsFixed(1)} → '}${event.score?.toStringAsFixed(1) ?? t('снята', 'removed')}',
  ].join(' · ');
}

class DiaryPage extends StatefulWidget {
  const DiaryPage(
    this.library,
    this.items,
    this.open, {
    super.key,
    this.start,
    this.end,
  });
  final DateTime? start, end;
  final Library library;
  final List<Entry> items;
  final ValueChanged<Entry> open;

  @override
  State<DiaryPage> createState() => _DiaryPageState();
}

class _DiaryPageState extends State<DiaryPage> {
  static const pageSize = 60;
  final events = <TimelineEvent>[];
  late Map<String, Entry> entries;
  final search = TextEditingController();
  final scroll = ScrollController();
  Timer? debounce;
  late DiarySearch filter;
  int? category;
  TimelineKind kind = TimelineKind.all;
  DateTimeRange? period;
  final expanded = <(String, DateTime)>{};
  bool notesOnly = false, more = false;

  @override
  void initState() {
    super.initState();
    entries = {for (final item in widget.items) item.id: item};
    reload();
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(DiaryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items != oldWidget.items) {
      entries = {for (final item in widget.items) item.id: item};
    }
    if (widget.start != oldWidget.start || widget.end != oldWidget.end) {
      period = null;
      expanded.clear();
      events.clear();
      reload();
    } else if (widget.items != oldWidget.items) {
      reload();
    }
  }

  void reload() {
    final last = period?.end;
    filter = DiarySearch(
      widget.items,
      query: search.text,
      category: category,
      kind: kind,
      notesOnly: notesOnly,
      start: period?.start ?? widget.start,
      end: last == null
          ? widget.end
          : DateTime(last.year, last.month, last.day + 1),
    );
    final count = events.length > pageSize ? events.length : pageSize;
    events.clear();
    load(count);
  }

  void load(int count) {
    final page = filter.page(
      widget.library,
      before: events.lastOrNull,
      limit: count + 1,
    );
    more = page.length > count;
    events.addAll(page.take(count));
  }

  void change(VoidCallback update) {
    debounce?.cancel();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      update();
      events.clear();
      expanded.clear();
      reload();
    });
  }

  void reset() => change(() {
    search.clear();
    category = null;
    period = null;
    kind = TimelineKind.all;
    notesOnly = false;
  });

  Future<void> choosePeriod() async {
    final end = widget.end;
    final range = await showDateRangePicker(
      context: context,
      firstDate: widget.start ?? DateTime(1900),
      lastDate: end == null
          ? DateTime.now()
          : DateTime(end.year, end.month, end.day - 1),
      initialDateRange: period,
      builder: (ctx, child) => MediaQuery.sizeOf(ctx).width < 540
          ? DatePickerTheme(
              data: DatePickerTheme.of(ctx).copyWith(
                rangePickerHeaderHeadlineStyle: Theme.of(
                  ctx,
                ).textTheme.titleSmall,
              ),
              child: child!,
            )
          : child!,
      helpText: context.tr('Период дневника', 'Diary period'),
      saveText: context.tr('Применить', 'Apply'),
    );
    if (mounted && range != null) change(() => period = range);
  }

  Future<void> editNote(TimelineEvent event, Entry item) async {
    final t = context.tr;
    var draft = event.note;
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (_, update) {
          void save(String value) {
            if (value.trim().runes.length > 500) {
              update(
                () => error = t(
                  'Максимум 500 символов.',
                  'Maximum 500 characters.',
                ),
              );
              return;
            }
            try {
              if (widget.library.saveEventNote(event, value)) {
                Navigator.pop(dialog, true);
                return;
              }
              update(
                () => error = t(
                  'Событие изменилось. Откройте дневник заново.',
                  'The event changed. Reopen the diary.',
                ),
              );
            } catch (_) {
              update(
                () => error = t(
                  'Не удалось сохранить заметку.',
                  'Could not save note.',
                ),
              );
            }
          }

          return AlertDialog(
            scrollable: true,
            title: Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Text(describeEvent(context, event)),
                  TextFormField(
                    autofocus: true,
                    initialValue: event.note,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 500,
                    onChanged: (value) => draft = value,
                    decoration: InputDecoration(
                      labelText: t('Заметка к событию', 'Event note'),
                      errorText: error,
                      errorMaxLines: 3,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              if (event.note.isNotEmpty)
                TextButton(
                  onPressed: () => save(''),
                  child: Text(t('Удалить заметку', 'Delete note')),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: Text(t('Отмена', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => save(draft),
                child: Text(t('Сохранить', 'Save')),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && saved == true) setState(reload);
  }

  bool get filtered =>
      category != null || period != null || kind != TimelineKind.all;

  Widget controls([VoidCallback? refresh]) {
    final t = context.tr;
    final dates = MaterialLocalizations.of(context);
    final from = period?.start ?? widget.start;
    final until = widget.end;
    final last =
        period?.end ??
        (until == null
            ? null
            : DateTime(until.year, until.month, until.day - 1));
    final range = from == null || last == null
        ? t('Всё время', 'All time')
        : DateUtils.isSameDay(from, last)
        ? dates.formatShortDate(from)
        : '${dates.formatCompactDate(from)} – ${dates.formatCompactDate(last)}';
    Widget picker<T>(
      String label,
      T value,
      Map<T, String> options,
      ValueChanged<T> select,
    ) {
      Widget menu(double width) => ControlMenu<T>(
        tooltip: label,
        label: options[value],
        fieldWidth: width,
        selected: value,
        options: [
          for (final option in options.entries) (option.key, option.value),
        ],
        onSelected: (v) {
          change(() => select(v));
          refresh?.call();
        },
      );
      // AlertDialog measures intrinsic width before laying out its content.
      if (refresh != null) {
        return menu((MediaQuery.sizeOf(context).width - 76).clamp(0, 320));
      }
      return LayoutBuilder(
        builder: (_, constraints) => menu(constraints.maxWidth),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('diary-period'),
                onPressed: () async {
                  await choosePeriod();
                  refresh?.call();
                },
                icon: const Icon(Icons.date_range_outlined, size: 19),
                label: Text(range, textAlign: TextAlign.center),
              ),
            ),
            if (period != null)
              IconButton(
                tooltip: t('Снять период', 'Clear period'),
                onPressed: () {
                  change(() => period = null);
                  refresh?.call();
                },
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        picker<int>(t('Категория', 'Category'), category ?? -1, {
          -1: t('Все категории', 'All categories'),
          for (final (i, name) in context.types.indexed) i: name,
        }, (i) => category = i < 0 ? null : i),
        picker<TimelineKind>(t('Тип события', 'Event type'), kind, {
          TimelineKind.all: t('Все события', 'All events'),
          TimelineKind.added: t('Добавления', 'Additions'),
          TimelineKind.rated: t('Оценки', 'Ratings'),
          TimelineKind.status: t('Смена статуса', 'Status changes'),
          TimelineKind.progress: t('Прогресс', 'Progress'),
          TimelineKind.completed: t('Завершения', 'Completions'),
        }, (v) => kind = v),
      ],
    );
  }

  Widget filters(bool compact) {
    final t = context.tr;
    final searchBox = TextField(
      key: const ValueKey('diary-search'),
      controller: search,
      onChanged: (_) {
        debounce?.cancel();
        debounce = Timer(
          const Duration(milliseconds: 180),
          () => change(() {}),
        );
      },
      onSubmitted: (_) => change(() {}),
      decoration: InputDecoration(
        hintText: t('Название или заметка', 'Title or note'),
        prefixIcon: const Icon(Icons.search),
        suffixIconConstraints: const BoxConstraints(),
        suffixIcon: ValueListenableBuilder(
          valueListenable: search,
          builder: (_, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: t('Очистить поиск', 'Clear search'),
                  icon: const Icon(Icons.close),
                  onPressed: () => change(search.clear),
                ),
        ),
      ),
    );
    final notes = FilterChip(
      avatar: notesOnly ? null : const Icon(Icons.notes_outlined, size: 18),
      label: Text(t('Только с заметками', 'With notes only')),
      selected: notesOnly,
      onSelected: (v) => change(() => notesOnly = v),
    );
    final clear = TextButton(
      onPressed: filtered || notesOnly || filter.query.isNotEmpty
          ? reset
          : null,
      child: Text(t('Сбросить', 'Reset')),
    );
    final label = t('Фильтры', 'Filters');
    if (compact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: searchBox),
              IconButton(
                tooltip: label,
                isSelected: filtered,
                icon: const Icon(Icons.tune),
                selectedIcon: Icon(Icons.tune, color: context.accent),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (ctx) => StatefulBuilder(
                    builder: (ctx, update) => AlertDialog(
                      title: Text(label),
                      scrollable: true,
                      insetPadding: const EdgeInsets.all(14),
                      content: SizedBox(
                        width: 330,
                        child: controls(() {
                          if (ctx.mounted) update(() {});
                        }),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () {
                            reset();
                            Navigator.pop(ctx);
                          },
                          child: Text(t('Сбросить', 'Reset')),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(t('Готово', 'Done')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [notes, if (filtered || filter.query.isNotEmpty) clear],
          ),
        ],
      );
    }
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          searchBox,
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              clear,
            ],
          ),
          controls(),
          Align(alignment: Alignment.centerLeft, child: notes),
        ],
      ),
    );
  }

  Widget eventCard(TimelineEvent event, Entry item) {
    final t = context.tr;
    final theme = Theme.of(context);
    final note = event.note.isNotEmpty;
    return RowCard(
      highlight: note,
      child: InkWell(
        borderRadius: panelRadius,
        onTap: () => widget.open(item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    event.tracking?.imported == true
                        ? 'Letterboxd'
                        : MaterialLocalizations.of(
                            context,
                          ).formatTimeOfDay(TimeOfDay.fromDateTime(event.time)),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: context.muted,
                    ),
                  ),
                  IconButton(
                    tooltip: note
                        ? t('Изменить заметку', 'Edit note')
                        : t('Добавить заметку', 'Add note'),
                    icon: Icon(
                      note ? Icons.edit_outlined : Icons.note_add_outlined,
                      size: 19,
                    ),
                    onPressed: () => editNote(event, item),
                  ),
                ],
              ),
              Text(
                describeEvent(context, event),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: context.muted,
                ),
              ),
              if (note)
                Container(
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.only(left: 12, right: 6),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: context.accent, width: 3),
                    ),
                  ),
                  child: Text(
                    event.note,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String groupLabel(int count, bool open) {
    final ru = switch (count % 100) {
      >= 11 && <= 14 => 'обновлений',
      _ => switch (count % 10) {
        1 => 'обновление',
        2 || 3 || 4 => 'обновления',
        _ => 'обновлений',
      },
    };
    final label = context.tr('$count $ru прогресса', '$count progress updates');
    final action = open
        ? context.tr('Свернуть', 'Collapse')
        : context.tr('Раскрыть', 'Expand');
    return '$label · $action';
  }

  Widget feed() {
    final t = context.tr;
    if (events.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: Text(
            filtered || filter.query.isNotEmpty
                ? t('По этим условиям событий нет.', 'No matching events.')
                : notesOnly
                ? t('Заметок пока нет', 'No notes yet')
                : widget.start != null || widget.end != null
                ? t('За этот период событий нет.', 'No events in this period.')
                : t(
                    'Добавьте произведение, чтобы начать дневник.',
                    'Add an entry to start your diary.',
                  ),
          ),
        ),
      );
    }
    final groups = <(String, DateTime), List<TimelineEvent>>{};
    for (final event in events) {
      if (event.progressOnly) {
        (groups[(event.id, DateUtils.dateOnly(event.time))] ??= []).add(event);
      }
    }
    // Expanded updates keep their original place among the day's other events.
    final rows = <({TimelineEvent event, int count})>[];
    for (final event in events) {
      final key = (event.id, DateUtils.dateOnly(event.time));
      final group = event.progressOnly ? groups[key] : null;
      if (group != null && group.length > 1) {
        if (group.first == event) rows.add((event: event, count: group.length));
        if (!expanded.contains(key)) continue;
      }
      rows.add((event: event, count: 0));
    }
    final theme = Theme.of(context);
    return ListView.builder(
      controller: scroll,
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: rows.length + (more ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == rows.length) {
          return TextButton(
            onPressed: () => setState(() => load(pageSize)),
            child: Text(t('Показать ещё', 'Load more')),
          );
        }
        final row = rows[i], event = row.event;
        final item = entries[event.id];
        if (item == null) return const SizedBox.shrink();
        final day = DateUtils.dateOnly(event.time);
        final key = (event.id, day);
        final open = expanded.contains(key);
        final newDay =
            i == 0 || !DateUtils.isSameDay(day, rows[i - 1].event.time);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (newDay)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 4 : 18, bottom: 10),
                child: Row(
                  spacing: 9,
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 18,
                      color: context.accent,
                    ),
                    Expanded(
                      child: Text(
                        MaterialLocalizations.of(context).formatFullDate(day),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              const SizedBox(height: 8),
            if (row.count == 0)
              eventCard(event, item)
            else
              RowCard(
                child: ListTile(
                  leading: Icon(Icons.trending_up, color: context.accent),
                  title: Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(groupLabel(row.count, open)),
                  trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
                  onTap: () => setState(() {
                    if (open) {
                      expanded.remove(key);
                    } else {
                      expanded.add(key);
                    }
                  }),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, bounds) {
      if (bounds.maxWidth < 730) {
        return Column(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bounds.maxHeight * .48),
              child: SingleChildScrollView(child: filters(true)),
            ),
            Expanded(child: feed()),
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 22,
        children: [
          SizedBox(
            width: 300,
            child: SingleChildScrollView(child: filters(false)),
          ),
          Expanded(child: feed()),
        ],
      );
    },
  );
}
