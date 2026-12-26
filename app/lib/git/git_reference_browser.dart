import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../workbench/quick_input.dart';
import 'git_branch_actions.dart';
import 'git_cli.dart';
import 'git_commit_dialog.dart';
import 'git_status_store.dart';

const gitReferenceCommands = {
  'git.repositories.compareRef': '与引用比较…',
  'git.repositories.copyCommitHash': '复制提交哈希',
  'git.repositories.copyBranchName': '复制分支名称',
  'git.repositories.copyTagName': '复制标签名称',
};

typedef GitRefSettings = ({
  int shortLength,
  bool details,
  bool alphabetical,
  Object? checkoutType,
  num similarity
});

final class GitMergeTarget {
  const GitMergeTarget(this.catalog, this.item);

  final GitReferenceCatalog catalog;
  final GitRefChoice item;
}

final class GitRebaseTarget {
  const GitRebaseTarget(this.catalog, this.item);

  final GitReferenceCatalog catalog;
  final GitRefChoice item;
}

Future<GitRefChoice?> pickGitReference(
    BuildContext context, GitReferenceCatalog catalog, GitRefSettings settings,
    {bool compare = false,
    bool merge = false,
    bool rebase = false,
    bool detached = false,
    VoidCallback? onHead,
    bool worktree = false,
    GitBranchProtection? protection}) async {
  final kinds = rebase
      ? const [GitRefKind.local, GitRefKind.remote]
      : merge || compare || onHead != null
          ? GitRefKind.values
          : GitRefKind.checkout(settings.checkoutType, detached: detached);
  final upstream = merge || rebase
      ? catalog.rows.where(catalog.isCurrent).firstOrNull?.ref.upstream
      : null;
  final items = <QuickItem>[];
  GitRefChoice? choice;
  QuickItem reference(GitRefChoice item, {bool pinned = false}) {
    final kind = item.kind;
    final summary = item.summary;
    return QuickItem(
        label: item.name,
        arguments: item.ref.id,
        description: pinned
            ? '(上游)'
            : '${catalog.isCurrent(item) ? '✓ ' : ''}${kind.label} · ${item.short(settings.shortLength)}'
                '${kind == GitRefKind.local && protection?.matches(item.name) == true ? ' · 受保护' : ''}',
        detail: !settings.details || summary == null
            ? null
            : '${summary.author} · ${summary.subject}',
        onRun: () async {
          choice = item;
        });
  }

  if (rebase && upstream != null) {
    final tracked = catalog.rows
        .where((item) =>
            item.kind == GitRefKind.remote && item.ref.id == upstream)
        .firstOrNull;
    if (tracked != null) items.add(reference(tracked, pinned: true));
  }
  if (!merge && !rebase && onHead != null && catalog.head != null) {
    items.add(QuickItem(
        label: worktree ? '创建新分支…' : 'HEAD',
        description: catalog.branch ?? catalog.head,
        onRun: () async => onHead()));
  }
  for (final kind in kinds) {
    final rows = catalog.group(kind, alphabetical: settings.alphabetical);
    if (merge || rebase) {
      // RefItemsProcessor filters short names across all displayed groups.
      rows.removeWhere((item) =>
          item.name == 'origin/HEAD' ||
          item.name == catalog.branch ||
          upstream == 'refs/remotes/${item.name}');
    }
    if (rows.isEmpty) continue;
    items.add(QuickItem(label: kind.label, kind: QuickItemKind.separator));
    items.addAll(rows.map(reference));
  }
  String hint() {
    if (rebase) return '选择变基目标分支';
    if (merge) return '选择要合并的分支或标签';
    if (worktree) return '选择用于创建工作树的分支或标签';
    if (onHead != null) return '选择创建分支的起点';
    if (compare) return '选择要比较的引用';
    return detached ? '选择游离检出的引用' : '选择要检出的分支或标签';
  }

  await QuickInput.show(context,
      items: items, emptyMessage: '没有可选的引用', hint: hint());
  return choice;
}

/// A modal can outlive the SCM pane that opened it. Retire both dialogs
/// when that pane loses its repository or receives a new status snapshot.
class GitReferenceHost extends StatefulWidget {
  const GitReferenceHost(
      {super.key,
      required this.repository,
      required this.snapshot,
      required this.settings,
      required this.dispatch,
      this.protection,
      required this.child});
  final GitCli repository;
  final Object? snapshot;
  final GitRefSettings settings;
  final void Function(String, Object) dispatch;
  final GitBranchProtection? protection;
  final Widget child;
  @override
  State<GitReferenceHost> createState() => GitReferenceHostState();
}

class GitReferenceHostState extends State<GitReferenceHost> {
  final _browser = GlobalKey<_GitReferenceBrowserState>();
  Completer<void>? _retired;

  @override
  void didUpdateWidget(GitReferenceHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.repository != oldWidget.repository ||
        widget.snapshot != oldWidget.snapshot) {
      _retire();
    }
  }

  void _retire() {
    final token = _retired;
    if (token != null && !token.isCompleted) token.complete();
  }

  @override
  void dispose() {
    _retire();
    super.dispose();
  }

  Future<void> browse(String root) async {
    if (widget.repository.root != root || _retired != null) return;
    final token = _retired = Completer<void>();
    final repository = widget.repository;
    final settings = widget.settings;
    final dispatch = widget.dispatch;
    // Both merge and rebase require the same idle, conflict-free snapshot.
    final canMerge = switch (widget.snapshot) {
      (GitStatusSnapshot status, _, false) =>
        status.root == root &&
            status.tracking.operation == null &&
            !status.tracking.rebasePending &&
            !status.conflicts,
      _ => false,
    };
    try {
      final start = await showDialog<Object>(
          context: context,
          builder: (_) => _GitReferenceBrowser(
              key: _browser,
              repository: repository,
              settings: settings,
              dispatch: dispatch,
              canMerge: canMerge,
              protection: widget.protection,
              retired: token));
      if (!mounted || token.isCompleted) return;
      if (start is GitMergeTarget && canMerge) {
        dispatch('git.repositories.merge', start);
      } else if (start is GitRebaseTarget && canMerge) {
        dispatch('git.repositories.rebase', start);
      } else if (start is GitCheckout) {
        dispatch(
            start.branch == null
                ? 'git.repositories.checkoutDetached'
                : 'git.repositories.checkout',
            start);
      } else if (start is GitTagSelection) {
        dispatch(
            start.item == null
                ? 'git.repositories.createTag'
                : 'git.repositories.deleteTag',
            start);
      } else if (start is GitBranchTarget) {
        dispatch(
            start.catalog.isCurrent(start.item)
                ? 'git.renameBranch'
                : 'git.repositories.deleteBranch',
            start);
      } else if (start is GitBranchStart) {
        dispatch(
            start.source == null
                ? 'git.repositories.createBranch'
                : 'git.repositories.createFrom',
            start);
      }
    } finally {
      _retire();
      _retired = null;
    }
  }

  Future<void> execute(String command, Object? choice) async {
    if (choice is GitRefChoice && _retired?.isCompleted == false) {
      await _browser.currentState?.execute(command, choice);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _GitReferenceBrowser extends StatefulWidget {
  const _GitReferenceBrowser(
      {super.key,
      required this.repository,
      required this.settings,
      required this.dispatch,
      required this.canMerge,
      required this.protection,
      required this.retired});
  final GitCli repository;
  final GitRefSettings settings;
  final void Function(String, GitRefChoice) dispatch;
  final bool canMerge;
  final GitBranchProtection? protection;
  final Completer<void> retired;
  @override
  State<_GitReferenceBrowser> createState() => _GitReferenceBrowserState();
}

class _GitReferenceBrowserState extends State<_GitReferenceBrowser> {
  late final _owner = GitCommitDetails(widget.repository);
  GitReferenceCatalog? _catalog;
  Completer<void>? _comparison;
  GitRefChoice? _selected;
  String? _error;
  bool _busy = false;
  bool get _live => mounted && !widget.retired.isCompleted && !_owner.closed;

  @override
  void initState() {
    super.initState();
    widget.retired.future.then((_) {
      if (!mounted) return;
      _comparison?.complete();
      _comparison = null;
      _owner.close();
      setState(() {
        _selected = null;
        _catalog = null;
        _error = '仓库已变化，请重新打开引用列表。';
      });
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _comparison?.complete();
    _comparison = null;
    if (!_owner.closed) _owner.close();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final catalog = await _owner.referenceCatalog();
      if (!_live) return;
      setState(() => _catalog = catalog);
    } catch (error) {
      if (_live) setState(() => _error = error.toString());
    }
  }

  Future<void> _pick() async {
    final catalog = _catalog;
    if (!_live || _busy || catalog == null) return;
    setState(() {
      _busy = true;
      _selected = null;
      _error = null;
    });
    try {
      final choice = await pickGitReference(context, catalog, widget.settings,
          protection: widget.protection);
      if (!_live || choice == null) return;
      await _owner.validateReferences(catalog, [choice]);
      if (_live) setState(() => _selected = choice);
    } catch (error) {
      if (_live) setState(() => _error = error.toString());
    } finally {
      if (_live) setState(() => _busy = false);
    }
  }

  void _checkout(
      GitReferenceCatalog catalog, GitRefChoice item, bool detached) {
    if (!_live) return;
    try {
      Navigator.pop(
          context, GitCheckout.reference(catalog, item, detached: detached));
    } on GitError catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> execute(String command, GitRefChoice item) async {
    final catalog = _catalog;
    if (!_live || _busy || catalog == null || !catalog.rows.contains(item)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _selected = null;
    });
    try {
      if (command == 'git.repositories.compareRef') {
        final source = await pickGitReference(context, catalog, widget.settings,
            compare: true);
        if (!_live || source == null) return;
        await _owner.validateReferences(catalog, [source, item]);
        if (!_live || !mounted) return;
        final reader = GitCommitDetails(widget.repository);
        final token = _comparison = Completer<void>();
        try {
          await showDialog<void>(
              context: context,
              builder: (_) => GitCommitDialog(
                  id: item.ref.tip,
                  details: reader,
                  retired: token.future,
                  action: GitCompareAction.ref,
                  ref: source.ref.id,
                  expected: source.ref.tip,
                  expectedTarget: item.ref,
                  shortLength: widget.settings.shortLength,
                  similarity: widget.settings.similarity));
        } finally {
          _comparison = null;
          if (!reader.closed) reader.close();
        }
      } else {
        final copyHash = command == 'git.repositories.copyCommitHash';
        if (!copyHash && command != _nameAction(item)) return;
        await _owner.validateReferences(catalog, [item]);
        if (!_live) return;
        await Clipboard.setData(
            ClipboardData(text: copyHash ? item.ref.tip : item.name));
      }
    } catch (error) {
      if (_live) setState(() => _error = error.toString());
    } finally {
      if (_live) setState(() => _busy = false);
    }
  }

  String _nameAction(GitRefChoice item) => item.kind == GitRefKind.tags
      ? 'git.repositories.copyTagName'
      : 'git.repositories.copyBranchName';

  Widget _row(GitReferenceCatalog catalog, GitRefChoice item) {
    final current = catalog.isCurrent(item);
    final detail = item.summary;
    final nameAction = _nameAction(item);
    return ListTile(
      dense: true,
      key: ValueKey(('git-ref', item.ref.id)),
      selected: _selected == item,
      enabled: !_busy,
      leading: Icon(
          current
              ? Icons.check
              : item.kind == GitRefKind.tags
                  ? Icons.label_outline
                  : item.kind == GitRefKind.remote
                      ? Icons.cloud_outlined
                      : Icons.call_split,
          size: 17),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
          [
            if (current) '当前分支',
            if (item.kind == GitRefKind.local &&
                widget.protection?.matches(item.name) == true)
              '受保护',
            item.short(widget.settings.shortLength),
            if (detail != null) detail.subject
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis),
      onTap: () async {
        if (!_live || _busy) return;
        setState(() {
          _busy = true;
          _selected = null;
          _error = null;
        });
        try {
          await _owner.validateReferences(catalog, [item]);
          if (_live) setState(() => _selected = item);
        } catch (error) {
          if (_live) setState(() => _error = error.toString());
        } finally {
          if (_live) setState(() => _busy = false);
        }
      },
      trailing: PopupMenuButton<String>(
          enabled: !_busy,
          key: ValueKey(('git-ref-menu', item.ref.id)),
          tooltip: '引用操作',
          onSelected: (id) {
            if (!_live || !mounted) return;
            if (id == 'checkout' || id == 'detach') {
              _checkout(catalog, item, id == 'detach');
            } else if (id == 'git.repositories.merge' ||
                id == 'git.repositories.rebase') {
              if (widget.canMerge && item.kind == GitRefKind.local) {
                Navigator.pop(
                    context,
                    id == 'git.repositories.merge'
                        ? GitMergeTarget(catalog, item)
                        : GitRebaseTarget(catalog, item));
              }
            } else if (id == 'deleteTag') {
              Navigator.pop(context, GitTagSelection(catalog, item));
            } else if (id == 'manage') {
              Navigator.pop<GitBranchTarget>(
                  context, (catalog: catalog, item: item));
            } else if (id == 'git.repositories.createFrom') {
              Navigator.pop<GitBranchStart>(
                  context, (catalog: catalog, source: item));
            } else {
              widget.dispatch(id, item);
            }
          },
          itemBuilder: (_) => [
                if (item.kind != GitRefKind.tags)
                  const PopupMenuItem(value: 'checkout', child: Text('检出分支')),
                const PopupMenuItem(value: 'detach', child: Text('游离检出')),
                if (item.kind == GitRefKind.local) ...[
                  PopupMenuItem(
                      value: 'git.repositories.merge',
                      enabled: widget.canMerge,
                      child: const Text('合并分支')),
                  PopupMenuItem(
                      value: 'git.repositories.rebase',
                      enabled: widget.canMerge,
                      child: const Text('变基到此分支')),
                ],
                const PopupMenuItem(
                    value: 'git.repositories.createFrom',
                    child: Text('从此引用创建分支…')),
                if (item.kind == GitRefKind.tags)
                  const PopupMenuItem(value: 'deleteTag', child: Text('删除标签…')),
                if (item.kind == GitRefKind.local)
                  PopupMenuItem(
                      value: 'manage',
                      child: Text(current ? '重命名分支…' : '删除分支…')),
                for (final id in [
                  'git.repositories.compareRef',
                  nameAction,
                  'git.repositories.copyCommitHash'
                ])
                  PopupMenuItem(
                      value: id, child: Text(gitReferenceCommands[id]!)),
              ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final rows = <Object>[];
    if (catalog != null) {
      for (final kind in GitRefKind.values) {
        final group = catalog.group(kind, folders: true);
        if (group.isNotEmpty) rows.addAll([kind, ...group]);
      }
    }
    final selected = _selected;
    return AlertDialog(
      key: const ValueKey('git-reference-browser'),
      title: Text('分支和标签 · ${widget.repository.root}',
          maxLines: 1, overflow: TextOverflow.ellipsis),
      content: SizedBox(
          width: 600,
          height: 470,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (catalog != null)
              Text(catalog.branch ?? '游离 HEAD · ${catalog.head ?? ''}',
                  key: const ValueKey('git-ref-head'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            if (_error != null)
              Text(_error!, key: const ValueKey('git-ref-error')),
            if (_busy || catalog == null && _error == null)
              const LinearProgressIndicator(),
            if (catalog != null && rows.isEmpty) const Text('没有可用的分支或标签'),
            if (catalog != null)
              Expanded(
                  child: ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) {
                        final item = rows[i];
                        if (item is GitRefKind) {
                          return Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(item.label));
                        }
                        return _row(catalog, item as GitRefChoice);
                      })),
            if (selected != null)
              SelectableText(
                  [
                    selected.ref.id,
                    selected.ref.tip,
                    if (selected.ref.upstream.isNotEmpty)
                      '上游 · ${selected.ref.upstream}',
                    if (selected.summary case final detail?)
                      '${detail.author} · ${DateTime.fromMillisecondsSinceEpoch(detail.seconds * 1000)} · ${detail.subject}',
                  ].join('\n'),
                  key: const ValueKey('git-ref-selected'),
                  maxLines: 4),
          ])),
      actions: [
        if (catalog != null && selected != null)
          TextButton(
              key: const ValueKey('git-ref-checkout'),
              onPressed:
                  _busy ? null : () => _checkout(catalog, selected, false),
              child: const Text('检出所选引用')),
        TextButton(
            key: const ValueKey('git-ref-create-tag'),
            onPressed: _busy || catalog == null
                ? null
                : () {
                    if (_live) Navigator.pop(context, GitTagSelection(catalog));
                  },
            child: const Text('创建标签…')),
        TextButton(
            key: const ValueKey('git-ref-create-branch'),
            onPressed: _busy || catalog == null
                ? null
                : () {
                    if (_live) {
                      Navigator.pop<GitBranchStart>(
                          context, (catalog: catalog, source: null));
                    }
                  },
            child: const Text('创建分支…')),
        TextButton(
            key: const ValueKey('git-ref-picker'),
            onPressed: _busy || catalog == null ? null : _pick,
            child: const Text('选择检出引用…')),
        TextButton(
            key: const ValueKey('git-ref-close'),
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭')),
      ],
    );
  }
}
