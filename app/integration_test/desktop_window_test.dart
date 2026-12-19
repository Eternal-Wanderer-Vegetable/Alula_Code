import 'dart:async';
import 'dart:io';

import 'package:alula_app/workbench/desktop_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:win32/win32.dart' show PostMessage, WM_CLOSE;

class _CloseObserver with WindowListener {
  final requests = StreamController<void>.broadcast();

  @override
  void onWindowClose() => requests.add(null);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the engine window stays open until the workbench approves',
      (tester) async {
    await Future.wait([
      windowManager.ensureInitialized(),
      windowManager.ensureInitialized(),
    ]);
    final original = await windowManager.getTitle();
    final observer = _CloseObserver();
    windowManager.addListener(observer);
    addTearDown(() async {
      windowManager.removeListener(observer);
      await observer.requests.close();
      await windowManager.setTitle(original);
      await windowManager.setPreventClose(false);
    });
    await windowManager.show();
    await windowManager.setTitle('Alula window binding test');
    await windowManager.setPreventClose(true);

    Future<void> expectIntercepted(Future<void> Function() request) async {
      final notification = observer.requests.stream.first;
      await request();
      await notification.timeout(const Duration(seconds: 10));
      expect(await windowManager.isVisible(), isTrue);
      expect(await windowManager.getTitle(), 'Alula window binding test');
    }

    await expectIntercepted(windowManager.close);
    if (Platform.isWindows) {
      const host = MethodChannel('alula/window_host');
      final handle = await host.invokeMethod<int>('getHandle');
      expect(handle, isNot(anyOf(isNull, 0)));
      await expectIntercepted(() async {
        expect(PostMessage(handle!, WM_CLOSE, 0, 0), isNonZero);
      });
    }
  });
}
