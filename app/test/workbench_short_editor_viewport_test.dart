import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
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

  final temp = Directory.systemTemp.createTempSync('alula-short-viewport-');
  addTearDown(() => temp.deleteSync(recursive: true));
  final path = temp.path;
  final workspace = Directory('$path/workspace')..createSync();
  final file = File('${workspace.path}/document.txt')
    ..writeAsStringSync('\uFEFFgroup fixture 😀 中文\r\nsecond line\r\n');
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

void main() {
  testWidgets(
    'P05.443 minimum-height editor group still exposes and edits its text viewport',
    (tester) async {
      final (:commands, :file, session: _) = await _mount(tester);
      final group = tester.getRect(_originalRegion);
      expect(group.height, closeTo(editorGroupMinimumHeight, 0.1));
      expect(_originalEditor, findsOneWidget);
      expect(find.byKey(const ValueKey('breadcrumb-editor')), findsOneWidget);
      final viewport = tester.getRect(_originalEditor);
      expect(viewport.height, greaterThan(0));
      final editable = find.descendant(
        of: _originalEditor,
        matching: find.byType(EditableText),
      );
      final render = tester.state<EditableTextState>(editable).renderEditable;
      expect(render.size.height, greaterThan(0));
      expect(render.localToGlobal(Offset.zero).dy, closeTo(viewport.top, 0.1));
      expect(viewport.bottom, lessThanOrEqualTo(group.bottom));

      final editor = tester.widget<RustTextInputField>(_originalEditor);
      final field = tester.state<RustTextInputFieldState>(_originalEditor);
      final bodyPoint = viewport.topLeft + Offset(53, viewport.height / 2);
      await tester.tapAt(bodyPoint);
      await tester.pumpAndSettle();
      expect(editor.focusNode!.hasPrimaryFocus, isTrue);
      expect(field.editingValue.text, contains('group fixture 😀 中文'));
      final before = field.editingValue;
      final insertion = before.text.indexOf('group fixture');
      expect(insertion, greaterThanOrEqualTo(0));
      final updated = before.text.replaceRange(insertion, insertion, 'edited ');
      tester.testTextInput.updateEditingValue(
        before.copyWith(
          text: updated,
          selection: TextSelection.collapsed(
            offset: insertion + 'edited '.length,
          ),
          composing: TextRange.empty,
        ),
      );
      await tester.pumpAndSettle();
      expect(editor.inputWindow.document.isDirty, isTrue);
      final saved = await tester.runAsync(() => commands.execute('file.save'));
      await tester.pumpAndSettle();
      expect(saved, CommandExecutionStatus.executed);
      expect(editor.inputWindow.document.isDirty, isFalse);
      expect(
        file.readAsStringSync(),
        contains('edited group fixture 😀 中文\r\n'),
      );
      expect(file.readAsBytesSync().take(3), orderedEquals([0xef, 0xbb, 0xbf]));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
