import 'dart:typed_data';

/// Retains the encoded bytes of recently visible covers. Reusing the same
/// byte object also lets Flutter reuse its decoded MemoryImage.
class CoverCache {
  CoverCache(
    this._read, {
    this.maxBytes = 24 * 1024 * 1024,
    this.maxEntries = 160,
  });

  final Uint8List? Function(String) _read;
  final int maxBytes, maxEntries;
  final _entries = <String, Uint8List?>{};
  int _bytes = 0;

  Uint8List? read(String id) {
    if (_entries.containsKey(id)) {
      final cached = _entries.remove(id);
      _entries[id] = cached;
      return cached;
    }

    final image = _read(id);
    final size = image?.lengthInBytes ?? 0;
    if (size > maxBytes || maxEntries <= 0) return image;
    while (_entries.length >= maxEntries || _bytes + size > maxBytes) {
      invalidate(_entries.keys.first);
    }
    _entries[id] = image;
    _bytes += size;
    return image;
  }

  void invalidate(String id) {
    _bytes -= _entries.remove(id)?.lengthInBytes ?? 0;
  }

  void clear() {
    _entries.clear();
    _bytes = 0;
  }
}
