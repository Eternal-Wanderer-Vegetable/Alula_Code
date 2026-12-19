import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  const settings = '// 旧设置 🔧\r\n{"workbench.editor.useModal":"off"}\r\n';
  const shortcuts = '// 旧键位 🔧\r\n[\r\n'
      '{"key":"ctrl+f9","command":"workbench.profiles.actions.manageProfiles"}'
      '\r\n]\r\n';
  const draft = '未保存的正文 🔧\r\n第二行\r\n';
  final profileRow = find.byKey(const ValueKey(UserDataProfile.defaultId));
  final modal = find.byKey(const ValueKey('modal-editor-dialog'));
  late Directory temp;
  late UserDataProfile profile;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('alula-default-profile');
    profile = UserDataProfile.defaultProfile(p.join(temp.path, '.alula'));
  });

  tearDown(() => temp.deleteSync(recursive: true));

  Map<String, Object?> journal(String filePath, String text) => {
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 9,
            'docs': [
              {'id': 9, 'path': filePath, 'text': text},
            ],
          },
        ],
      };

  void writePreferences() {
    Directory(profile.location).createSync();
    File(profile.settingsPath).writeAsStringSync(settings);
    File(profile.keybindingsPath).writeAsStringSync(shortcuts);
  }

  void expectOriginalBytes() {
    expect(File(profile.settingsPath).readAsBytesSync(), utf8.encode(settings));
    expect(File(profile.keybindingsPath).readAsBytesSync(),
        utf8.encode(shortcuts));
  }

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: WorkbenchPage(
          keybindingsStore: KeybindingsStore(profile: profile),
          sessionStore: SessionStore(profile: profile),
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  Future<void> openFromMenu(WidgetTester tester) async {
    await tester.tap(find.text('文件(F)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('配置档案'));
    await tester.pumpAndSettle();
    expect(profileRow, findsOneWidget);
  }

  Future<void> openFromPalette(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      ),
      '配置档案 (Profiles)',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('qi-首选项: 配置档案 (Profiles)')));
    await tester.pumpAndSettle();
    expect(profileRow, findsOneWidget);
  }

  String activeDocument(WidgetTester tester) => tester
      .widget<RustTextInputField>(find.byType(RustTextInputField).first)
      .inputWindow
      .document
      .resync()
      .content;

  testWidgets('parity-cfg-14: existing data is adopted across two boots',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    writePreferences();
    final file = File(p.join(temp.path, 'recovery.txt'))
      ..writeAsStringSync('原始文件\r\n');
    File(profile.sessionPath)
        .writeAsStringSync(jsonEncode(journal(file.path, draft)));

    await mount(tester);
    expect(activeDocument(tester), draft);
    final editorInput = find.descendant(
      of: find.byType(RustTextInputField).first,
      matching: find.byType(EditableText),
    );
    await tester.tap(editorInput);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(profileRow, findsOneWidget);
    expect(modal, findsNothing);
    expect(find.text(profile.settingsPath), findsOneWidget);
    expect(find.text(profile.keybindingsPath), findsOneWidget);
    await tester.tap(find.text('用户设置'));
    await tester.pumpAndSettle();
    expect(activeDocument(tester), settings.replaceAll('\r\n', '\n'));
    expectOriginalBytes();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(profileRow, findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(activeDocument(tester), draft);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    await mount(tester);
    expect(activeDocument(tester), draft);
    await openFromPalette(tester);
    await tester.tap(find.text('用户键盘快捷方式'));
    await tester.pumpAndSettle();
    expect(activeDocument(tester), shortcuts.replaceAll('\r\n', '\n'));
    expectOriginalBytes();
    expect(file.readAsStringSync(), '原始文件\r\n');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets(
      'parity-cfg-14: a fresh installation displays the default profile',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    expect(Directory(profile.location).existsSync(), isFalse);
    await mount(tester);
    await openFromMenu(tester);
    expect(File(profile.settingsPath).existsSync(), isFalse);
    expect(File(profile.keybindingsPath).existsSync(), isFalse);
    expect(modal, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('modal-editor-close')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  test('parity-cfg-14: a stopped session write is recoverable in place', () {
    writePreferences();
    final filePath = p.join(temp.path, 'recovery.txt');
    final previous = journal(filePath, '上一份草稿');
    final latest = journal(filePath, draft);
    expect(SessionStore(profile: profile).save(previous), isTrue);
    final interrupted = SessionStore(
      profile: profile,
      afterTemporaryJournalFlushed: () => throw StateError('fixture stop'),
    );
    expect(interrupted.save(latest), isFalse);
    final reopened = SessionStore(
      profile: UserDataProfile.defaultProfile(profile.location),
    );
    expect(reopened.tryLoad(), latest);
    expect(reopened.lastLoadStatus, SessionLoadStatus.recoveredFromTemporary);
    expectOriginalBytes();
    expect(reopened.save(latest), isTrue);
    expect(SessionStore(profile: profile).tryLoad(), latest);
    expectOriginalBytes();
  });
}
