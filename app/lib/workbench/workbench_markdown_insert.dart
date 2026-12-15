part of 'workbench_page.dart';

const _insertMarkdownLinkCommand = 'markdown.editor.insertLinkFromWorkspace';
const _insertMarkdownImageCommand = 'markdown.editor.insertImageFromWorkspace';
const _markdownInsertLanguages = {
  'markdown',
  'prompt',
  'instructions',
  'chatagent',
  'skill'
};
const _maxMarkdownContext = 64 * 1024;
const _maxMarkdownInsertSelections = 64;

extension _WorkbenchMarkdownInsert on _WorkbenchPageState {
  bool _isMarkdownInsertDocument(OpenDoc doc) =>
      _markdownInsertLanguages.contains(_documentLanguage(doc));

  bool _canInsertMarkdownResource(OpenDoc? doc) =>
      doc != null &&
      !doc.doc.readOnly &&
      doc.diskState != DiskDocumentState.readOnly &&
      _isMarkdownInsertDocument(doc);

  Object? _markdownInsertSetting(OpenDoc doc, String key) =>
      _pasteSetting(doc, 'markdown.editor.$key');

  String? _markdownMediaSnippet(OpenDoc doc, String key) {
    final value = _markdownInsertSetting(doc, key);
    return value is String && value.length <= 1024 ? value : null;
  }

  bool _allowsMarkdownFileDrop(OpenDoc doc) {
    if (!_canInsertMarkdownResource(doc)) return false;
    final setting = _markdownInsertSetting(doc, 'drop.enabled');
    return setting != 'never' && setting != false;
  }

  Widget _markdownExplorerDropTarget(OpenDoc doc, {required Widget child}) {
    if (!_allowsMarkdownFileDrop(doc)) return child;
    bool accepts(ExplorerResourceDrag drag) =>
        !drag.cancelled &&
        identical(drag.roots, _workspaceRoots) &&
        drag.paths.isNotEmpty &&
        drag.paths.length <= maxPasteAsUriCount &&
        _canReceiveExternalTextDrop(doc) &&
        _allowsMarkdownFileDrop(doc);
    return DragTarget<ExplorerResourceDrag>(
      onWillAcceptWithDetails: (details) => accepts(details.data),
      onAcceptWithDetails: (details) {
        if (!accepts(details.data)) return;
        final target = doc.inputFieldKey.currentState
            ?.externalTextDropTargetAt(details.offset);
        if (target == null) return;
        _onExternalTextDrop(
            doc,
            EditorExternalTextDropRequest(
              externalTextTarget: target,
              plainText: '',
              fileUris:
                  details.data.paths.map(Uri.file).toList(growable: false),
            ));
      },
      builder: (_, __, ___) => child,
    );
  }

  String? _markdownDroppedText(
      OpenDoc doc, EditorExternalTextDropRequest request) {
    if (!_allowsMarkdownFileDrop(doc)) {
      return request.fileUris.isEmpty ? request.plainText : null;
    }
    final offset = request.externalTextTarget.targetOffsetUtf16;
    final prefer = _markdownSmartInsert(
        doc,
        [TextSelection.collapsed(offset: offset)],
        _markdownInsertSetting(doc, 'drop.enabled'));
    if (request.fileUris.isNotEmpty) {
      final files = request.fileUris;
      if (files.length > maxPasteAsUriCount ||
          !files.every(_isExistingMarkdownResource)) {
        return null;
      }
      if (prefer) return _markdownLinkText(doc, files, label: '');
      return files.map((uri) => uri.toFilePath()).join(' ');
    }
    final url = request.plainText.length <= maxPasteAsUriUtf16
        ? markdownClipboardUrl(request.plainText)
        : null;
    if (!prefer || url == null) return request.plainText;
    return _markdownLinkText(doc, [Uri.parse(url)],
        label: '', kind: MarkdownLinkKind.link, originalUrl: url);
  }

  String _markdownLinkText(
    OpenDoc doc,
    List<Uri> resources, {
    required String label,
    MarkdownLinkKind? kind,
    String separator = ' ',
    String? originalUrl,
  }) =>
      renderMarkdownLinks(
        resources,
        documentDirectory:
            doc.path == null ? _workspaceRoot : p.dirname(doc.path!),
        label: label,
        kind: kind,
        separator: separator,
        originalUrl: originalUrl,
        audioSnippet: _markdownMediaSnippet(doc, 'filePaste.audioSnippet'),
        videoSnippet: _markdownMediaSnippet(doc, 'filePaste.videoSnippet'),
      );

  List<String>? _markdownLinkReplacements(
    OpenDoc doc,
    List<Uri> resources,
    List<TextSelection> ranges, {
    MarkdownLinkKind? kind,
    String separator = ' ',
    String? originalUrl,
  }) {
    if (ranges.isEmpty || ranges.length > _maxMarkdownInsertSelections) {
      return null;
    }
    final replacements = <String>[];
    var total = 0;
    for (final range in ranges) {
      if (range.end - range.start > maxPasteAsUriUtf16) return null;
      final text = _markdownLinkText(
        doc,
        resources,
        label: _readDocumentRange(doc, range.start, range.end),
        kind: kind,
        separator: separator,
        originalUrl: originalUrl,
      );
      total += text.length;
      if (total > maxPasteAsPlainTextUtf16) return null;
      replacements.add(text);
    }
    return List.unmodifiable(replacements);
  }

  bool _markdownSmartInsert(
      OpenDoc doc, List<TextSelection> ranges, Object? setting) {
    if (setting == 'always') return true;
    if (setting == 'never' ||
        doc.inputWindow.totalUtf16Length > _maxMarkdownContext) {
      return false;
    }
    final source = _readDocumentRange(doc, 0, doc.inputWindow.totalUtf16Length);
    if (!ranges.every((range) =>
        canSmartInsertMarkdownLink(source, range.start, range.end))) {
      return false;
    }
    return setting != 'smartWithSelection' ||
        ranges.any((range) =>
            source.substring(range.start, range.end).trim().isNotEmpty);
  }

  ({List<PasteAsOption> options, bool plainUrl}) _markdownPasteOptions(
    OpenDoc doc,
    EditorPasteAsPayload payload,
  ) {
    final uriList = parsePasteAsUriList(payload.uriList);
    final url =
        payload.hasPlainText && payload.text.length <= maxPasteAsUriUtf16
            ? markdownClipboardUrl(payload.text)
            : null;
    final plainUrl = url != null &&
        (uriList.isEmpty ||
            (uriList.length == 1 &&
                const {'http', 'https'}.contains(uriList.single.scheme) &&
                uriList.single == Uri.parse(url)));
    final setting = _markdownInsertSetting(doc,
        plainUrl ? 'pasteUrlAsFormattedLink.enabled' : 'filePaste.enabled');
    if (setting == 'never' || setting == false) {
      return (options: const [], plainUrl: plainUrl);
    }
    final resources = plainUrl ? [Uri.parse(url)] : uriList;
    if (resources.isEmpty || !resources.every(isMarkdownLinkUri)) {
      return (options: const [], plainUrl: plainUrl);
    }

    final ranges = _pasteSelectionSnapshot(doc);
    final prefer = ranges.length <= _maxMarkdownInsertSelections &&
        _markdownSmartInsert(doc, ranges, setting);
    final naturalKinds = resources.map(markdownLinkKind).toSet();
    final natural =
        plainUrl ? MarkdownLinkKind.link : naturalKinds.singleOrNull;
    PasteAsOption? option(MarkdownLinkKind? format, {required bool preferred}) {
      final suffix = switch (format) {
        MarkdownLinkKind.link => '.uri',
        MarkdownLinkKind.image => '.image',
        MarkdownLinkKind.audio => '.audio',
        MarkdownLinkKind.video => '.video',
        null => '',
      };
      final replacements = _markdownLinkReplacements(doc, resources, ranges,
          kind: format, originalUrl: plainUrl ? url : null);
      if (replacements == null) return null;
      return PasteAsOption(
        id: 'markdown.link$suffix',
        kind: 'markdown.link$suffix',
        label: switch (format) {
          MarkdownLinkKind.link => '插入 Markdown 链接',
          MarkdownLinkKind.image => '插入 Markdown 图片',
          MarkdownLinkKind.audio => '插入 Markdown 音频',
          MarkdownLinkKind.video => '插入 Markdown 视频',
          null => '插入 Markdown 链接和媒体',
        },
        text: replacements.first,
        selectionTexts: replacements,
        preferByDefault: preferred,
      );
    }

    final link = natural == MarkdownLinkKind.link
        ? null
        : option(MarkdownLinkKind.link, preferred: false);
    return (
      options: [
        if (option(natural, preferred: prefer) case final naturalOption?)
          naturalOption,
        if (link != null) link,
      ],
      plainUrl: plainUrl,
    );
  }

  Future<void> _insertMarkdownResources(bool image, [Object? arguments]) async {
    final doc = _active;
    if (doc == null || !_canInsertMarkdownResource(doc)) return;
    _flushInput(doc, commitComposition: true);
    final version = doc.doc.version;
    final ranges = _pasteSelectionSnapshot(doc);
    if (ranges.isEmpty || ranges.length > _maxMarkdownInsertSelections) {
      return;
    }
    final crossWindow = doc.crossWindowSelection != null;
    final roots = _workspaceRoots;
    final resources = arguments == null
        ? await _pickMarkdownResources(doc, image: image)
        : _parseMarkdownCommandResources(arguments, roots.primary);
    if (!mounted ||
        !identical(roots, _workspaceRoots) ||
        !identical(doc, _active) ||
        resources == null ||
        resources.isEmpty ||
        resources.length > maxPasteAsUriCount ||
        !_canInsertMarkdownResource(doc) ||
        version != doc.doc.version ||
        !_pasteSelectionSnapshotMatches(doc, ranges,
            crossWindow: crossWindow)) {
      return;
    }
    if (!resources.every((uri) =>
        _isExistingMarkdownResource(uri) &&
        (!image || markdownLinkKind(uri) != MarkdownLinkKind.link))) {
      _notifyOperationFailure(
        message: '选中的文件不可用或格式不受支持',
        source: 'Markdown',
        sourceId: 'markdown.insertResource',
      );
      return;
    }
    final replacements = _markdownLinkReplacements(doc, resources, ranges,
        kind: image ? null : MarkdownLinkKind.link,
        separator: image ? '\n' : ' ');
    if (replacements == null) return;
    final title = image ? '插入 Markdown 图片' : '插入 Markdown 链接';
    final applied = await _applyPasteAsOption(
      doc,
      PasteAsOption(
        id: 'markdown.insert',
        kind: 'markdown.link',
        label: title,
        text: replacements.first,
        selectionTexts: replacements,
      ),
      payload: const EditorPasteAsPayload(text: ''),
      expectedVersion: version,
      selections: ranges,
      wasCrossWindow: crossWindow,
    );
    _lastPasteAsSession = null;
    final owner = _ownerOfView(doc);
    if (applied != null && mounted && owner != null) {
      _focusEditorAfterLayout(owner, doc);
    }
  }

  List<Uri>? _parseMarkdownCommandResources(Object arguments, String? root) {
    final values = arguments is List ? arguments : [arguments];
    if (values.length > maxPasteAsUriCount) return null;
    final resources = <Uri>[];
    for (final value in values) {
      if (value is Uri) {
        resources.add(value);
      } else if (value is String && value.length <= maxPasteAsUriUtf16) {
        if (p.isAbsolute(value)) {
          resources.add(Uri.file(value));
        } else if (value.startsWith('file:')) {
          final uri = Uri.tryParse(value);
          if (uri == null) return null;
          resources.add(uri);
        } else if (root != null && value.isNotEmpty) {
          resources.add(Uri.file(p.join(root, value)));
        } else {
          return null;
        }
      } else {
        return null;
      }
    }
    return resources;
  }

  Future<List<Uri>?> _pickMarkdownResources(OpenDoc doc,
      {required bool image}) async {
    final roots = _workspaceRoots.paths;
    final root =
        roots.firstOrNull ?? (doc.path == null ? null : p.dirname(doc.path!));
    if (root == null || !mounted) return null;
    final search = QuickOpenSearch();
    List<Uri>? accepted;
    final title = image ? '插入图片' : '插入链接';
    final owner = _ownerOfView(doc);
    bool matches(String path) =>
        !image || markdownLinkKind(Uri.file(path)) != MarkdownLinkKind.link;
    try {
      await QuickInput.show(
        context,
        hint: '搜索文件以$title',
        restoreFocus: owner == null ? null : _focusNodeFor(owner, doc),
        filePicker: true,
        fileIconTheme: _quickInputFileIconTheme,
        canSelectMany: true,
        items: const [],
        onAccept: (items) {
          final paths = items
              .map((item) => item.resourcePath)
              .whereType<String>()
              .toSet();
          if (paths.length <= maxPasteAsUriCount) {
            accepted = paths.map(Uri.file).toList(growable: false);
          }
        },
        itemsProvider: (query) async {
          final matchesInWorkspace = await search.searchMatches(
            root,
            query,
            additionalRoots: roots.skip(1),
            includePath: (_, path) => matches(path),
          );
          return [
            for (final item in matchesInWorkspace)
              if (matches(item.path))
                QuickItem(
                  label: p.basename(item.path),
                  description: p.relative(item.path, from: root),
                  resourcePath: item.path,
                ),
          ];
        },
      );
    } finally {
      search.cancel();
    }
    return accepted;
  }
}

bool _isExistingMarkdownResource(Uri uri) {
  if (uri.scheme != 'file' ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.toString().length > maxPasteAsUriUtf16) {
    return false;
  }
  try {
    return File.fromUri(uri).existsSync();
  } on Object {
    return false;
  }
}
