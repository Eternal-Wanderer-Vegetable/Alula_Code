import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';
import '../editor/diff_view_model.dart';
import 'git_change_preview.dart';
import 'git_cli.dart';
import 'git_resource.dart';

const gitMultiCommands = {
  GitChangeGroup.workingTree: 'git.viewChanges',
  GitChangeGroup.staged: 'git.viewStagedChanges',
  GitChangeGroup.untracked: 'git.viewUntrackedChanges',
};

typedef GitMultiBuffer = ({String text, bool dirty});
typedef GitMultiBufferReader = GitMultiBuffer? Function(String absolute);

class GitMultiResource {
  GitMultiResource._(
      this.path, this.kind, this.previous, this.entry, this.file);
  final String path, kind;
  final String? previous;
  final GitStatusEntry? entry;
  final GitCommitFile? file;
  String get label => previous == null ? path : '$previous → $path';
}

/// Only the resource manifest and view state survive tab switches. A file
/// belonging to both the index and working tree has two different inputs.
class GitMultiInput {
  GitMultiInput.history(GitCommitChanges changes, int shortLength)
      : this._snapshot(changes,
          '${changes.info.id.substring(0, shortLength.clamp(1, changes.info.id.length))} - ${changes.info.subject}', null);

  factory GitMultiInput.stash(GitStashEntry entry, GitCommitChanges changes) {
    if (entry.id != changes.info.id || entry.root != changes.info.root ||
        entry.parents.first != changes.parent) {
      throw GitError('储藏与差异快照不匹配。');
    }
    return GitMultiInput._snapshot(changes, 'Git Stash ${entry.label}', entry);
  }

  GitMultiInput._snapshot(GitCommitChanges changes, this.title, this.stash)
      : isGitlink = null,
        root = changes.info.root,
        group = null,
        head = changes.info.id,
        files = [
          for (final f in changes.files)
            GitMultiResource._(
                f.path, f.kind, f.kind == 'R' ? f.before?.path : null, null, f)
        ];

  GitMultiInput.scm(this.root, GitChangeGroup source, String? revision,
      List<GitStatusEntry> entries, GitUntrackedMode mode,
      {this.isGitlink})
      : group = source,
        stash = null,
        title = 'Git · ${source.label}',
        head = revision,
        files = [] {
    refresh(revision, entries, mode);
  }

  final String root, title;
  final bool Function(String path)? isGitlink;
  final GitChangeGroup? group;
  String? head;
  final GitStashEntry? stash;
  String get id => group?.name ?? (stash == null ? 'commit-$head' : 'stash-$head');
  List<GitMultiResource> files;
  final folded = <String>{};
  String? selected;
  int revision = 0;
  static const limit = 16384;
  bool limited = false;

  void refresh(
      String? next, List<GitStatusEntry> entries, GitUntrackedMode mode) {
    final source = group;
    if (source == null) return;
    final position = files.indexWhere((r) => r.path == selected);
    final staged = source == GitChangeGroup.staged;
    final updated = <GitMultiResource>[];
    limited = false;
    for (final entry in entries) {
      if (!entry.groups(mode).contains(source)) continue;
      if (updated.length == limit) {
        limited = true;
        break;
      }
      final kind = entry.isUntracked
          ? 'A'
          : staged
              ? entry.x
              : entry.y;
      updated.add(GitMultiResource._(
          entry.path, kind, kind == 'R' ? entry.origPath : null, entry, null));
    }
    updated.sort((a, b) {
      final left = a.path.split('/'), right = b.path.split('/');
      for (var i = 0; i < left.length && i < right.length; i++) {
        if ((i == left.length - 1) != (i == right.length - 1)) {
          return i == left.length - 1 ? 1 : -1;
        }
        final order = left[i].toLowerCase().compareTo(right[i].toLowerCase());
        if (order != 0) return order;
      }
      return a.path.compareTo(b.path);
    });
    head = next;
    revision++;
    files = updated;
    final live = files.map((r) => r.path).toSet();
    folded.removeWhere((name) => !live.contains(name));
    if (!live.contains(selected)) {
      selected = files.isEmpty
          ? null
          : files[position.clamp(0, files.length - 1)].path;
    }
  }
}

typedef GitMultiSnapshot = ({
  String? left,
  String? right,
  String? leftLabel,
  String? rightLabel,
  bool dirty,
  bool editable,
  DiffViewModelResult diff
});

DiffViewModelResult _project(GitCommitSnapshot pair) =>
    computeDiffViewModel(pair.left ?? '', pair.right ?? '');

/// One cancellable reader per visible resource. No shared mutable index or
/// graph reader can be invalidated by an unrelated row scrolling off screen.
class GitMultiReader {
  GitMultiReader(GitCli git) {
    _owner = git.runner == null ? AlulaGitRunner(AlulaCore.load()) : null;
    _git = GitCli(
        root: git.root,
        runner: git.runner,
        commands: _owner,
        resolveInstallation: git.resolveInstallation,
        output: git.output);
  }
  late final AlulaGitRunner? _owner;
  late final GitCli _git;
  bool _closed = false;
  void close() {
    if (_closed) return;
    _closed = true;
    _owner?.close();
  }

  Future<GitMultiSnapshot> read(GitMultiInput input, GitMultiResource item,
      GitMultiBufferReader buffer) async {
    final revision = input.revision;
    void check() {
      if (_closed || input.root != _git.root || input.revision != revision) {
        throw GitError('比较输入已失效。');
      }
    }

    check();
    String? left, right, leftLabel, rightLabel;
    var dirty = false, editable = false;
    final file = item.file;
    if (file != null) {
      if (input.group != null || file.binary || file.submodule) {
        throw GitError('二进制或子模块，无法显示文本差异。');
      }
      Future<String?> side(GitFileVersion? version) async {
        if (version == null) return null;
        final bytes = await _git.readFileVersion(version, maxBytes: 1000000);
        check();
        if (bytes.contains(0)) throw GitError('二进制文件，无法显示文本差异。');
        return utf8.decode(bytes);
      }

      left = await side(file.before);
      right = await side(file.after);
      leftLabel = file.before?.commit;
      rightLabel = file.after?.commit;
    } else {
      final preview = await GitChangePreview.open(_git, item.entry!,
          head: input.head,
          gitlink: input.isGitlink?.call(item.path) ?? false,
          staged: input.group == GitChangeGroup.staged,
          similarityThreshold: 50,
          includePatch: false);
      check();
      if (preview.binary) throw GitError('二进制文件，无法显示文本差异。');
      if (item.kind == 'D' && !preview.source.gitlink) {
        left = preview.right.text;
        leftLabel = preview.right.label;
      } else {
        left = preview.left?.text;
        leftLabel = preview.left?.label;
        right = preview.right.text;
        rightLabel = preview.right.label;
        editable =
            !preview.right.readOnly && input.group != GitChangeGroup.staged;
        if (editable) {
          final current = buffer(p.normalize(p.join(input.root, item.path)));
          if (current != null) {
            dirty = current.dirty;
            right = current.text;
            if (dirty) rightLabel = '工作区（未保存）';
          }
        }
      }
    }
    check();
    final pair = (left: left, right: right);
    final diff = (left?.length ?? 0) + (right?.length ?? 0) > 32768
        ? await compute(_project, pair)
        : _project(pair);
    check();
    if (diff.fallbackReason != null) throw GitError('文件超过逐行预览上限。');
    return (
      left: left,
      right: right,
      leftLabel: leftLabel,
      rightLabel: rightLabel,
      dirty: dirty,
      editable: editable,
      diff: diff
    );
  }
}
