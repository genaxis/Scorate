import 'package:material_ui/material_ui.dart';
import 'catalog.dart';
import 'library.dart';
import 'preferences.dart';

class EntryPicker extends StatefulWidget {
  final List<Entry> entries;
  final Set<String> initial;
  final int? limit;
  final String? title;
  const EntryPicker(
    this.entries,
    this.initial, {
    super.key,
    this.limit,
    this.title,
  });
  @override
  State<EntryPicker> createState() => _EntryPickerState();
}

class _EntryPickerState extends State<EntryPicker> {
  late final ids = widget.initial.toSet();
  String query = '';
  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final types = context.types;
    final all = widget.entries;
    final limit = widget.limit ?? all.length;
    void add(Iterable<Entry> entries) => setState(() {
      for (final entry in entries) {
        if (ids.length >= limit) break;
        ids.add(entry.id);
      }
    });
    final shown = query.isEmpty
        ? all
        : all
              .where(
                (e) => searchKey(
                  '${e.title} ${e.year} ${types[e.category]} ${e.tags}\n${e.alternateTitles}',
                ).contains(query),
              )
              .toList();
    return AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: Text(widget.title ?? t('Выбор записей', 'Select entries')),
      content: SizedBox(
        width: 540,
        height: 450,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autofocus: true,
              onChanged: (v) => setState(() => query = searchKey(v)),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: t(
                  'Название, категория, год или тег',
                  'Title, category, year or tag',
                ),
              ),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: () => add(all),
                  child: Text(
                    all.length > limit
                        ? t('Первые $limit', 'First $limit')
                        : t('Выбрать все', 'Select all'),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(ids.clear),
                  child: Text(t('Снять все', 'Clear all')),
                ),
                if (query.isNotEmpty && shown.isNotEmpty)
                  TextButton(
                    onPressed: () => add(shown),
                    child: Text(
                      '${t("Добавить найденные", "Add matches")} (${shown.length})',
                    ),
                  ),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text(t('Нет совпадений', 'No matches')))
                  : ListView.builder(
                      key: ValueKey(query),
                      itemCount: shown.length,
                      itemBuilder: (_, index) {
                        final e = shown[index];
                        return CheckboxListTile(
                          key: ValueKey(e.id),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          selected: ids.contains(e.id),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(
                            e.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            join([
                              types[e.category],
                              e.year,
                              if (e.genres.isNotEmpty)
                                e.genres
                              else if (e.credits.isNotEmpty)
                                e.credits.split('·').first,
                              e.tags,
                            ]),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          value: ids.contains(e.id),
                          onChanged: ids.length >= limit && !ids.contains(e.id)
                              ? null
                              : (v) => setState(() {
                                  if (v!) {
                                    ids.add(e.id);
                                  } else {
                                    ids.remove(e.id);
                                  }
                                }),
                        );
                      },
                    ),
            ),
            Text(
              '${t("Выбрано", "Selected")}  ${ids.length} / $limit',
              style: TextStyle(color: context.accent),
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
          onPressed: ids.isEmpty ? null : () => Navigator.pop(context, ids),
          child: Text(t('Применить', 'Apply')),
        ),
      ],
    );
  }
}

class MatchPicker extends StatefulWidget {
  final Entry entry;
  final List<Hit> initial;
  const MatchPicker(this.entry, this.initial, {super.key});
  @override
  State<MatchPicker> createState() => _MatchPickerState();
}

class _MatchPickerState extends State<MatchPicker> {
  late final query = TextEditingController(text: widget.entry.title);
  late List<Hit> hits = widget.initial;
  Hit? selected;
  bool busy = false, failed = false;
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> find() async {
    if (query.text.trim().isEmpty || busy) return;
    setState(() {
      busy = true;
      failed = false;
      selected = null;
    });
    try {
      final found = await lookup(
        query.text.trim(),
        widget.entry.category,
        Localizations.localeOf(context).languageCode,
      );
      if (mounted) setState(() => hits = found);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final e = widget.entry;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: Text(t('Выберите произведение', 'Choose a match')),
      content: SizedBox(
        width: 570,
        height: 470,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              join([e.title, e.year, context.types[e.category]]),
              style: TextStyle(color: context.accent),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: query,
              onSubmitted: (_) => find(),
              decoration: InputDecoration(
                labelText: t('Уточнить поиск', 'Refine search'),
                suffixIcon: IconButton(
                  tooltip: t('Найти', 'Search'),
                  onPressed: busy ? null : find,
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
            if (busy) const LinearProgressIndicator(),
            if (failed)
              Text(
                t(
                  'Не удалось выполнить поиск. Попробуйте ещё раз.',
                  'Search failed. Try again.',
                ),
              ),
            Expanded(
              child: hits.isEmpty
                  ? Center(
                      child: Text(
                        t(
                          'Уточните название и нажмите Enter.',
                          'Enter a title and press Enter.',
                        ),
                      ),
                    )
                  : ListView.separated(
                      key: ObjectKey(hits),
                      itemCount: hits.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final hit = hits[i];
                        final active = selected == hit;
                        return ColoredBox(
                          color: active
                              ? context.accent.withValues(alpha: .12)
                              : Colors.transparent,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              HitRow(
                                hit,
                                () => setState(() => selected = hit),
                                selected: active,
                              ),
                              if (hit.id.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text(
                                    join([hit.source, hit.id]),
                                    style: TextStyle(
                                      color: context.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Text(
              t(
                'Обновятся только выбранные ранее поля.',
                'Only the previously selected fields will be updated.',
              ),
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
          onPressed: selected == null || busy
              ? null
              : () => Navigator.pop(context, selected),
          child: Text(t('Обновить', 'Update')),
        ),
      ],
    );
  }
}
