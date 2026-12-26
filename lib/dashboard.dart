import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'preferences.dart';
import 'progress.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({
    super.key,
    required this.items,
    required this.ratingDates,
    required this.prefs,
    required this.cover,
    required this.onOpen,
    required this.onDiscover,
    required this.onContinue,
    required this.onRecommend,
  });

  final List<Entry> items;
  final Map<String, int> ratingDates;
  final Preferences prefs;
  final Uint8List? Function(String) cover;
  final ValueChanged<Entry> onOpen;
  final VoidCallback onDiscover, onContinue, onRecommend;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final random = Random();
  String? pickedId;

  void pick(List<Entry> planned) {
    final alternatives = planned
        .where((entry) => entry.id != pickedId)
        .toList();
    final choices = alternatives.isEmpty ? planned : alternatives;
    setState(() => pickedId = choices[random.nextInt(choices.length)].id);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = widget.items;
    final prefs = widget.prefs;
    final local = MaterialLocalizations.of(context);
    final scores = items.map((item) => item.score).whereType<double>().toList();
    final average = scores.isEmpty
        ? '—'
        : (scores.reduce((a, b) => a + b) / scores.length).toStringAsFixed(1);
    final thumbs = <String, Uint8List?>{};

    Widget panel(Widget child) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: child,
    );

    Widget metric(String name, String value, {Color? color}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(name, style: TextStyle(color: context.muted)),
      ],
    );

    Widget entryRow(Entry entry, String? detail, {bool showProgress = false}) {
      final thumbnail = thumbs.putIfAbsent(
        entry.id,
        () => widget.cover(entry.id),
      );
      final score = entry.score;
      const placeholder = Icon(Icons.bookmark_border, size: 20);
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => widget.onOpen(entry),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              spacing: 10,
              children: [
                SizedBox(
                  width: 36,
                  height: 48,
                  child: ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: thumbnail == null
                        ? placeholder
                        : Image.memory(
                            thumbnail,
                            fit: BoxFit.cover,
                            cacheWidth: 112,
                            errorBuilder: (_, _, _) => placeholder,
                          ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        entry.title,
                        style: theme.textTheme.titleSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (detail != null)
                        Text(
                          detail,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: context.muted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (showProgress && entry.total > 0)
                        LinearProgressIndicator(
                          value: (entry.progress / entry.total).clamp(0, 1),
                          minHeight: 3,
                          backgroundColor: scheme.surfaceContainerHighest,
                        ),
                    ],
                  ),
                ),
                if (score != null)
                  Text(
                    score.toStringAsFixed(1),
                    style: TextStyle(
                      color: prefs.score(context, score),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                Icon(Icons.chevron_right, size: 17, color: context.muted),
              ],
            ),
          ),
        ),
      );
    }

    Widget module(
      DashboardSection section,
      List<Entry> entries,
      String empty, {
      String? Function(Entry)? detail,
      VoidCallback? openAll,
      Widget? footer,
    }) => panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(section.label(context), style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            Text(empty, style: TextStyle(color: context.muted))
          else
            for (int i = 0; i < min(entries.length, 3); i++) ...[
              if (i > 0) const Divider(height: 1),
              entryRow(
                entries[i],
                detail?.call(entries[i]),
                showProgress: section == DashboardSection.inProgress,
              ),
            ],
          if (openAll != null && entries.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: openAll,
                child: Text(t('Показать в библиотеке', 'Show in library')),
              ),
            ),
          if (footer != null) ...[const Divider(height: 16), footer],
        ],
      ),
    );

    String date(int time) =>
        local.formatShortDate(DateTime.fromMicrosecondsSinceEpoch(time));
    final modules = <DashboardSection, Widget>{};
    if (prefs.showDashboardSection(DashboardSection.inProgress)) {
      modules[DashboardSection.inProgress] = module(
        DashboardSection.inProgress,
        items.where((item) => item.inProgress).toList(),
        t(
          'Здесь будут записи в процессе и на повторе.',
          'Entries in progress or being revisited will appear here.',
        ),
        detail: (item) => item.total > 0 || item.progress > 0 || item.season > 0
            ? progressLabel(context, item.category, item.tracking)
            : null,
        openAll: widget.onContinue,
      );
    }
    if (prefs.showDashboardSection(DashboardSection.planned)) {
      final planned = items.where((item) => item.status == 0).toList();
      final picked = planned.where((item) => item.id == pickedId).firstOrNull;
      modules[DashboardSection.planned] = module(
        DashboardSection.planned,
        planned,
        t('Список планов пока пуст.', 'Your plans are empty.'),
        footer: planned.isEmpty
            ? null
            : Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () => pick(planned),
                    icon: const Icon(Icons.shuffle, size: 17),
                    label: Text(
                      picked != null && planned.length > 1
                          ? t('Другой вариант', 'Pick another')
                          : t('Выбрать случайно', 'Pick at random'),
                    ),
                  ),
                  if (picked != null)
                    Tooltip(
                      message: t('Открыть запись', 'Open entry'),
                      child: TextButton(
                        onPressed: () => widget.onOpen(picked),
                        child: Text(picked.title),
                      ),
                    ),
                ],
              ),
      );
    }
    if (prefs.showDashboardSection(DashboardSection.recentlyAdded)) {
      final entries = [...items]
        ..sort((a, b) {
          final created = b.created.compareTo(a.created);
          return created == 0 ? b.id.compareTo(a.id) : created;
        });
      modules[DashboardSection.recentlyAdded] = module(
        DashboardSection.recentlyAdded,
        entries,
        t(
          'Добавь первую запись в библиотеку.',
          'Add your first library entry.',
        ),
        detail: (item) => date(item.created),
      );
    }
    if (prefs.showDashboardSection(DashboardSection.recentlyRated)) {
      final entries =
          items
              .where(
                (item) =>
                    item.score != null &&
                    widget.ratingDates.containsKey(item.id),
              )
              .toList()
            ..sort(
              (a, b) => widget.ratingDates[b.id]!.compareTo(
                widget.ratingDates[a.id]!,
              ),
            );
      modules[DashboardSection.recentlyRated] = module(
        DashboardSection.recentlyRated,
        entries,
        t(
          'Поставь личную оценку, чтобы запись появилась здесь.',
          'Give an entry a personal rating to see it here.',
        ),
        detail: (item) => date(widget.ratingDates[item.id]!),
      );
    }
    if (prefs.showDashboardSection(DashboardSection.favourites)) {
      modules[DashboardSection.favourites] = module(
        DashboardSection.favourites,
        items.where((entry) => entry.favorite).toList(),
        t(
          'Нажми сердце на карточке, чтобы добавить её сюда.',
          'Press the heart on a card to add it here.',
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              t('Главная', 'Home'),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            TextButton.icon(
              onPressed: widget.onRecommend,
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: Text(t('Что выбрать сегодня?', 'What to pick today?')),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('Библиотека пока пуста', 'Your library is empty'),
                  style: theme.textTheme.titleLarge,
                ),
                Text(
                  t(
                    'Добавь первую запись, чтобы увидеть сводку.',
                    'Add your first entry to see your overview.',
                  ),
                ),
                TextButton(
                  onPressed: widget.onDiscover,
                  child: Text(t('Найти в каталоге', 'Browse catalogue')),
                ),
              ],
            ),
          )
        else ...[
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Text(
                  t('Сводка библиотеки', 'Library at a glance'),
                  style: theme.textTheme.titleMedium,
                ),
                Wrap(
                  spacing: 28,
                  runSpacing: 8,
                  children: [
                    metric(
                      t('Всего записей', 'Total entries'),
                      '${items.length}',
                    ),
                    metric(
                      t('Завершено', 'Completed'),
                      '${items.where((item) => item.status == 2).length}',
                    ),
                    metric(t('Оценено', 'Rated'), '${scores.length}'),
                    metric(
                      t('Средняя оценка', 'Average rating'),
                      average,
                      color: scheme.primary,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (modules.isEmpty)
            Text(
              t(
                'Блоки главной можно включить в настройках.',
                'Enable Home sections in Settings.',
              ),
              style: TextStyle(color: context.muted),
            )
          else
            LayoutBuilder(
              builder: (_, constraints) {
                final columns =
                    constraints.maxWidth >= 740 && modules.length > 1 ? 2 : 1;
                final width =
                    (constraints.maxWidth - 12 * (columns - 1)) / columns;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final section in prefs.dashboardOrder)
                      if (modules[section] case final part?)
                        SizedBox(
                          key: ValueKey(section),
                          width: width,
                          child: part,
                        ),
                  ],
                );
              },
            ),
        ],
      ],
    );
  }
}
