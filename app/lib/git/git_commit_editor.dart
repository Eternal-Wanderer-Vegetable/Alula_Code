import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Save updates the editor buffer's savepoint. Only closing its final view
/// resolves the Git process's single-use editor request.
class GitCommitEditorSession {
  GitCommitEditorSession(this.root, this.saved, {this.terminal = false});

  final String root;
  final bool terminal;
  String saved;
  final _result = Completer<String?>();
  Future<String?> get result => _result.future;
  bool get finished => _result.isCompleted;

  void close({bool discard = false}) {
    if (!finished) _result.complete(discard ? null : saved);
  }
}

class GitCommitEditorBar extends StatelessWidget {
  const GitCommitEditorBar(
      {super.key,
      required this.repository,
      required this.accept,
      required this.discard});

  final String repository;
  final VoidCallback accept;
  final VoidCallback discard;

  @override
  Widget build(BuildContext context) => Row(children: [
        const SizedBox(width: 8),
        Expanded(
            child: Text('提交消息 · $repository',
                maxLines: 1, overflow: TextOverflow.ellipsis)),
        IconButton(
            key: const ValueKey('git.commitMessageAccept'),
            tooltip: '接受提交消息',
            onPressed: accept,
            icon: const Icon(Icons.check)),
        IconButton(
            key: const ValueKey('git.commitMessageDiscard'),
            tooltip: '放弃提交消息',
            onPressed: discard,
            icon: const Icon(Icons.close)),
      ]);
}
