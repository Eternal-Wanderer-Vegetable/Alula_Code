import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart' show Icons;
import 'package:path/path.dart' as p;

import '../git/git_cli.dart';
import '../git/git_installation.dart';
import 'timeline_view.dart';

typedef GitTimelineOptions = ({
  bool enabled,
  bool showUncommitted,
  bool showAuthor,
  bool authored,
  Object? revision,
});

const defaultGitTimelineOptions = (
  enabled: true,
  showUncommitted: false,
  showAuthor: true,
  authored: false,
  revision: null,
);

class GitTimelineItem extends TimelineItem {
  GitTimelineItem(GitFileCommit commit, this.source,
      {required this.previous, required super.sequence})
      : version = commit.version,
        pending = null,
        super(
          id: commit.version.commit,
          timestamp:
              source.options.authored ? commit.authored : commit.timestamp,
          label: commit.subject.isEmpty ? '（无提交说明）' : commit.subject,
          icon: Icons.commit,
          description: source.options.showAuthor ? commit.author : null,
        );

  const GitTimelineItem._change(
    this.source,
    this.pending, {
    required bool working,
    required this.version,
    required this.previous,
    required super.timestamp,
  }) : super(
          id: working ? 'working' : 'index',
          label: working ? '未提交的更改' : '暂存的更改',
          icon: working ? Icons.circle_outlined : Icons.commit,
          sequence: working ? -2 : -1,
        );

  final ({String root, String resource, GitTimelineOptions options}) source;
  final ({String? head, String? index})? pending;
  final GitFileVersion version;
  final GitFileVersion? previous;
  bool get working => id == 'working';
  String get versionLabel => pending == null ? id.substring(0, 8) : label;

  bool matches(String resource, GitTimelineOptions options) =>
      source.resource == resource &&
      options.enabled &&
      source.options.revision == options.revision &&
      (pending == null || source.options == options);

  Future<bool> isCurrent(GitCli git) async {
    final expected = pending;
    if (!p.equals(git.root, source.root)) return false;
    if (expected == null) return true;
    return await git.historyHead() == expected.head &&
        await git.timelineIndexId(version.path) == expected.index;
  }
}

/// Only the timeline's current repository owns an operation timestamp.
/// Ordinary status reads and pagination must not move the staged row.
class GitTimelineClock {
  String? _root;
  DateTime? _date;

  DateTime observe(String root) {
    if (_root != root) {
      _root = root;
      _date = DateTime.now();
    }
    return _date!;
  }

  void wrote(String root) {
    if (_root == root) _date = DateTime.now();
  }
}

class GitTimelineProvider implements TimelineProvider {
  const GitTimelineProvider(this.gitForDirectory,
      {this.optionsFor, this.clock});

  final GitTimelineClock? clock;

  final GitCli Function(String directory) gitForDirectory;
  final GitTimelineOptions Function(String resource)? optionsFor;

  static const sourceId = 'timeline.gitHistory';

  @override
  String get id => sourceId;

  @override
  String get label => 'Git 历史';

  @override
  Future<TimelinePage> provideTimeline(
    String resource, {
    required String? cursor,
    required int limit,
  }) async {
    final options = optionsFor?.call(resource) ?? defaultGitTimelineOptions;
    if (!options.enabled) {
      return const TimelinePage(items: [], emptyMessage: '文件所在仓库未打开');
    }
    final directory = p.dirname(resource);
    if (!await Directory(directory).exists()) {
      return const TimelinePage(items: [], emptyMessage: '文件目录不可用');
    }
    final String? root;
    try {
      root = await gitForDirectory(directory).worktreeRoot();
    } on GitUnavailable catch (error) {
      return TimelinePage(items: const [], emptyMessage: error.message);
    } on ProcessException {
      return const TimelinePage(items: [], emptyMessage: '无法启动 Git，请检查 Git 安装');
    }
    if (root == null || !p.isWithin(root, resource)) {
      return const TimelinePage(items: [], emptyMessage: '当前文件不在 Git 仓库中');
    }
    final git = gitForDirectory(root);
    final source = (root: root, resource: resource, options: options);
    final path = p.relative(resource, from: root).replaceAll(p.separator, '/');
    final items = <GitTimelineItem>[];
    final String? head;
    final String logPath;
    final int offset;
    if (cursor == null) {
      offset = 0;
      final operationDate = clock?.observe(root);
      head = await git.historyHead();
      final changes = await git.status(hideUntracked: true);
      final entry = changes.where((e) => e.path == path).firstOrNull;
      final staged = entry?.hasStagedChanges == true;
      final working =
          options.showUncommitted && entry?.hasUnstagedChanges == true;
      logPath = staged ? entry!.origPath ?? path : path;
      if (staged || working) {
        final pending = (head: head, index: await git.timelineIndexId(path));
        final base = head == null || entry!.x == 'A'
            ? null
            : (commit: head, path: logPath, exists: true);
        final index = (commit: '', path: path, exists: pending.index != null);
        final now = DateTime.now();
        if (working) {
          items.add(GitTimelineItem._change(
            source,
            pending,
            working: true,
            timestamp: now,
            version: (commit: '', path: path, exists: entry!.y != 'D'),
            previous: staged ? index : base,
          ));
        }
        if (staged) {
          items.add(GitTimelineItem._change(
            source,
            pending,
            working: false,
            timestamp: operationDate ?? now,
            version: index,
            previous: base,
          ));
        }
      }
    } else {
      // Pin the pre-rename log path too. A staged rename can be undone
      // between pages, even when HEAD has not moved.
      final page = jsonDecode(cursor) as List<dynamic>;
      if (page[0] != root || page[1] != resource) {
        return const TimelinePage(items: []);
      }
      head = page[2] as String;
      logPath = page[3] as String;
      offset = page[4] as int;
    }
    final commits = head == null
        ? const <GitFileCommit>[]
        : await git.fileLog(logPath,
            head: head, skip: offset, limit: limit + 1);
    for (var i = 0; i < commits.length && i < limit; i++) {
      items.add(GitTimelineItem(
        commits[i],
        source,
        previous: i + 1 < commits.length ? commits[i + 1].version : null,
        sequence: offset + i,
      ));
    }
    return TimelinePage(
      items: items,
      emptyMessage: items.isEmpty ? '当前文件没有 Git 提交记录' : null,
      cursor: commits.length > limit
          ? jsonEncode([root, resource, head, logPath, offset + limit])
          : null,
    );
  }
}
