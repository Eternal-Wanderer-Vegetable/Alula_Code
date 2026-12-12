import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

part 'bundled_language_associations.g.dart';

/// The maximum prefix inspected by the fixed reference's text model.
const editorLanguageFirstLineLimit = 1000;

typedef EditorLanguageMode = ({
  String id,
  String label,
  List<String> aliases,
});

class _LanguageDeclaration {
  const _LanguageDeclaration(
    this.id, {
    this.aliases,
    this.filenames = const [],
    this.extensions = const [],
    this.patterns = const [],
    this.firstLine,
  });

  final String id;
  final List<String>? aliases;
  final List<String> filenames;
  final List<String> extensions;
  final List<String> patterns;
  final String? firstLine;
}

class BundledLanguageAssociations {
  BundledLanguageAssociations._() {
    final names = <String, String>{};
    final aliases = <String, Set<String>>{};
    for (final declaration in [
      const _LanguageDeclaration(
        'plaintext',
        aliases: ['Plain Text', 'text'],
        extensions: ['.txt'],
      ),
      ..._bundledDeclarations,
    ]) {
      final id = declaration.id;
      final declaredAliases = declaration.aliases;
      aliases.putIfAbsent(id, () => <String>{}).addAll(declaredAliases ?? []);
      if (declaredAliases == null) {
        names.putIfAbsent(id, () => id);
      } else if (declaredAliases.isNotEmpty) {
        names[id] = declaredAliases.first;
      }

      for (final name in declaration.filenames) {
        _filenames[name.toLowerCase()] = id;
      }
      for (final extension in declaration.extensions) {
        _suffixes[extension.toLowerCase()] = id;
      }
      for (final pattern in declaration.patterns) {
        _patterns.add((
          length: pattern.length,
          onPath: pattern.contains('/'),
          glob: Glob(pattern, context: _pathContext, caseSensitive: false),
          id: id,
        ));
      }
      final firstLine = declaration.firstLine;
      if (firstLine != null) {
        _firstLines.add((
          expression:
              RegExp(firstLine.startsWith('^') ? firstLine : '^$firstLine'),
          id: id,
        ));
      }
    }
    ids = Set.unmodifiable(aliases.keys);
    modes = List.unmodifiable([
      for (final MapEntry(key: id, value: name) in names.entries)
        (
          id: id,
          label: name,
          aliases: List<String>.unmodifiable(
            aliases[id]!.where((alias) => alias != name && alias != id),
          ),
        ),
    ]..sort((left, right) =>
        left.label.toLowerCase().compareTo(right.label.toLowerCase())));
  }

  static final instance = BundledLanguageAssociations._();
  static final _pathContext = p.Context(style: p.Style.posix, current: '/');
  static final _lineEnding = RegExp(r'[\r\n]');

  late final Set<String> ids;
  late final List<EditorLanguageMode> modes;
  final _filenames = <String, String>{};
  final _suffixes = <String, String>{};
  final _patterns = <({int length, bool onPath, Glob glob, String id})>[];
  final _firstLines = <({RegExp expression, String id})>[];

  /// Exact basename, longest matching glob, then longest literal suffix.
  /// Equal-length matches prefer the last registered declaration.
  String? byPath(String path) {
    final normalized = path.replaceAll('\\', '/').toLowerCase();
    final name = p.posix.basename(normalized);
    final exact = _filenames[name];
    if (exact != null) return exact;

    String? patternId;
    var patternLength = 0;
    for (final rule in _patterns.reversed) {
      if (rule.length > patternLength &&
          rule.glob.matches(rule.onPath ? normalized : name)) {
        patternLength = rule.length;
        patternId = rule.id;
      }
    }
    if (patternId != null) return patternId;

    String? suffixId;
    var suffixLength = 0;
    for (final MapEntry(key: suffix, value: id) in _suffixes.entries) {
      if (suffix.length > suffixLength && name.endsWith(suffix)) {
        suffixLength = suffix.length;
        suffixId = id;
      }
    }
    return suffixId;
  }

  String? byFirstLine(String prefix) {
    final bounded = prefix.length > editorLanguageFirstLineLimit
        ? prefix.substring(0, editorLanguageFirstLineLimit)
        : prefix;
    final end = bounded.indexOf(_lineEnding);
    final start = bounded.startsWith('\uFEFF') ? 1 : 0;
    final line = bounded.substring(start, end < 0 ? bounded.length : end);
    if (line.isEmpty) return null;
    for (final rule in _firstLines.reversed) {
      if (rule.expression.hasMatch(line)) return rule.id;
    }
    return null;
  }
}
