import 'package:material_ui/material_ui.dart';

import '../theme/workbench_typography.dart';
import 'git_change_preview.dart';
import 'git_selected_lines.dart';

/// The index side is an immutable Git resource. It never shares a text
/// controller, focus node or undo history with the working file.
class GitIndexSelectionDialog extends StatefulWidget {
  const GitIndexSelectionDialog({
    super.key,
    required this.initial,
    required this.onKey,
    required this.onApply,
    required this.onCommand,
  });

  final GitChangePreview initial;
  final KeyEventResult Function(KeyEvent) onKey;
  final Future<GitChangePreview?> Function(
      GitChangePreview, GitLineRange, bool Function()) onApply;
  final VoidCallback onCommand;

  @override
  State<GitIndexSelectionDialog> createState() => GitIndexSelectionState();
}

class GitIndexSelectionState extends State<GitIndexSelectionDialog> {
  late GitChangePreview _preview = widget.initial;
  String get _text => _preview.right.text!.replaceAll('\r\n', '\n');
  late final _controller = TextEditingController.fromValue(TextEditingValue(
      text: _text, selection: const TextSelection.collapsed(offset: 0)));
  final _focus = FocusNode(debugLabel: 'git-index-right');
  String _message = '';
  bool _busy = false;

  Future<void> unstage() async {
    bool active() => mounted && ModalRoute.of(context)?.isCurrent == true;
    if (_busy || !active() || !_focus.hasFocus) return;
    final selection = _controller.selection;
    if (!selection.isValid) return;
    final text = _controller.text;
    int line(int offset) => '\n'.allMatches(text.substring(0, offset)).length;
    final range = (start: line(selection.start), end: line(selection.end));
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final next = await widget.onApply(_preview, range,
          () => active() && _controller.selection == selection);
      if (!mounted || !active()) return;
      if (next == null) {
        Navigator.of(context).pop();
        return;
      }
      if (identical(next, _preview)) {
        _message = '所选行没有已暂存的更改。';
        return;
      }
      _preview = next;
      final updated = _text;
      final latest = _controller.selection;
      _controller.value = TextEditingValue(
          text: updated,
          selection: TextSelection(
            baseOffset: latest.baseOffset.clamp(0, updated.length),
            extentOffset: latest.extentOffset.clamp(0, updated.length),
          ));
      _message = '已取消暂存所选行。';
    } catch (error) {
      if (mounted) _message = error.toString();
    } finally {
      if (active()) {
        setState(() => _busy = false);
        _focus.requestFocus();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('${_preview.title} · 索引（只读）'),
        content: SizedBox(
            width: 740,
            height: 480,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: Focus(
                canRequestFocus: false,
                onKeyEvent: (_, event) => widget.onKey(event),
                child: TextField(
                  key: const ValueKey('git-index-selection'),
                  focusNode: _focus,
                  controller: _controller,
                  autofocus: true,
                  readOnly: true,
                  showCursor: true,
                  expands: true,
                  maxLines: null,
                  textAlignVertical: TextAlignVertical.top,
                  style: WorkbenchFonts.editorText(),
                  decoration: const InputDecoration(border: InputBorder.none),
                ),
              )),
              if (_message.isNotEmpty)
                Text(_message, maxLines: 2, overflow: TextOverflow.ellipsis),
            ])),
        actions: [
          ExcludeFocus(
              child: TextButton(
            key: const ValueKey('git-unstage-selection'),
            onPressed: _busy ? null : widget.onCommand,
            child: const Text('取消暂存所选行'),
          )),
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('关闭')),
        ],
      );
}
