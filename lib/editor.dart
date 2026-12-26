import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'library.dart';
import 'local_cover.dart';
import 'appearance.dart';
import 'preferences.dart';
import 'progress.dart';
import 'entry_details.dart' show RatingHistory;

class Editor extends StatefulWidget {
  final Entry initial;
  final Library library;
  final Preferences prefs;
  final Hit? hit;
  final bool mixed;
  final Future<bool> Function()? onDelete;
  const Editor(
    this.initial,
    this.library,
    this.prefs, {
    super.key,
    this.hit,
    this.mixed = false,
    this.onDelete,
  });
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final item = widget.initial;
  late int category = item.category, status = item.status;
  late bool favorite = item.favorite;
  late String title = item.title,
      year = item.year,
      notes = item.notes,
      tags = item.tags,
      score = item.score?.toStringAsFixed(1) ?? '',
      minutes = item.minutes == 0 ? '' : '${item.minutes}';
  late Tracking tracking = item.tracking;
  Tracking get currentTracking => (
    status: status,
    season: tracksSeasons(category) ? tracking.season : 0,
    progress: tracking.progress,
    total: tracking.total,
  );
  late final criteria = item.criteria.entries
      .map((e) => [e.key, e.value.first.toString(), e.value.last.toString()])
      .toList();
  late final history = widget.library.history(item.id);
  late Uint8List? image = item.updated == 0
      ? null
      : widget.library.cover(item.id);
  bool changed = false;
  late Uint8List? backdrop = item.updated == 0
      ? null
      : widget.library.backdrop(item.id);
  bool backdropChanged = false;
  String? error;

  late String description = item.description,
      genres = item.genres,
      credits = item.credits,
      source = item.source;
  late final titleInput = TextEditingController(text: title);
  late bool mixed = widget.mixed;
  Timer? delay;
  List<Hit> suggestions = [];
  String? hint;
  bool searching = false, loading = false, started = false;
  int revision = 0, edition = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!started && widget.hit != null) {
      started = true;
      selectHit(widget.hit!);
    }
  }

  @override
  void dispose() {
    delay?.cancel();
    titleInput.dispose();
    super.dispose();
  }

  void suggest(String value, {bool manual = false}) {
    title = value;
    delay?.cancel();
    final id = ++revision, q = value.trim();
    setState(() {
      suggestions = [];
      hint = null;
      searching = false;
    });
    if (q.isEmpty || (!manual && (q.length < 2 || item.updated != 0))) return;
    final lang = Localizations.localeOf(context).languageCode;
    final kinds = mixed ? [0, 1] : [category];
    delay = Timer(
      manual ? Duration.zero : const Duration(milliseconds: 450),
      () async {
        if (!mounted || id != revision) return;
        setState(() => searching = true);
        var errors = 0;
        final groups = await Future.wait(
          kinds.map((type) async {
            try {
              return await lookup(q, type, lang);
            } catch (_) {
              errors++;
              return <Hit>[];
            }
          }),
        );
        if (!mounted || id != revision) return;
        setState(() {
          searching = false;
          suggestions = [
            for (int i = 0; i < 6; i++)
              for (final group in groups)
                if (group.length > i) group[i],
          ].take(6).toList();
          if (suggestions.isEmpty) {
            hint = errors == kinds.length
                ? context.tr(
                    'Нет связи с каталогом. Можно заполнить вручную.',
                    'Offline. Enter details manually.',
                  )
                : context.tr('Ничего не найдено', 'No matches');
          }
        });
      },
    );
  }

  Future<void> selectHit(Hit hit) async {
    delay?.cancel();
    if (widget.hit == null || edition > 0) FocusScope.of(context).unfocus();
    final id = ++revision;
    final lang = Localizations.localeOf(context).languageCode;
    setState(() {
      suggestions = [];
      hint = null;
      searching = false;
      loading = true;
      if (item.updated == 0) {
        titleInput.text = title = hit.title;
        category = hit.category;
      }
      mixed = false;
    });
    final data = await enrich(hit, lang);
    if (!mounted || revision != id) return;
    final cover = await downloadCover(data.poster);
    if (!mounted || revision != id) return;
    final existing = item.updated != 0;
    if (existing) {
      setState(() => loading = false);
    }
    final selection = existing ? await review(data, cover) : null;
    if (!mounted || revision != id) return;
    setState(() {
      loading = false;
      if (existing && selection == null) return;
      bool use(String key) => !existing || selection!.contains(key);
      if (use('title')) titleInput.text = title = data.title;
      if (use('year')) year = data.year;
      if (use('description')) description = data.description;
      if (use('genres')) genres = data.genres;
      if (use('credits')) credits = data.detail;
      if (data.source.isNotEmpty) source = data.source;
      if (use('image') && cover != null) {
        image = cover;
        changed = true;
      }
      edition++;
      if (existing) {
        hint = context.tr(
          'Данные подставлены. Нажмите «Сохранить», чтобы применить.',
          'Details filled in. Save to apply.',
        );
      } else if (cover == null) {
        hint = context.tr(
          'Обложка недоступна. Можно выбрать файл.',
          'No cover available. Choose a file instead.',
        );
      }
    });
  }

  Hit? knownHit() => linkedHit(source, category, title, year, credits);

  Future<Set<String>?> review(Hit hit, Uint8List? bytes) async {
    final t = context.tr;
    final changes = <String, (String, String, String)>{
      'title': (t('Название', 'Title'), title, hit.title),
      'year': (t('Год', 'Year'), year, hit.year),
      'genres': (t('Жанры', 'Genres'), genres, hit.genres),
      'description': (
        t('Описание', 'Description'),
        description,
        hit.description,
      ),
      'credits': (
        t('Авторы и сведения', 'Credits and details'),
        credits,
        hit.detail,
      ),
    }..removeWhere((_, v) => v.$3.isEmpty || v.$2 == v.$3);
    final selected = changes.keys.toSet();
    if (bytes != null && image == null) selected.add('image');
    return showDialog<Set<String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          void toggle(String key, bool? checked) => update(() {
            if (checked == true) {
              selected.add(key);
            } else {
              selected.remove(key);
            }
          });
          return AlertDialog(
            insetPadding: const EdgeInsets.all(14),
            title: Text(t('Обновить сведения', 'Update details')),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (changes.isEmpty && bytes == null)
                      Text(
                        t(
                          'Новых данных нет. Попробуйте выбрать другой результат.',
                          'No new information. Try another result.',
                        ),
                      ),
                    for (final e in changes.entries)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: selected.contains(e.key),
                        onChanged: (v) => toggle(e.key, v),
                        title: Text(
                          e.value.$1,
                          style: TextStyle(
                            color: c.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (e.value.$2.isNotEmpty)
                              Text(
                                e.value.$2,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.muted,
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                            Text(
                              e.value.$3,
                              style: TextStyle(
                                color: Theme.of(c).colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (bytes != null)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: selected.contains('image'),
                        onChanged: (v) => toggle('image', v),
                        title: Text(t('Обложка', 'Cover')),
                        subtitle: Align(
                          alignment: Alignment.centerLeft,
                          child: Image.memory(
                            bytes,
                            height: 120,
                            cacheWidth: 180,
                          ),
                        ),
                      ),
                    Text(
                      t(
                        'Оценки, прогресс, заметки и теги сохранятся.',
                        'Ratings, progress, notes and tags are preserved.',
                      ),
                      style: TextStyle(color: c.muted),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(t('Отмена', 'Cancel')),
              ),
              FilledButton(
                onPressed: selected.isEmpty
                    ? null
                    : () => Navigator.pop(c, selected),
                child: Text(t('Подставить', 'Use selected')),
              ),
            ],
          );
        },
      ),
    );
  }

  double? number(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
  Future<void> pick({bool forBackdrop = false}) async {
    try {
      final bytes = await pickLocalCover();
      if (mounted && bytes != null) {
        setState(() {
          if (forBackdrop) {
            backdrop = bytes;
            backdropChanged = true;
          } else {
            image = bytes;
            changed = true;
          }
          error = null;
        });
      }
    } catch (failure) {
      if (mounted) {
        setState(
          () => error = failure is CoverTooLarge
              ? context.tr(
                  'Изображение должно быть меньше 12 МБ',
                  'Image must be smaller than 12 MB',
                )
              : context.tr(
                  'Не удалось открыть изображение',
                  'Cannot open image',
                ),
        );
      }
    }
  }

  void submit() {
    void fail(String s) => setState(() => error = s);
    final rating = number(score);
    final duration = minutes.trim().isEmpty ? 0 : int.tryParse(minutes.trim());
    bool valid(double? n) => n != null && n >= 0 && n <= 10;
    if (title.trim().isEmpty) {
      return fail(context.tr('Введите название', 'Enter a title'));
    }
    if (year.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(year)) {
      return fail(
        context.tr('Укажите год из четырёх цифр', 'Use a four-digit year'),
      );
    }
    if (score.trim().isNotEmpty && !valid(rating)) {
      return fail(
        context.tr(
          'Оценка должна быть от 0 до 10',
          'Rating must be between 0 and 10',
        ),
      );
    }
    if (duration == null || duration < 0 || duration > 10080) {
      return fail(
        context.tr(
          'Укажите длительность в минутах',
          'Enter a duration in minutes',
        ),
      );
    }
    final value = currentTracking;
    if (!validTracking(category, value)) {
      return fail(
        context.tr(
          'Проверьте сезон, прогресс и общее количество',
          'Check the season, progress and total',
        ),
      );
    }
    final values = <String, List<double>>{};
    for (final c in criteria) {
      final name = c[0].trim(), value = number(c[1]), weight = number(c[2]);
      if (name.isEmpty ||
          values.containsKey(name) ||
          !valid(value) ||
          weight == null ||
          !weight.isFinite ||
          weight < 0.1 ||
          weight > 100) {
        return fail(
          context.tr(
            'Укажите разные критерии, баллы 0–10 и вес от 0,1 до 100',
            'Use unique criteria, scores from 0 to 10 and weights from 0.1 to 100',
          ),
        );
      }
      values[name] = [value!, weight];
    }
    try {
      final saved = widget.library.save(
        Entry(
          id: item.id,
          title: title.trim(),
          year: year,
          description: description.trim(),
          genres: genres.trim(),
          credits: credits.trim(),
          source: source,
          category: category,
          status: status,
          notes: notes.trim(),
          tags: tags.trim(),
          score: rating == null ? null : (rating * 10).round() / 10,
          minutes: duration,
          progress: value.progress,
          total: value.total,
          season: value.season,
          favorite: favorite,
          criteria: values,
        ),
        image: changed ? image : null,
        clear: changed && image == null,
        backdrop: backdropChanged ? backdrop : null,
        clearBackdrop: backdropChanged && backdrop == null,
        expectedVersion: item.updated == 0 ? null : item.updated,
      );
      if (!saved) {
        return fail(
          context.tr(
            'Запись была изменена или удалена. Закройте редактор и откройте её заново.',
            'The entry changed or was deleted. Close the editor and reopen it.',
          ),
        );
      }
      Navigator.pop(context, true);
    } catch (_) {
      fail(
        context.tr(
          'Не удалось сохранить запись. Проверьте доступ к базе и свободное место.',
          'Cannot save. Check database permissions and disk space.',
        ),
      );
    }
  }

  Widget field(
    String label,
    String value,
    ValueChanged<String> update, {
    int lines = 1,
    bool focus = false,
  }) => TextFormField(
    key: ValueKey((label, edition)),
    initialValue: value,
    autofocus: focus,
    maxLines: lines,
    onChanged: (v) {
      update(v);
      if (label.contains("/ 10")) setState(() {});
    },
    style: label.contains("/ 10") && number(score)?.isFinite == true
        ? TextStyle(color: widget.prefs.score(context, number(score)!))
        : null,
    decoration: InputDecoration(labelText: label),
  );
  Widget select(
    String label,
    List<String> items,
    int value,
    ValueChanged<int> update,
  ) => DropdownButtonFormField<int>(
    borderRadius: controlRadius,
    key: ValueKey((label, value)),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (int i = 0; i < items.length; i++)
        DropdownMenuItem(
          value: i,
          child: Text(items[i], overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => setState(() => update(v!)),
  );
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: Row(
        children: [
          Expanded(
            child: Text(
              item.updated == 0
                  ? context.tr('Новая запись', 'New entry')
                  : context.tr('Изменить запись', 'Edit entry'),
            ),
          ),
          IconButton(
            tooltip: context.tr('Избранное', 'Favourite'),
            icon: Icon(
              favorite ? Icons.favorite : Icons.favorite_border,
              color: favorite ? Colors.pinkAccent : null,
            ),
            onPressed: () => setState(() => favorite = !favorite),
          ),
        ],
      ),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: AbsorbPointer(
            absorbing: loading,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                const SizedBox(height: 1),
                select(
                  context.tr('Категория', 'Category'),
                  context.types,
                  category,
                  (v) {
                    category = v;
                    mixed = false;
                    suggest(title);
                  },
                ),
                TextFormField(
                  controller: titleInput,
                  readOnly: loading,
                  autofocus: item.updated == 0 && widget.hit == null,
                  onChanged: suggest,
                  decoration: InputDecoration(
                    labelText: context.tr('Название', 'Title'),
                    helperText: item.updated == 0 && widget.hit == null
                        ? mixed
                              ? context.tr(
                                  'Онлайн-поиск фильмов и сериалов',
                                  'Online film and series search',
                                )
                              : context.tr(
                                  'Подсказки из каталога при вводе',
                                  'Online suggestions as you type',
                                )
                        : null,
                    helperMaxLines: 2,
                  ),
                ),
                if (item.updated != 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton.icon(
                          onPressed: loading || title.trim().isEmpty
                              ? null
                              : () {
                                  final known = knownHit();
                                  if (known != null) {
                                    selectHit(known);
                                  } else {
                                    suggest(title, manual: true);
                                  }
                                },
                          icon: const Icon(
                            Icons.auto_fix_high_outlined,
                            size: 18,
                          ),
                          label: Text(context.tr('Автозаполнение', 'Autofill')),
                        ),
                        if (knownHit() != null)
                          TextButton(
                            onPressed: () => suggest(title, manual: true),
                            child: Text(
                              context.tr('Найти другое', 'Find another'),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (searching || loading) const LinearProgressIndicator(),
                if (loading)
                  Text(
                    context.tr(
                      'Загружаем данные и обложку…',
                      'Loading details and cover…',
                    ),
                  ),
                if (hint != null)
                  Text(hint!, style: TextStyle(color: context.muted)),
                if (suggestions.isNotEmpty)
                  Column(
                    children: [
                      for (final hit in suggestions)
                        HitRow(hit, () => selectHit(hit), compact: true),
                    ],
                  ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (image != null)
                      Image.memory(
                        image!,
                        height: 144,
                        width: 102,
                        fit: BoxFit.cover,
                        cacheWidth: 220,
                      ),
                    OutlinedButton.icon(
                      onPressed: pick,
                      icon: const Icon(Icons.image_outlined),
                      label: Text(
                        image == null
                            ? context.tr('Добавить обложку', 'Add cover')
                            : context.tr('Заменить', 'Replace'),
                      ),
                    ),
                    if (image != null)
                      IconButton(
                        tooltip: context.tr('Убрать обложку', 'Remove cover'),
                        onPressed: () => setState(() {
                          image = null;
                          changed = true;
                        }),
                        icon: const Icon(Icons.close),
                      ),
                  ],
                ),
                select(
                  context.tr('Статус', 'Status'),
                  context.states,
                  status,
                  (v) => status = v,
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Tooltip(
                    message: context.tr('Обновить прогресс', 'Update progress'),
                    child: TextButton.icon(
                      onPressed: () async {
                        final value = await editProgress(
                          context,
                          category,
                          currentTracking,
                        );
                        if (mounted && value != null) {
                          setState(() {
                            tracking = value;
                            status = value.status;
                          });
                        }
                      },
                      icon: const Icon(Icons.timelapse_outlined),
                      label: Text(
                        progressLabel(context, category, currentTracking),
                      ),
                    ),
                  ),
                ),
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: field(
                        context.tr('Год', 'Year'),
                        year,
                        (v) => year = v,
                      ),
                    ),
                    Expanded(
                      child: field(
                        context.tr('Оценка / 10', 'Rating / 10'),
                        score,
                        (v) => score = v,
                      ),
                    ),
                  ],
                ),
                Text(
                  context.tr('О произведении', 'About'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => pick(forBackdrop: true),
                      icon: const Icon(Icons.wallpaper_outlined),
                      label: Text(
                        backdrop == null
                            ? context.tr(
                                'Выбрать фон страницы',
                                'Choose page background',
                              )
                            : context.tr(
                                'Заменить фон страницы',
                                'Replace page background',
                              ),
                      ),
                    ),
                    if (backdrop != null)
                      TextButton(
                        onPressed: () => setState(() {
                          backdrop = null;
                          backdropChanged = true;
                        }),
                        child: Text(
                          context.tr('Убрать фон', 'Remove background'),
                        ),
                      ),
                  ],
                ),
                field(
                  context.tr('Длительность, мин', 'Duration, min'),
                  minutes,
                  (value) => minutes = value,
                ),
                field(context.tr('Жанры', 'Genres'), genres, (v) => genres = v),
                field(
                  context.tr('Авторы и сведения', 'Credits and details'),
                  credits,
                  (v) => credits = v,
                  lines: 2,
                ),
                field(
                  context.tr('Описание', 'Description'),
                  description,
                  (v) => description = v,
                  lines: 4,
                ),
                if (source.isNotEmpty)
                  Text(
                    source,
                    style: TextStyle(color: context.muted, fontSize: 12),
                  ),
                Text(
                  context.tr('Личное', 'Personal'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                field(
                  context.tr('Теги через запятую', 'Comma-separated tags'),
                  tags,
                  (v) => tags = v,
                ),
                field(
                  context.tr('Мои впечатления', 'Notes'),
                  notes,
                  (v) => notes = v,
                  lines: 3,
                ),
                for (final c in criteria)
                  Row(
                    key: ObjectKey(c),
                    spacing: 6,
                    children: [
                      Expanded(
                        flex: 2,
                        child: field(
                          context.tr('Критерий', 'Criterion'),
                          c[0],
                          (v) => c[0] = v,
                        ),
                      ),
                      Expanded(
                        child: field(
                          context.tr('Балл', 'Score'),
                          c[1],
                          (v) => c[1] = v,
                        ),
                      ),
                      Expanded(
                        child: field(
                          context.tr('Вес', 'Weight'),
                          c[2],
                          (v) => c[2] = v,
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(() => criteria.remove(c)),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                TextButton.icon(
                  onPressed: () => setState(() => criteria.add(['', '', '1'])),
                  icon: const Icon(Icons.add),
                  label: Text(
                    context.tr('Добавить критерий оценки', 'Add criterion'),
                  ),
                ),
                if (history.isNotEmpty)
                  ExpansionTile(
                    title: Text(
                      context.tr('История личной оценки', 'Rating history'),
                    ),
                    children: [RatingHistory(history, widget.prefs)],
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (error != null)
          SizedBox(
            width: 550,
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (widget.onDelete case final delete?)
          TextButton.icon(
            onPressed: loading
                ? null
                : () async {
                    if (await delete() && context.mounted) {
                      Navigator.pop(context);
                    }
                  },
            style: ButtonStyle(
              foregroundColor: enabledColour(
                Theme.of(context).colorScheme.error,
              ),
            ),
            icon: const Icon(Icons.delete_outline),
            label: Text(context.tr('Удалить', 'Delete')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Отмена', 'Cancel')),
        ),
        FilledButton(
          onPressed: loading ? null : submit,
          child: Text(context.tr('Сохранить', 'Save')),
        ),
      ],
    );
  }
}
