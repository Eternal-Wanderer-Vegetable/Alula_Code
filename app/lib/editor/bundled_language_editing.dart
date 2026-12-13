part 'bundled_language_editing.g.dart';

enum EditingTokenKind { code, string, comment, regex }

typedef EditorDelimiterPair = ({String open, String close});

class LanguagePattern {
  const LanguagePattern(this.source, [this.flags = '']);

  final String source;
  final String flags;

  static final _compiled = Expando<RegExp>();
  static final _invalid = Expando<bool>();

  RegExp? get expression {
    if (_invalid[this] == true) return null;
    try {
      return _compiled[this] ??= RegExp(
        source,
        caseSensitive: !flags.contains('i'),
        multiLine: flags.contains('m'),
        dotAll: flags.contains('s'),
        unicode: flags.contains('u'),
      );
    } on FormatException {
      _invalid[this] = true;
      return null;
    }
  }

  bool matches(String text) {
    final pattern = expression;
    if (pattern == null) return false;
    return flags.contains('y')
        ? pattern.matchAsPrefix(text) != null
        : pattern.hasMatch(text);
  }
}

class LanguageIndentationRules {
  const LanguageIndentationRules({
    required this.increase,
    required this.decrease,
    this.nextLine,
    this.ignore,
  });

  final LanguagePattern increase;
  final LanguagePattern decrease;
  final LanguagePattern? nextLine;
  final LanguagePattern? ignore;
}

enum LanguageEnterIndent { keep, indent, indentOutdent, outdent }

class LanguageEnterRule {
  const LanguageEnterRule({
    required this.before,
    required this.indent,
    this.after,
    this.previous,
    this.append = '',
    this.remove = 0,
  });

  final LanguagePattern before;
  final LanguagePattern? after;
  final LanguagePattern? previous;
  final LanguageEnterIndent indent;
  final String append;
  final int remove;
}

class LanguageFoldingRules {
  const LanguageFoldingRules({this.offSide = false, this.start, this.end});

  final bool offSide;
  final LanguagePattern? start;
  final LanguagePattern? end;
}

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
    this.wordPattern,
    this.indentation,
    this.onEnter = const [],
    this.folding = const LanguageFoldingRules(),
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
  final LanguagePattern? wordPattern;
  final LanguageIndentationRules? indentation;
  final List<LanguageEnterRule> onEnter;
  final LanguageFoldingRules folding;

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
