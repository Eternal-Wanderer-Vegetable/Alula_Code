part of 'workbench_page.dart';

final _docCommentStart = RegExp(r'^\s*$|/\*\*\s*$|^\s*/\*\*+\s*$');
final _docCommentEnd = RegExp(r'^\s*(\*+/)?\s*$');
final _docCommentPrefix = RegExp(r'/\**\s*$');
final _docCommentSuffix = RegExp(r'^\s*\**/');
final _docCommentParameter = RegExp(r'^ \* @param(?: (\{\S+\}))?\s+(\S+)\s*$');

({int line, int start, int end, String indent})? _typeScriptDocCommentRange(
    OpenDoc doc, int caret, int version) {
  final line = doc.doc.lineBoundary(caret);
  final length = line.endUtf16 - line.startUtf16;
  if (line.version != version || length > 4096 || caret > line.endUtf16) {
    return null;
  }
  final text = length == 0
      ? ''
      : doc.doc.readRange(line.startUtf16, maxLenUtf16: length).text;
  final local = caret - line.startUtf16;
  if (local < 0 || local > text.length) return null;
  final before = text.substring(0, local);
  final after = text.substring(local);
  if (!_docCommentStart.hasMatch(before) || !_docCommentEnd.hasMatch(after)) {
    return null;
  }
  return (
    line: doc.doc.positionAt(caret).line,
    start: _docCommentPrefix.firstMatch(before)?.start ?? local,
    end: local + (_docCommentSuffix.firstMatch(after)?.end ?? 0),
    indent: RegExp(r'^[ \t]*').firstMatch(before)!.group(0)!,
  );
}

String _typeScriptDocSnippet(String native, String indent) {
  if (native == '/** */') return '/**\n$indent * \$0\n$indent */';
  String literal(String text) =>
      text.replaceAll(r'\', r'\\').replaceAll(r'$', r'\$');
  var index = 1;
  String tabstop([String? value]) {
    final number = index++;
    return value == null ? '\${$number}' : '\${$number:$value}';
  }

  final rows = native.replaceAll('\r\n', '\n').split('\n');
  String commentLine(String input) {
    final text = input.trimLeft();
    if (text.trimRight() == '*') return ' * \$0';
    if (text.trimRight() == '* @returns') return ' * @returns ${tabstop()}';
    if (!text.startsWith('*')) return literal(text);
    final parameter = _docCommentParameter.firstMatch(' $text');
    if (parameter == null) return literal(' $text');
    final type = switch (parameter.group(1)) {
      '{any}' || '{*}' => '{${tabstop('*')}} ',
      final String type => '${literal(type)} ',
      null => '',
    };
    final name = literal(parameter.group(2)!);
    return ' * @param $type$name ${tabstop()}';
  }

  return [
    literal(rows.first),
    for (final line in rows.skip(1)) '$indent${commentLine(line)}',
  ].join('\n');
}

extension _WorkbenchTypeScriptEditing on _WorkbenchTypeScript {
  Future<SuggestCandidate?> documentationCompletion(
    OpenDoc doc,
    _TypeScriptSuggestSource source,
    int caret,
    int version,
    bool Function() isCurrent,
  ) async {
    if (!source.jsDoc || !isCurrent()) return null;
    final range = _typeScriptDocCommentRange(doc, caret, version);
    if (range == null) return null;
    final response = await _positionRequest(
      doc,
      caret,
      version,
      'docCommentTemplate',
      completion: source.options,
      isCurrent: isCurrent,
    );
    final text = response is Map ? response['newText'] : null;
    if (!isCurrent() ||
        text is! String ||
        !text.startsWith('/**') ||
        !text.endsWith('*/') ||
        text.length > 16 * 1024) {
      return null;
    }
    final snippet = _typeScriptDocSnippet(text, range.indent);
    return SuggestCandidate(
      label: '/** */',
      detail: 'JSDoc 注释',
      source: 'TypeScript',
      insertText: snippet,
      isSnippet: true,
      sortText: '\u0000',
      metadata: {
        'textEdit': {
          'newText': snippet,
          'range': {
            'start': {'line': range.line, 'character': range.start},
            'end': {'line': range.line, 'character': range.end},
          },
        },
      },
    );
  }

  void scheduleClosingTag(
      OpenDoc doc, RustTextInputDelta delta, EditorGroup owner) {
    if (delta.operations.isEmpty) return;
    _closingTagTimer?.cancel();
    _closingTagTimer = null;
    final operation = delta.operations.singleOrNull;
    final caret = delta.selection;
    if (operation == null ||
        operation.type != OpType.insert ||
        (operation.text != '>' && operation.text != '/') ||
        delta.composingWindow != null ||
        caret == null ||
        !caret.isCollapsed ||
        delta.previousSelection?.isCollapsed != true ||
        caret.extentOffset != operation.offsetUtf16 + 1 ||
        doc.additionalSelections.isNotEmpty ||
        doc.undoRedoBusy ||
        doc.doc.readOnly) {
      return;
    }
    final offset = caret.extentOffset;
    final local = operation.offsetUtf16 - doc.inputWindow.startUtf16;
    final text = doc.inputWindow.text;
    if (local <= 0 ||
        local > text.length ||
        text[local - 1] == '>' ||
        (operation.text == '/' && text[local - 1] != '<')) {
      return;
    }
    final source = completionSource(doc);
    if (source == null || !source.autoClosingTags) return;
    bool current() =>
        _workbench.mounted &&
        !_workbench._disposing &&
        _workbench._focusedRegion == owner.region &&
        identical(_workbench._active, doc) &&
        _workbench._focusNodeFor(owner, doc).hasFocus &&
        doc.doc.version == delta.version &&
        doc.selection == caret &&
        !doc.doc.readOnly &&
        doc._shared.pendingSave == null &&
        doc.additionalSelections.isEmpty &&
        !doc.inputWindow.hasComposition &&
        doc.inputWindow.pendingCount == 0 &&
        completionSourceIsCurrent(doc, source);
    _closingTagTimer = Timer(const Duration(milliseconds: 100), () async {
      _closingTagTimer = null;
      try {
        final response = await _positionRequest(
          doc,
          offset,
          delta.version,
          'jsxClosingTag',
          isCurrent: current,
        );
        if (!current()) return;
        if (response
            case {
              'newText': final String closing,
              'caretOffset': final int shift,
            }
            when closing.isNotEmpty &&
                closing.length <= 1024 &&
                !closing.contains('\n') &&
                !closing.contains('\r') &&
                shift >= 0 &&
                shift <= closing.length) {
          final window = doc.inputWindow;
          final insertion = offset - window.startUtf16;
          if (insertion >= 0 &&
              insertion <= window.text.length &&
              window.text.startsWith(closing, insertion)) {
            return;
          }
          _workbench._insertTypeScriptClosingTag(
            doc,
            delta.version,
            offset,
            closing,
            shift,
          );
        }
      } on AlulaException catch (error) {
        debugPrint('TypeScript JSX closing tag: $error');
      } on SyncMismatchException {
        // A concurrent edit owns the new Rust snapshot.
      }
    });
  }
}
