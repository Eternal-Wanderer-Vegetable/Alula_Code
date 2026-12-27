import 'dart:async';
import 'dart:convert';
import 'dart:io' show InternetAddress;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge/alula_core.dart';
import 'git_output.dart';

String _displayTarget(String target) {
  if (target.isEmpty || target.length > 261) return '未知';
  if (RegExp(r'^[0-9a-fA-F:.]+$').hasMatch(target) &&
      InternetAddress.tryParse(target) != null) {
    return target;
  }
  final parts = RegExp(r'^(\[[0-9a-fA-F:]+\]|[a-zA-Z0-9.-]+)(?::(\d{1,5}))?$')
      .firstMatch(target);
  if (parts == null) return '未知';
  final host = parts[1]!;
  final port = parts[2];
  if (port != null && (int.parse(port) < 1 || int.parse(port) > 65535)) {
    return '未知';
  }
  if (host.startsWith('[')) {
    return InternetAddress.tryParse(host.substring(1, host.length - 1)) != null
        ? target
        : '未知';
  }
  return host.length <= 253 &&
          (host == 'localhost' ||
              RegExp(r'^[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$').hasMatch(host))
      ? target
      : '未知';
}

class _AskpassRequest {
  _AskpassRequest(this.prompt);

  final GitAskpassPrompt prompt;
  final token = Object();
  final reply = Completer<String?>();
  VoidCallback? revoke;
}

/// Each workbench owns one controller. A response is bound to an opaque
/// request identity, never to the selected repo, a PID, or a queue position.
class GitAskpassController extends ChangeNotifier {
  static const capacity = 8;
  final _queue = <_AskpassRequest>[];
  bool _disposed = false;
  FocusNode? _boundary;

  int get pendingCount => _queue.length;
  bool get hasFocus => _boundary?.hasFocus ?? false;

  Future<String?> prompt(GitAskpassPrompt request) {
    if (_disposed ||
        pendingCount >= capacity ||
        request.pid <= 0 ||
        !const {'username', 'password', 'passphrase', 'confirm'}
            .contains(request.kind)) {
      return Future.value();
    }
    final entry = _AskpassRequest(request);
    _queue.add(entry);
    _listenForClose(request.closed, entry.token);
    notifyListeners();
    return entry.reply.future;
  }

  // The close future need not retain the completed reply or its contents.
  void _listenForClose(Future<void> closed, Object token) {
    final owner = WeakReference(this);
    void cancel() => owner.target?._finish(token, null);
    unawaited(closed.then<void>((_) => cancel(), onError: (_) => cancel()));
  }

  void _finish(Object token, String? value) {
    final index = _queue.indexWhere((e) => identical(e.token, token));
    if (index < 0 || index > 0 && value != null) return;
    final entry = _queue.removeAt(index);
    entry.revoke?.call();
    entry.reply.complete(value);
    notifyListeners();
  }

  void _cancelAll() {
    for (final entry in _queue) {
      entry.revoke?.call();
      entry.reply.complete(null);
    }
    _queue.clear();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelAll();
    notifyListeners();
    super.dispose();
  }
}

class GitAskpassPanel extends StatefulWidget {
  const GitAskpassPanel({super.key, required this.controller});
  final GitAskpassController controller;

  @override
  State<GitAskpassPanel> createState() => _GitAskpassPanelState();
}

class _GitAskpassPanelState extends State<GitAskpassPanel> {
  @override
  void didUpdateWidget(GitAskpassPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller._cancelAll();
    }
  }

  @override
  void dispose() {
    widget.controller._cancelAll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final entry = widget.controller._queue.firstOrNull;
          if (entry == null) return const SizedBox.shrink();
          return Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: _AskpassCard(
                    key: ObjectKey(entry.token),
                    owner: widget.controller,
                    entry: entry),
              ),
            ),
          );
        },
      );
}

// ValueNotifier's default diagnostic representation includes its value.
class _CredentialInput extends TextEditingController {
  @override
  String toString() => 'Git credential (hidden)';
}

class _AskpassCard extends StatefulWidget {
  const _AskpassCard({super.key, required this.owner, required this.entry});
  final GitAskpassController owner;
  final _AskpassRequest entry;

  @override
  State<_AskpassCard> createState() => _AskpassCardState();
}

class _AskpassCardState extends State<_AskpassCard>
    with WidgetsBindingObserver {
  final _text = _CredentialInput();
  final _boundary = FocusNode(canRequestFocus: false);
  final _input = FocusNode();
  final _cancel = FocusNode();
  final _no = FocusNode();
  final _accept = FocusNode();
  var _revision = 0;
  var _retired = false;
  var _invalid = false;
  bool get _confirm => widget.entry.prompt.kind == 'confirm';

  @override
  void initState() {
    super.initState();
    widget.owner._boundary = _boundary;
    widget.entry.revoke = _revoke;
    WidgetsBinding.instance.addObserver(this);
  }

  void _revoke() {
    _retired = true;
    _text.clear();
    if (_boundary.hasFocus) _boundary.unfocus();
  }

  void _forget() {
    if (!mounted || _retired || _confirm) return;
    _text.clear();
    // Retire the field's undo history and any outstanding platform edits.
    setState(() => _revision++);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _boundary.hasFocus) {
      _forget();
      _boundary.unfocus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (identical(widget.owner._boundary, _boundary)) {
      widget.owner._boundary = null;
    }
    widget.entry.revoke = null;
    _retired = true;
    _text.clear();
    _text.dispose();
    for (final node in [_boundary, _input, _cancel, _no, _accept]) {
      node.dispose();
    }
    super.dispose();
  }

  bool get _canTrust {
    final request = widget.entry.prompt;
    return _displayTarget(request.host) != '未知' &&
        _validFingerprint(request.fingerprint);
  }

  bool _validFingerprint(String fingerprint) => RegExp(
          r'^(?:SHA256:[A-Za-z0-9+/]{43}=?|MD5:(?:[A-Fa-f0-9]{2}:){15}[A-Fa-f0-9]{2})$')
      .hasMatch(fingerprint);

  void _finish(String? value) {
    if (!mounted || _retired) return;
    if (_confirm && value == 'yes' && !_canTrust) return;
    widget.owner._finish(widget.entry.token, value);
  }

  // Match the helper's byte limit. Never truncate and submit a prefix.
  void _validateAnswer(String value) {
    if (_retired || !mounted) return;
    if (value.length > 4096 ||
        value.contains(RegExp(r'[\x00\r\n]')) ||
        value.length > 4096 ~/ 3 && utf8.encode(value).length > 4096) {
      _invalid = true;
      _forget();
    } else if (_invalid && value.isNotEmpty) {
      setState(() => _invalid = false);
    }
  }

  void _submit() {
    if (_retired || !mounted || _invalid) return;
    if (_text.value.isComposingRangeValid &&
        !_text.value.composing.isCollapsed) {
      return;
    }
    _finish(_text.text);
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (_retired) return KeyEventResult.handled;
    final key = event.logicalKey;
    final keys = HardwareKeyboard.instance;
    final modified = keys.isControlPressed || keys.isMetaPressed;
    if (modified &&
            const [
              LogicalKeyboardKey.keyC,
              LogicalKeyboardKey.keyX,
              LogicalKeyboardKey.keyZ,
              LogicalKeyboardKey.keyY,
              LogicalKeyboardKey.insert,
            ].contains(key) ||
        keys.isShiftPressed && key == LogicalKeyboardKey.delete) {
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape) {
      _finish(null);
    } else if (key == LogicalKeyboardKey.tab) {
      final nodes = [
        if (!_confirm) _input,
        _cancel,
        if (_confirm) _no,
        _accept
      ];
      final index = nodes.indexWhere((n) => n.hasFocus);
      nodes[(index + (keys.isShiftPressed ? -1 : 1)) % nodes.length]
          .requestFocus();
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space && !_input.hasFocus) {
      if (_cancel.hasFocus) {
        _finish(null);
      } else if (_confirm) {
        _finish(_accept.hasFocus ? 'yes' : 'no');
      } else {
        if (_text.value.isComposingRangeValid &&
            !_text.value.composing.isCollapsed) {
          return KeyEventResult.skipRemainingHandlers;
        }
        _submit();
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.entry.prompt;
    final kind = switch (request.kind) {
      'username' => '用户名',
      'password' => '密码',
      'passphrase' => '密钥口令',
      _ => '确认',
    };
    final target = _displayTarget(request.host);
    final fingerprint = request.fingerprint;
    final hasFingerprint = _validFingerprint(fingerprint);
    final repo = gitDisplayName(request.root);
    final name =
        RegExp(r'[\u200e\u200f\u202a-\u202e\u2066-\u2069]').hasMatch(repo)
            ? '[已隐藏]'
            : repo;
    final theme = Theme.of(context);
    final revision = _revision;
    return Focus(
      focusNode: _boundary,
      onFocusChange: (focused) {
        if (!focused) _forget();
      },
      // Preserve the platform text-input path without sending keystrokes
      // to workbench or editor shortcuts.
      onKeyEvent: (_, __) => KeyEventResult.skipRemainingHandlers,
      child: DefaultTextEditingShortcuts(
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: _key,
          child: TextFieldTapRegion(
            groupId: widget.entry.token,
            child: Material(
              key: const ValueKey('git-askpass-panel'),
              color: theme.colorScheme.surfaceContainerHigh,
              elevation: 8,
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      const Icon(Icons.lock_outline, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(_confirm ? '确认 SSH 主机身份' : 'Git 身份验证',
                              style: theme.textTheme.titleMedium)),
                      if (widget.owner.pendingCount > 1)
                        Text('另有 ${widget.owner.pendingCount - 1} 个请求'),
                    ]),
                    const SizedBox(height: 8),
                    Text(request.terminal
                        ? '仓库 $name · 终端 Git 助手 PID ${request.pid}'
                        : '仓库 $name · Git PID ${request.pid}'),
                    Text('目标 $target', textDirection: TextDirection.ltr),
                    if (_confirm)
                      Text(hasFingerprint ? 'SSH 指纹 $fingerprint' : '未提供可核对的指纹',
                          textDirection: TextDirection.ltr),
                    const SizedBox(height: 10),
                    if (!_confirm)
                      KeyedSubtree(
                        key: ValueKey(revision),
                        child: TextField(
                          key: const ValueKey('git-askpass-input'),
                          controller: _text,
                          focusNode: _input,
                          groupId: widget.entry.token,
                          obscureText: true,
                          enableInteractiveSelection: false,
                          contextMenuBuilder: null,
                          autofillHints: null,
                          autocorrect: false,
                          enableSuggestions: false,
                          enableIMEPersonalizedLearning: false,
                          enableInlinePrediction: false,
                          stylusHandwritingEnabled: false,
                          smartQuotesType: SmartQuotesType.disabled,
                          smartDashesType: SmartDashesType.disabled,
                          keyboardType: TextInputType.visiblePassword,
                          textInputAction: TextInputAction.done,
                          onChanged: _validateAnswer,
                          onEditingComplete: () {
                            if (revision == _revision && _input.hasFocus) {
                              _submit();
                            }
                          },
                          decoration: InputDecoration(
                              labelText: kind,
                              errorText: _invalid
                                  ? '请输入单行凭据，最多 4096 个 UTF-8 字节。'
                                  : null,
                              isDense: true,
                              border: const OutlineInputBorder()),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Text(
                        _confirm
                            ? '请通过可信渠道核对指纹。确认后，SSH 可能会记住此主机密钥。'
                            : request.terminal
                                ? '请确认你刚在此终端发起 Git 操作。切换到编辑器会清空输入。'
                                : '仅发送给此 Git 进程。切换到编辑器会清空输入。',
                        style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                      TextButton(
                        key: const ValueKey('git-askpass-cancel'),
                        focusNode: _cancel,
                        onPressed: () => _finish(null),
                        child: const Text('取消'),
                      ),
                      if (_confirm)
                        TextButton(
                          key: const ValueKey('git-askpass-no'),
                          focusNode: _no,
                          onPressed: () => _finish('no'),
                          child: const Text('拒绝'),
                        ),
                      FilledButton(
                        key: ValueKey(_confirm
                            ? 'git-askpass-yes'
                            : 'git-askpass-submit'),
                        focusNode: _accept,
                        onPressed: !_confirm
                            ? _submit
                            : _canTrust
                                ? () => _finish('yes')
                                : null,
                        child: Text(_confirm ? '确认并继续' : '提交'),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
