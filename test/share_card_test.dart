import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scorate/share_card.dart';

void main() {
  testWidgets('Export writes a standalone PNG to the selected destination', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('scorate-share-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/recap.png');
    const channel = MethodChannel('scorate/files');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'saveCardPng');
      return file.path;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (current) {
              context = current;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    await tester.runAsync(
      () => saveShareCard(
        context,
        title: 'Итоги года',
        subtitle: '2026',
        metrics: [('Оценено', '22'), ('Средняя оценка', '8.2')],
      ),
    );
    final bytes = file.readAsBytesSync();
    expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(ByteData.sublistView(bytes).getUint32(16), 980);
  });
}
