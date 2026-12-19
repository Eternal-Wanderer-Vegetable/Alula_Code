import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irondash_message_channel/irondash_message_channel.dart';
// Test fixtures need the package's native-channel override, which is test-only.
// ignore: implementation_imports
import 'package:super_native_extensions/src/native/context.dart'
    show setContextOverride;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(() {
    mockNativeDragDrop();
    final mockContext = MockMessageChannelContext();
    for (final channel in ['DragManager', 'DropManager', 'MenuManager']) {
      mockContext.registerMockChannelHandler(
        channel,
        (_) async => ['ok', null],
      );
    }
    setContextOverride(mockContext);
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.irondash.engine_context'),
          (call) async => call.method == 'getEngineHandle' ? 1 : null,
        );
  });

  testWidgets(
    'Open With cancel, selection, side open, and reopen keep buffer',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync(
        'alula-fs-07-open-with-',
      );
      final root = Directory('${temp.path}/workspace')..createSync();
      final file = File('${root.path}/notes.md')
        ..writeAsStringSync('disk text');
      final settings = File('${root.path}/settings.json')
        ..writeAsStringSync('{}');
      final parity = jsonDecode(
        File('../tools/vscode-parity/fixtures/fs-07/open-with.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(
        (parity['reference'] as Map<String, dynamic>)['commit'],
        '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e',
      );
      File('${temp.path}/session.json').writeAsStringSync(
        '{"v":1,"editorTabMode":"multiple",'
        '"workbench.editor.useModal":"off","groups":[]}',
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => temp.delete(recursive: true));
      });

      await tester.pumpWidget(
        MaterialApp(
          home: WorkbenchPage(
            autoFolder: root.path,
            layoutStore: LayoutStore(path: '${temp.path}/layout.json'),
            sessionStore: SessionStore(path: '${temp.path}/session.json'),
            keybindingsStore: KeybindingsStore(path: '${temp.path}/keys.json'),
            recentHistoryPath: '${temp.path}/recent.json',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      Future<void> rightClickFile(String name) async {
        await tester.tap(
          find.text(name).first,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
      }

      Future<void> rightClick() => rightClickFile('notes.md');

      Future<void> choose(String label) async {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      await rightClick();
      await choose('打开方式…');
      expect(
        find.byKey(const ValueKey('open-with-text-editor')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(RustTextInputField), findsOneWidget);

      await rightClick();
      await choose('打开方式…');
      await choose('Text Editor');
      await tester.pumpAndSettle();
      expect(find.byType(RustTextInputField), findsOneWidget);
      await tester.enterText(find.byType(RustTextInputField), 'dirty buffer');
      await tester.pump();
      expect(find.text('dirty buffer'), findsOneWidget);
      expect(file.readAsStringSync(), 'disk text');

      await rightClick();
      await choose('在侧边打开');
      expect(find.byType(RustTextInputField), findsNWidgets(2));
      expect(find.text('dirty buffer'), findsNWidgets(2));
      expect(file.readAsStringSync(), 'disk text');

      await rightClick();
      await choose('用默认编辑器重新打开');
      expect(find.byType(RustTextInputField), findsNWidgets(2));
      expect(find.text('dirty buffer'), findsNWidgets(2));
      expect(file.readAsStringSync(), 'disk text');

      await rightClickFile('settings.json');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(RustTextInputField).last,
        'dirty settings',
      );
      await tester.pump();

      await rightClickFile('settings.json');
      await choose('打开方式…');
      expect(
          find.byKey(const ValueKey('open-with-modal-editor')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('open-with-modal-editor')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('modal-editor-dialog')), findsOneWidget);
      expect(find.text('dirty settings'), findsNWidgets(2));
      expect(settings.readAsStringSync(), '{}');

      await tester.tap(find.byKey(const ValueKey('modal-editor-move-to-tab')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('modal-editor-dialog')), findsNothing);
      expect(find.byType(RustTextInputField), findsNWidgets(2));
      expect(find.text('dirty settings'), findsOneWidget);
      expect(settings.readAsStringSync(), '{}');
    },
  );
}
