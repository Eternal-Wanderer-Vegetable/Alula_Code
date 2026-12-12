import 'dart:convert';

import '../configuration/configuration_layers.dart';
import 'indentation.dart';

typedef EditorIndentation = ({int tabSize, int indentSize, bool insertSpaces});
typedef EditorIndentationConfiguration = ({
  EditorIndentation options,
  bool detectIndentation
});

const defaultEditorIndentation =
    (tabSize: 4, indentSize: 4, insertSpaces: true);

// Fits one bounded Rust UTF-16 read, including for files with very long lines.
const indentationSampleUtf16 = 64 * 1024;

EditorIndentationConfiguration readEditorIndentation(
  ConfigurationLayers settings,
  String language,
) {
  Object? setting(String key) =>
      settings.getValue('editor.$key', languageId: language);
  final tabSize = _size(setting('tabSize'), defaultEditorIndentation.tabSize);
  return (
    options: (
      tabSize: tabSize,
      indentSize: _size(setting('indentSize'), tabSize),
      insertSpaces: _boolean(setting('insertSpaces')),
    ),
    detectIndentation: _boolean(setting('detectIndentation')),
  );
}

final _integerPrefix = RegExp(r'^[+-]?\d+');

int _size(Object? value, int fallback) {
  final number = _integerPrefix.stringMatch(value.toString().trimLeft());
  return (int.tryParse(number ?? '') ?? fallback).clamp(1, maxIndentationSize);
}

bool _boolean(Object? value) => switch (value) {
      final bool enabled => enabled,
      'false' || '' || 0 => false,
      _ => true,
    };

/// Scores leading whitespace with the fixed Code OSS indentation guesser's
/// candidate widths, strong-evidence rule for two spaces, and alignment check.
EditorIndentation detectEditorIndentation(
  String sample,
  EditorIndentation defaults,
) {
  var tabLines = 0;
  var spaceLines = 0;
  var previous = '';
  var previousIndent = 0;
  final scores = List<int>.filled(9, 0);
  for (final line in LineSplitter.split(sample).take(10000)) {
    final indent = leadingIndentLength(line);
    if (indent == line.length) continue;
    final prefix = line.substring(0, indent);
    if (prefix.contains('\t')) {
      tabLines++;
    } else if (indent > 1) {
      spaceLines++;
    }
    final change =
        _indentationDifference(previous, previousIndent, line, indent);
    if (change.alignment &&
        !(defaults.insertSpaces && defaults.tabSize == change.spaces)) {
      continue;
    }
    if (change.spaces <= 8) scores[change.spaces]++;
    previous = line;
    previousIndent = indent;
  }

  final insertSpaces =
      tabLines == spaceLines ? defaults.insertSpaces : spaceLines > tabLines;
  var tabSize = defaults.tabSize;
  if (insertSpaces) {
    var score = 0;
    for (final width in const [2, 4, 6, 8, 3, 5, 7]) {
      if (scores[width] > score) {
        score = scores[width];
        tabSize = width;
      }
    }
    if (tabSize == 4 && scores[2] > 0 && scores[2] * 3 >= scores[4] * 2) {
      tabSize = 2;
    }
  }
  return (tabSize: tabSize, indentSize: tabSize, insertSpaces: insertSpaces);
}

({int spaces, bool alignment}) _indentationDifference(
  String previous,
  int previousIndent,
  String current,
  int currentIndent,
) {
  var common = 0;
  while (common < previousIndent &&
      common < currentIndent &&
      previous.codeUnitAt(common) == current.codeUnitAt(common)) {
    common++;
  }
  final oldSpaces = _countSpaces(previous, common, previousIndent);
  final oldTabs = previousIndent - common - oldSpaces;
  final newSpaces = _countSpaces(current, common, currentIndent);
  final newTabs = currentIndent - common - newSpaces;
  if ((oldSpaces > 0 && oldTabs > 0) || (newSpaces > 0 && newTabs > 0)) {
    return (spaces: 0, alignment: false);
  }
  final spaces = (newSpaces - oldSpaces).abs();
  final tabs = (newTabs - oldTabs).abs();
  if (tabs != 0) {
    return (spaces: spaces % tabs == 0 ? spaces ~/ tabs : 0, alignment: false);
  }
  final aligns = spaces > 0 &&
      newSpaces > 0 &&
      newSpaces <= previous.length &&
      newSpaces < current.length &&
      current.codeUnitAt(newSpaces) != 0x20 &&
      previous.codeUnitAt(newSpaces - 1) == 0x20 &&
      previous.endsWith(',');
  return (spaces: spaces, alignment: aligns);
}

int _countSpaces(String line, int start, int end) {
  var spaces = 0;
  for (var index = start; index < end; index++) {
    if (line.codeUnitAt(index) == 0x20) spaces++;
  }
  return spaces;
}
