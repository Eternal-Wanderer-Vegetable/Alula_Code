import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'settings_filters.dart';

class SettingsSearchField extends StatefulWidget {
  const SettingsSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.query,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final SettingsFilterQuery query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  State<SettingsSearchField> createState() => _SettingsSearchFieldState();
}

class _SettingsSearchFieldState extends State<SettingsSearchField> {
  static const _suggestionHeight = 36.0;
  static final _wordBeforeCaret = RegExp(r'(?:^|\s)(@\S*)$');
  static final _wordAfterCaret = RegExp(r'^\S*');
  final _scroll = ScrollController();
  TextEditingValue? _dismissed;
  int _selected = 0;

  TextRange? get _completionRange {
    final value = widget.controller.value;
    final caret = value.selection.extentOffset;
    if (!widget.focusNode.hasFocus ||
        value == _dismissed ||
        !value.selection.isCollapsed ||
        caret < 0 ||
        caret > value.text.length ||
        value.composing.isValid && !value.composing.isCollapsed) {
      return null;
    }
    final match = _wordBeforeCaret.firstMatch(value.text.substring(0, caret));
    if (match == null) return null;
    final suffix = _wordAfterCaret.firstMatch(value.text.substring(caret))!;
    return TextRange(start: caret - match[1]!.length, end: caret + suffix.end);
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
    widget.focusNode.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    widget.focusNode.removeListener(_refresh);
    _scroll.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() => _selected = 0);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _replace(TextRange range, String replacement) {
    final text = widget.controller.text
        .replaceRange(range.start, range.end, replacement);
    widget.controller.value = TextEditingValue(
      text: text,
      selection:
          TextSelection.collapsed(offset: range.start + replacement.length),
    );
    widget.onChanged(text);
    widget.focusNode.requestFocus();
  }

  void _accept(TextRange range, String option) {
    final hasSpace = range.end < widget.controller.text.length;
    _replace(range, hasSpace ? option.trimRight() : option);
  }

  void _remove(SettingsFilterToken token) {
    final text = widget.controller.text;
    // Consume adjacent separator whitespace without rewriting the other terms.
    var end = token.end;
    while (end < text.length && text[end].trim().isEmpty) {
      end++;
    }
    var start = token.start;
    if (end == text.length) {
      while (start > 0 && text[start - 1].trim().isEmpty) {
        start--;
      }
    }
    _replace(TextRange(start: start, end: end), '');
  }

  @override
  Widget build(BuildContext context) {
    final range = _completionRange;
    final options = range == null
        ? const <String>[]
        : settingsFilterSuggestions(
            widget.controller.text.substring(
                range.start, widget.controller.selection.extentOffset),
            {
              for (final token in widget.query.tokens)
                if (token.end <= range.start || token.start >= range.end)
                  token.label,
            },
          );
    return ExcludeFocusTraversal(
      child: Focus(
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
            return KeyEventResult.ignored;
          }
          final key = event.logicalKey;
          if (range != null && options.isNotEmpty) {
            if (key == LogicalKeyboardKey.escape) {
              setState(() => _dismissed = widget.controller.value);
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.arrowDown ||
                key == LogicalKeyboardKey.arrowUp) {
              final direction = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
              setState(
                  () => _selected = (_selected + direction) % options.length);
              if (_scroll.hasClients) {
                final position = _scroll.position;
                final top = _selected * _suggestionHeight;
                final bottom =
                    top + _suggestionHeight - position.viewportDimension;
                _scroll.jumpTo(position.pixels
                    .clamp(bottom.clamp(0.0, position.maxScrollExtent), top)
                    .toDouble());
              }
              return KeyEventResult.handled;
            }
            if (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter ||
                key == LogicalKeyboardKey.tab) {
              _accept(range, options[_selected]);
              return KeyEventResult.handled;
            }
          }
          if (key == LogicalKeyboardKey.escape &&
              widget.controller.text.isNotEmpty) {
            widget.onClear();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('settings-search'),
              controller: widget.controller,
              focusNode: widget.focusNode,
              // Keep the caret on filter tokens inserted before desktop focus.
              selectAllOnFocus: false,
              onChanged: widget.onChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: '搜索设置',
                isDense: true,
                border: const OutlineInputBorder(),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const ValueKey('settings-search-filters'),
                      tooltip: '筛选设置',
                      icon: const Icon(Icons.filter_list),
                      onPressed: () {
                        final text = widget.controller.text;
                        final start = text.length;
                        _replace(TextRange.collapsed(start),
                            text.isEmpty || text.endsWith(' ') ? '@' : ' @');
                      },
                    ),
                    if (widget.controller.text.isNotEmpty)
                      IconButton(
                        key: const ValueKey('settings-search-clear'),
                        tooltip: '清除搜索',
                        onPressed: widget.onClear,
                        icon: const Icon(Icons.close),
                      ),
                  ],
                ),
              ),
            ),
            if (range != null && options.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 144),
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  child: ListView.builder(
                    primary: false,
                    controller: _scroll,
                    shrinkWrap: true,
                    itemCount: options.length,
                    itemExtent: _suggestionHeight,
                    itemBuilder: (context, index) => Semantics(
                      selected: index == _selected,
                      child: InkWell(
                        canRequestFocus: false,
                        onTap: () => _accept(range, options[index]),
                        child: Ink(
                          color: index == _selected
                              ? Theme.of(context).colorScheme.secondaryContainer
                              : null,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(options[index].trimRight()),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.query.tokens.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final token in widget.query.tokens)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: InputChip(
                          label: Text(token.label),
                          deleteButtonTooltipMessage: '移除筛选 ${token.label}',
                          onDeleted: () => _remove(token),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
