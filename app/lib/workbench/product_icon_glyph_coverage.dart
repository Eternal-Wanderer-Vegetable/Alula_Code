import 'dart:typed_data';

/// Glyph coverage of a native OpenType or TrueType face.
final class ProductIconGlyphCoverage {
  ProductIconGlyphCoverage._(this._data, this._cmaps, this._glyphCount);

  final ByteData _data;
  final List<({int start, int end, int format})> _cmaps;
  final int _glyphCount;

  static ProductIconGlyphCoverage? read(Uint8List bytes) {
    if (bytes.length < 12) return null;
    final data = ByteData.sublistView(bytes);
    final type = data.getUint32(0);
    if (type != 0x00010000 && type != 0x4f54544f) return null;
    final count = data.getUint16(4);
    if (count == 0 || 12 + count * 16 > bytes.length) return null;

    final tables = <int, ({int start, int end})>{};
    for (var i = 0; i < count; i++) {
      final entry = 12 + i * 16;
      final start = data.getUint32(entry + 8);
      final end = start + data.getUint32(entry + 12);
      if (end > bytes.length) return null;
      tables[data.getUint32(entry)] = (start: start, end: end);
    }
    final cmap = tables[0x636d6170]; // cmap
    final maxp = tables[0x6d617870]; // maxp
    final head = tables[0x68656164]; // head
    if (cmap == null ||
        cmap.end - cmap.start < 4 ||
        maxp == null ||
        maxp.end - maxp.start < 6 ||
        head == null ||
        head.end - head.start < 54 ||
        !(tables.containsKey(0x676c7966) ||
            tables.containsKey(0x43464620) ||
            tables.containsKey(0x43464632))) {
      return null;
    }
    final glyphCount = data.getUint16(maxp.start + 4);
    final encodings = data.getUint16(cmap.start + 2);
    if (glyphCount < 2 || cmap.start + 4 + encodings * 8 > cmap.end) {
      return null;
    }
    final subtables = <({int start, int end, int format})>{};
    for (var i = 0; i < encodings; i++) {
      final entry = cmap.start + 4 + i * 8;
      final platform = data.getUint16(entry);
      final encoding = data.getUint16(entry + 2);
      if (platform != 0 &&
          (platform != 3 || (encoding != 1 && encoding != 10))) {
        continue;
      }
      final start = cmap.start + data.getUint32(entry + 4);
      if (start + 2 > cmap.end) continue;
      final format = data.getUint16(start);
      if (format == 4 && start + 16 <= cmap.end) {
        final end = start + data.getUint16(start + 2);
        final segmentBytes = data.getUint16(start + 6);
        if (segmentBytes.isEven &&
            segmentBytes != 0 &&
            end <= cmap.end &&
            start + 16 + segmentBytes * 4 <= end) {
          subtables.add((start: start, end: end, format: format));
        }
      } else if (format == 12 && start + 16 <= cmap.end) {
        final end = start + data.getUint32(start + 4);
        final groups = data.getUint32(start + 12);
        if (end <= cmap.end && start + 16 + groups * 12 <= end) {
          subtables.add((start: start, end: end, format: format));
        }
      }
    }
    return subtables.isEmpty
        ? null
        : ProductIconGlyphCoverage._(data, subtables.toList(), glyphCount);
  }

  bool contains(int codePoint) {
    for (final subtable in _cmaps) {
      final glyph = switch (subtable.format) {
        4 when codePoint <= 0xffff =>
          _format4(subtable.start, subtable.end, codePoint),
        12 => _format12(subtable.start, codePoint),
        _ => 0,
      };
      if (glyph > 0 && glyph < _glyphCount) return true;
    }
    return false;
  }

  int _format4(int start, int end, int point) {
    final segmentBytes = _data.getUint16(start + 6);
    final ends = start + 14;
    final starts = ends + segmentBytes + 2;
    final deltas = starts + segmentBytes;
    final ranges = deltas + segmentBytes;
    for (var i = 0; i < segmentBytes; i += 2) {
      if (point > _data.getUint16(ends + i)) continue;
      final first = _data.getUint16(starts + i);
      if (point < first) return 0;
      final delta = _data.getUint16(deltas + i);
      final offset = _data.getUint16(ranges + i);
      if (offset == 0) return (point + delta) & 0xffff;
      final position = ranges + i + offset + 2 * (point - first);
      if (position + 2 > end) return 0;
      final glyph = _data.getUint16(position);
      return glyph == 0 ? 0 : (glyph + delta) & 0xffff;
    }
    return 0;
  }

  int _format12(int start, int point) {
    var low = 0;
    var high = _data.getUint32(start + 12);
    while (low < high) {
      final middle = (low + high) ~/ 2;
      final group = start + 16 + middle * 12;
      final first = _data.getUint32(group);
      if (point < first) {
        high = middle;
      } else if (point > _data.getUint32(group + 4)) {
        low = middle + 1;
      } else {
        return _data.getUint32(group + 8) + point - first;
      }
    }
    return 0;
  }
}
