import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'preferences.dart';

Future<void> saveShareCard(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<(String, String)> metrics,
  Uint8List? cover,
}) async {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final direction = Directionality.of(context);
  final t = context.tr;
  ui.Image? poster;
  try {
    final path = await const MethodChannel(
      'scorate/files',
    ).invokeMethod<String>('saveCardPng');
    if (path == null || !context.mounted) return;
    if (!path.toLowerCase().endsWith('.png')) {
      throw const FormatException('Expected a PNG filename');
    }
    if (cover != null) {
      try {
        final codec = await ui.instantiateImageCodec(
          cover,
          targetWidth: 250,
          allowUpscaling: false,
        );
        try {
          poster = (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } on Exception {
        // A missing or unreadable cover does not prevent exporting the rating.
      }
    }

    const width = 980;
    final height = 265 + 92 * ((metrics.length + 1) ~/ 2);
    final record = ui.PictureRecorder();
    final canvas = Canvas(record);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = scheme.surface,
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 980, 8),
      Paint()..color = scheme.primary,
    );

    double text(
      String value,
      double x,
      double y,
      double span,
      double size, {
      required Color color,
      FontWeight? weight,
      int lines = 1,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontFamily: 'Segoe UI',
            fontWeight: weight,
          ),
        ),
        textDirection: direction,
        maxLines: lines,
        ellipsis: '…',
      )..layout(maxWidth: span);
      painter.paint(canvas, Offset(x, y));
      final painted = painter.height;
      painter.dispose();
      return painted;
    }

    const inset = 38.0;
    text(
      'SCORATE',
      inset,
      31,
      300,
      20,
      color: scheme.primary,
      weight: FontWeight.w700,
    );
    final hasPoster = poster != null;
    if (poster case final image?) {
      const bounds = Rect.fromLTWH(inset, 75, 110, 150);
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(bounds, const Radius.circular(9)),
      );
      paintImage(canvas: canvas, rect: bounds, image: image, fit: BoxFit.cover);
      canvas.restore();
    }
    final titleLeft = hasPoster ? 174.0 : inset;
    final titleWidth = width - titleLeft - inset;
    final titleHeight = text(
      title,
      titleLeft,
      81,
      titleWidth,
      44,
      color: scheme.onSurface,
      weight: FontWeight.w700,
      lines: 2,
    );
    text(
      subtitle,
      titleLeft,
      91 + titleHeight,
      titleWidth,
      21,
      color: scheme.onSurfaceVariant,
    );
    for (final (index, metric) in metrics.indexed) {
      final x = inset + (index % 2) * 461;
      final y = 247.0 + (index ~/ 2) * 92;
      final bounds = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, 444, 78),
        const Radius.circular(9),
      );
      canvas.drawRRect(bounds, Paint()..color = scheme.surfaceContainer);
      text(metric.$1, x + 17, y + 9, 410, 18, color: scheme.onSurfaceVariant);
      text(
        metric.$2,
        x + 17,
        y + 32,
        410,
        27,
        color: scheme.primary,
        weight: FontWeight.w700,
      );
    }
    final picture = record.endRecording();
    try {
      final rendered = await picture.toImage(width, height);
      try {
        final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) throw StateError('Could not encode PNG');
        await File(path).writeAsBytes(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          flush: true,
        );
      } finally {
        rendered.dispose();
      }
    } finally {
      picture.dispose();
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t('PNG сохранён', 'PNG saved'))));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(t('Не удалось сохранить PNG', 'Could not save PNG')),
        ),
      );
    }
  } finally {
    poster?.dispose();
  }
}
