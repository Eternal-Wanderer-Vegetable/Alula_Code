import 'local_history_store.dart';
import 'timeline_view.dart';

class LocalHistoryTimelineProvider implements TimelineProvider {
  const LocalHistoryTimelineProvider(this.store, {this.entryLimit});

  final LocalHistoryStore store;
  final int Function(String resource)? entryLimit;

  static const sourceId = 'timeline.localHistory';

  @override
  String get id => sourceId;

  @override
  String get label => '本地历史记录';

  @override
  Future<TimelinePage> provideTimeline(
    String resource, {
    required String? cursor,
    required int limit,
  }) async {
    final history = await store.entries(resource);
    final cap = entryLimit?.call(resource) ?? history.length;
    final entries = history.take(cap).toList();
    final offset = cursor == null
        ? 0
        : entries.indexWhere((entry) => entry.id == cursor) + 1;
    final page = entries.skip(offset).take(limit).toList();
    return TimelinePage(
      items: [
        for (final entry in page)
          TimelineItem(
            id: entry.id,
            revision: entry.revision,
            timestamp: entry.timestamp,
            label: entry.name ?? '文件已保存',
          ),
      ],
      cursor: offset + page.length < entries.length && page.isNotEmpty
          ? page.last.id
          : null,
    );
  }
}
