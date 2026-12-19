import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../editor/rust_text_input_window.dart';
import 'editor_presentation.dart';
import 'semantic_token_theme.dart';
import 'textmate_theme.dart';
import 'workbench_colors.dart';
import '../theme/workbench_typography.dart';

typedef _Token = Map<String, Object?>;
typedef _Field = ({String label, String value});

/// Uses the editor's committed window and the same token layers as its painter.
class EditorTokenInspector extends StatelessWidget {
  const EditorTokenInspector({
    super.key,
    required this.editingValues,
    required this.window,
    required this.language,
    required this.version,
    required this.lexical,
    required this.semantic,
    required this.painted,
    required this.styleForToken,
    required this.colorForKind,
    required this.textMateTheme,
    required this.semanticTheme,
    required this.onClose,
  });

  final ValueListenable<TextEditingValue> editingValues;
  final RustTextInputWindow window;
  final String language;
  final int version;
  final List<Map<String, Object?>> lexical;
  final List<Map<String, Object?>> semantic;
  final List<Map<String, Object?>> painted;
  final TextStyle? Function(Map<String, Object?>)? styleForToken;
  final Color Function(String) colorForKind;
  final TextMateTheme? textMateTheme;
  final SemanticTokenTheme? semanticTheme;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    final bodyColor = colors['quickInput.foreground'] ?? colors.foreground;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: editingValues,
      builder: (context, editing, _) {
        final inspection = _inspect(context, editing, colors);
        return Material(
          key: const ValueKey('editor-token-inspector'),
          elevation: 4,
          color: colors['quickInput.background'] ?? colors.background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(
              color: bodyColor.withValues(alpha: .30),
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440, maxHeight: 320),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 5, 7, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          inspection?.token ?? 'No current token',
                          key: const ValueKey('editor-token-inspector-token'),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: bodyColor,
                            fontFamily: WorkbenchFonts.monospaceFamily(),
                            fontFamilyFallback:
                                WorkbenchFonts.monospaceFallback(),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (inspection != null)
                        Text(
                          '${inspection.length} ${inspection.length == 1 ? 'char' : 'chars'}',
                          key: const ValueKey('editor-token-inspector-length'),
                          style: TextStyle(color: bodyColor, fontSize: 11),
                        ),
                      IconButton(
                        tooltip: 'Close token inspector',
                        icon: Icon(Icons.close, size: 16, color: bodyColor),
                        visualDensity: VisualDensity.compact,
                        onPressed: onClose,
                      ),
                    ],
                  ),
                  if (inspection != null)
                    Flexible(
                      child: SingleChildScrollView(
                        child: Table(
                          columnWidths: const {
                            0: FlexColumnWidth(1),
                            1: FlexColumnWidth(2),
                          },
                          defaultVerticalAlignment:
                              TableCellVerticalAlignment.top,
                          children: [
                            for (final (index, field)
                                in inspection.fields.indexed)
                              TableRow(
                                children: [
                                  _cell(field.label, bodyColor,
                                      'token-inspector-label-$index'),
                                  _cell(field.value, bodyColor,
                                      'token-inspector-value-$index'),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _cell(String text, Color color, String key) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
        child: Text(
          text,
          key: ValueKey(key),
          style: TextStyle(color: color, fontSize: 12),
        ),
      );

  ({String token, int length, List<_Field> fields})? _inspect(
    BuildContext context,
    TextEditingValue editing,
    WorkbenchColors colors,
  ) {
    if (!editing.selection.isValid ||
        editing.text != window.text ||
        window.pendingText != null ||
        window.version != window.document.version) {
      return null;
    }
    final offset = editing.selection.extentOffset + window.startUtf16;
    final syntax = _tokenAt(lexical, offset);
    final meaning =
        version == window.version ? _tokenAt(semantic, offset) : null;
    final rendered =
        version == window.version ? _tokenAt(painted, offset) : null;
    final token = meaning ?? syntax;
    if (token == null) return null;
    String contents(_Token token) {
      final limit = editing.text.length;
      final start =
          ((token['start_utf16'] as int) - window.startUtf16).clamp(0, limit);
      final end =
          ((token['end_utf16'] as int) - window.startUtf16).clamp(start, limit);
      return editing.text.substring(start, end);
    }

    final base = workbenchEditorTextStyle(Theme.of(context).platform, colors);
    final tokenStyle = rendered == null
        ? null
        : styleForToken?.call(rendered) ??
            TextStyle(color: colorForKind(rendered['kind'] as String? ?? ''));
    final style = base.merge(tokenStyle);
    final foreground = style.color ?? colors.foreground;
    final background = colors['editor.background'] ?? colors.background;
    final scopes = (syntax?['scopes'] as List?)?.whereType<String>().toList() ??
        const <String>[];
    final scopeRule = textMateTheme?.ruleAt(
        textMateTheme?.resolve(scopes).foregroundRule, scopes);
    final semanticKind = meaning?['kind'] as String?;
    final parts = semanticKind?.split('.');
    final rules = semanticKind == null
        ? const <String, List<String>>{}
        : semanticTheme?.matchedRules(semanticKind, language) ?? const {};
    final font = [
      if (style.fontWeight == FontWeight.bold) 'bold',
      if (style.fontStyle == FontStyle.italic) 'italic',
      if (style.decoration?.contains(TextDecoration.underline) == true)
        'underline',
      if (style.decoration?.contains(TextDecoration.lineThrough) == true)
        'strikethrough',
    ];
    final tokenText = contents(token);
    final syntaxText = syntax == null ? null : contents(syntax);
    return (
      token: _showToken(tokenText),
      length: (token['end_utf16'] as int) - (token['start_utf16'] as int),
      fields: [
        (
          label: 'language',
          value: syntax?['language_id'] as String? ??
              (scopes.firstOrNull == 'source.json.comments' ? 'jsonc' : language),
        ),
        (
          label: 'standard token type',
          value: syntax?['token_type'] as String? ?? _standardType(scopes),
        ),
        (label: 'foreground', value: formatThemeTokenColor(foreground)),
        (label: 'background', value: formatThemeTokenColor(background)),
        if (background.a == 1)
          (label: 'contrast ratio', value: _contrast(foreground, background)),
        if (font.isNotEmpty) (label: 'font style', value: font.join(' ')),
        if (parts != null) (label: 'semantic token type', value: parts.first),
        if (parts != null && parts.length > 1)
          (label: 'modifiers', value: parts.skip(1).join(' ')),
        for (final MapEntry(key: rule, value: fields) in rules.entries)
          (label: fields.join(', '), value: rule),
        if (syntaxText != null && syntaxText != tokenText)
          (
            label: 'textmate token',
            value: '${_showToken(syntaxText)} (${syntaxText.length})'
          ),
        if (scopes.isNotEmpty)
          (label: 'textmate scopes', value: scopes.reversed.join('\n')),
        if (scopeRule != null &&
            (semanticKind == null || scopeRule.foreground != foreground))
          (
            label: 'foreground',
            value: '${scopeRule.selector}\n${jsonEncode({
                  if (scopeRule.foreground case final color?)
                    'foreground': formatThemeTokenColor(color),
                  if (scopeRule.fontStyle case final value?) 'fontStyle': value,
                })}'
          ),
        if (scopes.isNotEmpty && scopeRule == null && semanticKind == null)
          (label: 'foreground', value: 'No theme selector'),
      ],
    );
  }
}

_Token? _tokenAt(List<_Token> tokens, int offset) {
  var low = 0;
  var high = tokens.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if ((tokens[middle]['end_utf16'] as int) <= offset) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  if (low == tokens.length) return null;
  final token = tokens[low];
  return (token['start_utf16'] as int) <= offset ? token : null;
}

String _standardType(List<String> scopes) {
  for (final scope in scopes.reversed) {
    if (scope.startsWith('comment.')) return 'Comment';
    if (scope.startsWith('string.regexp.')) return 'RegEx';
    if (scope.startsWith('string.')) return 'String';
  }
  return 'Other';
}

String _showToken(String value) {
  if (value.length > 40) {
    final codePoints = value.runes.toList(growable: false);
    if (codePoints.length > 40) {
      value = '${String.fromCharCodes(codePoints.take(20))}…'
          '${String.fromCharCodes(codePoints.skip(codePoints.length - 20))}';
    }
  }
  return value.replaceAll('\t', '→').replaceAll(' ', '·');
}

String _contrast(Color foreground, Color background) {
  // The pinned inspector rounds luminance before computing the ratio.
  double luminance(Color color) =>
      (color.computeLuminance() * 10000).round() / 10000;
  final a = luminance(Color.alphaBlend(foreground, background));
  final b = luminance(background);
  return ((math.max(a, b) + .05) / (math.min(a, b) + .05)).toStringAsFixed(2);
}
