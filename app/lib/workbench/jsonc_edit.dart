import 'dart:convert';

import 'jsonc.dart';

/// A path consists of object keys. A dotted setting ID is one key.
class JsoncPropertyEdit {
  const JsoncPropertyEdit.set(this.path, this.value) : _remove = false;

  const JsoncPropertyEdit.remove(this.path)
      : value = null,
        _remove = true;

  final List<String> path;
  final Object? value;
  final bool _remove;

  /// Return the updated source, or null if the operation has no effect.
  String? apply(String source,
      {List<String> prefix = const [], bool onlyIfMissing = false}) {
    if (path.isEmpty) throw ArgumentError.value(path, 'path', 'Empty path');
    final keys = [...prefix, ...path];
    final masked = _validate(source);
    final root = masked.indexOf(_nonWhitespace);
    if (root < 0) {
      if (_remove) return null;
      final eol = _lineEnding(source);
      final separator = source.isEmpty ||
              source == '\uFEFF' ||
              source.endsWith('\n') ||
              source.endsWith('\r')
          ? ''
          : eol;
      return '$source$separator'
          '{$eol  ${jsonEncode(keys.first)}: ${_encode(keys, 1)}$eol}$eol';
    }

    var objectStart = root;
    for (final (depth, key) in keys.indexed) {
      if (masked[objectStart] != '{') {
        throw _locatedError(source, objectStart, '配置路径必须指向 JSON 对象');
      }
      final object = _JsoncObject.read(masked, objectStart);
      final property = object.lastProperty(key);
      if (property == null) {
        if (_remove) return null;
        return object.insert(source, jsonEncode(key), _encode(keys, depth + 1));
      }
      if (depth < keys.length - 1) {
        objectStart = property.valueStart;
        continue;
      }
      if (onlyIfMissing) return null;
      if (_remove) return object.remove(source, key);

      final replacement = jsonEncode(value);
      final current =
          decodeJsonc(source.substring(property.valueStart, property.end));
      try {
        if (jsonEncode(current) == replacement) return null;
      } on JsonUnsupportedObjectError {
        // A valid JSON number can exceed the range of a Dart double.
      }
      return source.replaceRange(
          property.valueStart, property.end, replacement);
    }
    return null;
  }

  String _encode(List<String> keys, int next) {
    Object? nested = value;
    for (var index = keys.length - 1; index >= next; index--) {
      nested = {keys[index]: nested};
    }
    return jsonEncode(nested);
  }
}

// Validate the entire document before walking spans. The second mask retains
// commas so the edit can distinguish separators from trivia and trailing commas.
String _validate(String source) {
  // The native editor treats a raw NUL as binary content, even in a comment.
  final nul = source.indexOf('\u0000');
  if (nul >= 0) throw _locatedError(source, nul, '配置文件包含 NUL 字符');
  try {
    final masked = maskJsonc(source);
    if (masked.contains(_nonWhitespace)) jsonDecode(masked);
    return maskJsonc(source, keepTrailingCommas: true);
  } on FormatException catch (error) {
    throw _locatedError(source, error.offset ?? 0, error.message);
  }
}

FormatException _locatedError(String source, int offset, String message) {
  final lines = source.substring(0, offset).split(_newlines);
  return FormatException(
    '第 ${lines.length} 行，第 ${lines.last.length + 1} 列：$message',
    source,
    offset,
  );
}

final _newlines = RegExp(r'\r\n|\r|\n');
final _nonWhitespace = RegExp(r'[^ \t\r\n]');
final _stringSyntax = RegExp(r'["\\]');
final _containerSyntax = RegExp(r'["{}\[\]]');
final _valueDelimiter = RegExp(r'[,}\] \t\r\n]');
final _indentOnly = RegExp(r'^[ \t]*$');

String _lineEnding(String source) =>
    _newlines.firstMatch(source)?.group(0) ?? '\n';

int _endOfString(String source, int start) {
  var offset = start + 1;
  while (true) {
    final token = source.indexOf(_stringSyntax, offset);
    if (source[token] == '"') return token + 1;
    offset = token + 2;
  }
}

int _endOfValue(String source, int start) {
  final char = source[start];
  if (char == '"') return _endOfString(source, start);
  if (char != '{' && char != '[') {
    return source.indexOf(_valueDelimiter, start);
  }
  var depth = 1;
  var offset = start + 1;
  while (depth > 0) {
    final token = source.indexOf(_containerSyntax, offset);
    offset = token + 1;
    switch (source[token]) {
      case '"':
        offset = _endOfString(source, token);
      case '{' || '[':
        depth++;
      default:
        depth--;
    }
  }
  return offset;
}

typedef _Property = ({
  String key,
  int start,
  int valueStart,
  int end,
  int? comma,
});

class _JsoncObject {
  _JsoncObject(this.open, this.close, this.properties);

  factory _JsoncObject.read(String masked, int open) {
    final properties = <_Property>[];
    var start = masked.indexOf(_nonWhitespace, open + 1);
    while (masked[start] != '}') {
      final keyEnd = _endOfString(masked, start);
      final colon = masked.indexOf(_nonWhitespace, keyEnd);
      final valueStart = masked.indexOf(_nonWhitespace, colon + 1);
      final end = _endOfValue(masked, valueStart);
      final after = masked.indexOf(_nonWhitespace, end);
      final comma = masked[after] == ',' ? after : null;
      properties.add((
        key: jsonDecode(masked.substring(start, keyEnd)) as String,
        start: start,
        valueStart: valueStart,
        end: end,
        comma: comma,
      ));
      start = comma == null ? after : masked.indexOf(_nonWhitespace, comma + 1);
    }
    return _JsoncObject(open, start, properties);
  }

  final int open;
  final int close;
  final List<_Property> properties;

  _Property? lastProperty(String key) {
    for (final property in properties.reversed) {
      if (property.key == key) return property;
    }
    return null;
  }

  String insert(String source, String key, String encoded) {
    final last = properties.lastOrNull;
    final lineStart = _lineStart(source, close);
    final closingIndent = source.substring(lineStart, close);
    final trailingComma = last?.comma == null ? '' : ',';
    final String withProperty;
    if (lineStart > open && _indentOnly.hasMatch(closingIndent)) {
      final siblingIndent = properties
          .map((property) => source.substring(
              _lineStart(source, property.start), property.start))
          .where(_indentOnly.hasMatch)
          .firstOrNull;
      final indent = siblingIndent ?? '$closingIndent  ';
      withProperty = source.replaceRange(
        lineStart,
        lineStart,
        '$indent$key: $encoded$trailingComma${_lineEnding(source)}',
      );
    } else {
      final previous = source[close - 1];
      final space =
          previous == '{' || previous == ' ' || previous == '\t' ? '' : ' ';
      withProperty = source.replaceRange(
          close, close, '$space$key: $encoded$trailingComma');
    }
    // Insert the separator next to the old value, before any end-of-line comment.
    return last != null && last.comma == null
        ? withProperty.replaceRange(last.end, last.end, ',')
        : withProperty;
  }

  String remove(String source, String key) {
    final removals = <(int, int)>[];
    for (final property in properties) {
      if (property.key != key) continue;
      removals.add((property.start, property.end));
      if (property.comma case final comma?) removals.add((comma, comma + 1));
    }
    // Remove every occurrence of a duplicate key so an older value cannot
    // become visible. Keep any trivia around the affected commas.
    if (properties.last.key == key && properties.last.comma == null) {
      final survivor =
          properties.reversed.where((p) => p.key != key).firstOrNull;
      if (survivor?.comma case final comma?) removals.add((comma, comma + 1));
    }
    removals.sort((a, b) => a.$1.compareTo(b.$1));
    final output = StringBuffer();
    var offset = 0;
    for (final (start, end) in removals) {
      output.write(source.substring(offset, start));
      offset = end;
    }
    return (output..write(source.substring(offset))).toString();
  }
}

int _lineStart(String source, int offset) {
  while (
      offset > 0 && source[offset - 1] != '\n' && source[offset - 1] != '\r') {
    offset--;
  }
  return offset;
}
