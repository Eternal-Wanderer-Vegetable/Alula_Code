import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/recent_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory profile;
  late SessionStore session;

  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula_startup');
    session = SessionStore(path: '${profile.path}/session.json');
  });

  tearDown(() => profile.deleteSync(recursive: true));

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(AlulaApp(
      useDesktopStartupEditor: true,
      layoutStore: LayoutStore(path: '${profile.path}/layout.json'),
      sessionStore: session,
      keybindingsStore:
          KeybindingsStore(path: '${profile.path}/keybindings.json'),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Finder keyed(String key) => find.byKey(ValueKey(key));

  Future<void> activate(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('desktop startup honors the preference across restarts',
      (tester) async {
    await mount(tester);
    expect(keyed('welcome-page'), findsOneWidget);
    expect(find.byType(RustTextInputField), findsNothing);
    final preference = keyed('welcome-show-on-startup');
    expect(tester.widget<CheckboxListTile>(preference).value, isTrue);

    await activate(tester, preference);
    await unmount(tester);
    await mount(tester);
    expect(tester.widget<CheckboxListTile>(preference).value, isFalse);

    await activate(tester, keyed('welcome-close'));
    await unmount(tester);
    await mount(tester);
    expect(keyed('welcome-page'), findsNothing);
    expect(keyed('empty-group-watermark'), findsOneWidget);

    await activate(
        tester, keyed('watermark-action-workbench.action.showCommands'));
    expect(keyed('quick-input'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(keyed('empty-group-watermark'), findsOneWidget);

    await activate(tester, keyed('watermark-show-welcome'));
    await activate(tester, preference);
    await activate(tester, keyed('welcome-close'));
    await unmount(tester);
    await mount(tester);
    expect(keyed('welcome-page'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('restored file wins over Welcome and receives keyboard focus',
      (tester) async {
    File('${profile.path}/settings.json').writeAsStringSync(
        '{"security.workspace.trust.untrustedFiles":"open"}');
    final file = File('${profile.path}/sample.txt')
      ..writeAsStringSync('\uFEFFsource 🐙\r\n');
    final original = file.readAsBytesSync();
    await mount(tester);
    final open = keyed('welcome-action-workbench.action.files.openFile');
    await activate(tester, open);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(keyed('welcome-page'), findsOneWidget);
    expect(find.byType(RustTextInputField), findsNothing);
    await activate(tester, open);
    await tester.enterText(find.byType(TextField), file.path);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final editor = find.byType(RustTextInputField);
    expect(
        tester.widget<RustTextInputField>(editor).focusNode?.hasFocus, isTrue);

    await unmount(tester);
    await mount(tester);
    expect(editor, findsOneWidget);
    expect(keyed('welcome-page'), findsNothing);
    expect(file.readAsBytesSync(), original);
    await unmount(tester);
  });

  testWidgets('narrow Welcome keeps bounded recents and returns from Help',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 420);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final recent =
        RecentHistoryStore(path: '${session.resolvePath()}.recent-history');
    for (var index = 0; index < 6; index++) {
      final file = File('${profile.path}/sample-$index.txt')..createSync();
      expect(recent.recordFile(file.path), isTrue);
    }
    final folder = Directory('${profile.path}/project')..createSync();
    expect(recent.recordWorkspace(folder.path), isTrue);

    await mount(tester);
    expect(keyed('welcome-recent-workspace-0'), findsOneWidget);
    expect(keyed('welcome-recent-file-4'), findsOneWidget);
    expect(keyed('welcome-recent-file-5'), findsNothing);
    final more = keyed('welcome-recent-more');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    Focus.of(tester.element(find.text('更多最近项目…'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(keyed('quick-input'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'sample-0');
    await tester.pumpAndSettle();
    expect(find.textContaining('sample-0.txt'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final help = keyed('welcome-action-help.about');
    await tester.ensureVisible(help);
    await tester.pumpAndSettle();
    final focus = Focus.of(tester.element(find.text('关于 Alula Code')));
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(keyed('welcome-page'), findsOneWidget);
    expect(focus.hasPrimaryFocus, isTrue);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });
}
