import 'dart:collection';

import 'package:material_ui/material_ui.dart';

import 'keybindings.dart';
import '../theme/workbench_typography.dart';

const toggleKeybindingsLogCommandId = 'workbench.action.toggleKeybindingsLog';

/// A bounded log for one workbench window. Keep only diagnostic text and
/// publish it after the current focus chain finishes dispatching the event.
class KeybindingTroubleshooting extends ChangeNotifier {
  static const capacity = 128;
  final _entries = ListQueue<String>(capacity);
  _PendingEntry? _pending;
  bool _scheduled = false;
  bool _disposed = false;
  bool _enabled = false;

  bool get enabled => _enabled;
  List<String> get entries => List.unmodifiable(_entries);

  void setEnabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    _pending = null;
    notifyListeners();
  }

  void begin({
    required String physical,
    required String logical,
    required String modifiers,
    required String dispatch,
    required String layout,
    required String focus,
    required String sequence,
    required KeybindingCandidates candidates,
  }) {
    if (!_enabled) return;
    _commitPending();
    final lines = StringBuffer()
      ..writeln(
          '/ 原始按键 ${_clip(physical)} · 逻辑键 ${_clip(logical)} · $modifiers')
      ..writeln(
          '| 转换 ${_clip(dispatch)} · 布局 ${_clip(layout)} · 焦点 ${_clip(focus)}')
      ..writeln('| 解析 ${_clip(sequence)} · ${candidates.count} 条候选');
    for (final (:binding, :whenMatches) in candidates.rules) {
      final source = binding.isUserDefined ? '用户' : '系统';
      final command = binding.isUnbound ? '空命令' : _clip(binding.commandId);
      final condition = binding.when == null ? '始终' : _clip(binding.when!);
      final outcome = whenMatches ? '成立' : '不成立';
      lines.writeln('| $source $command · When $condition · $outcome');
    }
    if (candidates.count > candidates.rules.length) {
      lines
          .writeln('| 其余 ${candidates.count - candidates.rules.length} 条候选已省略');
    }
    _pending = _PendingEntry(
      text: lines.toString(),
      noCandidates: candidates.count == 0,
      anyWhenMatches: candidates.anyWhenMatches,
    );
    if (_scheduled) return;
    _scheduled = true;
    Future<void>.microtask(() {
      _scheduled = false;
      if (_disposed || !_enabled) return;
      _commitPending();
      notifyListeners();
    });
  }

  void commandInvoked(String command) {
    _pending?.command ??= _clip(command);
  }

  void setOutcome(String outcome) {
    _pending?.outcome = outcome;
  }

  void unhandled() {
    _pending?.unhandled = true;
  }

  void _commitPending() {
    final entry = _pending;
    if (entry == null) return;
    _pending = null;
    final result = switch (entry.command) {
      final String command => '匹配命令 $command',
      null => entry.outcome ??
          (entry.noCandidates
              ? '没有键位候选'
              : !entry.anyWhenMatches
                  ? '候选的 When 条件均不成立'
                  : entry.unhandled
                      ? '未分派快捷方式命令'
                      : '按键由当前控件处理'),
    };
    if (_entries.length == capacity) _entries.removeFirst();
    _entries.addLast('${entry.text}\\ $result');
  }

  @override
  void dispose() {
    _disposed = true;
    _pending = null;
    _entries.clear();
    super.dispose();
  }
}

class _PendingEntry {
  _PendingEntry({
    required this.text,
    required this.noCandidates,
    required this.anyWhenMatches,
  });

  final String text;
  final bool noCandidates;
  final bool anyWhenMatches;
  String? command;
  String? outcome;
  bool unhandled = false;
}

final _logControlCharacters = RegExp(r'[\x00-\x1f\x7f]');

String _clip(String text) {
  const limit = 112;
  if (text.length <= limit) {
    return text.replaceAll(_logControlCharacters, ' ');
  }
  final truncated = String.fromCharCodes(text.runes.take(limit));
  return '${truncated.replaceAll(_logControlCharacters, ' ')}…';
}

class KeybindingTroubleshootingPanel extends StatelessWidget {
  const KeybindingTroubleshootingPanel({
    super.key,
    required this.log,
    required this.onToggle,
    required this.onShowProblems,
  });

  final KeybindingTroubleshooting log;
  final VoidCallback onToggle;
  final VoidCallback onShowProblems;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: log,
        builder: (context, _) {
          final entries = log.entries;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    key: const ValueKey('keybinding-troubleshooting-toggle'),
                    onPressed: onToggle,
                    child: Text(log.enabled ? '停止记录' : '开始记录'),
                  ),
                  TextButton(
                    onPressed: onShowProblems,
                    child: const Text('查看问题'),
                  ),
                  Text(
                      '${entries.length} / ${KeybindingTroubleshooting.capacity} 条'),
                ],
              ),
              Expanded(
                child: entries.isEmpty
                    ? const Center(child: Text('尚无按键记录'))
                    : ListView.builder(
                        key: const ValueKey('keybinding-troubleshooting-log'),
                        reverse: true,
                        itemCount: entries.length,
                        itemBuilder: (_, index) => Padding(
                          padding: const EdgeInsets.fromLTRB(14, 5, 14, 8),
                          child: SelectableText(
                            entries[entries.length - index - 1],
                            style: WorkbenchFonts.monospaceText(),
                          ),
                        ),
                      ),
              ),
            ],
          );
        },
      );
}
