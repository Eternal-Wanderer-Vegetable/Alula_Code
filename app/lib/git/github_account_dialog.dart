import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'github_auth.dart';

class GitHubAccountDialog extends StatefulWidget {
  const GitHubAccountDialog(
      {super.key,
      required this.provider,
      required this.purpose,
      this.manual = false});

  final GitHubAccountProvider provider;
  final String purpose;
  final bool manual;

  static Future<String?> pick(
      BuildContext context, GitHubAccountProvider provider, String purpose,
      {Future<void>? closed, bool manual = false}) {
    final route = DialogRoute<String>(
      context: context,
      builder: (_) => GitHubAccountDialog(
          provider: provider, purpose: purpose, manual: manual),
    );
    void dismiss() {
      if (route.isActive) route.navigator?.removeRoute(route);
    }

    unawaited(closed?.then<void>((_) => dismiss(), onError: (_) => dismiss()));
    return Navigator.of(context, rootNavigator: true).push(route);
  }

  @override
  State<GitHubAccountDialog> createState() => _GitHubAccountDialogState();
}

class _GitHubAccountDialogState extends State<GitHubAccountDialog> {
  List<String>? _accounts;
  GitHubAuthFailure? _failure;
  bool _busy = false;

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final users = await widget.provider.accounts();
      if (mounted) {
        setState(() {
          if (users.isEmpty) {
            _failure = GitHubAuthFailure.signedOut;
          } else {
            _accounts = users;
          }
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _failure =
            error is GitHubAuthFailure ? error : GitHubAuthFailure.unavailable);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('选择 GitHub 账户'),
        content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.purpose),
                  const SizedBox(height: 10),
                  if (_failure case final error?) ...[
                    Text(error.message),
                    const SelectableText('gh auth login --hostname github.com'),
                  ],
                  if (_busy)
                    const LinearProgressIndicator()
                  else if (_accounts case final users?)
                    for (final login in users)
                      ListTile(
                          title: Text('@$login'),
                          onTap: () => Navigator.pop(context, login))
                  else
                    FilledButton(
                        onPressed: _load,
                        child:
                            Text(_failure == null ? '读取 GitHub CLI 账户' : '重试')),
                ],
              ),
            )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          if (widget.manual)
            TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('手动输入')),
        ],
      );
}
