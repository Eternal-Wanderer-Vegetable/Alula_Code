/// File nesting is a presentation of files in one directory. The input order
/// is the Explorer's existing sibling order.
class ExplorerFileNesting {
  ExplorerFileNesting(Map<String, dynamic> settings,
      {required this.caseSensitive})
      : enabled = settings['explorer.fileNesting.enabled'] == true,
        expand = settings['explorer.fileNesting.expand'] != false {
    if (!enabled) return;
    final custom = settings['explorer.fileNesting.patterns'];
    final patterns = <String, Object?>{
      ..._defaults,
      if (custom is Map<String, dynamic>) ...custom,
    };
    for (final entry in patterns.entries) {
      final parent = _FileNamePattern.parse(_key(entry.key.trim()));
      if (parent == null || entry.value is! String) continue;
      final children = [
        for (final part in (entry.value as String).split(','))
          if (_FileNamePattern.parse(part.replaceAll('\u200b', '').trim())
              case final child?)
            _key(child.pattern),
      ];
      if (children.isNotEmpty) _rules[parent] = children;
    }
  }

  static const _defaults = {
    '*.ts': r'${capture}.js',
    '*.js': r'${capture}.js.map, ${capture}.min.js, ${capture}.d.ts',
    '*.jsx': r'${capture}.js',
    '*.tsx': r'${capture}.ts',
    'tsconfig.json': 'tsconfig.*.json',
    'package.json':
        'package-lock.json, yarn.lock, pnpm-lock.yaml, bun.lockb, bun.lock',
  };

  static final _token = RegExp(r'\$[({](capture|basename|dirname|extname)[)}]');

  final bool enabled;
  final bool expand;
  final bool caseSensitive;
  final _rules = <_FileNamePattern, List<String>>{};

  String _key(String name) => caseSensitive ? name : name.toLowerCase();

  Map<String, List<String>> group(Iterable<String> names, String directory) {
    if (_rules.isEmpty) return const {};
    final original = {for (final name in names) _key(name): name};
    final ordered = original.keys.toList();
    final order = {for (final (index, name) in ordered.indexed) name: index};
    final sorted = [...ordered]..sort();
    final dirname = _key(directory);
    final matchesByPattern = <String, List<String>>{};
    final childrenOf = <String, List<List<String>>>{};
    final soleParent = <List<String>, String?>{};

    for (final name in ordered) {
      final dot = name.lastIndexOf('.');
      for (final rule in _rules.entries) {
        final capture = rule.key.capture(name);
        if (capture == null) continue;
        for (final template in rule.value) {
          final pattern = template.replaceAllMapped(
              _token,
              (match) => switch (match[1]) {
                    'capture' => capture,
                    'basename' => dot < 1 ? name : name.substring(0, dot),
                    'extname' => dot < 1 ? '' : name.substring(dot + 1),
                    _ => dirname,
                  });
          final matches = matchesByPattern.putIfAbsent(pattern, () {
            final child = _FileNamePattern.parse(pattern);
            if (child == null) return const [];
            if (child.suffix == null) {
              return original.containsKey(pattern) ? [pattern] : const [];
            }
            return child.matchesIn(sorted);
          });
          if (matches.isEmpty) continue;
          childrenOf.putIfAbsent(name, () => []).add(matches);
          soleParent.update(matches, (parent) => parent == name ? name : null,
              ifAbsent: () => name);
        }
      }
    }

    final hasParent = {
      for (final entry in soleParent.entries)
        for (final name in entry.key)
          if (name != entry.value) name,
    };
    final result = <String, List<String>>{};
    // Only walk from roots. Disconnected cycles therefore remain ordinary
    // siblings. Reachable descendants are displayed directly under each root.
    for (final name in ordered) {
      if (hasParent.contains(name) || !childrenOf.containsKey(name)) continue;
      final descendants = {name};
      final visitedMatches = <List<String>>{};
      final pending = [name];
      while (pending.isNotEmpty) {
        for (final matches
            in childrenOf[pending.removeLast()] ?? const <List<String>>[]) {
          if (!visitedMatches.add(matches)) continue;
          for (final child in matches) {
            if (descendants.add(child)) pending.add(child);
          }
        }
      }
      descendants.remove(name);
      if (descendants.isEmpty) continue;
      final children = descendants.toList()
        ..sort((a, b) => order[a]!.compareTo(order[b]!));
      result[original[name]!] = [
        for (final child in children) original[child]!
      ];
    }
    return result;
  }
}

class _FileNamePattern {
  _FileNamePattern(this.pattern, this.prefix, this.suffix);

  final String pattern;
  final String prefix;
  final String? suffix;

  static _FileNamePattern? parse(String pattern) {
    if (pattern.isEmpty || pattern.contains('/')) return null;
    final star = pattern.indexOf('*');
    if (star < 0) return _FileNamePattern(pattern, pattern, null);
    if (pattern.indexOf('*', star + 1) >= 0) return null;
    return _FileNamePattern(
        pattern, pattern.substring(0, star), pattern.substring(star + 1));
  }

  String? capture(String name) {
    final end = suffix;
    if (end == null) return name == prefix ? '' : null;
    if (name.length < prefix.length + end.length ||
        !name.startsWith(prefix) ||
        !name.endsWith(end)) {
      return null;
    }
    return name.substring(prefix.length, name.length - end.length);
  }

  List<String> matchesIn(List<String> sorted) {
    var first = 0;
    var end = sorted.length;
    while (first < end) {
      final middle = (first + end) ~/ 2;
      if (sorted[middle].compareTo(prefix) < 0) {
        first = middle + 1;
      } else {
        end = middle;
      }
    }
    final matches = <String>[];
    while (first < sorted.length && sorted[first].startsWith(prefix)) {
      final name = sorted[first++];
      if (capture(name) != null) matches.add(name);
    }
    return matches;
  }
}
