import 'dart:async';
import 'dart:io';

import 'package:alula_app/workbench/local_history_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Future<void> flushLocalHistory(WidgetTester tester, Directory profile) async {
  var drained = false;
  final store = LocalHistoryStore(p.join(profile.path, 'local-history'));
  unawaited(store.flush().then((_) => drained = true));

  // File IO completes on the real event loop, while the save callback may
  // be waiting to resume in the widget test's fake clock.
  for (var i = 0; i < 100 && !drained; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(drained, isTrue,
      reason: 'Local history must finish before profile deletion');
}
