import 'dart:io';
import 'dart:ui' show instantiateImageCodec;

import 'package:flutter/services.dart';

class CoverTooLarge implements Exception {
  const CoverTooLarge();
}

Future<Uint8List?> pickLocalCover() async {
  final path = await const MethodChannel(
    'scorate/files',
  ).invokeMethod<String>('cover');
  if (path == null) return null;
  final file = File(path);
  if (await file.length() > 12 * 1024 * 1024) throw const CoverTooLarge();
  final bytes = await file.readAsBytes();
  final codec = await instantiateImageCodec(
    bytes,
    targetWidth: 640,
    allowUpscaling: false,
  );
  try {
    final frame = await codec.getNextFrame();
    frame.image.dispose();
  } finally {
    codec.dispose();
  }
  return bytes;
}
