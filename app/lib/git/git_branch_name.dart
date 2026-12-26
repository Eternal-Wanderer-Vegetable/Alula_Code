import 'dart:async';
import 'dart:isolate';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'git_cli.dart';

class GitBranchNames {
  GitBranchNames(Object? Function(String) setting, GitReferenceCatalog catalog,
      {Random? random})
      : prefix = setting('git.branchPrefix') as String? ?? '',
        separator = setting('git.branchWhitespaceChar') as String? ?? '-',
        pattern = setting('git.branchValidationRegex') as String? ?? '',
        generate = setting('git.branchRandomName.enable') == true,
        dictionaries = ((setting('git.branchRandomName.dictionary') as List?) ??
                const ['adjectives', 'animals'])
            .whereType<String>()
            .take(5)
            .map((s) => s.toLowerCase())
            .toList(),
        existing = catalog.group(GitRefKind.local).map((r) => r.name).toSet(),
        _random = random ?? Random();

  final String prefix, separator, pattern;
  final bool generate;
  final List<String> dictionaries;
  final Set<String> existing;
  final Random _random;
  static const _words = {
    'adjectives': [
      'bright',
      'calm',
      'swift',
      'gentle',
      'bold',
      'curious',
      'lucky',
      'quiet',
      'nimble',
      'brave',
      'happy',
      'wild'
    ],
    'animals': [
      'otter',
      'falcon',
      'crane',
      'orca',
      'fox',
      'koala',
      'panda',
      'heron',
      'tiger',
      'lynx',
      'dolphin',
      'wren'
    ],
    'colors': [
      'blue',
      'coral',
      'amber',
      'teal',
      'indigo',
      'gold',
      'green',
      'azure',
      'peach',
      'plum',
      'red',
      'gray'
    ],
  };

  String suggest() {
    if (!generate) return prefix;
    for (var attempt = 0; attempt < 5; attempt++) {
      final parts = <String>[];
      for (final key in dictionaries) {
        final words = _words[key];
        if (words != null) parts.add(words[_random.nextInt(words.length)]);
        if (key == 'numbers') {
          parts.add((100 + _random.nextInt(900)).toString());
        }
      }
      if (parts.isEmpty) break;
      final name = prefix + parts.join(separator);
      if (!existing.contains(name)) return name;
    }
    return prefix;
  }

  String normalize(String input) {
    final name = input.trim().replaceFirst(RegExp(r'^-+'), '');
    if (name.isEmpty) return '';
    return name.replaceAll(
        RegExp(r'^\.|/\.|\.\.|~|\^|:|/$|\.lock$|\.lock/|\\|\*|\s|\.$|\[|\]$'),
        separator);
  }

  String? conflict(String name) {
    if (name.isEmpty) return '请输入分支名称。';
    return gitBranchConflict(existing, name);
  }

  // A workspace-supplied expression must never block the UI isolate.
  Future<String?> validatePattern(String name) async {
    if (pattern.isEmpty) return null;
    final port = ReceivePort();
    final worker = await Isolate.spawn(_match, (port.sendPort, pattern, name));
    try {
      return await port.first.timeout(const Duration(seconds: 1),
              onTimeout: () => '分支名称校验超时，请检查 git.branchValidationRegex。')
          as String?;
    } finally {
      worker.kill(priority: Isolate.immediate);
      port.close();
    }
  }

  static void _match((SendPort, String, String) request) {
    final (port, pattern, name) = request;
    try {
      port.send(RegExp(pattern).hasMatch(name) ? null : '分支名称需要匹配 $pattern');
    } on FormatException {
      port.send('git.branchValidationRegex 无效，请检查设置。');
    }
  }
}

class GitBranchNameDialog extends StatefulWidget {
  const GitBranchNameDialog(
      {super.key,
      required this.names,
      required this.start,
      this.currentName,
      this.protected = false,
      this.worktree = false,
      required this.repository});
  final GitBranchNames names;
  final String start;
  final String? currentName;
  final bool protected;
  final bool worktree;
  final GitCli repository;
  @override
  State<GitBranchNameDialog> createState() => _GitBranchNameDialogState();
}

class _GitBranchNameDialogState extends State<GitBranchNameDialog> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _suggest(initial: true);
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _suggest({bool initial = false}) {
    final names = widget.names;
    final text = initial && widget.currentName != null
        ? widget.currentName!
        : names.suggest();
    _input.value = TextEditingValue(
        text: text,
        selection: TextSelection(
            baseOffset: text.startsWith(names.prefix) ? names.prefix.length : 0,
            extentOffset: text.length));
    _error = null;
  }

  Future<void> _accept() async {
    if (_busy || _input.value.composing.isValid) return;
    final names = widget.names;
    final name = names.normalize(_input.text);
    final error = names.conflict(name);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() => _busy = true);
    try {
      final problem = await names.validatePattern(name);
      if (!mounted) return;
      if (problem != null) throw GitError(problem);
      await widget.repository.checkBranchName(name);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, name);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _busy = false;
        });
        _focus.requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = widget.names;
    final name = names.normalize(_input.text);
    final rename = widget.currentName != null;
    final message = _error ??
        (_input.text.isEmpty || _input.text == widget.currentName
            ? null
            : names.conflict(name));
    return AlertDialog(
        scrollable: true,
        title: Text(rename
            ? '重命名当前分支'
            : widget.worktree
                ? '为工作树创建新分支'
                : '创建并切换分支'),
        content: SizedBox(
            width: 490,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      rename
                          ? '当前分支 · ${widget.start}${widget.protected ? ' · 受保护' : ''}'
                          : '起点 · ${widget.start}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 16),
                  TextField(
                      key: const ValueKey('git-branch-name'),
                      autofocus: true,
                      focusNode: _focus,
                      controller: _input,
                      readOnly: _busy,
                      maxLength: 4096,
                      decoration: InputDecoration(
                          labelText: '分支名称',
                          errorText: message,
                          errorMaxLines: 3,
                          helperText:
                              name != _input.text ? '新分支将命名为“$name”' : null,
                          counterText: '',
                          suffixIcon: !names.generate
                              ? null
                              : IconButton(
                                  tooltip: '重新生成分支名称',
                                  icon: const Icon(Icons.refresh),
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          setState(_suggest);
                                          _focus.requestFocus();
                                        })),
                      onChanged: (_) => setState(() => _error = null),
                      onSubmitted: (_) => _accept()),
                ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              key: const ValueKey('git-branch-create'),
              onPressed: _busy ? null : _accept,
              child: Text(rename
                  ? '重命名分支'
                  : widget.worktree
                      ? '下一步'
                      : '创建分支')),
        ]);
  }
}
