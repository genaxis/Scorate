import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'library_transfer.dart';
import 'csv_import.dart';
import 'csv_import_dialog.dart';
import 'preferences.dart';

class LibraryDataActions extends StatefulWidget {
  const LibraryDataActions(
    this.folder,
    this.onRestored, {
    super.key,
    this.onImported,
  });
  final Directory folder;
  final VoidCallback onRestored;
  final VoidCallback? onImported;

  @override
  State<LibraryDataActions> createState() => _LibraryDataActionsState();
}

Future<T> withBusyDialog<T>(
  BuildContext context,
  String label,
  Future<T> Function() task,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final progress = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(label),
        content: const LinearProgressIndicator(),
      ),
    ),
  );
  unawaited(navigator.push(progress));
  try {
    return await task();
  } finally {
    if (navigator.mounted && progress.isActive) {
      navigator.removeRoute(progress);
    }
  }
}

class _LibraryDataActionsState extends State<LibraryDataActions> {
  static const files = MethodChannel('scorate/files');
  late final transfer = LibraryTransfer(widget.folder);
  bool working = false;

  void report(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<T> whileBusy<T>(String label, Future<T> Function() task) =>
      withBusyDialog(context, label, task);

  Future<void> export(LibraryExport format) async {
    if (working) return;
    final t = context.tr;
    setState(() => working = true);
    try {
      final method = switch (format) {
        LibraryExport.sqlite => 'saveLibraryCopy',
        LibraryExport.json => 'saveLibraryJson',
        LibraryExport.csv => 'saveLibraryCsv',
      };
      final destination = await files.invokeMethod<String>(method);
      if (!mounted || destination == null) return;
      await whileBusy(
        t('Сохранение библиотеки', 'Saving library'),
        () => transfer.export(destination, format),
      );
      if (mounted) report(t('Файл сохранён', 'File saved'));
    } on LiveLibraryFile {
      if (mounted) {
        report(
          t(
            'Выберите другое имя: нельзя перезаписывать рабочую базу.',
            'Choose another file: the live library cannot be overwritten.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        report(t('Не удалось сохранить файл', 'Could not save file'));
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> importCsv() async {
    if (working) return;
    final t = context.tr;
    setState(() => working = true);
    var committing = false, committed = false;
    try {
      final source = await files.invokeMethod<String>('openLibraryCsv');
      if (!mounted || source == null) return;
      final sheet = await whileBusy(
        t('Чтение CSV', 'Reading CSV'),
        () => CsvSheet.read(source),
      );
      if (!mounted) return;
      final plan = await showDialog<CsvPlan>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CsvImportDialog(sheet, transfer.databasePath),
      );
      if (!mounted || plan == null) return;
      committing = true;
      await whileBusy(
        t('Импорт CSV', 'Importing CSV'),
        () => plan.commit(transfer.databasePath),
      );
      if (!mounted) return;
      committed = true;
      (widget.onImported ?? widget.onRestored)();
      report(
        plan.letterboxd
            ? t(
                'Добавлено просмотров: ${plan.viewCount} · Фильмов: ${plan.changes.length}',
                'Viewings added: ${plan.viewCount} · Films: ${plan.changes.length}',
              )
            : t(
                'Импортировано: ${plan.changes.length}',
                'Imported: ${plan.changes.length}',
              ),
      );
    } on FormatException catch (error) {
      if (mounted) {
        report(
          error.message == 'size'
              ? t(
                  'Лимит: 32 МБ, 50 000 записей, 256 колонок.',
                  'Limit: 32 MB, 50,000 entries, 256 columns.',
                )
              : t(
                  'Проверьте кодировку UTF-8, кавычки и наличие заголовка и данных.',
                  'Check UTF-8 encoding, quoting, headers and data.',
                ),
        );
      }
    } catch (_) {
      if (mounted) {
        report(
          committed
              ? t(
                  'Импорт завершён. Перезапусти приложение для обновления данных.',
                  'Import complete. Restart the app to refresh the library.',
                )
              : committing
              ? t(
                  'Не удалось импортировать. Проверьте доступ к базе и повторите предпросмотр.',
                  'Import failed. Check database access and preview again.',
                )
              : t('Не удалось прочитать CSV', 'Could not read CSV'),
        );
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  List<File> localCopies() {
    try {
      return Snapshots(widget.folder).output
          .listSync(followLinks: false)
          .whereType<File>()
          .where((file) => file.path.toLowerCase().endsWith('.sqlite'))
          .toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    } on FileSystemException {
      return [];
    }
  }

  Future<String?> chooseCopy() async {
    final copies = localCopies();
    if (copies.isNotEmpty) {
      final result = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.tr('Выбрать резервную копию', 'Choose a backup')),
          content: SizedBox(
            width: 440,
            height: 300,
            child: ListView.builder(
              itemCount: copies.length,
              itemBuilder: (_, i) {
                final file = copies[i];
                final time = file.lastModifiedSync();
                final local = MaterialLocalizations.of(context);
                return ListTile(
                  leading: const Icon(Icons.storage_outlined),
                  title: Text(file.uri.pathSegments.last),
                  subtitle: Text(
                    '${local.formatMediumDate(time)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
                  ),
                  onTap: () => Navigator.pop(context, file.path),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.tr('Отмена', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, ''),
              child: Text(context.tr('Выбрать файл…', 'Choose file…')),
            ),
          ],
        ),
      );
      if (result != '') return result;
    }
    if (!mounted) return null;
    return files.invokeMethod<String>('openLibraryCopy');
  }

  Future<void> restore() async {
    if (working) return;
    final t = context.tr;
    setState(() => working = true);
    PreparedLibraryCopy? copy;
    var restored = false;
    try {
      final source = await chooseCopy();
      if (!mounted || source == null) return;
      final prepared = await whileBusy(
        t('Проверка резервной копии', 'Checking backup'),
        () => transfer.prepareRestore(source),
      );
      copy = prepared;
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            t('Заменить текущую библиотеку?', 'Replace the current library?'),
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Text(
                  File(source).uri.pathSegments.last,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  t(
                    'Записей: ${prepared.entries} · Подборок: ${prepared.collections} · Тир-листов: ${prepared.tierLists}',
                    'Entries: ${prepared.entries} · Collections: ${prepared.collections} · Tier lists: ${prepared.tierLists}',
                  ),
                ),
                Text(
                  t(
                    'Копия заменит записи, настройки и историю. Перед восстановлением Scorate сохранит текущую базу в папке Backups.',
                    'The backup will replace entries, settings and history. Scorate will save the current database in Backups first.',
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
              onPressed: () => Navigator.pop(context, true),
              child: Text(t('Восстановить', 'Restore')),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final recovery = await whileBusy(
        t('Восстановление библиотеки', 'Restoring library'),
        () => transfer.restore(prepared),
      );
      restored = true;
      if (!mounted) return;
      widget.onRestored();
      report(
        t(
          'Библиотека восстановлена. Копия до замены: ${File(recovery).uri.pathSegments.last}',
          'Library restored. Pre-restore backup: ${File(recovery).uri.pathSegments.last}',
        ),
      );
    } on LiveLibraryFile {
      if (mounted) {
        report(
          t(
            'Выберите файл резервной копии. Рабочая база уже открыта.',
            'Choose a backup file, not the live library.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        report(
          restored
              ? t(
                  'Библиотека восстановлена. Перезапусти Scorate, чтобы обновить интерфейс.',
                  'Library restored. Restart Scorate to refresh the interface.',
                )
              : copy == null
              ? t(
                  'Не удалось прочитать копию Scorate',
                  'Could not read the Scorate backup',
                )
              : t(
                  'Восстановление не выполнено. Библиотека сохранена.',
                  'Restore failed. Your library was preserved.',
                ),
        );
      }
    } finally {
      try {
        await copy?.discard();
      } on FileSystemException {
        // The temporary copy does not affect the current library.
      } finally {
        if (mounted) setState(() => working = false);
      }
    }
  }

  Future<void> checkIntegrity() async {
    if (working) return;
    final t = context.tr;
    setState(() => working = true);
    try {
      final result = await whileBusy(
        t('Проверка целостности базы', 'Checking database integrity'),
        transfer.checkIntegrity,
      );
      if (!mounted) return;
      final message = switch (result) {
        LibraryCheck.healthy => t(
          'Ошибок в структуре SQLite, записях и связях не обнаружено.',
          'No errors found in the SQLite structure, records, or links.',
        ),
        LibraryCheck.sqlite => t(
          'SQLite сообщает о повреждении файла базы.',
          'SQLite reported database file corruption.',
        ),
        LibraryCheck.schema => t(
          'Структура файла не соответствует базе Scorate.',
          'The file does not have a supported Scorate schema.',
        ),
        LibraryCheck.records => t(
          'В базе найдены некорректные данные.',
          'The database contains invalid records.',
        ),
        LibraryCheck.links => t(
          'В базе найдены связи с отсутствующими записями или дубли ссылок.',
          'The database contains missing or duplicate links.',
        ),
      };
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            result == LibraryCheck.healthy
                ? t('База в порядке', 'Database looks good')
                : t('Найдены проблемы', 'Problems found'),
          ),
          content: SizedBox(width: 410, child: Text(message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(t('Закрыть', 'Close')),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        report(t('Не удалось проверить базу', 'Could not check the database'));
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          t(
            'Копия SQLite переносит всю библиотеку. JSON и CSV экспортируют действующие записи без обложек.',
            'A SQLite copy transfers the whole library. JSON and CSV export active entries without covers.',
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: working ? null : () => export(LibraryExport.sqlite),
              icon: const Icon(Icons.save_outlined),
              label: Text(t('Сохранить копию в файл', 'Save backup to file')),
            ),
            OutlinedButton.icon(
              onPressed: working ? null : restore,
              icon: const Icon(Icons.restore),
              label: Text(t('Восстановить из копии', 'Restore from backup')),
            ),
            OutlinedButton.icon(
              onPressed: working ? null : checkIntegrity,
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(
                t('Проверить целостность базы', 'Check database integrity'),
              ),
            ),
            TextButton(
              onPressed: working ? null : () => export(LibraryExport.json),
              child: Text(t('Экспорт JSON', 'Export JSON')),
            ),
            TextButton(
              onPressed: working ? null : () => export(LibraryExport.csv),
              child: Text(t('Экспорт CSV', 'Export CSV')),
            ),
            OutlinedButton.icon(
              onPressed: working ? null : importCsv,
              icon: const Icon(Icons.upload_file_outlined),
              label: Text(t('Импорт CSV', 'Import CSV')),
            ),
          ],
        ),
      ],
    );
  }
}
