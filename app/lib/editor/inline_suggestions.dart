import 'package:material_ui/material_ui.dart';

/// Offsets are absolute UTF-16 code units in the requested document version.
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

/// A provider must explicitly mark a replacement as an inline edit.
/// A completion which removes source characters cannot become ghost text.
class InlineEdit {
  const InlineEdit(this.startUtf16, this.endUtf16, this.text,
      {this.isInlineEdit = false});
  final int startUtf16;
  final int endUtf16;
  final String text;
  final bool isInlineEdit;
}

typedef InlineEditProvider = Future<List<InlineEdit>> Function(
    InlineSuggestionRequest request);

typedef InlineInsertion = ({int offsetUtf16, String text});

/// Match the source as a subsequence, keeping offsets on grapheme boundaries.
/// The caller already bounded both strings to the current input window.
List<InlineInsertion>? inlineInsertions(
    String source, InlineEdit edit, int caret, String mode) {
  if (source.length > 4096 ||
      edit.text.length > 4096 ||
      source.contains('\n') ||
      edit.text.contains('\x00')) {
    return null;
  }
  final result = <InlineInsertion>[];
  final old = source.characters.iterator;
  var hasOld = old.moveNext();
  var cursor = edit.startUtf16;
  final pending = StringBuffer();
  void flush() {
    if (pending.isEmpty) return;
    result.add((offsetUtf16: cursor, text: pending.toString()));
    pending.clear();
  }

  for (final cluster in edit.text.characters) {
    if (hasOld && cluster == old.current) {
      flush();
      if (result.length > 32) return null;
      cursor += cluster.length;
      hasOld = old.moveNext();
    } else {
      pending.write(cluster);
    }
  }
  if (hasOld) return null;
  flush();
  if (result.isEmpty || result.length > 32) return null;
  if (mode == 'prefix' &&
      (result.length != 1 || result.single.offsetUtf16 != edit.endUtf16)) {
    return null;
  }
  if (mode == 'subwordSmart' && result.first.offsetUtf16 < caret) return null;
  return result;
}

typedef InlinePreviewRun = ({String text, bool inserted});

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
  const InlineGhostText(this.text, this.offsetUtf16, this.tabSize,
      {this.runs = const [], this.toolbar, this.hover, super.key});
  final Widget? toolbar;
  final ValueChanged<bool>? hover;
  final List<InlinePreviewRun> runs;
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
    TextStyle? sourceStyle,
    Color? background,
  }) sync* {
    if (hover != null && caret.left >= gutter) {
      final measure = TextPainter(
          text: TextSpan(text: _display(text.split('\n').first), style: style),
          textDirection: TextDirection.ltr)
        ..layout();
      final width = measure.width;
      measure.dispose();
      yield Positioned(
        left: caret.left,
        top: caret.top,
        width: width.clamp(12.0, double.infinity),
        height: caret.height + (gap?.height ?? 0),
        child: MouseRegion(
          key: const ValueKey('inline-ghost-hover'),
          hitTestBehavior: HitTestBehavior.translucent,
          opaque: false,
          onEnter: (_) => hover!(true),
          onExit: (_) => hover!(false),
        ),
      );
    }
    if (runs.isNotEmpty) {
      if (caret.left >= gutter) {
        yield Positioned(
          left: caret.left,
          top: caret.top,
          right: 0,
          child: IgnorePointer(
              child: ColoredBox(
            color: background ?? Colors.transparent,
            child: Text.rich(
                TextSpan(children: [
                  for (final run in runs)
                    TextSpan(
                        text: _display(run.text),
                        style: run.inserted ? style : sourceStyle),
                ]),
                key: const ValueKey('inline-ghost-parts'),
                softWrap: false,
                overflow: TextOverflow.clip),
          )),
        );
      }
      return;
    }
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

/// Mirrors the partial accept callback of the pinned editor. Its TextLength
/// counts scalar values in the last line of the newly accepted part. Keep
/// this compatibility value out of the document, cursor and undo layers.
typedef InlinePartialAcceptance = ({
  int length,
  ({InlineAcceptKind kind, int acceptedLength}) info,
  ({int characters, double ratio, int count}) stats,
});

InlinePartialAcceptance inlinePartialAcceptance(
    int beforeUtf16, String inserted, int partLength, InlineAcceptKind kind) {
  final line = inserted.lastIndexOf('\n') + 1;
  final reported = beforeUtf16 + line + inserted.substring(line).runes.length;
  return (
    length: reported,
    info: (kind: kind, acceptedLength: reported),
    stats: (
      characters: inserted.length,
      ratio: inserted.length / partLength,
      count: 1
    ),
  );
}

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
  InlinePartialAcceptance? partial,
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
