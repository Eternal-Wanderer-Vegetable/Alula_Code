part 'bundled_language_editing.g.dart';

enum EditingTokenKind { code, string, comment, regex }

typedef EditorDelimiterPair = ({String open, String close});

class ClosingRule {
  const ClosingRule(
    this.open,
    this.close, {
    this.notIn = const [],
    this.beforeText,
    this.ignoreCase = false,
  });

  final String open;
  final String close;
  final List<EditingTokenKind> notIn;
  final String? beforeText;
  final bool ignoreCase;
}

class LanguageEditingRules {
  const LanguageEditingRules({
    this.source,
    this.lineComment,
    this.lineCommentNoIndent = false,
    this.blockComment,
    this.brackets = const [],
    this.autoClosing = const [],
    this.surrounding = const [],
    this.autoCloseBefore,
  });

  static const closingBeforeWhitespace = ' \n\t\r';
  static const closingBeforeQuotes = ';:.,=}])>$closingBeforeWhitespace';
  static const closingBeforeBrackets =
      '\u0027"`;:.,=}])>$closingBeforeWhitespace';

  static LanguageEditingRules forLanguage(String id) =>
      bundledLanguageEditingRules[id] ?? const LanguageEditingRules();

  final String? source;
  final String? lineComment;
  final bool lineCommentNoIndent;
  final EditorDelimiterPair? blockComment;
  final List<EditorDelimiterPair> brackets;
  final List<ClosingRule> autoClosing;
  final List<EditorDelimiterPair> surrounding;
  final String? autoCloseBefore;

  Map<String, Object?> inspectionRules({bool matchBrackets = false}) => {
        if (lineComment case final token?) 'lineComment': token,
        if (blockComment case (:final open, :final close))
          'blockComment': {'open': open, 'close': close},
        'quotes': [
          for (final pair in autoClosing)
            if (isEditingQuote(pair.close))
              {'open': pair.open, 'close': pair.close},
        ],
        if (matchBrackets)
          'brackets': [
            for (final (:open, :close) in brackets)
              if (open.isNotEmpty && close.isNotEmpty)
                {'open': open, 'close': close},
          ],
      };
}

bool isEditingQuote(String text) => text == '"' || text == "'" || text == '`';
