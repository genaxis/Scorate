import 'dart:typed_data';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'catalog.dart';
import 'library.dart';
import 'preferences.dart';
import 'batch_picker.dart';

const batchFields = [
  'title',
  'year',
  'genres',
  'description',
  'credits',
  'cover',
];

enum Outcome { updated, same, missing, ambiguous, failed, conflict, partial }

enum Stage { lookup, details, image, saved }

Future<Hit> batchDetails(Hit h, String lang) => enrich(h, lang, strict: true);

class BatchRun {
  final Library library;
  final List<Entry> entries;
  final Set<String> fields;
  final bool emptyOnly;
  final String language;
  final Future<List<Hit>> Function(Entry, String) search;
  final Future<Hit> Function(Hit, String) details;
  final Future<Uint8List?> Function(String) cover;
  final Duration delay;
  final results = <String, Outcome>{};
  final candidates = <String, List<Hit>>{};
  final _chosen = <String, Hit>{};
  final _covers = <String, (String, int)>{};
  final _changed = <String>{};
  List<(String, Outcome)> get report => [
    for (final e in entries)
      if (results.containsKey(e.id)) (e.title, results[e.id]!),
  ];
  bool canRetry(Entry e) =>
      results[e.id] == Outcome.failed || results[e.id] == Outcome.partial;
  List<Entry> get errors => entries.where(canRetry).toList();
  int passDone = 0, passTotal = 0;
  bool retrying = false;

  bool stopped = false;
  Stage stage = Stage.lookup;
  String current = '';
  int get updated => _changed.length;
  int get done => results.length;
  int get total => entries.length;
  BatchRun(
    this.library,
    this.entries,
    Set<String> selected,
    this.emptyOnly,
    this.language, {
    this.search = batchMatches,
    this.details = batchDetails,
    this.cover = downloadCover,
    this.delay = const Duration(milliseconds: 450),
  }) : fields = Set.unmodifiable(selected);

  Future<void> run(VoidCallback tick) => _pass(entries, tick);

  Future<void> retry(VoidCallback tick, {Entry? only}) {
    final queue = errors.where((e) => only == null || e.id == only.id).toList();
    return _pass(queue, tick, retry: true);
  }

  Future<void> resolve(Entry entry, Hit hit, VoidCallback tick) {
    _chosen[entry.id] = hit;
    return _pass([entry], tick, retry: true);
  }

  Future<void> _pass(
    List<Entry> queue,
    VoidCallback tick, {
    bool retry = false,
  }) async {
    stopped = false;
    retrying = retry;
    passDone = 0;
    passTotal = queue.length;
    for (final entry in queue) {
      if (stopped) break;
      current = entry.title;
      stage = Stage.lookup;
      tick();
      var result = Outcome.failed;
      var contacted = false;
      try {
        final original = entry.fields;
        final wanted = fields
            .where(
              (key) =>
                  !emptyOnly ||
                  (key == 'cover'
                      ? !library.hasCover(entry.id)
                      : (original[key] as String).trim().isEmpty),
            )
            .toSet();
        final pending = _covers[entry.id];
        if (pending != null) {
          contacted = true;
          stage = Stage.image;
          tick();
          final bytes = await cover(pending.$1);
          if (stopped) break;
          if (bytes == null) {
            result = Outcome.partial;
          } else {
            result = library.completeCover(entry.id, pending.$2, bytes)
                ? Outcome.updated
                : Outcome.conflict;
            _covers.remove(entry.id);
          }
        } else if (wanted.isEmpty) {
          result = Outcome.same;
        } else {
          contacted = true;
          final outcome = await process(entry, wanted, tick);
          if (outcome == null) break;
          result = outcome;
        }
      } catch (_) {
        if (stopped) break;
        result = _covers.containsKey(entry.id)
            ? Outcome.partial
            : Outcome.failed;
      }
      results[entry.id] = result;
      passDone++;
      if (result != Outcome.ambiguous) candidates.remove(entry.id);
      if (!canRetry(entry)) _chosen.remove(entry.id);
      stage = Stage.saved;
      tick();
      if (contacted && !stopped && passDone < passTotal) {
        await Future<void>.delayed(delay);
      } else if (passDone % 20 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
  }

  // Null means the user stopped before committing the current entry.
  Future<Outcome?> process(
    Entry entry,
    Set<String> wanted,
    VoidCallback tick,
  ) async {
    final choice = _chosen[entry.id];
    final hits = choice == null ? await search(entry, language) : [choice];
    if (stopped) return null;
    if (hits.isEmpty) return Outcome.missing;
    if (hits.length != 1) {
      candidates[entry.id] = hits;
      return Outcome.ambiguous;
    }
    stage = Stage.details;
    tick();
    final data = await details(hits.single, language);
    if (stopped) return null;
    final linked =
        linkedHit(
          entry.source,
          entry.category,
          entry.title,
          entry.year,
          entry.credits,
        ) !=
        null;
    if (choice == null &&
        !linked &&
        entry.year.isNotEmpty &&
        data.year.isNotEmpty &&
        entry.year != data.year) {
      return Outcome.missing;
    }
    final incoming = data.entry.fields, original = entry.fields;
    final patch = <String, String>{};
    for (final key in wanted.where((key) => key != 'cover')) {
      final next = (incoming[key] as String).trim();
      if (next.isNotEmpty && next != original[key]) patch[key] = next;
    }
    Uint8List? bytes;
    bool imageFailed = false;
    if (wanted.contains('cover') && data.poster.isNotEmpty) {
      stage = Stage.image;
      tick();
      try {
        bytes = await cover(data.poster);
      } catch (_) {
        bytes = null;
      }
      if (stopped) return null;
      imageFailed = bytes == null;
      if (bytes != null &&
          !emptyOnly &&
          listEquals(bytes, library.cover(entry.id))) {
        bytes = null;
      }
    }
    if (patch.isEmpty && bytes == null) {
      return imageFailed ? Outcome.failed : Outcome.same;
    }
    if (data.source.isNotEmpty &&
        (choice != null ||
            entry.source.isEmpty ||
            patch.containsKey('description'))) {
      patch['source'] = data.source;
    }
    final version = DateTime.now().toUtc().microsecondsSinceEpoch;
    if (!library.updateMetadata(entry, patch, bytes, version: version)) {
      return Outcome.conflict;
    }
    _changed.add(entry.id);
    if (imageFailed) _covers[entry.id] = (data.poster, version);
    return imageFailed ? Outcome.partial : Outcome.updated;
  }
}

class BatchDialog extends StatefulWidget {
  final Library library;
  final Snapshots snapshots;
  final Set<String> initialIds;
  final ValueChanged<Set<String>> onSelectionChanged;
  const BatchDialog(
    this.library,
    this.snapshots, {
    super.key,
    required this.initialIds,
    required this.onSelectionChanged,
  });
  @override
  State<BatchDialog> createState() => _BatchDialogState();
}

class _BatchDialogState extends State<BatchDialog> {
  late final entries = widget.library.all();
  final selected = batchFields.toSet();
  late Set<String> ids = entries
      .map((e) => e.id)
      .where(widget.initialIds.contains)
      .toSet();
  bool emptyOnly = true,
      working = false,
      backingUp = false,
      backupError = false;
  BatchRun? job;
  @override
  void dispose() {
    job?.stopped = true;
    super.dispose();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  Future<void> start() async {
    if (working || selected.isEmpty || ids.isEmpty) return;
    final run = BatchRun(
      widget.library,
      entries.where((e) => ids.contains(e.id)).toList(),
      selected,
      emptyOnly,
      Localizations.localeOf(context).languageCode,
    );
    setState(() {
      working = true;
      job = run;
      backingUp = !emptyOnly;
      backupError = false;
    });
    try {
      if (backingUp) {
        try {
          await widget.snapshots.run(manual: true);
        } catch (_) {
          backupError = true;
          return;
        }
        backingUp = false;
      }
      if (mounted && !run.stopped) await run.run(refresh);
    } finally {
      if (mounted) {
        setState(() {
          working = false;
          backingUp = false;
        });
      }
    }
  }

  Future<void> chooseEntries() async {
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (_) => EntryPicker(entries, ids),
    );
    if (mounted && result != null) {
      setState(() => ids = result);
      widget.onSelectionChanged(result);
    }
  }

  Future<void> repeat({Entry? only, Hit? choice}) async {
    if (working) return;
    final run = job!;
    setState(() => working = true);
    try {
      if (choice != null) {
        await run.resolve(only!, choice, refresh);
      } else {
        await run.retry(refresh, only: only);
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> pickMatch(Entry entry) async {
    final hit = await showDialog<Hit>(
      context: context,
      builder: (_) => MatchPicker(entry, job!.candidates[entry.id] ?? const []),
    );
    if (mounted && hit != null) await repeat(only: entry, choice: hit);
  }

  Widget options(BuildContext context) {
    final t = context.tr;
    final labels = [
      t('Название', 'Title'),
      t('Год выпуска', 'Release year'),
      t('Жанры', 'Genres'),
      t('Описание', 'Description'),
      t('Авторы и сведения', 'Credits and details'),
      t('Обложка', 'Cover'),
    ];
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                ids.length == entries.length
                    ? '${t("Вся библиотека", "Entire library")} · ${entries.length}'
                    : '${t("Выбрано", "Selected")} · ${ids.length} / ${entries.length}',
                style: TextStyle(
                  color: context.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              OutlinedButton(
                onPressed: chooseEntries,
                child: Text(t('Выбрать записи', 'Select entries')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            t(
              'Выбор записей не зависит от фильтров библиотеки. В каталоги отправляются названия или идентификаторы выбранных произведений.',
              'Selection is independent of library filters. Only selected titles or IDs are sent to catalogues.',
            ),
          ),
          const Divider(height: 22),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                t('Какие поля обновить', 'Fields to update'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              TextButton(
                onPressed: () => setState(() {
                  if (selected.length == batchFields.length) {
                    selected.clear();
                  } else {
                    selected.addAll(batchFields);
                  }
                }),
                child: Text(
                  selected.length == batchFields.length
                      ? t('Снять все', 'Clear all')
                      : t('Выбрать все', 'Select all'),
                ),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (_, box) => Wrap(
              children: [
                for (int i = 0; i < batchFields.length; i++)
                  SizedBox(
                    width: box.maxWidth >= 460
                        ? box.maxWidth / 2
                        : box.maxWidth,
                    child: CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        labels[i],
                        style: const TextStyle(fontSize: 14),
                      ),
                      value: selected.contains(batchFields[i]),
                      onChanged: (v) => setState(() {
                        if (v!) {
                          selected.add(batchFields[i]);
                        } else {
                          selected.remove(batchFields[i]);
                        }
                      }),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: emptyOnly,
            onChanged: (v) => setState(() => emptyOnly = v),
            title: Text(t('Только пустые поля', 'Only empty fields')),
            subtitle: Text(
              emptyOnly
                  ? t(
                      'Сведения и обложки, которые уже есть, останутся без изменений.',
                      'Existing values and covers will be kept.',
                    )
                  : t(
                      'Выбранные поля будут заменены, если каталог вернёт данные. Сначала создадим резервную копию.',
                      'Selected values may be replaced. A backup will be created first.',
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            t(
              'Оценки, прогресс, заметки и теги сохранятся. При нескольких совпадениях можно выбрать произведение в отчёте.',
              'Ratings, progress, notes and tags are preserved. Choose ambiguous matches in the report.',
            ),
            style: TextStyle(color: context.muted),
          ),
        ],
      ),
    );
  }

  Widget progress(BuildContext context, BatchRun run) {
    final t = context.tr;
    final retrying = working && run.retrying;
    final count = retrying ? run.passDone : run.done;
    final total = retrying ? run.passTotal : run.total;
    final fraction = total == 0 ? 0.0 : count / total;
    final issues = working
        ? <Entry>[]
        : run.entries.where((e) {
            final outcome = run.results[e.id];
            return outcome != null &&
                outcome != Outcome.same &&
                outcome != Outcome.updated;
          }).toList();
    final reasons = {
      Outcome.missing: t('Нет точного совпадения', 'No exact match'),
      Outcome.ambiguous: t('Несколько совпадений', 'Multiple matches'),
      Outcome.conflict: t('Запись уже изменена', 'Entry changed elsewhere'),
      Outcome.failed: t(
        'Ошибка загрузки или записи',
        'Download or save failed',
      ),
      Outcome.partial: t(
        'Данные обновлены без обложки',
        'Updated without cover',
      ),
    };
    final status = backingUp
        ? t('Создаём резервную копию…', 'Creating a backup…')
        : run.stopped
        ? (working
              ? t('Останавливаем…', 'Stopping…')
              : t('Остановлено', 'Stopped'))
        : !working
        ? (run.done < run.total
              ? t('Остановлено', 'Stopped')
              : t('Готово', 'Finished'))
        : [
            t('Поиск', 'Searching'),
            t('Загрузка сведений', 'Loading details'),
            t('Загрузка обложки', 'Downloading cover'),
            t('Обработано', 'Processed'),
          ][run.stage.index];
    if (backupError) {
      return Text(
        t(
          'Не удалось создать резервную копию. Библиотека не изменена. Проверьте свободное место и доступ к папке.',
          'Backup failed. Nothing changed. Check disk space and folder permissions.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          status,
          style: TextStyle(
            color: context.accent,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (working)
          Text(run.current, maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 16),
        LinearProgressIndicator(
          value: backingUp ? null : fraction,
          minHeight: 7,
        ),
        const SizedBox(height: 8),
        Text(
          '${retrying ? t("Повторно · ", "Retry · ") : ""}$count / $total    ·    ${(fraction * 100).floor()}%',
        ),
        const SizedBox(height: 12),
        Text(
          '${t("Обновлено", "Updated")}  ${run.updated}    ·    ${t("Без изменений", "Unchanged")}  ${run.done - run.updated}',
        ),
        if (working || run.stopped)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              t(
                'Уже внесённые изменения сохраняются при остановке.',
                'Changes made before stopping are kept.',
              ),
              style: TextStyle(color: context.muted),
            ),
          ),
        if (!working && issues.isNotEmpty) ...[
          const Divider(height: 24),
          Text(
            '${t("Требуют проверки", "Needs review")} · ${issues.length}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: issues.length,
              itemBuilder: (_, i) {
                final entry = issues[i];
                final outcome = run.results[entry.id]!;
                final retry = run.canRetry(entry);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        join([
                          entry.title,
                          entry.year,
                          context.types[entry.category],
                        ]),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        reasons[outcome]!,
                        style: TextStyle(color: context.muted),
                      ),
                      if (outcome != Outcome.conflict)
                        Wrap(
                          children: [
                            if (retry)
                              TextButton(
                                onPressed: () => repeat(only: entry),
                                child: Text(t('Повторить', 'Retry')),
                              ),
                            if (outcome != Outcome.partial)
                              TextButton(
                                onPressed: () => pickMatch(entry),
                                child: Text(
                                  outcome == Outcome.ambiguous
                                      ? t(
                                          'Выбрать произведение',
                                          'Choose match',
                                        )
                                      : t('Найти вручную', 'Search manually'),
                                ),
                              ),
                          ],
                        ),
                      const Divider(height: 1),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final run = job;
    return PopScope(
      canPop: !working,
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(14),
        title: Text(t('Массовое автозаполнение', 'Library autofill')),
        content: SizedBox(
          width: 530,
          child: run == null ? options(context) : progress(context, run),
        ),
        actions: [
          if (working)
            OutlinedButton(
              onPressed: run!.stopped
                  ? null
                  : () => setState(() => run.stopped = true),
              child: Text(t('Остановить', 'Stop')),
            )
          else
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                run == null ? t('Отмена', 'Cancel') : t('Закрыть', 'Close'),
              ),
            ),
          if (!working && run != null && run.errors.isNotEmpty)
            FilledButton(
              onPressed: () => repeat(),
              child: Text(
                '${t("Повторить ошибки", "Retry failed")} (${run.errors.length})',
              ),
            ),
          if (run == null)
            FilledButton(
              onPressed: selected.isEmpty || ids.isEmpty ? null : start,
              child: Text(t('Начать', 'Start')),
            ),
        ],
      ),
    );
  }
}
