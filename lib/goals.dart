import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'appearance.dart';
import 'library.dart';
import 'preferences.dart';

enum Goal {
  monthCompleted(false, ActivityKind.completed),
  monthRated(false, ActivityKind.rated),
  yearCompleted(true, ActivityKind.completed),
  yearRated(true, ActivityKind.rated);

  const Goal(this.annual, this.kind);
  final bool annual;
  final ActivityKind kind;
  String get key => 'goal_$name';
  String label(BuildContext context) => kind == ActivityKind.completed
      ? context.tr('Завершить', 'Complete')
      : context.tr('Оценить', 'Rate');
  int target(Preferences prefs) {
    final value = int.tryParse(prefs.values[key] ?? '') ?? 0;
    return value >= 1 && value <= 9999 ? value : 0;
  }
}

class GoalProgress {
  GoalProgress(Library library, this.now) {
    final rows = library.db.select(
      '''
      SELECT 'rated' AS kind, count(DISTINCT h.id) AS annual,
        count(DISTINCT h.id) FILTER (WHERE h.changed>=?1) AS monthly
      FROM history h JOIN entries e ON e.id=h.id
      WHERE e.deleted=0 AND h.score IS NOT NULL AND h.changed BETWEEN ?2 AND ?3
      UNION ALL
      SELECT 'completed', count(DISTINCT a.entry_id),
        count(DISTINCT a.entry_id) FILTER (WHERE a.changed>=?1)
      FROM entry_activity a JOIN entries e ON e.id=a.entry_id
      WHERE e.deleted=0 AND a.kind='completed' AND a.changed BETWEEN ?2 AND ?3
    ''',
      [
        DateTime(now.year, now.month).microsecondsSinceEpoch,
        DateTime(now.year).microsecondsSinceEpoch,
        now.microsecondsSinceEpoch,
      ],
    );
    counts = {
      for (final g in Goal.values)
        g:
            rows.firstWhere((row) => row['kind'] == g.kind.name)[g.annual
                    ? 'annual'
                    : 'monthly']
                as int,
    };
  }
  final DateTime now;
  late final Map<Goal, int> counts;
}

Future<void> showGoalsEditor(
  BuildContext context,
  Preferences prefs,
  GoalProgress progress,
) {
  final targets = {for (final g in Goal.values) g: g.target(prefs)};
  final t = context.tr;
  bool failed = false;
  return showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        insetPadding: const EdgeInsets.all(14),
        title: Text(t('Цели', 'Goals')),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Text(
                  t(
                    'Каждое произведение учитывается один раз за период. Оставьте поле пустым, чтобы отключить цель.',
                    'Each entry counts once per period. Leave a field blank to disable a goal.',
                  ),
                ),
                for (final annual in [false, true]) ...[
                  Text(
                    annual ? t('На год', 'Yearly') : t('На месяц', 'Monthly'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Row(
                    spacing: 10,
                    children: [
                      for (final g in Goal.values.where(
                        (g) => g.annual == annual,
                      ))
                        Expanded(
                          child: TextFormField(
                            key: ValueKey(g),
                            initialValue: targets[g] == 0
                                ? ''
                                : '${targets[g]}',
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(4),
                            ],
                            decoration: InputDecoration(
                              labelText: g.label(context),
                              helperText: t(
                                'Уже: ${progress.counts[g]}',
                                'So far: ${progress.counts[g]}',
                              ),
                            ),
                            onChanged: (v) => targets[g] = int.tryParse(v) ?? 0,
                          ),
                        ),
                    ],
                  ),
                ],
                if (failed)
                  Text(
                    t('Не удалось сохранить цели', 'Could not save goals'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Отмена', 'Cancel')),
          ),
          FilledButton(
            onPressed: () {
              try {
                prefs.saveAll({
                  for (final g in Goal.values) g.key: '${targets[g]}',
                });
              } catch (_) {
                update(() => failed = true);
                return;
              }
              Navigator.pop(context);
            },
            child: Text(t('Сохранить', 'Save')),
          ),
        ],
      ),
    ),
  );
}

class GoalsCard extends StatelessWidget {
  const GoalsCard(this.prefs, this.progress, {super.key});
  final Preferences prefs;
  final GoalProgress progress;
  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: DashboardSection.goals.label(context),
      icon: Icons.flag_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          for (final annual in [false, true])
            if (Goal.values.any(
              (g) => g.annual == annual && g.target(prefs) > 0,
            )) ...[
              Text(
                annual
                    ? '${progress.now.year}'
                    : MaterialLocalizations.of(
                        context,
                      ).formatMonthYear(progress.now),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final g in Goal.values)
                if (g.annual == annual && g.target(prefs) > 0) ...[
                  Row(
                    children: [
                      Expanded(child: Text(g.label(context))),
                      Text('${progress.counts[g]} / ${g.target(prefs)}'),
                    ],
                  ),
                  LinearProgressIndicator(
                    key: ValueKey(g.key),
                    borderRadius: controlRadius,
                    value: (progress.counts[g]! / g.target(prefs)).clamp(0, 1),
                    semanticsLabel: g.label(context),
                  ),
                ],
            ],
        ],
      ),
    );
  }
}
