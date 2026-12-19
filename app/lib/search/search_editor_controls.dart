import 'package:material_ui/material_ui.dart';

import 'search_editor_document.dart';

/// Search controls for one visible Search Editor document.
class SearchEditorControls extends StatefulWidget {
  const SearchEditorControls({
    super.key,
    required this.settings,
    required this.searching,
    required this.onChanged,
    required this.onSearch,
    required this.onCancel,
    required this.onClose,
    required this.onLocations,
  });

  final SearchEditorSettings settings;
  final bool searching;
  final VoidCallback onChanged;
  final ValueChanged<SearchEditorSettings> onSearch;
  final VoidCallback onCancel;
  final VoidCallback onClose;
  final VoidCallback onLocations;

  @override
  State<SearchEditorControls> createState() => SearchEditorControlsState();
}

class SearchEditorControlsState extends State<SearchEditorControls> {
  final _focus = FocusNode(debugLabel: 'search-editor-query');
  late final TextEditingController _query;
  late SearchEditorSettings _draft;
  var _details = false;

  SearchEditorSettings get draft => _draft.copyWith(query: _query.text);

  void focusQuery({bool select = false}) {
    _focus.requestFocus();
    if (select) {
      _query.selection =
          TextSelection(baseOffset: 0, extentOffset: _query.text.length);
    }
  }

  void _submit() => widget.onSearch(draft);

  @override
  void initState() {
    super.initState();
    _draft = widget.settings;
    _query = TextEditingController(text: _draft.query);
    _details = _draft.include.isNotEmpty ||
        _draft.exclude.isNotEmpty ||
        !_draft.useExcludes ||
        _draft.onlyOpenEditors;
  }

  @override
  void didUpdateWidget(covariant SearchEditorControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settings.serialize('') == oldWidget.settings.serialize('')) {
      return;
    }
    _draft = widget.settings;
    if (_query.text != _draft.query) {
      _query.value = TextEditingValue(
        text: _draft.query,
        selection: TextSelection.collapsed(offset: _draft.query.length),
      );
    }
  }

  @override
  void dispose() {
    widget.onClose();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _update(SearchEditorSettings settings) {
    setState(() => _draft = settings);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('search-editor-query'),
                  focusNode: _focus,
                  controller: _query,
                  minLines: 1,
                  maxLines: 3,
                  onChanged: (_) => widget.onChanged(),
                  onSubmitted: (_) => _submit(),
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: '搜索编辑器查询',
                    isDense: true,
                  ),
                ),
              ),
              IconButton(
                tooltip: '再次搜索',
                key: const ValueKey('search-editor-rerun'),
                icon: const Icon(Icons.refresh, size: 17),
                onPressed: _submit,
              ),
              if (widget.searching)
                IconButton(
                  tooltip: '取消搜索编辑器查询',
                  key: const ValueKey('search-editor-cancel'),
                  icon: const Icon(Icons.close, size: 17),
                  onPressed: widget.onCancel,
                ),
              IconButton(
                tooltip: '搜索编辑器选项',
                key: const ValueKey('search-editor-details'),
                isSelected: _details,
                icon: const Icon(Icons.tune, size: 17),
                onPressed: () => setState(() => _details = !_details),
              ),
              TextButton.icon(
                key: const ValueKey('search-editor-locations'),
                onPressed: widget.onLocations,
                icon: const Icon(Icons.open_in_new, size: 14),
                label: const Text('打开结果位置'),
              ),
            ]),
            if (_details) ...[
              Row(children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey(
                        ('search-editor-include', widget.settings.include)),
                    initialValue: _draft.include,
                    decoration:
                        const InputDecoration(labelText: '包含文件', isDense: true),
                    onChanged: (value) =>
                        _update(_draft.copyWith(include: value)),
                    onFieldSubmitted: (_) => _submit(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    key: ValueKey(
                        ('search-editor-exclude', widget.settings.exclude)),
                    initialValue: _draft.exclude,
                    decoration:
                        const InputDecoration(labelText: '排除文件', isDense: true),
                    onChanged: (value) =>
                        _update(_draft.copyWith(exclude: value)),
                    onFieldSubmitted: (_) => _submit(),
                  ),
                ),
              ]),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  FilterChip(
                      label: const Text('区分大小写'),
                      selected: _draft.caseSensitive,
                      onSelected: (value) =>
                          _update(_draft.copyWith(caseSensitive: value))),
                  FilterChip(
                      label: const Text('全词匹配'),
                      selected: _draft.wholeWord,
                      onSelected: (value) =>
                          _update(_draft.copyWith(wholeWord: value))),
                  FilterChip(
                      label: const Text('正则表达式'),
                      selected: _draft.isRegExp,
                      onSelected: (value) =>
                          _update(_draft.copyWith(isRegExp: value))),
                  FilterChip(
                      label: const Text('使用排除设置'),
                      selected: _draft.useExcludes,
                      onSelected: (value) =>
                          _update(_draft.copyWith(useExcludes: value))),
                  FilterChip(
                      label: const Text('仅打开的编辑器'),
                      selected: _draft.onlyOpenEditors,
                      onSelected: (value) =>
                          _update(_draft.copyWith(onlyOpenEditors: value))),
                  PopupMenuButton<int>(
                    tooltip: '搜索编辑器上下文行数',
                    onSelected: (value) =>
                        _update(_draft.copyWith(contextLines: value)),
                    itemBuilder: (context) => [
                      for (final value in [0, 1, 2, 3, 5, 10])
                        PopupMenuItem(value: value, child: Text('$value 行')),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Text('上下文 ${_draft.contextLines} 行'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
}
