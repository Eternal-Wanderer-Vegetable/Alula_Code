import 'dart:io';
import 'dart:isolate';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';
import 'git_changes_list.dart';
import 'git_cli.dart';
import 'git_index_batch.dart';
import 'git_status_store.dart';

enum GitDiscardChoice { tracked, all }

bool get gitTrashAvailable =>
    Platform.isWindows ||
    Platform.isMacOS ||
    Platform.isLinux && !Platform.environment.containsKey('SNAP');

typedef GitDiscardResult = ({
  List<GitFileTarget> attempted,
  List<GitBatchFailure> failures
});

/// The caller checked a literal ls-files receipt and owns the repository.
/// Check parent directories again in the worker. No recursive disk deletes.
Future<void> _removeUntracked(String root, String name, bool trash) =>
    Isolate.run(() {
      // Windows Shell parsing requires native separators even for Git paths.
      final path = p.normalize(p.join(root, name));
      if (!p.isWithin(root, path)) throw GitError('文件不在当前仓库内。');
      var dir = p.dirname(path);
      while (!p.equals(dir, root)) {
        if (!p.isWithin(root, dir) ||
            FileSystemEntity.typeSync(dir, followLinks: false) !=
                FileSystemEntityType.directory ||
            FileSystemEntity.typeSync(p.join(dir, '.git'),
                    followLinks: false) !=
                FileSystemEntityType.notFound) {
          throw GitError('路径包含链接或嵌套仓库。');
        }
        dir = p.dirname(dir);
      }
      final type = FileSystemEntity.typeSync(path, followLinks: false);
      if (type != FileSystemEntityType.file &&
          type != FileSystemEntityType.link) {
        throw GitError('目标已变化，请重新核对。');
      }
      if (trash) {
        AlulaCore.load()
            .workspace
            .deleteEntry(root, path, trash: true, undoBudget: 0);
      } else if (type == FileSystemEntityType.link) {
        Link(path).deleteSync();
      } else {
        File(path).deleteSync();
      }
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw GitError('路径仍然存在，请刷新后检查。');
      }
    });

/// Each receipt belongs to one prompt. A failed recycle is never consent
/// for permanent deletion, and successful items must not be retried.
Future<GitDiscardResult?> discardGitFiles({
  required GitCli git,
  required List<GitFileTarget> targets,
  required GitStatusSnapshot before,
  required GitStatusSnapshot live,
  required bool Function() current,
  required bool Function(String) dirty,
  required bool trash,
  required Future<GitDiscardChoice?> Function(Widget) confirm,
  Future<GitlinkUpdatePlan?> Function(String)? inspectGitlink,
  Future<void> Function(GitlinkUpdatePlan)? updateGitlink,
  Future<void> Function(String, String, bool) remove = _removeUntracked,
}) async {
  if (git.root != live.root ||
      before.root != live.root ||
      before.branch != live.branch ||
      before.head != live.head) {
    throw GitError('仓库或分支已变化，请核对后重新操作。');
  }
  final rows = {
    for (final e in live.entries)
      if (e.hasUnstagedChanges || e.isUntracked) (e.path, e.isUntracked): e
  };
  final receipts = <GitFileTarget, String>{};
  final modules = <GitFileTarget, GitlinkUpdatePlan>{};
  final failures = <GitBatchFailure>[];
  for (final target in targets) {
    if (!current()) return null;
    final e = target.entry;
    final check = rows[(e.path, e.isUntracked)];
    try {
      if (check == null ||
          check.x != e.x ||
          check.y != e.y ||
          check.origPath != e.origPath ||
          !e.isUntracked && !const {'M', 'D', 'T'}.contains(e.y)) {
        throw GitError('无法确认工作区更改，请刷新后单独核对。');
      }
      final module = e.isUntracked ? null : await inspectGitlink?.call(e.path);
      if (module != null) {
        if (module.path != e.path || updateGitlink == null) {
          throw GitError('无法确认子模块的更新目标。');
        }
        modules[target] = module;
        continue;
      }
      receipts[target] = e.isUntracked
          ? await git.inspectUntracked(e.path)
          : await git.inspectDiscard(e.path, deleted: e.y == 'D');
    } catch (error) {
      failures.add((target: target, error: error));
    }
  }
  if (!current()) return null;
  if (receipts.isEmpty && modules.isEmpty) {
    return (attempted: targets, failures: failures);
  }
  final files = [...receipts.keys, ...modules.keys];
  final unsaved = {
    for (final t in files)
      if (dirty(t.entry.path)) t.entry.path
  };
  final choice = await confirm(GitDiscardDialog(
      files: files,
      unsaved: unsaved,
      skipped: failures.length,
      trash: trash,
      modules: {for (final m in modules.values) m.path: m}));
  if (choice == null || !current()) return null;
  final attempted = choice == GitDiscardChoice.tracked
      ? targets.where((t) => !t.entry.isUntracked).toList()
      : targets;
  failures.removeWhere(
      (f) => choice == GitDiscardChoice.tracked && f.target.entry.isUntracked);
  final recycleFailures = <GitFileTarget>[];
  var recycled = false;
  Future<void> clean(GitFileTarget t, bool recycle) async {
    final path = t.entry.path;
    try {
      await git.inspectUntracked(path, expected: receipts[t]!);
      if (!current()) return;
      try {
        await remove(git.root, path, recycle);
        if (recycle) recycled = true;
      } on GitError {
        rethrow;
      } catch (_) {
        if (recycle) {
          recycleFailures.add(t);
        } else {
          failures.add((target: t, error: GitError('无法删除，请检查占用和权限后再试。')));
        }
      }
    } catch (_) {
      failures.add((target: t, error: GitError('文件内容、忽略规则或跟踪状态已变化，请重新核对。')));
    }
  }

  for (final t in attempted) {
    if (!current()) return null;
    if (!receipts.containsKey(t)) continue;
    if (t.entry.isUntracked) {
      // As in the Git provider, probe trash support with the first file.
      if (trash && !recycled && recycleFailures.isNotEmpty) {
        recycleFailures.add(t);
      } else {
        await clean(t, trash);
      }
      continue;
    }
    try {
      await git.discardTracked(t.entry.path, receipts[t]!, current);
    } on GitRunFailure catch (e) {
      failures.add((
        target: t,
        error: GitError(e.status == 'writeChanged'
            ? '磁盘或索引已变化，或目标为只读。请重新核对。'
            : '无法替换文件，请检查占用、权限及磁盘状态。')
      ));
    } catch (error) {
      failures.add((target: t, error: error));
    }
  }
  if (recycleFailures.isNotEmpty && current()) {
    final fallback = await confirm(GitDiscardDialog(
        files: recycleFailures,
        unsaved: unsaved,
        skipped: 0,
        trash: false,
        retry: true));
    if (!current()) return null;
    for (final t in recycleFailures) {
      if (!current()) return null;
      if (fallback == GitDiscardChoice.all) {
        await clean(t, false);
      } else {
        failures
            .add((target: t, error: GitError('未永久删除。请检查剩余文件和回收站，解除占用后再试。')));
      }
    }
  }
  // Only the previously confirmed gitlinks can reach the update path.
  // A failure here must never fall back to ordinary file discard or removal.
  for (final entry in modules.entries) {
    if (!current()) return null;
    try {
      await updateGitlink!(entry.value);
    } catch (error) {
      failures.add((target: entry.key, error: error));
    }
  }
  return (attempted: attempted, failures: failures);
}

class GitDiscardDialog extends StatelessWidget {
  const GitDiscardDialog(
      {super.key,
      required this.files,
      required this.unsaved,
      required this.skipped,
      required this.trash,
      this.modules = const {},
      this.retry = false});
  final Map<String, GitlinkUpdatePlan> modules;
  final List<GitFileTarget> files;
  final Set<String> unsaved;
  final int skipped;
  final bool trash;
  final bool retry;

  @override
  Widget build(BuildContext context) {
    final count = files.length;
    final untracked = files.where((t) => t.entry.isUntracked).length;
    final tracked = count - untracked;
    final mixed = tracked > 0 && untracked > 0;
    final onlyModules = modules.length == count && count != 0;
    final restore = modules.isEmpty && files.every((t) => t.entry.y == 'D');
    final subject =
        count == 1 ? '“${files.single.entry.path}”' : '全部 $count 个文件';
    final bin = Platform.isMacOS ? '废纸篓' : '回收站';
    final message = onlyModules
        ? '将子模块切换到父仓索引记录的提交吗？'
        : retry
            ? '无法移到$bin，改为永久删除吗？'
            : mixed
                ? '放弃 $tracked 个已跟踪文件的更改并删除 $untracked 个未跟踪文件？'
                : untracked > 0
                    ? '确定要删除$subject吗？'
                    : restore
                        ? '确定要还原$subject吗？'
                        : '确定要放弃$subject的更改吗？';
    final action = restore ? '还原' : '放弃';
    final delete = trash ? '移到$bin' : '永久删除';
    return AlertDialog(
        key: ValueKey(retry ? 'git-recycle-failed' : 'git-discard-dialog'),
        title: Text(message),
        content: SizedBox(
            width: 480,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (modules.isNotEmpty)
                    const Text('子模块将以分离 HEAD 检出已有提交。不会拉取或覆盖本地修改。'),
                  if (tracked > modules.length) ...[
                    Text(restore
                        ? '将从暂存区恢复已删除的文件。'
                        : '此操作无法撤销。磁盘上的工作区更改将被暂存区内容替换。'),
                    const Text('保留已暂存的更改和编辑器中未保存的内容。'),
                  ],
                  if (untracked > 0)
                    Text(trash
                        ? '未跟踪文件可从$bin恢复。只处理列出的文件和链接。'
                        : '列出的未跟踪文件或链接将永久删除，无法撤销。'),
                  if (skipped > 0) Text('另有 $skipped 项无法确认，将跳过并列出原因。'),
                  const SizedBox(height: 8),
                  Flexible(
                      child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: count,
                          itemBuilder: (_, i) {
                            final e = files[i].entry;
                            final module = modules[e.path];
                            if (module != null) {
                              return SelectableText(
                                  '${e.path}\n当前    ${module.current}\n目标    ${module.target}',
                                  key:
                                      ValueKey('git-discard-module-${e.path}'));
                            }
                            final verb = e.isUntracked
                                ? delete
                                : e.y == 'D'
                                    ? '还原'
                                    : '放弃';
                            return Text(
                                '$verb  ${e.path}${unsaved.contains(e.path) ? "（有未保存的编辑）" : ""}');
                          })),
                ])),
        actions: [
          TextButton(
              key: const ValueKey('git-discard-cancel'),
              onPressed: () => Navigator.pop(context),
              child: const Text('取消')),
          if (mixed)
            TextButton(
                key: const ValueKey('git-discard-tracked'),
                onPressed: () =>
                    Navigator.pop(context, GitDiscardChoice.tracked),
                child: Text('仅放弃 $tracked 个已跟踪文件的更改')),
          FilledButton(
              key: const ValueKey('git-discard-confirm'),
              onPressed: () => Navigator.pop(context, GitDiscardChoice.all),
              child: Text(onlyModules
                  ? '切换子模块提交'
                  : mixed
                      ? '全部处理（$count）'
                      : untracked > 0
                          ? delete
                          : count == 1
                              ? '$action文件'
                              : '$action全部 $count 个文件'))
        ]);
  }
}
