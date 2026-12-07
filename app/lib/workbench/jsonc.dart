import 'dart:convert';
import 'dart:typed_data';

Object? decodeJsonc(String source) => jsonDecode(maskJsonc(source));

/// Mask comments and trailing commas to preserve the original UTF-16 offsets.
String maskJsonc(String source, {bool keepTrailingCommas = false}) {
  final units = Uint16List.fromList(source.codeUnits);
  var previous = '';
  int? trailingComma;
  var index = 0;
  if (source.startsWith('\uFEFF')) {
    units[0] = 0x20;
    index = 1;
  }
  while (index < source.length) {
    final char = source[index];
    if (char == ' ' || char == '\t' || char == '\r' || char == '\n') {
      index++;
      continue;
    }

    if (char == '/' && index + 1 < source.length) {
      final next = source[index + 1];
      if (next == '/') {
        while (index < source.length &&
            source[index] != '\r' &&
            source[index] != '\n') {
          units[index++] = 0x20;
        }
        continue;
      }
      if (next == '*') {
        final end = source.indexOf('*/', index + 2);
        if (end < 0) {
          throw FormatException('Unterminated block comment', source, index);
        }
        while (index < end + 2) {
          if (source[index] != '\r' && source[index] != '\n') {
            units[index] = 0x20;
          }
          index++;
        }
        continue;
      }
    }

    if (!keepTrailingCommas &&
        (char == ']' || char == '}') &&
        trailingComma != null) {
      units[trailingComma] = 0x20;
    }
    trailingComma = char == ',' && !'[{,:'.contains(previous) ? index : null;
    previous = char;
    index++;
    if (char == '"') {
      while (index < source.length) {
        final char = source[index++];
        if (char == '"') break;
        if (char == '\\') index++;
      }
    }
  }
  return String.fromCharCodes(units);
}
