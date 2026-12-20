import 'package:material_ui/material_ui.dart';

import 'git_cli.dart';

enum GitChangeGroup {
  merge('合并更改', 'm', 'merge'),
  staged('暂存的更改', 's', 'true'),
  workingTree('更改', 'w', 'false'),
  untracked('未跟踪的更改', 'u', 'untracked');

  const GitChangeGroup(this.label, this.rowKey, this.headerKey);
  final String label;
  final String rowKey;
  final String headerKey;
}

enum GitUntrackedMode {
  mixed,
  separate,
  hidden;

  static GitUntrackedMode fromSetting(Object? value) => switch (value) {
        'separate' => separate,
        'hidden' => hidden,
        _ => mixed,
      };
}

/// One porcelain record can contribute two independent resources. Conflict
/// codes describe stages of one unresolved path, never an index/worktree pair.
extension GitResourceStatus on GitStatusEntry {
  Iterable<GitChangeGroup> groups(GitUntrackedMode mode) sync* {
    if (isConflict) {
      yield GitChangeGroup.merge;
    } else if (isUntracked || isIgnored) {
      if (mode == GitUntrackedMode.mixed) yield GitChangeGroup.workingTree;
      if (mode == GitUntrackedMode.separate) yield GitChangeGroup.untracked;
    } else {
      if (hasStagedChanges) yield GitChangeGroup.staged;
      if (hasUnstagedChanges) yield GitChangeGroup.workingTree;
    }
  }

  GitMark mark({required bool staged}) {
    if (isConflict) {
      final reason = switch (code) {
        'DD' => '双方删除',
        'AU' => '由我方添加',
        'UD' => '由对方删除',
        'UA' => '由对方添加',
        'DU' => '由我方删除',
        'AA' => '双方添加',
        _ => '双方修改',
      };
      return GitMark('!', '冲突 · $reason', const Color(0xFFE4676B),
          deleted: const {'DD', 'UD', 'DU'}.contains(code));
    }
    if (isUntracked) return const GitMark('U', '未跟踪', Color(0xFF73C991));
    if (isIgnored) return const GitMark('I', '已忽略', Color(0xFF8C8C8C));
    final letter = staged ? x : y;
    return switch (letter) {
      'A' => GitMark('A', staged ? '索引中新增' : '意向添加', const Color(0xFF81B88B)),
      'D' => GitMark('D', staged ? '索引中删除' : '已删除', const Color(0xFFC74E39),
          deleted: true),
      'R' => GitMark('R', staged ? '索引中重命名' : '意向重命名', const Color(0xFF73C991)),
      'C' => const GitMark('C', '已复制', Color(0xFF73C991)),
      'T' => const GitMark('T', '类型已更改', Color(0xFFE2C08D)),
      _ => GitMark(letter, staged ? '索引中修改' : '已修改', const Color(0xFFE2C08D)),
    };
  }
}

class GitMark {
  const GitMark(this.letter, this.label, this.color, {this.deleted = false});

  final String letter;
  final String label;
  final Color color;
  final bool deleted;
}
