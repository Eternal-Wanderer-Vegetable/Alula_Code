part of 'workbench_page.dart';

extension _SearchResultLanguage on _WorkbenchPageState {
  bool _searchLanguage(OpenDoc doc) =>
      _documentLanguage(doc) == 'search-result';

  List<SuggestCandidate> _searchResultCompletions(OpenDoc doc, int caret) {
    final position = doc.doc.positionAt(caret);
    if (position.line > 3) return const [];
    final header =
        doc.doc.readLines(firstLine: 0, maxLines: 5, maxLineUtf16: 8192);
    return [
      for (final item in searchHeaderSuggestions(
          header.lines.map((line) => line.text).toList(),
          position.line,
          position.character))
        SuggestCandidate(
            label: item.label,
            insertText: item.text,
            source: 'search-result',
            wordStart: caret),
    ];
  }

  // Recognize both the pinned multi-root label and saved SRC-12 paths.
  String? _searchFilePath(String label, OpenDoc source) {
    if (label.contains('\x00') || label.startsWith('(Settings) ')) return null;
    final native =
        label.replaceAll('\\', p.separator).replaceAll('/', p.separator);
    final roots = _workspaceRoots.paths;
    final matches = <String>{};
    final marked = native.contains(' • ');
    final legacyPath = roots.length > 1 &&
        roots.any((root) {
          final prefix = _workspaceRoots.duplicateLabelDescription(root) ??
              _workspaceRoots.label(root);
          return native.startsWith('$prefix${p.separator}');
        });
    for (final root in roots) {
      final prefix = _workspaceRoots.duplicateLabelDescription(root) ??
          _workspaceRoots.label(root);
      final marker = '$prefix • ';
      final legacy = '$prefix${p.separator}';
      final String relative;
      if (marked) {
        if (!native.startsWith(marker)) continue;
        relative = native.substring(marker.length);
      } else if (roots.length > 1 && !p.isAbsolute(native)) {
        if (native.startsWith(legacy)) {
          relative = native.substring(legacy.length);
        } else {
          if (legacyPath) continue;
          if (source.path == null || !p.isWithin(root, source.path!)) continue;
          relative = native;
        }
      } else {
        relative = native;
      }
      final path = p.normalize(p.join(root, relative));
      if (p.isWithin(root, path)) matches.add(path);
    }
    if (roots.isEmpty && source.path != null && !marked) {
      final root = p.dirname(source.path!);
      final path = p.normalize(p.join(root, native));
      if (p.isWithin(root, path)) matches.add(path);
    }
    return matches.length == 1 ? matches.single : null;
  }

  DocumentLink? _searchResultLink(OpenDoc doc, int offset) {
    if (offset < 0 || offset > doc.inputWindow.totalUtf16Length) return null;
    final position = doc.doc.positionAt(offset);
    final text = doc.doc
        .readLines(firstLine: position.line, maxLines: 1, maxLineUtf16: 8192)
        .lines
        .firstOrNull
        ?.text;
    if (text == null ||
        text.length >= 8192 ||
        position.character >= text.length) {
      return null;
    }
    final label = searchResultFile(text);
    if (label == null) return null;
    final target = _searchFilePath(label, doc);
    if (target == null) return null;
    final start = offset - position.character;
    return DocumentLink(
        version: doc.doc.version,
        uri: Uri.file(target).toString(),
        isWeb: false,
        startUtf16: start,
        endUtf16: start + text.length);
  }

  Iterable<SearchResultSection> _searchSections(OpenDoc doc) {
    final length = doc.inputWindow.totalUtf16Length;
    if (length > searchResultLimit) return const [];
    return searchResultSections(_readDocumentRange(doc, 0, length));
  }

  List<DocumentSymbolNode> _searchSymbols(OpenDoc doc) {
    final symbols = <DocumentSymbolNode>[];
    for (final file in _searchSections(doc)) {
      if (_searchFilePath(file.label, doc) == null) continue;
      final last = file.rows.where((row) => row.match).lastOrNull;
      symbols.add(DocumentSymbolNode(
          kind: 'file',
          name: file.label,
          line: file.line + 1,
          startUtf16: file.start,
          endLine: (last?.line ?? file.line) + 1,
          endUtf16: last == null ? file.end : last.start + last.body.length));
      if (symbols.length >= 512) break;
    }
    return symbols;
  }

  Future<DefinitionResult?> _searchResultDefinition(OpenDoc doc, int offset,
      _LocationVersions versions, bool Function() current) async {
    final position = doc.doc.positionAt(offset);
    for (final file in _searchSections(doc)) {
      if (file.line > position.line) break;
      final header = file.line == position.line;
      final rows = file.rows
          .where((row) => header ? row.match : row.line == position.line)
          .take(512)
          .toList();
      if (!header && rows.isEmpty) continue;
      final path = _searchFilePath(file.label, doc);
      if (path == null) throw const FormatException('无法定位搜索结果文件');
      final open = _findOpenDocumentByPath(path);
      final String source;
      if (open != null) {
        if (open.inputWindow.totalUtf16Length > searchResultLimit ||
            open.inputWindow.pendingText != null) {
          throw const FormatException('无法核验搜索结果文件');
        }
        source = _readDocumentRange(open, 0, open.inputWindow.totalUtf16Length);
      } else {
        final disk = await File(path).stat();
        if (!current()) return null;
        if (disk.type != FileSystemEntityType.file ||
            disk.size > searchResultLimit * 4) {
          throw const FormatException('无法定位搜索结果文件');
        }
        versions[_canonicalPath(path)] = (id: -1, version: -1, disk: disk);
        source = await compute(_readSearchTarget, path);
        if (!current()) return null;
      }
      final requested = rows.map((row) => row.sourceLine).toSet();
      final lines = <int, String>{};
      for (final (index, line) in LineSplitter.split(source).indexed) {
        if (requested.remove(index)) lines[index] = line;
        if (requested.isEmpty) break;
      }
      final targets = <DefinitionTarget>[];
      final uri = Uri.file(path).toString();
      for (final row in rows) {
        if (!lines.containsKey(row.sourceLine) ||
            !row.matches(lines[row.sourceLine]!)) {
          throw const FormatException('搜索文档的匹配已过期，请重新搜索');
        }
        void add(int column) => targets.add(DefinitionTarget(
            uri: uri, line: row.sourceLine, character: column));
        if (!header && offset < row.start) {
          add(0);
        } else {
          final relative = offset - row.start;
          for (final span in row.spans) {
            if (header) {
              add(span.column);
            } else if (span.start <= relative && relative <= span.end) {
              add(span.column + relative - span.start);
              break;
            }
            if (targets.length >= 512) break;
          }
        }
        if (targets.length >= 512) break;
      }
      if (targets.isEmpty) return null;
      return DefinitionResult(
          version: doc.doc.version,
          uri: uri,
          line: targets.first.line,
          character: targets.first.character,
          alternatives: targets.skip(1).toList());
    }
    return null;
  }
}

String _readSearchTarget(String path) {
  final text = AlulaCore.load().workspace.readFileDocument(path).content;
  if (text.length > searchResultLimit) {
    throw const FormatException('搜索结果文件超过核验上限');
  }
  return text;
}

// In 4bda7217 even the two-space separator is bold. Its extension compares
// the separator with one space when choosing the context decoration.
TextStyle? Function(Map<String, Object?>) _searchStyle(
        TextStyle? Function(Map<String, Object?>)? base) =>
    (token) {
      final scopes = token['scopes'];
      final style = base?.call(token);
      if (scopes is List && scopes.contains('meta.resultLinePrefix.search')) {
        return (style ?? const TextStyle())
            .copyWith(fontWeight: FontWeight.bold);
      }
      return style;
    };
