import 'dart:convert';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_focus_context.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/auxiliary_window_transfer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auxiliary_window_test.dart' show dispatchPlatformMethod;
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  test('Rust view retention keeps identity, versions, and dirty savepoint', () {
    final core = AlulaCore.load();
    const text = '\uFEFFLine 😀\r\nTail\r\n';
    final original = core.openDoc(7111, text);
    final peer = AlulaCore.load().retainDocumentView(original.id);
    final third = core.retainDocumentView(original.id);
    addTearDown(original.close);
    addTearDown(peer.close);
    addTearDown(third.close);
    original.close();
    original.close();
    expect(peer.resync().content, text);
    peer.apply([const TextOp.insert(1, '变')]);
    expect(third.resync().content, '\uFEFF变Line 😀\r\nTail\r\n');
    expect(third.version, peer.version);
    expect(third.isDirty, isTrue);
    expect(third.savepointMatches(text), isTrue);
    peer.close();
    expect(third.resync().content, startsWith('\uFEFF变'));
    third.close();
    expect(() => core.retainDocumentView(original.id),
        throwsA(isA<AlulaException>()));
  });

  testWidgets(
      'auxiliary receives tabs and shared groups, preserves rejected drops and closes in a batch',
      (tester) async {
    final core = AlulaCore.load();
    final first = core.openDoc(7112, 'file 😀\r\n');
    final second = core.openDoc(7113, 'scratch 🦊\r\n');
    second.setSavepoint('');
    addTearDown(first.close);
    addTearDown(second.close);
    const windows = MethodChannel('mixin.one/desktop_multi_window');
    const messages = MethodChannel('mixin.one/desktop_multi_window/channels');
    const manager = MethodChannel('window_manager');
    final messenger = tester.binding.defaultBinaryMessenger;
    final focusEvents = <Map>[];
    final closeSnapshots = <Map>[];
    final outgoing = <Map>[];
    var acceptTransfer = false;
    var acceptClose = false;
    var closes = 0;
    final payload = AuxiliaryWindowPayload.forDocument(
      name: 'file',
      documentId: first.id,
      sharedDocument: true,
      mainWindowId: 'main',
      text: '',
      dirty: false,
    );
    messenger.setMockMethodCallHandler(windows, (call) async {
      if (call.method == 'getWindowDefinition') {
        return {'windowId': 'aux-11', 'windowArgument': payload.toArguments()};
      }
      if (call.method == 'getAllWindows') {
        return [
          {'windowId': 'aux-11', 'windowArgument': payload.toArguments()},
          {'windowId': 'aux-12', 'windowArgument': payload.toArguments()},
        ];
      }
      return null;
    });
    messenger.setMockMethodCallHandler(messages, (call) async {
      if (call.method != 'invokeMethod') return null;
      final request = call.arguments as Map;
      if (request['method'] == auxiliaryFocusContextMethod) {
        focusEvents.add(request['arguments'] as Map);
      }
      if (request['method'] == auxiliaryEditorGroupsMethod) {
        return [
          {'id': '0', 'label': '编辑器组 1'}
        ];
      }
      if (request['method'] == auxiliaryReceiveViewMethod) {
        outgoing.add(request['arguments'] as Map);
        return acceptTransfer;
      }
      if (request['method'] == auxiliaryWindowCloseReturnMethod) {
        closeSnapshots.add(request['arguments'] as Map);
        return acceptClose;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(manager, (call) async {
      if (call.method == 'isFocused') return true;
      if (call.method == 'close' || call.method == 'destroy') closes++;
      return null;
    });
    addTearDown(() {
      for (final channel in [windows, messages, manager]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
    await tester.pumpWidget(AuxiliaryEditorApp(payload: payload));
    await tester.pumpAndSettle();

    Future<Object?> message(String method, [Object? arguments]) =>
        dispatchPlatformMethod(
            tester,
            messages.name,
            MethodCall('methodCall', {
              'channel': 'mixin.one/window_controller/aux-11',
              'method': method,
              'arguments': arguments,
            }));

    final scratch = AuxiliaryWindowPayload.forDocument(
      name: 'scratch',
      documentId: second.id,
      sharedDocument: true,
      text: '',
      dirty: true,
    ).toMap()
      ..['version'] = second.version
      ..['selectionBase'] = 0
      ..['selectionExtent'] = 0;
    expect(
        await message(auxiliaryReceiveViewMethod, {
          'group': 'stale',
          'document': scratch,
        }),
        isFalse);
    expect(
        await message(auxiliaryReceiveViewMethod, {
          'group': '0',
          'document': scratch,
        }),
        isTrue);
    await tester.pumpAndSettle();
    expect(find.text('file'), findsOneWidget);
    expect(find.text('scratch'), findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey('auxiliary-editor-tab-actions-0-7113')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('拆分到新编辑器组'));
    await tester.pumpAndSettle();
    expect(find.byType(RustTextInputField), findsNWidgets(2));
    expect(find.text('scratch'), findsNWidgets(2));
    expect(focusEvents.any((event) => event['groupId'] == 'aux-11:editor:1'),
        isTrue);
    expect(focusEvents.every((event) => !jsonEncode(event).contains('scratch')),
        isTrue);

    final editors =
        tester.widgetList<RustTextInputField>(find.byType(RustTextInputField));
    final ids = editors.map((editor) => editor.inputWindow.document.id);
    expect(ids, everyElement(second.id));

    Future<void> sendToPeer(String item) async {
      await tester.tap(
          find.byKey(const ValueKey('auxiliary-editor-tab-actions-1-7113')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
      await tester.tap(find.text('辅助窗口 2 · 编辑器组 1'));
      await tester.pumpAndSettle();
    }

    await sendToPeer('移动到编辑器组…');
    expect(find.byType(RustTextInputField), findsNWidgets(2));
    expect(outgoing.single['group'], '0');
    expect((outgoing.single['document'] as Map)['documentId'], second.id);

    acceptTransfer = true;
    await sendToPeer('复制到编辑器组…');
    expect(find.byType(RustTextInputField), findsNWidgets(2));
    await sendToPeer('移动到编辑器组…');
    expect(find.byType(RustTextInputField), findsOneWidget);
    expect(find.text('scratch'), findsOneWidget);
    expect(find.text('file'), findsOneWidget);

    final close = find.byKey(const ValueKey('auxiliary-close-button'));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(closes, 0);
    expect(find.byType(RustTextInputField), findsOneWidget);
    expect((closeSnapshots.single['documents'] as List).length, 2);
    acceptClose = true;
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(closes, 1);
    expect(closeSnapshots.last['sequence'], closeSnapshots.first['sequence']);
    expect(second.resync().content, 'scratch 🦊\r\n');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
