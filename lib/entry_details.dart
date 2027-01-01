import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' show ResultSet;

import 'library.dart';
import 'appearance.dart';
import 'catalog.dart' show russianCredits, russianGenres;
import 'entry_indicators.dart';
import 'entry_runs.dart';
import 'run_history.dart';
import 'preferences.dart';
import 'progress.dart';
import 'recommendations.dart';
import 'share_card.dart';
import 'timeline.dart';

class EntryDetails extends StatefulWidget {
  const EntryDetails({
    super.key,
    required this.id,
    required this.library,
    required this.prefs,
    required this.onEdit,
    required this.related,
    required this.onOpenRelated,
    this.onChanged,
  });

  final String id;
  final Library library;
  final Preferences prefs;
  final Future<void> Function(Entry) onEdit;
  final List<Entry> Function(Entry) related;
  final ValueChanged<Entry> onOpenRelated;
  final VoidCallback? onChanged;

  @override
  State<EntryDetails> createState() => _EntryDetailsState();
}

class _EntryDetailsState extends State<EntryDetails> {
  late Entry? entry = widget.library.find(widget.id);

  Future<void> edit(Entry item) async {
    await widget.onEdit(item);
    if (!mounted) return;
    final updated = widget.library.find(widget.id);
    if (updated == null) {
      Navigator.pop(context);
    } else {
      setState(() => entry = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = entry;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final t = context.tr;
    if (item == null) {
      return Scaffold(
        appBar: AppBar(leading: const BackButton()),
        body: Center(child: Text(t('Запись недоступна', 'Entry unavailable'))),
      );
    }
    final image = widget.library.cover(item.id);
    final backdrop = widget.library.backdrop(item.id);
    final score = item.score;
    final calculated = item.calculated;
    final history = widget.library.history(item.id);
    final notes = widget.library.eventNotes(item.id);
    final diary = widget.library.diary(item.id, saveOrder: true);
    final runs = entryRuns(diary, {
      for (final row in history.reversed)
        row['changed'] as int: (row['score'] as num?)?.toDouble(),
    }, notes);
    diary.sort((a, b) => a.time.compareTo(b.time));
    final currentRun = runs.lastOrNull?.status == item.status
        ? runs.last
        : null;
    final ratingTimes = history.map((row) => row['changed']).toSet();
    final similar = widget.related(item);
    final minutes = durationMinutes(item);
    void refresh() {
      widget.onChanged?.call();
      if (mounted) setState(() => entry = widget.library.find(widget.id));
    }

    Widget section(IconData icon, String title, Widget content) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SectionCard(icon: icon, title: title, child: content),
    );

    Widget field(String title, String value) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(color: context.muted),
          ),
          SelectableText(
            value,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
          ),
        ],
      ),
    );

    Widget heading(bool compact) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        SelectableText(
          item.title,
          key: const ValueKey('entry-title'),
          style:
              (compact
                      ? theme.textTheme.headlineSmall
                      : theme.textTheme.headlineMedium)
                  ?.copyWith(fontWeight: FontWeight.w700, height: 1.15),
        ),
        EntryRatings(item, widget.prefs, compact: compact),
      ],
    );

    final tracking = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (item.favorite)
              const Icon(Icons.favorite, color: Color(0xffef454d), size: 17),
            StatusBadge(item.status),
            if (entryProgress(context, item) case final progress?)
              Text(progress),
          ],
        ),
        if (item.total > 0) EntryProgressBar(item, height: 6),
        QuickProgress(
          entry: item,
          onComplete: () => completeAndRate(
            context,
            widget.library,
            item,
            refresh,
            widget.prefs.undoSeconds,
          ),
          onChanged: (value, {restart = false}) => saveQuickProgress(
            context,
            widget.library,
            item,
            value,
            refresh,
            restart: restart,
            undoSeconds: widget.prefs.undoSeconds,
          ),
        ),
      ],
    );

    Widget summary(BuildContext context, BoxConstraints bounds) {
      final compact = bounds.maxWidth < 590;
      final poster = image == null
          ? null
          : ClipRRect(
              borderRadius: controlRadius,
              child: SizedBox(
                width: compact ? bounds.maxWidth * .30 : 184,
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: Image.memory(
                    image,
                    fit: BoxFit.contain,
                    cacheWidth: 480,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined),
                  ),
                ),
              ),
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Row(
            spacing: compact ? 14 : 26,
            children: [
              ?poster,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 18,
                  children: [heading(compact), if (!compact) tracking],
                ),
              ),
            ],
          ),
          if (compact) tracking,
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(t('Запись библиотеки', 'Library entry')),
        actions: [
          if (score != null || calculated != null)
            IconButton(
              tooltip: t('Сохранить карточку с оценкой', 'Save rating card'),
              icon: const Icon(Icons.download_outlined),
              onPressed: () => saveShareCard(
                context,
                title: item.title,
                subtitle: [
                  context.types[item.category],
                  if (item.year.isNotEmpty) item.year,
                ].join(' · '),
                cover: image,
                metrics: [
                  if (score != null)
                    (
                      t('Личная оценка', 'Personal rating'),
                      '${score.toStringAsFixed(1)} / 10',
                    ),
                  if (calculated != null)
                    (
                      t('По критериям', 'Weighted rating'),
                      '${calculated.toStringAsFixed(1)} / 10',
                    ),
                ],
              ),
            ),
          TextButton.icon(
            onPressed: () => edit(item),
            icon: const Icon(Icons.edit_outlined),
            label: Text(t('Редактировать', 'Edit')),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: panelRadius,
                    child: Stack(
                      children: [
                        if (backdrop != null)
                          Positioned.fill(
                            child: Image.memory(
                              backdrop,
                              fit: BoxFit.cover,
                              cacheWidth: 1050,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                          )
                        else if (image != null)
                          Positioned.fill(
                            child: ImageFiltered(
                              imageFilter: ImageFilter.blur(
                                sigmaX: 24,
                                sigmaY: 24,
                              ),
                              child: Image.memory(
                                image,
                                fit: BoxFit.cover,
                                cacheWidth: 320,
                                errorBuilder: (_, _, _) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                if (backdrop == null && image == null)
                                  Color.alphaBlend(
                                    scheme.primary.withValues(alpha: .09),
                                    scheme.surfaceContainerLow,
                                  )
                                else
                                  scheme.surfaceContainer.withValues(
                                    alpha: backdrop != null && image != null
                                        ? .48
                                        : .88,
                                  ),
                                scheme.surfaceContainer.withValues(alpha: .92),
                              ],
                              stops: backdrop == null && image == null
                                  ? null
                                  : const [0, .38],
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(
                              MediaQuery.sizeOf(context).width < 660 ? 16 : 24,
                            ),
                            child: LayoutBuilder(builder: summary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (runs.isNotEmpty)
                    section(Icons.replay, switch (item.category) {
                      7 => t('История прохождений', 'Playthrough history'),
                      9 ||
                      10 ||
                      11 ||
                      12 ||
                      13 => t('История чтения', 'Reading history'),
                      15 => t('История прослушиваний', 'Listening history'),
                      8 || 14 => t('История впечатлений', 'Impressions'),
                      _ => t('История просмотров', 'Watch history'),
                    }, RunHistory(runs, item.category, widget.prefs)),
                  section(
                    categoryIcon(item.category),
                    t('О произведении', 'About'),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            context.types[item.category],
                            if (item.year.isNotEmpty) item.year,
                            if (minutes != null) '$minutes ${t('мин', 'min')}',
                          ].join(' · '),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: context.muted,
                          ),
                        ),
                        if (item.releaseDate case final day?)
                          field(
                            t('Дата выхода', 'Release date'),
                            MaterialLocalizations.of(
                              context,
                            ).formatShortDate(day),
                          ),
                        if (item.status == 0 && item.reminderDate != null)
                          field(
                            t('Напоминание', 'Reminder'),
                            MaterialLocalizations.of(
                              context,
                            ).formatShortDate(item.reminderDate!),
                          ),
                        if (item.alternateTitles.isNotEmpty)
                          field(
                            t('Альтернативные названия', 'Alternative titles'),
                            item.alternateTitles,
                          ),
                        if (item.description.isNotEmpty)
                          field(t('Описание', 'Description'), item.description),
                        if (item.genres.isNotEmpty)
                          field(
                            t('Жанры', 'Genres'),
                            widget.prefs.lang == 'ru'
                                ? russianGenres(item.genres)
                                : item.genres,
                          ),
                        if (item.credits.isNotEmpty)
                          field(
                            t('Авторы и сведения', 'Credits and details'),
                            widget.prefs.lang == 'ru' && item.category <= 6
                                ? russianCredits(item.credits)
                                : item.credits,
                          ),
                        if (item.tags.isNotEmpty)
                          field(t('Теги', 'Tags'), item.tags),
                      ],
                    ),
                  ),
                  if (item.notes.isNotEmpty)
                    section(
                      Icons.notes_outlined,
                      t('Заметки', 'Notes'),
                      SelectableText(item.notes),
                    ),
                  section(
                    Icons.menu_book_outlined,
                    t('Дневник', 'Diary'),
                    EntryDiary(
                      diary,
                      started: currentRun?.start,
                      finished: currentRun?.finish,
                      notes: {
                        for (final note in notes.entries)
                          if (!ratingTimes.contains(note.key))
                            note.key: note.value,
                      },
                      created: item.created,
                    ),
                  ),
                  if (item.criteria.isNotEmpty)
                    section(
                      Icons.tune,
                      t('Критерии оценки', 'Rating criteria'),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final criterion in item.criteria.entries)
                            ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              title: Text(criterion.key),
                              trailing: Text(
                                '${criterion.value.first.toStringAsFixed(1)}  ·  ×${criterion.value.last}',
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (history.isNotEmpty)
                    section(
                      Icons.history,
                      t('История личной оценки', 'Rating history'),
                      RatingHistory(history, widget.prefs, notes: notes),
                    ),
                  if (similar.isNotEmpty)
                    section(
                      Icons.auto_awesome_outlined,
                      t('Похожие произведения', 'Similar entries'),
                      Column(
                        children: [
                          for (final other in similar)
                            ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              title: Text(other.title),
                              subtitle: Text(
                                [
                                  context.types[other.category],
                                  if (other.year.isNotEmpty) other.year,
                                  if (other.genres.isNotEmpty) other.genres,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => widget.onOpenRelated(other),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RatingHistory extends StatelessWidget {
  const RatingHistory(
    this.history,
    this.prefs, {
    super.key,
    this.notes = const {},
  });
  final Map<int, String> notes;
  final ResultSet history;
  final Preferences prefs;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final row in history)
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          title: Text(
            MaterialLocalizations.of(context).formatMediumDate(
              DateTime.fromMicrosecondsSinceEpoch(row['changed']),
            ),
          ),
          subtitle: notes[row['changed']] == null
              ? null
              : Text(notes[row['changed']]!),
          trailing: Text(
            row['score']?.toStringAsFixed(1) ?? context.tr('Снята', 'Removed'),
            style: TextStyle(
              color: row['score'] == null
                  ? null
                  : prefs.score(context, row['score']),
            ),
          ),
        ),
    ],
  );
}
