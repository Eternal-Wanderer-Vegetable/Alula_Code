import 'package:flutter/material.dart';

/// Optional, insertion-only provider. Offsets are absolute UTF-16 code units.
/// No provider is installed by the desktop app.
typedef InlineSuggestionRequest = ({
  String? uri,
  int version,
  int offsetUtf16,
  bool explicit,
  Future<void> cancelled,
});
typedef InlineSuggestionProvider = Future<List<String>> Function(
  InlineSuggestionRequest request,
);

/// Keep at most 16 unique insertions. Cap input before normalizing or measuring.
List<String> inlineCandidates(List<String> items) {
  final accepted = <String>{};
  for (final raw in items.take(32)) {
    if (raw.isEmpty || raw.length > 4096 || raw.contains('\x00')) continue;
    final text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if ('\n'.allMatches(text).length > 12) continue;
    accepted.add(text);
    if (accepted.length == 16) break;
  }
  return accepted.toList(growable: false);
}

/// Paint-only overlay. The editor supplies the actual caret and line height.
/// Never mix preview characters into EditableText or its accessibility value.
class InlineGhostText extends StatelessWidget {
  const InlineGhostText(this.text, this.offsetUtf16, this.tabSize, {super.key});
  final String text;
  final int offsetUtf16;
  final int tabSize;
  int get extraLines => '\n'.allMatches(text).length;

  String _display(String part) => part.replaceAll('\t', ' ' * tabSize);
  Widget _line(String value, String key) => IgnorePointer(
        child: Text(_display(value),
            key: ValueKey(key), softWrap: false, overflow: TextOverflow.clip),
      );

  @override
  Widget build(BuildContext context) =>
      _line(text.split('\n').first, 'inline-ghost-first');

  Iterable<Widget> layout({
    required Rect caret,
    required Rect? gap,
    required double gutter,
    required double origin,
    required TextStyle style,
  }) sync* {
    if (caret.left >= gutter) {
      yield Positioned(
          left: caret.right,
          top: caret.top,
          right: 0,
          child: DefaultTextStyle(style: style, child: this));
    }
    if (extraLines != 0 && gap != null) {
      yield Positioned(
          left: gutter,
          top: gap.top,
          height: gap.height,
          right: 0,
          child: ClipRect(
              child: Transform.translate(
                  offset: Offset(origin, 0),
                  child: DefaultTextStyle(style: style, child: continuation))));
    }
  }

  Widget get continuation =>
      _line(text.substring(text.indexOf('\n') + 1), 'inline-ghost-rest');
}

enum InlineAcceptKind { word, line, full }

/// The original insertion identifies the candidate across partial accepts.
/// [startUtf16, endUtf16) covers this edit, acceptedLength is cumulative.
typedef InlineAcceptance = ({
  String? uri,
  int requestVersion,
  String candidate,
  InlineAcceptKind kind,
  int startUtf16,
  int endUtf16,
  int acceptedLength,
});

/// Match the language's first word, or accept the punctuation before it.
/// A whitespace run can end an earlier step. Don't bisect a grapheme even
/// when the language regex matches a single code unit.
int inlineAcceptLength(String text, InlineAcceptKind kind, RegExp wordPattern) {
  if (kind == InlineAcceptKind.full) return text.length;
  if (kind == InlineAcceptKind.line) {
    final newline = text.indexOf('\n');
    return newline < 0 ? text.length : newline + 1;
  }
  final match = wordPattern.firstMatch(text);
  var end = match == null
      ? text.length
      : match.start == 0
          ? match.end
          : match.start;
  final space = RegExp(r'\s+').firstMatch(text);
  if (space != null && space.end < end) end = space.end;
  var offset = 0;
  for (final cluster in text.characters) {
    offset += cluster.length;
    if (offset >= end) break;
  }
  return offset;
}
