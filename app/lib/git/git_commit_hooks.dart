import 'package:material_ui/material_ui.dart';

import 'git_output.dart';

/// Only commands with an explicit user choice can request --no-verify.
enum GitNoVerifyCommit {
  normal('git.commitNoVerify', '提交（跳过验证）'),
  staged('git.commitStagedNoVerify', '提交暂存的更改（跳过验证）', stagedOnly: true),
  allChanges('git.commitAllNoVerify', '提交全部更改（跳过验证）', all: true),
  signed('git.commitSignedNoVerify', '提交并添加尾注（跳过验证）', signOff: true),
  stagedSigned('git.commitStagedSignedNoVerify', '提交暂存的更改并添加尾注（跳过验证）',
      stagedOnly: true, signOff: true),
  allSigned('git.commitAllSignedNoVerify', '提交全部更改并添加尾注（跳过验证）',
      all: true, signOff: true);

  const GitNoVerifyCommit(this.id, this.title,
      {this.stagedOnly = false, this.all = false, this.signOff = false});

  final String id;
  final String title;
  final bool stagedOnly;
  final bool all;
  final bool signOff;
}

// LSP uses 1 for errors and 4 for hints. A source exclusion overrides '*'.
bool blocksGitCommit(Map<String, Object?> diagnostic, Object? sources) {
  final source = diagnostic['source'];
  if (source is! String || source.isEmpty) return false;
  final rules = sources is Map ? sources : const {'*': 'error'};
  if (rules[source] == 'none') return false;
  final level = diagnostic['severity'];
  if (level is! int || level < 1 || level > 4) return false;
  bool matches(Object? value) => switch (value) {
        'error' => level == 1,
        'warning' => level <= 2,
        'information' => level <= 3,
        'hint' => true,
        _ => false,
      };
  return matches(rules[source]) || matches(rules['*']);
}

enum GitHookChoice { proceed, remember, problems }

class GitHookDialog extends StatelessWidget {
  const GitHookDialog({super.key, this.problems});

  // Null identifies the explicit no-verify prompt. Diagnostics are checked
  // independently even after the user chooses not to ask again.
  final Set<String>? problems;

  @override
  Widget build(BuildContext context) {
    final files = problems;
    final prefix = files == null ? 'git-no-verify' : 'git-diagnostics';
    Widget action(String id, String title, [GitHookChoice? choice]) =>
        TextButton(
            key: ValueKey('$prefix-$id'),
            onPressed: () => Navigator.pop(context, choice),
            child: Text(title));
    return AlertDialog(
      title: Text(files == null ? '跳过 Git 提交验证？' : '存在未解决的诊断'),
      content: Text(files == null
          ? '本次提交将跳过 pre-commit 和 commit-msg 钩子。仍会检查已启用的编辑器诊断。'
          : files.length == 1
              ? '“${gitDisplayName(files.first)}”存在未解决的诊断。是否继续提交？'
              : '${files.length} 个文件存在未解决的诊断。是否继续提交？'),
      actions: [
        action('cancel', '取消'),
        if (files == null)
          action('remember', '确定，以后不再询问', GitHookChoice.remember)
        else
          action('problems', '查看问题', GitHookChoice.problems),
        action('proceed', files == null ? '确定' : '仍然提交', GitHookChoice.proceed),
      ],
    );
  }
}
