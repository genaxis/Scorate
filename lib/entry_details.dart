import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart' show ResultSet;

import 'library.dart';
import 'preferences.dart';
import 'progress.dart';
import 'recommendations.dart';
import 'share_card.dart';

class EntryDetails extends StatefulWidget {
  const EntryDetails({
    super.key,
    required this.id,
    required this.library,
    required this.prefs,
    required this.onEdit,
    required this.related,
    required this.onOpenRelated,
  });

  final String id;
  final Library library;
  final Preferences prefs;
  final Future<void> Function(Entry) onEdit;
  final List<Entry> Function(Entry) related;
  final ValueChanged<Entry> onOpenRelated;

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
    final similar = widget.related(item);
    final minutes = durationMinutes(item);

    Widget section(String title, Widget content) => Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(title, style: theme.textTheme.titleLarge),
          content,
        ],
      ),
    );

    Widget rating(String label, double? value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
        Text(
          value?.toStringAsFixed(1) ?? '—',
          style: theme.textTheme.headlineSmall?.copyWith(
            color: value == null ? null : widget.prefs.score(context, value),
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );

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
                    borderRadius: BorderRadius.circular(6),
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
                        ColoredBox(
                          color: backdrop != null
                              ? scheme.surface.withValues(alpha: .74)
                              : image == null
                              ? scheme.surfaceContainer
                              : scheme.surface.withValues(alpha: .91),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              spacing: 14,
                              children: [
                                if (image != null)
                                  Flexible(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 146,
                                      ),
                                      child: AspectRatio(
                                        aspectRatio: 2 / 3,
                                        child: Image.memory(
                                          image,
                                          fit: BoxFit.contain,
                                          cacheWidth: 400,
                                          errorBuilder: (_, _, _) => const Icon(
                                            Icons.broken_image_outlined,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  flex: 3,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 8,
                                    children: [
                                      Text(
                                        [
                                          context.types[item.category],
                                          if (item.year.isNotEmpty) item.year,
                                          if (minutes != null)
                                            '$minutes ${t('мин', 'min')}',
                                        ].join(' · '),
                                        style: TextStyle(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                      SelectableText(
                                        item.title,
                                        style: theme.textTheme.headlineSmall,
                                      ),
                                      Wrap(
                                        spacing: 8,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(context.states[item.status]),
                                          if (item.favorite)
                                            const Icon(
                                              Icons.favorite,
                                              color: Color(0xffef454d),
                                              size: 16,
                                            ),
                                        ],
                                      ),
                                      if (item.total > 0 ||
                                          item.progress > 0 ||
                                          item.season > 0)
                                        Text(
                                          progressLabel(
                                            context,
                                            item.category,
                                            item.tracking,
                                          ),
                                        ),
                                      if (item.total > 0)
                                        LinearProgressIndicator(
                                          value: (item.progress / item.total)
                                              .clamp(0, 1),
                                        ),
                                      Wrap(
                                        spacing: 24,
                                        runSpacing: 8,
                                        children: [
                                          rating(
                                            t(
                                              'Личная оценка',
                                              'Personal rating',
                                            ),
                                            score,
                                          ),
                                          if (calculated != null)
                                            rating(
                                              t(
                                                'По критериям',
                                                'Weighted rating',
                                              ),
                                              calculated,
                                            ),
                                        ],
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
                  ),
                  section(
                    t('Дневник', 'Diary'),
                    EntryDiary(widget.library.diary(item.id)),
                  ),
                  if (item.description.isNotEmpty)
                    section(
                      t('Описание', 'Description'),
                      SelectableText(item.description),
                    ),
                  if (item.genres.isNotEmpty)
                    section(t('Жанры', 'Genres'), SelectableText(item.genres)),
                  if (item.credits.isNotEmpty)
                    section(
                      t('Авторы и сведения', 'Credits and details'),
                      SelectableText(item.credits),
                    ),
                  if (item.notes.isNotEmpty)
                    section(t('Заметки', 'Notes'), SelectableText(item.notes)),
                  if (item.tags.isNotEmpty)
                    section(t('Теги', 'Tags'), SelectableText(item.tags)),
                  if (item.criteria.isNotEmpty)
                    section(
                      t('Критерии оценки', 'Rating criteria'),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final criterion in item.criteria.entries)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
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
                      t('История личной оценки', 'Rating history'),
                      RatingHistory(history, widget.prefs),
                    ),
                  if (similar.isNotEmpty)
                    section(
                      t('Похожие произведения', 'Similar entries'),
                      Column(
                        children: [
                          for (final other in similar)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(other.title),
                              subtitle: Text(context.types[other.category]),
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
  const RatingHistory(this.history, this.prefs, {super.key});
  final ResultSet history;
  final Preferences prefs;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final row in history)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(
            MaterialLocalizations.of(context).formatMediumDate(
              DateTime.fromMicrosecondsSinceEpoch(row['changed']),
            ),
          ),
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
