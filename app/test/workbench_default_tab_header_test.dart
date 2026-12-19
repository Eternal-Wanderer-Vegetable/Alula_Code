import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final _originalRegion = find.byKey(const ValueKey('wb-region-editor'));
final _originalEditor = find.descendant(
  of: _originalRegion,
  matching: find.byType(RustTextInputField),
);

Future<({CommandService commands, File file, SessionStore session})> _mount(
  WidgetTester tester,
) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final temp = Directory.systemTemp.createTempSync('alula-default-tab-header-');
  addTearDown(() => temp.deleteSync(recursive: true));
  final path = temp.path;
  final workspace = Directory('$path/workspace')..createSync();
  final file = File('${workspace.path}/document.txt')
    ..writeAsStringSync('\uFEFFgroup fixture 😀 中文\r\nsecond line\r\n');
  final peerFile = File('${workspace.path}/peer.txt')
    ..writeAsStringSync('peer\r\n');
  final layout = LayoutStore(path: '$path/layout.json');
  final split = defaultLayout();
  final peer = split.splitLeaf('editor', 'editor-2', Axis.vertical)!;
  split.leafOf('editor')!.weight = 0.001;
  peer.weight = 1;
  layout.save(split);

  final session = SessionStore(path: '$path/session.json');
  expect(
    session.save({
      'v': 1,
      'workspace': workspace.path,
      'focused': 'editor',
      'groups': [
        {
          'region': 'editor',
          'active': 20,
          'docs': [
            {'id': 20, 'path': file.path},
          ],
        },
        {
          'region': 'editor-2',
          'active': 21,
          'docs': [
            {'id': 21, 'path': peerFile.path},
          ],
        },
      ],
    }),
    isTrue,
  );
  late CommandService commands;
  await tester.pumpWidget(
    MaterialApp(
      home: WorkbenchPage(
        layoutStore: layout,
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: '$path/keybindings.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    commands: commands,
    file: file,
    session: SessionStore(path: '$path/session.json'),
  );
}

void _expectHeader(WidgetTester tester, String region) {
  final group = tester.getRect(find.byKey(ValueKey('wb-region-$region')));
  final strip = tester.getRect(
    find.byKey(ValueKey('editor-tab-strip-$region')),
  );
  final breadcrumb = tester.getRect(find.byKey(ValueKey('breadcrumb-$region')));
  final body = tester.getRect(find.byKey(ValueKey('editor-body-drop-$region')));
  final isLinux = defaultTargetPlatform == TargetPlatform.linux;
  expect(strip.top, closeTo(group.top, 0.01));
  expect(strip.height, isLinux ? 32 : 31);
  expect(breadcrumb.top - strip.bottom, isLinux ? 0 : 1);
  expect(breadcrumb.height, 22);
  expect(body.top - group.top, 54);
}

void main() {
  testWidgets(
    'P05.444 ordinary main tab rows leave room for the minimum-height editor',
    (tester) async {
      final (:commands, :file, session: _) = await _mount(tester);
      final bytes = file.readAsBytesSync();
      expect(tester.getSize(_originalRegion).height, closeTo(70, 0.1));
      _expectHeader(tester, 'editor');
      _expectHeader(tester, 'editor-2');
      final editor = find.descendant(
        of: _originalEditor,
        matching: find.byType(EditableText),
      );
      expect(
        tester.state<EditableTextState>(editor).renderEditable.size.height,
        16,
      );
      final more = find.byKey(
        const ValueKey('editor-group-more-actions-editor'),
      );
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('editor-group-more-show-opened')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(
        await commands.execute('workbench.action.focusSecondEditorGroup'),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
      _expectHeader(tester, 'editor');
      _expectHeader(tester, 'editor-2');
      expect(file.readAsBytesSync(), orderedEquals(bytes));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
    }),
  );
}
