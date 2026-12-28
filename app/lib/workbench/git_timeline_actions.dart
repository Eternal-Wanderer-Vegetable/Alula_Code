import '../git/git_cli.dart';
import 'git_timeline.dart';
import 'timeline_view.dart';

const gitTimelineCommands = {
  'git.timeline.openDiff': '打开比较',
  'git.timeline.viewCommit': '查看提交',
  'git.timeline.compareWithSelected': '与所选版本比较',
  'git.timeline.selectForCompare': '选作比较',
  'github.timeline.openOnGitHub': '在 GitHub 上打开',
  'git.timeline.copyCommitId': '复制提交 ID',
  'git.timeline.copyCommitMessage': '复制提交消息',
};

/// The comparison anchor is independent of the highlighted list row.
/// Keep at most one anchor and one cancellable commit reader per Timeline.
class GitTimelineActions {
  GitTimelineItem? _selected;
  TimelineSourceState? _source;
  String? _resource;
  GitCommitDetails? _reader;
  int _generation = 0;

  GitTimelineItem? get selected => _selected;
  int get generation => _generation;

  void update(TimelineController? controller) {
    final source = controller?.sources
        .where((s) => s.id == GitTimelineProvider.sourceId && s.enabled)
        .firstOrNull;
    final resource = source == null ? null : controller?.resource;
    final previous = _selected;
    if (_resource != resource ||
        source == null ||
        (previous != null &&
            source.loaded &&
            !source.items.whereType<GitTimelineItem>().any((row) =>
                row.source.root == previous.source.root &&
                row.source.options.revision ==
                    previous.source.options.revision))) {
      _selected = null;
      cancel();
    } else if (previous?.pending != null && !source.items.contains(previous)) {
      // Index and working rows are valid only for the original first page.
      _selected = null;
      cancel();
    }
    _source = source;
    _resource = resource;
  }

  bool accepts(GitTimelineItem item) =>
      item.source.resource == _resource &&
      _source?.items.contains(item) == true;

  bool canCompare(GitTimelineItem item) {
    final left = _selected;
    return left != null &&
        accepts(item) &&
        left.source.resource == item.source.resource &&
        left.source.root == item.source.root &&
        left.source.options.revision == item.source.options.revision;
  }

  void select(GitTimelineItem item) {
    if (!accepts(item)) return;
    cancel();
    _selected = item;
  }

  void cancel() {
    _generation++;
    _reader?.close();
    _reader = null;
  }

  Future<void> withCommit(GitCli git, GitTimelineItem item,
      Future<void> Function(GitCommitDetails, GitCommitInfo) run) async {
    if (item.pending != null ||
        !accepts(item) ||
        git.root != item.source.root) {
      return;
    }
    cancel();
    final reader = _reader = GitCommitDetails(git);
    try {
      final info = await reader.read(item.id);
      if (_reader == reader) await run(reader, info);
    } catch (_) {
      if (_reader == reader) rethrow;
    } finally {
      if (_reader == reader) {
        _reader = null;
        reader.close();
      }
    }
  }
}
