import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'bundled_language_associations.dart';

const fileAssociationsSetting = 'files.associations';

/// The configured patterns apply ahead of bundled filename and suffix rules.
class ConfiguredLanguageAssociations {
  ConfiguredLanguageAssociations(Object? value) {
    if (value is! Map<String, Object?>) return;
    final registered = BundledLanguageAssociations.instance.ids;
    for (final MapEntry(key: pattern, value: id) in value.entries) {
      if (pattern.isEmpty || id is! String || !registered.contains(id)) {
        continue;
      }
      try {
        _rules.add((
          length: pattern.length,
          onPath: pattern.contains('/'),
          glob: Glob(pattern, context: _posix, caseSensitive: false),
          id: id,
        ));
      } on FormatException {
        // One malformed pattern must not suppress the other associations.
      }
    }
  }

  static final _posix = p.Context(style: p.Style.posix, current: '/');
  final _rules = <({int length, bool onPath, Glob glob, String id})>[];

  String? byPath(String path) {
    final normalized = path.replaceAll('\\', '/').toLowerCase();
    final name = p.posix.basename(normalized);
    String? result;
    var longest = 0;
    for (final rule in _rules.reversed) {
      if (rule.length > longest &&
          rule.glob.matches(rule.onPath ? normalized : name)) {
        longest = rule.length;
        result = rule.id;
      }
    }
    return result;
  }
}
