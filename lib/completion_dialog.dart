import 'package:material_ui/material_ui.dart';
import 'library.dart';
import 'preferences.dart';

class CompletionDialog extends StatefulWidget {
  const CompletionDialog(this.library, this.entry, {super.key, this.progress});
  final String? progress;
  final Library library;
  final Entry entry;

  @override
  State<CompletionDialog> createState() => _CompletionDialogState();
}

class _CompletionDialogState extends State<CompletionDialog> {
  late final today = DateUtils.dateOnly(DateTime.now());
  late final yesterday = DateTime(today.year, today.month, today.day - 1);
  late DateTime day = today;
  String rating = '', note = '';
  String? error;
  bool invalid = false;

  Future<void> calendar() async {
    final chosen = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(1900),
      lastDate: today,
    );
    if (mounted && chosen != null) setState(() => day = chosen);
  }

  void submit() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final t = context.tr;
    final score = double.tryParse(rating.trim().replaceAll(',', '.'));
    if (rating.trim().isNotEmpty &&
        (score == null || !score.isFinite || score < 0 || score > 10)) {
      setState(() => invalid = true);
      return;
    }
    if (note.trim().runes.length > 500) {
      setState(
        () => error = t('Не больше 500 символов', 'Up to 500 characters'),
      );
      return;
    }
    try {
      final change = widget.library.complete(widget.entry, (
        day: day,
        score: score,
        note: note,
      ));
      if (change == null) {
        setState(
          () => error = t(
            'Запись изменилась. Откройте её заново.',
            'The entry changed. Reopen it.',
          ),
        );
        return;
      }
      Navigator.pop(context, change);
    } catch (_) {
      setState(
        () => error = t(
          'Не удалось сохранить. Попробуйте ещё раз.',
          'Could not save. Try again.',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final entry = widget.entry;
    final theme = Theme.of(context);
    final date = MaterialLocalizations.of(context).formatShortDate(day);
    final existing = entry.score?.toStringAsFixed(1);
    return AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: Text(t('Завершить и оценить', 'Complete and rate')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                entry.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: context.accent,
                ),
              ),
              if (widget.progress case final progress?)
                Row(
                  spacing: 6,
                  children: [
                    Icon(Icons.task_alt, size: 18, color: context.accent),
                    Expanded(
                      child: Text(
                        '${context.states[2]} · $progress',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              Text(
                t('Дата завершения', 'Completion date'),
                style: theme.textTheme.labelLarge,
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    label: Text(t('Сегодня', 'Today')),
                    selected: day == today,
                    onSelected: (_) => setState(() => day = today),
                  ),
                  ChoiceChip(
                    label: Text(t('Вчера', 'Yesterday')),
                    selected: day == yesterday,
                    onSelected: (_) => setState(() => day = yesterday),
                  ),
                  TextButton.icon(
                    onPressed: calendar,
                    icon: const Icon(Icons.calendar_today_outlined, size: 17),
                    label: Text(date),
                  ),
                ],
              ),
              TextField(
                key: const ValueKey('completion-rating'),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: t('Оценка / 10', 'Rating / 10'),
                  prefixIcon: const Icon(Icons.star_outline),
                  helperMaxLines: 2,
                  helperText: existing == null
                      ? t('Необязательно', 'Optional')
                      : t(
                          'Пустое поле сохранит оценку $existing',
                          'Leave blank to keep $existing',
                        ),
                  errorText: invalid
                      ? t(
                          'Введите число от 0 до 10',
                          'Enter a number from 0 to 10',
                        )
                      : null,
                ),
                onChanged: (v) {
                  rating = v;
                  if (invalid) setState(() => invalid = false);
                },
              ),
              TextField(
                key: const ValueKey('completion-note'),
                decoration: InputDecoration(
                  labelText: t('Заметка в дневнике', 'Diary note'),
                  alignLabelWithHint: true,
                ),
                minLines: 2,
                maxLines: 4,
                maxLength: 500,
                onChanged: (v) => note = v,
              ),
              if (error != null)
                Text(error!, style: TextStyle(color: theme.colorScheme.error)),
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
          onPressed: submit,
          child: Text(t('Завершить', 'Complete')),
        ),
      ],
    );
  }
}
