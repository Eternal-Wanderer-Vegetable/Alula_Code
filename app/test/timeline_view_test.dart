import 'dart:async';

import 'package:alula_app/workbench/timeline_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final newest = DateTime.utc(2026, 12, 1, 12);

  TimelineItem item(String id, int minutes, {String? label}) => TimelineItem(
        id: id,
        timestamp: newest.add(Duration(minutes: minutes)),
        label: label ?? id,
      );

  test('each provider keeps and advances its own cursor', () async {
    final git = FakeTimelineProvider(
      'git',
      (resource, cursor, limit) async => cursor == null
          ? TimelinePage(items: [item('git-1', 2)], cursor: 'git-next')
          : TimelinePage(items: [item('git-2', 0)]),
    );
    final local = FakeTimelineProvider(
      'local',
      (resource, cursor, limit) async => cursor == null
          ? TimelinePage(items: [item('local-1', 1)], cursor: 'local-next')
          : TimelinePage(items: [item('local-2', -1)]),
    );
    final controller = TimelineController(
      providers: [git, local],
      resource: '/workspace/file.dart',
      pageSize: 1,
    );
    addTearDown(controller.dispose);

    await controller.ensureLoaded();
    await controller.loadMore('git');

    expect(git.cursors, [null, 'git-next']);
    expect(local.cursors, [null]);
    expect(controller.visibleItems.map((entry) => entry.item.id), [
      'git-1',
      'local-1',
      'git-2',
    ]);
    expect(controller.sources[1].cursor, 'local-next');
  });

  test('resource changes discard replies from the previous resource', () async {
    final oldRequest = Completer<TimelinePage>();
    final provider = FakeTimelineProvider(
      'fixture',
      (resource, cursor, limit) => resource == '/old.dart'
          ? oldRequest.future
          : Future.value(TimelinePage(items: [item('new', 0)])),
    );
    final controller = TimelineController(
      providers: [provider],
      resource: '/old.dart',
    );
    addTearDown(controller.dispose);

    final oldLoad = controller.ensureLoaded();
    await controller.setResource('/new.dart', load: true);
    oldRequest.complete(TimelinePage(items: [item('stale', 100)]));
    await oldLoad;

    expect(controller.visibleItems.map((entry) => entry.item.id), ['new']);
    expect(controller.resource, '/new.dart');
  });

  test('refresh preserves selection identity and merged order is deterministic',
      () async {
    final first = FakeTimelineProvider(
      'first',
      (resource, cursor, limit) async => TimelinePage(
        items: [item('same-time-first', 0), item('first-newer', 2)],
      ),
    );
    final second = FakeTimelineProvider(
      'second',
      (resource, cursor, limit) async => TimelinePage(
        items: [item('same-time-second', 0), item('second-newer', 1)],
      ),
    );
    final controller = TimelineController(
      providers: [first, second],
      resource: '/workspace/file.dart',
    );
    addTearDown(controller.dispose);

    await controller.ensureLoaded();
    final selected = controller.visibleItems[1];
    controller.select(selected);
    final expectedOrder =
        controller.visibleItems.map((entry) => entry.identity).toList();
    await controller.refresh();

    expect(
        controller.visibleItems.map((entry) => entry.identity), expectedOrder);
    expect(controller.selectedIdentity, selected.identity);
  });

  test('provider filters hide one source without changing the others',
      () async {
    final first = FakeTimelineProvider(
      'first',
      (resource, cursor, limit) async =>
          TimelinePage(items: [item('first-item', 1)]),
    );
    final second = FakeTimelineProvider(
      'second',
      (resource, cursor, limit) async =>
          TimelinePage(items: [item('second-item', 0)]),
    );
    final controller = TimelineController(
      providers: [first, second],
      resource: '/workspace/file.dart',
    );
    addTearDown(controller.dispose);

    await controller.ensureLoaded();
    await controller.setSourceEnabled('first', false);

    expect(
        controller.visibleItems.map((entry) => entry.item.id), ['second-item']);
    expect(controller.sources.first.items.single.id, 'first-item');
  });

  test('each provider retains at most its configured item limit', () async {
    final provider = FakeTimelineProvider(
      'fixture',
      (resource, cursor, limit) async => TimelinePage(
        items: [item('oldest', 0), item('newest', 2), item('middle', 1)],
        cursor: 'next-page',
      ),
    );
    final controller = TimelineController(
      providers: [provider],
      resource: '/workspace/file.dart',
      maxItemsPerSource: 2,
    );
    addTearDown(controller.dispose);

    await controller.ensureLoaded();

    expect(controller.sources.single.items.map((entry) => entry.id), [
      'newest',
      'middle',
    ]);
    expect(controller.sources.single.reachedLimit, isTrue);
    expect(controller.sources.single.hasMore, isFalse);
    expect(controller.sources.single.cursor, isNull);
  });

  testWidgets('Explorer Timeline section loads and renders provider items',
      (tester) async {
    final provider = FakeTimelineProvider(
      'fixture',
      (resource, cursor, limit) async => TimelinePage(
        items: [item('commit-1', 0, label: 'First change')],
      ),
      label: 'Fixture History',
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 320,
          height: 600,
          child: TimelineView(
            resource: '/workspace/file.dart',
            providers: [provider],
          ),
        ),
      ),
    ));

    await tester.tap(find.text('时间线'));
    await tester.pumpAndSettle();

    expect(find.text('Fixture History'), findsOneWidget);
    expect(find.text('First change'), findsOneWidget);
    expect(find.byKey(const ValueKey('timeline-refresh')), findsOneWidget);
  });
}

class FakeTimelineProvider implements TimelineProvider {
  FakeTimelineProvider(this.id, this.onProvide, {String? label})
      : label = label ?? id;

  @override
  final String id;

  @override
  final String label;

  final Future<TimelinePage> Function(
    String resource,
    String? cursor,
    int limit,
  ) onProvide;

  final List<String?> cursors = [];

  @override
  Future<TimelinePage> provideTimeline(
    String resource, {
    required String? cursor,
    required int limit,
  }) {
    cursors.add(cursor);
    return onProvide(resource, cursor, limit);
  }
}
