part of 'preferences.dart';

extension CriteriaTemplates on Preferences {
  Map<String, double> defaultCriteria(int category) {
    final en = lang == 'en';
    final names = switch (category) {
      7 => en ? ['Gameplay', 'Story', 'Sound'] : ['Геймплей', 'Сюжет', 'Звук'],
      9 =>
        en ? ['Style', 'Characters', 'Pacing'] : ['Стиль', 'Персонажи', 'Темп'],
      _ => const <String>[],
    };
    return {for (final name in names) name: 1};
  }

  Map<String, double> criteriaTemplate(int category) {
    final stored = values['criteriaTemplate.$category'];
    if (stored != null && stored.isNotEmpty) {
      try {
        final data = jsonDecode(stored);
        if (data is Map<String, dynamic> &&
            data.values.every((v) => v is num)) {
          final template = data.map(
            (name, weight) => MapEntry(name, (weight as num).toDouble()),
          );
          if (_validTemplate(template)) return template;
        }
      } on FormatException {
        // A damaged preference should not prevent editing entries.
      }
    }
    return defaultCriteria(category);
  }

  void saveCriteriaTemplate(int category, Map<String, double>? template) {
    if (template != null && !_validTemplate(template)) {
      throw ArgumentError('Invalid template');
    }
    set(
      'criteriaTemplate.$category',
      template == null ? '' : jsonEncode(template),
    );
  }
}

bool _validTemplate(Map<String, double> template) {
  final names = <String>{};
  return template.entries.every(
    (e) =>
        e.key.trim().isNotEmpty &&
        e.key == e.key.trim() &&
        names.add(e.key.toLowerCase()) &&
        e.value >= .1 &&
        e.value <= 100,
  );
}

Future<void> editCriteriaTemplate(
  BuildContext context,
  Preferences prefs, {
  int? category,
}) async {
  final t = context.tr;
  final types = context.types;
  final index =
      category ??
      await showDialog<int>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(t('Шаблоны критериев', 'Rating templates')),
          children: [
            for (final (i, name) in types.indexed)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, i),
                child: Row(
                  children: [
                    Expanded(child: Text(name)),
                    Text(
                      '${prefs.criteriaTemplate(i).length}',
                      style: TextStyle(color: ctx.muted),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
          ],
        ),
      );
  if (index == null || !context.mounted) return;
  List<List<String>> rowsFor(Map<String, double> template) => [
    for (final e in template.entries) [e.key, e.value.toString()],
  ];
  var rows = rowsFor(prefs.criteriaTemplate(index));
  var reset = false;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, update) {
        void change(VoidCallback action) => update(() {
          reset = false;
          error = null;
          action();
        });
        void save() {
          final template = {
            for (final row in rows)
              row.first.trim():
                  double.tryParse(row.last.trim().replaceAll(',', '.')) ??
                  double.nan,
          };
          if (template.length != rows.length || !_validTemplate(template)) {
            update(
              () => error = t(
                'Укажите разные названия и вес от 0,1 до 100.',
                'Enter unique names and weights from 0.1 to 100.',
              ),
            );
            return;
          }
          try {
            prefs.saveCriteriaTemplate(index, reset ? null : template);
            Navigator.pop(ctx);
          } catch (_) {
            update(
              () => error = t(
                'Не удалось сохранить шаблон.',
                'Could not save template.',
              ),
            );
          }
        }

        return AlertDialog(
          insetPadding: const EdgeInsets.all(14),
          title: Text('${t("Шаблон", "Template")} · ${types[index]}'),
          scrollable: true,
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                Text(
                  t(
                    'Шаблон добавляет критерии в редакторе. Сохранённые оценки не изменятся.',
                    'Add criteria from this template in the editor. Saved ratings stay unchanged.',
                  ),
                  style: TextStyle(color: ctx.muted),
                ),
                for (final row in rows)
                  Row(
                    key: ObjectKey(row),
                    spacing: 8,
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          initialValue: row.first,
                          decoration: InputDecoration(
                            labelText: t('Критерий', 'Criterion'),
                          ),
                          onChanged: (v) => change(() => row[0] = v),
                        ),
                      ),
                      Expanded(
                        child: TextFormField(
                          initialValue: row.last,
                          decoration: InputDecoration(
                            labelText: t('Вес', 'Weight'),
                          ),
                          onChanged: (v) => change(() => row[1] = v),
                        ),
                      ),
                      IconButton(
                        tooltip: t('Удалить критерий', 'Remove criterion'),
                        onPressed: () => change(() => rows.remove(row)),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: () => change(() => rows.add(['', '1'])),
                      icon: const Icon(Icons.add),
                      label: Text(t('Добавить критерий', 'Add criterion')),
                    ),
                    TextButton(
                      onPressed: () => change(() {
                        rows = rowsFor(prefs.defaultCriteria(index));
                        reset = true;
                      }),
                      child: Text(t('Сбросить', 'Reset')),
                    ),
                  ],
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: save,
              child: Text(t('Сохранить шаблон', 'Save template')),
            ),
          ],
        );
      },
    ),
  );
}
