import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'collection_store.dart';
import 'library.dart';
import 'preferences.dart';

// Only fields intended for sharing cross the export boundary.
typedef SharedEntry = ({
  String title,
  String detail,
  String? score,
  String? comment,
});

String _escape(String value) => value.replaceAllMapped(
  RegExp(r'[\\`*_\[\]<>#|~&]|^[+\-=]|(?<=^\d{1,9})[.)]'),
  (m) => '\\${m[0]}',
);

String collectionMarkdown(String name, List<SharedEntry> rows, bool numbered) {
  final out = StringBuffer()
    ..writeln('# ${_escape(name.replaceAll(RegExp(r'[\r\n]+'), ' '))}')
    ..writeln();
  for (final (i, row) in rows.indexed) {
    final prefix = numbered ? '${i + 1}. ' : '- ';
    final title = row.title.replaceAll(RegExp(r'[\r\n]+'), ' ');
    out.write('$prefix**${_escape(title)}** — ${_escape(row.detail)}');
    if (row.score != null) out.write(' · ${row.score}/10');
    if (row.comment case final comment?) {
      for (final line in const LineSplitter().convert(comment)) {
        out.write('  \n${' ' * prefix.length}${_escape(line)}');
      }
    }
    out.writeln();
  }
  return out.toString();
}

class CollectionPoster {
  CollectionPoster(this.picture, this.height, this.end);
  static const width = 1080;
  final ui.Picture picture;
  final int height, end;

  Future<Uint8List> png() async {
    final image = await picture.toImage(width, height);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('PNG encoding failed');
      return Uint8List.sublistView(bytes);
    } finally {
      image.dispose();
    }
  }

  // Measure only the visible page. Break before an entry, never inside a comment.
  static CollectionPoster? draw(
    ColorScheme colors,
    String name,
    String kind,
    List<SharedEntry> rows,
    bool numbered,
    int start,
  ) {
    const maxHeight = 7800.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final accent = colors.primary;
    final muted = colors.onSurfaceVariant;
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 1080, maxHeight),
      Paint()..color = colors.surface,
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 1080, 10),
      Paint()..color = accent,
    );
    double text(
      String value,
      double x,
      double y,
      double span,
      double size,
      Color color, {
      bool bold = false,
      bool right = false,
      bool measure = false,
    }) {
      final p = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: size,
            height: 1.28,
            color: color,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: right ? TextAlign.right : TextAlign.left,
      )..layout(minWidth: span, maxWidth: span);
      if (!measure) p.paint(canvas, Offset(x, y));
      final height = p.height;
      p.dispose();
      return height;
    }

    text('SCORATE', 48, 42, 240, 24, accent, bold: true);
    text(kind, 302, 42, 730, 24, muted, right: true);
    var y =
        100 + text(name, 48, 100, 984, 50, colors.onSurface, bold: true) + 32;
    var index = start;
    for (; index < rows.length; index++) {
      final row = rows[index];
      final left = numbered ? 154.0 : 48.0;
      final span = 1032 - left - (row.score == null ? 0 : 158);
      final h = text(
        row.title,
        left,
        y,
        span,
        34,
        colors.onSurface,
        measure: true,
        bold: true,
      );
      final meta = text(row.detail, left, y, span, 24, muted, measure: true);
      final note = row.comment == null
          ? 0.0
          : 16 +
                text(
                  row.comment!,
                  left,
                  y,
                  1032 - left,
                  27,
                  colors.onSurface,
                  measure: true,
                );
      final bottom = y + 62 + h + meta + note;
      if (bottom + 80 > maxHeight) break;
      canvas.drawLine(
        Offset(48, y),
        Offset(1032, y),
        Paint()
          ..color = colors.outlineVariant
          ..strokeWidth = 2,
      );
      if (numbered) {
        text('${index + 1}', 48, y + 26, 92, 30, accent, bold: true);
      }
      text(row.title, left, y + 26, span, 34, colors.onSurface, bold: true);
      text(row.detail, left, y + 36 + h, span, 24, muted);
      if (row.score case final score?) {
        text(
          '$score/10',
          884,
          y + 26,
          148,
          30,
          accent,
          right: true,
          bold: true,
        );
      }
      if (row.comment case final comment?) {
        text(
          comment,
          left,
          y + 52 + h + meta,
          1032 - left,
          27,
          colors.onSurface,
        );
      }
      y = bottom;
    }
    if (index == start) {
      recorder.endRecording().dispose();
      return null;
    }
    final multiple = start != 0 || index < rows.length;
    if (multiple) {
      text(
        '${start + 1}–$index / ${rows.length}',
        48,
        y + 14,
        984,
        22,
        muted,
        right: true,
      );
    }
    return CollectionPoster(
      recorder.endRecording(),
      (y + (multiple ? 78 : 26)).ceil(),
      index,
    );
  }
}

class _Preview extends CustomPainter {
  _Preview(this.poster);
  final CollectionPoster poster;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / CollectionPoster.width);
    canvas.drawPicture(poster.picture);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Preview oldDelegate) => oldDelegate.poster != poster;
}

Future<void> showCollectionExport(
  BuildContext context,
  CollectionGroup group,
  List<Entry> entries,
  Map<String, String> comments,
) async {
  final t = context.tr;
  final kind = group.rule != null
      ? t('Автоматическая подборка', 'Smart collection')
      : group.franchise
      ? t('Франшиза', 'Franchise')
      : t('Коллекция', 'Collection');
  final result = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ExportDialog(group.name, kind, entries, comments),
  );
  if (context.mounted && result != null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          t('Подборка сохранена в $result', 'Collection saved as $result'),
        ),
      ),
    );
  }
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog(this.name, this.kind, this.entries, this.comments);
  final String name, kind;
  final List<Entry> entries;
  final Map<String, String> comments;
  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  bool png = true,
      numbered = true,
      scores = true,
      comments = false,
      busy = false;
  final starts = [0];
  CollectionPoster? poster;
  String? markdown, error, message;
  static const previewLimit = 12000;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!busy) render();
  }

  @override
  void dispose() {
    poster?.picture.dispose();
    super.dispose();
  }

  void render() {
    error = null;
    message = null;
    final types = context.types;
    final rows = [
      for (final e in widget.entries)
        (
          title: e.title,
          detail: [
            types[e.category],
            if (e.year.isNotEmpty) e.year,
          ].join(' · '),
          score: scores ? e.score?.toStringAsFixed(1) : null,
          comment: comments ? widget.comments[e.id] : null,
        ),
    ];
    poster?.picture.dispose();
    poster = png
        ? CollectionPoster.draw(
            Theme.of(context).colorScheme,
            widget.name,
            widget.kind,
            rows,
            numbered,
            starts.last,
          )
        : null;
    markdown = png ? null : collectionMarkdown(widget.name, rows, numbered);
  }

  void update(VoidCallback change, {bool reset = true}) => setState(() {
    if (reset) starts.length = 1;
    change();
    render();
  });

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final path = await const MethodChannel('scorate/files')
          .invokeMethod<String>(
            png ? 'saveCollectionPng' : 'saveCollectionMarkdown',
            png ? starts.last + 1 : null,
          );
      if (path == null || !mounted) return;
      if (!path.toLowerCase().endsWith(png ? '.png' : '.md')) {
        throw const FormatException();
      }
      final bytes = png ? await poster!.png() : utf8.encode(markdown!);
      final output = File(path);
      final dir = await output.parent.createTemp('Scorate-export-');
      try {
        final staged = await File(
          '${dir.path}/collection',
        ).writeAsBytes(bytes, flush: true);
        await staged.rename(output.path);
      } finally {
        await dir.delete(recursive: true);
      }
      if (!mounted) return;
      if (png && poster!.end < widget.entries.length) {
        update(() => starts.add(poster!.end), reset: false);
        setState(
          () => message = context.tr(
            'Страница сохранена. Открыта следующая.',
            'Page saved. Showing the next page.',
          ),
        );
      } else {
        Navigator.pop(context, png ? 'PNG' : 'Markdown');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.tr(
            'Не удалось сохранить файл. Проверьте расширение и папку.',
            'Could not save. Check the extension and folder.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final page = poster;
    final abbreviated = (markdown?.length ?? 0) > previewLimit;
    final multiple =
        png &&
        (starts.last > 0 || page != null && page.end < widget.entries.length);
    Widget option(String label, bool value, ValueChanged<bool> select) =>
        FilterChip(
          selected: value,
          label: Text(label),
          onSelected: busy ? null : (v) => update(() => select(v)),
        );
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        insetPadding: const EdgeInsets.all(12),
        title: Text(t('Экспорт подборки', 'Export collection')),
        scrollable: true,
        content: SizedBox(
          width: 600,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('PNG')),
                  ButtonSegment(value: false, label: Text('Markdown')),
                ],
                selected: {png},
                onSelectionChanged: busy
                    ? null
                    : (s) => update(() => png = s.single),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  option(
                    t('Нумерация', 'Numbering'),
                    numbered,
                    (v) => numbered = v,
                  ),
                  option(
                    t('Личные оценки', 'Personal ratings'),
                    scores,
                    (v) => scores = v,
                  ),
                  option(
                    t('Комментарии', 'Comments'),
                    comments,
                    (v) => comments = v,
                  ),
                ],
              ),
              if (multiple)
                Row(
                  children: [
                    IconButton(
                      tooltip: t('Предыдущая страница', 'Previous page'),
                      onPressed: busy || starts.length == 1
                          ? null
                          : () => update(starts.removeLast, reset: false),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(
                        '${starts.last + 1}–${page?.end ?? widget.entries.length} / ${widget.entries.length}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      tooltip: t('Следующая страница', 'Next page'),
                      onPressed:
                          busy ||
                              page == null ||
                              page.end == widget.entries.length
                          ? null
                          : () => update(
                              () => starts.add(page.end),
                              reset: false,
                            ),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              if (png && page == null)
                Text(
                  t(
                    'Запись слишком длинная для PNG. Выберите Markdown или отключите комментарии.',
                    'Entry too long for PNG. Choose Markdown or hide comments.',
                  ),
                )
              else
                Container(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .38,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: SingleChildScrollView(
                    key: ValueKey((
                      png,
                      numbered,
                      scores,
                      comments,
                      starts.last,
                    )),
                    child: page != null
                        ? AspectRatio(
                            aspectRatio: CollectionPoster.width / page.height,
                            child: CustomPaint(painter: _Preview(page)),
                          )
                        : Padding(
                            padding: const EdgeInsets.all(12),
                            child: SelectableText(
                              abbreviated
                                  ? '${markdown!.characters.take(previewLimit)}…'
                                  : markdown!,
                              style: const TextStyle(fontFamily: 'Consolas'),
                            ),
                          ),
                  ),
                ),
              if (abbreviated)
                Text(
                  t(
                    'Показано начало списка. В файл войдут все записи.',
                    'Preview shortened. The file includes all entries.',
                  ),
                ),
              if (multiple)
                Text(
                  t(
                    'Каждая страница сохраняется отдельным файлом.',
                    'Each page is saved as a separate file.',
                  ),
                ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              else if (message != null)
                Text(message!),
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(t('Закрыть', 'Close')),
          ),
          FilledButton(
            onPressed: busy || png && page == null ? null : save,
            child: Text(
              multiple
                  ? t('Сохранить страницу', 'Save page')
                  : t('Сохранить', 'Save'),
            ),
          ),
        ],
      ),
    );
  }
}
