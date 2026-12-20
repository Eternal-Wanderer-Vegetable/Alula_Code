import 'dart:io';

import 'package:path/path.dart' as p;

import '../git/git_cli.dart';
import '../git/git_installation.dart';
import 'timeline_view.dart';

class GitTimelineItem extends TimelineItem {
  GitTimelineItem(GitFileCommit commit,
      {required this.previous, required super.sequence})
      : version = commit.version,
        super(
          id: commit.version.commit,
          timestamp: commit.timestamp,
          label: commit.subject.isEmpty ? '（无提交说明）' : commit.subject,
          description: commit.version.commit.substring(0, 8),
        );

  final GitFileVersion version;
  final GitFileVersion? previous;
}

class GitTimelineProvider implements TimelineProvider {
  const GitTimelineProvider(this.gitForDirectory);

  final GitCli Function(String directory) gitForDirectory;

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
    final git = gitForDirectory(p.dirname(resource));
    if (cursor == null) {
      if (!await Directory(git.root).exists()) {
        return const TimelinePage(items: [], emptyMessage: '文件目录不可用');
      }
      try {
        if (!await git.isRepo()) {
          return const TimelinePage(items: [], emptyMessage: '当前文件不在 Git 仓库中');
        }
      } on GitUnavailable catch (error) {
        return TimelinePage(items: const [], emptyMessage: error.message);
      } on ProcessException {
        return const TimelinePage(
            items: [], emptyMessage: '无法启动 Git，请检查 Git 安装');
      }
    }
    final parts = cursor?.split(':');
    final head = parts == null ? await git.historyHead() : parts.first;
    final offset = parts == null ? 0 : int.parse(parts.last);
    final commits = head == null
        ? const <GitFileCommit>[]
        : await git.fileLog(p.basename(resource),
            head: head, skip: offset, limit: limit + 1);
    if (commits.isEmpty) {
      return const TimelinePage(items: [], emptyMessage: '当前文件没有 Git 提交记录');
    }
    return TimelinePage(
      items: [
        for (var i = 0; i < commits.length && i < limit; i++)
          GitTimelineItem(
            commits[i],
            previous: i + 1 < commits.length ? commits[i + 1].version : null,
            sequence: offset + i,
          ),
      ],
      cursor: commits.length > limit ? '$head:${offset + limit}' : null,
    );
  }
}
