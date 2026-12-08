import 'dart:convert';

/// A tolerant tree for locating edits while a settings document is being typed.
/// Offsets are Dart string indices and refer to the original UTF-16 text.
class SettingsJsonNode {
  SettingsJsonNode(this.kind, this.start, this.end,
      {this.text,
      this.closed = false,
      this.properties = const [],
      this.items = const []});

  final String kind;
  final int start;
  final int end;
  final String? text;
  final bool closed;
  final List<SettingsJsonProperty> properties;
  final List<SettingsJsonNode> items;

  Object? get scalar {
    try {
      return jsonDecode(text ?? 'null');
    } on FormatException {
      return null;
    }
  }
}

typedef SettingsJsonProperty = ({
  SettingsJsonNode key,
  int? colonEnd,
  SettingsJsonNode? value,
  int? commaStart,
});

class SettingsJsonTree {
  SettingsJsonTree(String source) : _tokens = _lex(source).iterator {
    _advance();
    root = _read(0);
  }

  final Iterator<SettingsJsonNode> _tokens;
  final comments = <SettingsJsonNode>[];
  SettingsJsonNode? _next;
  late final SettingsJsonNode? root;

  static final _lexeme = RegExp(
    r'//[^\r\n]*|/\*[\s\S]*?(?:\*/|$)|"(?:[^"\\\r\n]|\\[^\r\n])*"?|'
    r'[{}\[\]:,]|[^/\s{}\[\]:,"\uFEFF]+|.',
  );
  static final _trivia = RegExp(r'^[\s\uFEFF]$');

  static Iterable<SettingsJsonNode> _lex(String source) sync* {
    for (final match in _lexeme.allMatches(source)) {
      final text = match.group(0)!;
      if (_trivia.hasMatch(text)) continue;
      final kind = switch (text[0]) {
        '"' => 'string',
        '/' when text.length > 1 => 'comment',
        '{' || '}' || '[' || ']' || ':' || ',' => text,
        't' || 'f' => 'boolean',
        'n' => 'null',
        _ => 'number',
      };
      yield SettingsJsonNode(kind, match.start, match.end, text: text);
    }
  }

  SettingsJsonNode? _take() {
    final token = _next;
    _advance();
    return token;
  }

  void _advance() {
    _next = null;
    while (_tokens.moveNext()) {
      final token = _tokens.current;
      if (token.kind != 'comment') {
        _next = token;
        return;
      }
      comments.add(token);
    }
  }

  SettingsJsonNode? _read(int depth) {
    final token = _next;
    if (token == null || const {',', '}', ']', ':'}.contains(token.kind)) {
      return null;
    }
    _take();
    if (token.kind != '{' && token.kind != '[') return token;
    if (depth == 64) return _skipContainer(token);
    return token.kind == '{' ? _object(token, depth) : _array(token, depth);
  }

  SettingsJsonNode _skipContainer(SettingsJsonNode opening) {
    var depth = 1;
    var end = opening.end;
    while (_next != null && depth > 0) {
      final token = _take()!;
      end = token.end;
      if (token.kind == '{' || token.kind == '[') depth++;
      if (token.kind == '}' || token.kind == ']') depth--;
    }
    return SettingsJsonNode(opening.kind, opening.start, end,
        closed: depth == 0);
  }

  SettingsJsonNode _object(SettingsJsonNode opening, int depth) {
    final properties = <SettingsJsonProperty>[];
    var end = opening.end;
    var closed = false;
    while (_next != null) {
      final token = _next!;
      if (token.kind == ']') break;
      _take();
      end = token.end;
      if (token.kind == '}') {
        closed = true;
        break;
      }
      if (token.kind != 'string') continue;
      final colonEnd = _next?.kind == ':' ? _take()!.end : null;
      final value = colonEnd == null ? null : _read(depth + 1);
      final comma = _next?.kind == ',' ? _take() : null;
      properties.add((
        key: token,
        colonEnd: colonEnd,
        value: value,
        commaStart: comma?.start,
      ));
      end = comma?.end ?? value?.end ?? colonEnd ?? end;
    }
    return SettingsJsonNode('{', opening.start, end,
        properties: properties, closed: closed);
  }

  SettingsJsonNode _array(SettingsJsonNode opening, int depth) {
    final items = <SettingsJsonNode>[];
    var end = opening.end;
    while (_next != null) {
      final token = _next!;
      if (token.kind == '}') break;
      if (token.kind == ']') {
        end = _take()!.end;
        break;
      }
      final item = _read(depth + 1);
      if (item == null) {
        end = _take()!.end;
      } else {
        items.add(item);
        end = item.end;
      }
    }
    return SettingsJsonNode('[', opening.start, end, items: items);
  }
}
