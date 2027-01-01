import 'package:material_ui/material_ui.dart';

import 'csv_import.dart';
import 'appearance.dart';
import 'preferences.dart';

class CsvImportDialog extends StatefulWidget {
  const CsvImportDialog(this.sheet, this.path, {super.key});
  final CsvSheet sheet;
  final String path;

  @override
  State<CsvImportDialog> createState() => _CsvImportDialogState();
}

class _CsvImportDialogState extends State<CsvImportDialog> {
  late final mapping = widget.sheet.headers.map(CsvField.detect).toList();
  CsvPolicy policy = CsvPolicy.skip;
  late bool letterboxd = widget.sheet.letterboxd;
  bool includeMatches = true;
  int category = 0;
  CsvPlan? plan;
  bool working = false, failed = false;
  bool errorsOnly = false;

  Future<void> preview() async {
    setState(() {
      working = true;
      failed = false;
      errorsOnly = false;
    });
    try {
      final result = await CsvImport(
        widget.sheet,
        mapping,
        letterboxd
            ? (includeMatches ? CsvPolicy.update : CsvPolicy.skip)
            : policy,
        category,
        letterboxd: letterboxd,
      ).preview(widget.path);
      if (mounted) setState(() => plan = result);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Widget choice<T extends Object>(
    String label,
    T value,
    Map<T, String> values,
    ValueChanged<T> change,
  ) {
    return ControlMenu<T>(
      fieldWidth: 260,
      tooltip: label,
      selected: value,
      enabled: !working,
      options: [
        for (final option in values.entries) (option.key, option.value),
      ],
      onSelected: (v) => setState(() => change(v)),
    );
  }

  Widget columns(String? warning) {
    final t = context.tr;
    final sheet = widget.sheet;
    return ListView(
      key: const ValueKey('csv-mapping'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      children: [
        if (sheet.letterboxd) ...[
          choice(t('Профиль импорта', 'Import profile'), letterboxd, {
            true: 'Letterboxd · diary.csv',
            false: t('Обычный CSV', 'Standard CSV'),
          }, (value) => letterboxd = value),
          const SizedBox(height: 16),
        ],
        if (letterboxd) ...[
          Text(
            t('Распознан дневник Letterboxd', 'Letterboxd diary detected'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            t(
              'Новые фильмы получат статус «Завершено». Каждый просмотр попадёт в дневник на дату Watched Date. Повторы останутся в одной карточке фильма.',
              'New films are marked completed. Each viewing is logged on its Watched Date. Rewatches share the same film entry.',
            ),
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            value: includeMatches,
            onChanged: working
                ? null
                : (v) => setState(() => includeMatches = v),
            title: Text(
              t(
                'Добавить просмотры к фильмам из библиотеки',
                'Import history for existing films',
              ),
            ),
            subtitle: Text(
              t(
                'Текущая оценка, статус, заметки и обложка сохранятся.',
                'Current rating, status, notes and cover stay unchanged.',
              ),
            ),
          ),
          const Divider(),
          for (final (label, target) in [
            ('Name · Year', t('Название и год', 'Title and year')),
            ('Watched Date', t('Дата просмотра', 'Viewing date')),
            ('Rating', t('Оценка · 4,5/5 → 9/10', 'Rating · 4.5/5 → 9/10')),
            ('Rewatch', t('Повторный просмотр', 'Rewatch')),
            ('Tags', t('Теги нового фильма', 'New film tags')),
            (
              'Review',
              t(
                'Заметка в дневнике · до 500 символов',
                'Diary note · up to 500 characters',
              ),
            ),
            ('Letterboxd URI', t('Ссылка на источник', 'Source link')),
          ])
            if (label.startsWith('Name') ||
                sheet.headers.any(
                  (h) => h.trim().toLowerCase() == label.toLowerCase(),
                ))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(color: context.muted),
                      ),
                    ),
                    Expanded(child: Text(target)),
                  ],
                ),
              ),
        ] else ...[
          Text(
            t(
              'Сопоставь колонки CSV с полями Scorate. Обязательно только название.',
              'Map CSV columns to Scorate fields. Only the title is required.',
            ),
          ),
          const SizedBox(height: 16),
          choice(t('При совпадении', 'On match'), policy, {
            CsvPolicy.skip: t('Пропустить', 'Skip'),
            CsvPolicy.update: t(
              'Обновить непустыми полями CSV',
              'Update using non-empty CSV cells',
            ),
            CsvPolicy.copy: t(
              'Создать отдельную запись',
              'Create a separate entry',
            ),
          }, (value) => policy = value),
          const SizedBox(height: 8),
          Text(
            t(
              'Сравниваем название и категорию. Если год указан в обеих записях, он тоже должен совпадать.',
              'Matches use title and category. Years must also match when both are known.',
            ),
          ),
          const SizedBox(height: 16),
          choice(t('Если категория не указана', 'Default category'), category, {
            for (final (i, name) in context.types.indexed) i: name,
          }, (value) => category = value),
          if (warning != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                warning,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const Divider(height: 24),
          for (final (i, header) in sheet.headers.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i + 1}. $header',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (sheet.rows.first.length > i)
                          Text(
                            sheet.rows.first[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: choice(t('Поле', 'Field'), mapping[i], {
                      for (final field in CsvField.values)
                        field: t(field.ru, field.en),
                    }, (value) => mapping[i] = value),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  String action(CsvRow row) {
    final t = context.tr;
    return switch (row.error) {
      CsvError.watchedDate => t(
        'Нужна дата просмотра ГГГГ-ММ-ДД не позднее сегодня',
        'Watched Date must be YYYY-MM-DD and not in the future',
      ),
      CsvError.filmYear => t(
        'Нужен год из четырёх цифр',
        'Use a four-digit year',
      ),
      CsvError.stars => t(
        'Оценка Letterboxd: 0,5–5 с шагом 0,5',
        'Letterboxd rating: 0.5–5 in half-star steps',
      ),
      CsvError.rewatch => t('Проверьте поле Rewatch', 'Check Rewatch'),
      CsvError.review => t(
        'Отзыв длиннее 500 символов',
        'Review exceeds 500 characters',
      ),
      CsvError.columns => t(
        'Число полей не совпадает с заголовком',
        'Column count mismatch',
      ),
      CsvError.title => t('Нет названия', 'Missing title'),
      CsvError.category => t('Неизвестная категория', 'Unknown category'),
      CsvError.status => t('Неизвестный статус', 'Unknown status'),
      CsvError.score => t(
        'Оценка должна быть от 0 до 10',
        'Rating must be 0–10',
      ),
      CsvError.favorite => t(
        'Избранное: укажи да или нет',
        'Favourite: use yes or no',
      ),
      CsvError.progress => t(
        'Проверьте сезон, прогресс и итог',
        'Check season, progress and total',
      ),
      CsvError.minutes => t(
        'Длительность: 0–10080 минут',
        'Duration: 0–10080 minutes',
      ),
      CsvError.ambiguous => t(
        'Несколько совпадений в библиотеке',
        'Multiple library matches',
      ),
      CsvError.repeated => t('Повтор в файле', 'Repeated entry in file'),
      null => switch (row.action) {
        CsvAction.add =>
          row.view != null
              ? t('Новый фильм', 'New film')
              : t('Добавить', 'Add'),
        CsvAction.copy => t('Создать копию', 'Create copy'),
        CsvAction.skip => t('Совпадение · пропустить', 'Match · skip'),
        CsvAction.update =>
          row.view != null
              ? t('Добавить просмотр', 'Add viewing')
              : t('Обновить', 'Update'),
        CsvAction.unchanged =>
          row.view != null
              ? t('Уже в дневнике', 'Already logged')
              : t('Без изменений', 'Unchanged'),
        CsvAction.invalid => t('Ошибка', 'Error'),
      },
    };
  }

  Widget results(CsvPlan result) {
    final t = context.tr;
    final changes = result.changes.length;
    final updates = result.changes
        .where((e) => result.versions.containsKey(e.id))
        .length;
    final skipped =
        result.rows.length - (result.letterboxd ? result.viewCount : changes);
    final invalid = result.rows.indexed
        .where((pair) => pair.$2.error != null)
        .toList();
    final errors = invalid.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          result.letterboxd
              ? t(
                  'Letterboxd · Просмотров: ${result.viewCount} · Новых фильмов: ${changes - updates} · Уже в библиотеке: $updates · Пропустить: $skipped (ошибок: $errors)',
                  'Letterboxd · Viewings: ${result.viewCount} · New films: ${changes - updates} · Existing: $updates · Skip: $skipped (errors: $errors)',
                )
              : t(
                  'Добавить: ${changes - updates} · Обновить: $updates · Пропустить: $skipped (ошибок: $errors)',
                  'Add: ${changes - updates} · Update: $updates · Skip: $skipped (errors: $errors)',
                ),
        ),
        const SizedBox(height: 6),
        Text(
          t(
            'Строки с ошибками будут пропущены. Перед импортом будет создана копия в Backups.',
            'Invalid rows will be skipped. A recovery copy will be saved in Backups before importing.',
          ),
        ),
        if (errors > 0)
          FilterChip(
            label: Text(t('Только ошибки', 'Errors only')),
            selected: errorsOnly,
            onSelected: (value) => setState(() => errorsOnly = value),
          ),
        const Divider(),
        Expanded(
          child: ListView.builder(
            key: ValueKey(errorsOnly),
            itemCount: errorsOnly ? errors : result.rows.length,
            itemBuilder: (_, i) {
              final (index, row) = errorsOnly
                  ? invalid[i]
                  : (i, result.rows[i]);
              final item = row.item ?? row.original;
              final old = row.original?.fields;
              final values = item?.fields;
              String show(CsvField field, dynamic value) {
                if (value == null || value == '') return '—';
                if (field == CsvField.status) return context.states[value];
                if (field == CsvField.category) return context.types[value];
                return '$value';
              }

              final summary = [
                if (item != null) context.types[item.category],
                if (item != null && item.year.isNotEmpty) item.year,
                if (row.view case final view?) ...[
                  view.day,
                  if (view.rewatch) t('Повтор', 'Rewatch'),
                  if (view.score != null)
                    '${view.score!.toStringAsFixed(1)}/10',
                ],
                action(row),
              ].join(' · ');
              final title = Text(
                '${index + 2}. ${row.title}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              );
              final details = Text(
                summary,
                style: TextStyle(
                  color: row.error == null
                      ? context.muted
                      : Theme.of(context).colorScheme.error,
                ),
              );
              if (row.item == null ||
                  values == null ||
                  (row.view != null &&
                      row.view!.uri.isEmpty &&
                      row.view!.note.isEmpty &&
                      item?.title == row.title &&
                      (row.original != null || item!.tags.isEmpty))) {
                return ListTile(
                  title: title,
                  subtitle: details,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                );
              }
              final update = row.action == CsvAction.update;
              return ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: title,
                subtitle: details,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                expandedAlignment: Alignment.centerLeft,
                children: [
                  if (row.view case final view?) ...[
                    if (item != null && item.title != row.title)
                      Text('${t("В библиотеке", "In library")}: ${item.title}'),
                    if (view.note.isNotEmpty) Text(view.note),
                    if (view.uri.isNotEmpty) Text(view.uri),
                    if (!update && item != null && item.tags.isNotEmpty)
                      Text('${t("Теги", "Tags")}: ${item.tags}'),
                  ] else
                    for (final field in CsvField.values.skip(1))
                      if (update
                          ? (old?[field.name] != values[field.name])
                          : (values[field.name] != null &&
                                values[field.name] != ''))
                        Text(
                          '${t(field.ru, field.en)}: ${update ? '${show(field, old?[field.name])} → ' : ''}${show(field, values[field.name])}',
                        ),
                  const SizedBox(height: 12),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final fields = mapping.where((f) => f != CsvField.ignore);
    final warning = !fields.contains(CsvField.title)
        ? t('Выберите колонку названия', 'Choose the title column')
        : fields.length != fields.toSet().length
        ? t('Поле выбрано дважды', 'A field is mapped twice')
        : null;
    final result = plan;
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      child: SizedBox(
        width: 720,
        height: 680,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                result == null
                    ? t('Импорт CSV', 'Import CSV')
                    : t('Предпросмотр импорта', 'Import preview'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (working) const LinearProgressIndicator(),
              if (failed)
                Text(
                  t('Не удалось проверить записи.', 'Could not check entries.'),
                ),
              Expanded(
                child: result == null ? columns(warning) : results(result),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(t('Отмена', 'Cancel')),
                  ),
                  if (result == null)
                    FilledButton(
                      onPressed: (letterboxd || warning == null) && !working
                          ? preview
                          : null,
                      child: Text(t('Предпросмотр', 'Preview')),
                    )
                  else ...[
                    TextButton(
                      onPressed: () => setState(() => plan = null),
                      child: Text(t('Назад', 'Back')),
                    ),
                    FilledButton(
                      onPressed: result.changes.isEmpty
                          ? null
                          : () => Navigator.pop(context, result),
                      child: Text(
                        result.letterboxd
                            ? t(
                                'Импортировать (${result.viewCount})',
                                'Import (${result.viewCount})',
                              )
                            : t(
                                'Импортировать (${result.changes.length})',
                                'Import (${result.changes.length})',
                              ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
