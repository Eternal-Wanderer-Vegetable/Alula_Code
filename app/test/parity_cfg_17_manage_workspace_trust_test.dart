import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:alula_app/workbench/workspace_trust_editor.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

const _trusted = '当前工作区受信任';
const _untrusted = '当前工作区未受信任';
const _add = '添加可信文件夹';
const _trust = '信任当前工作区';
const _revoke = '撤销当前文件夹的信任';

void main() {
  late Directory scratch;
  late String profile;
  late String parent;
  late String project;
  late CommandService commands;
  var window = 0;

  setUp(mockNativeDragDrop);

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('parity-cfg-17-manage');
    profile = p.join(scratch.path, 'profile');
    parent = p.join(scratch.path, 'trusted # 🛠');
    project = p.join(parent, 'project');
    Directory(project).createSync(recursive: true);
  });

  tearDown(() => scratch.deleteSync(recursive: true));

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, String path) async {
    await unmount(tester);
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = ++window;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: path,
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore:
            SessionStore(path: p.join(profile, 'session-$session.json')),
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
        workspaceTrustStore:
            WorkspaceTrustStore(applicationDataDirectory: profile),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> waitFor(WidgetTester tester, String label) async {
    final finder = find.text(label);
    for (var attempt = 0;
        attempt < 80 && finder.evaluate().isEmpty;
        attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(finder, findsOneWidget);
    await tester.pumpAndSettle();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey event) async {
    await tester.sendKeyEvent(event);
    await tester.pump();
  }

  Future<void> chord(WidgetTester tester, LogicalKeyboardKey modifier,
      LogicalKeyboardKey event) async {
    await tester.sendKeyDownEvent(modifier);
    await key(tester, event);
    await tester.sendKeyUpEvent(modifier);
    await tester.pump();
  }

  Future<void> palette(WidgetTester tester, String status) async {
    await key(tester, LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    final input = find.descendant(
      of: find.byKey(const ValueKey('quick-input')),
      matching: find.byType(TextField),
    );
    await tester.enterText(input, manageWorkspaceTrustTitle);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('qi-工作区: 管理工作区信任')), findsOneWidget);
    await key(tester, LogicalKeyboardKey.enter);
    await waitFor(tester, status);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.tap(find.byMaterialTooltip('关闭信任管理'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkspaceTrustEditor), findsNothing);
  }

  Set<String> grants() {
    final file = File(p.join(profile, 'workspace-trust.json'));
    if (!file.existsSync()) return {};
    final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    return (data['trustedUris'] as List)
        .cast<String>()
        .map(localPathFromFileUri)
        .map(localFilePathKey)
        .toSet();
  }

  bool addHasFocus(WidgetTester tester) => tester
      .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, _add))
      .focusNode!
      .hasFocus;

  String grantPath(String path) =>
      Platform.isWindows || Platform.isMacOS ? path.toLowerCase() : path;

  testWidgets('parity-cfg-17 adds, cancels and removes inherited grants',
      (tester) async {
    await mount(tester, project);
    await chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    await tester.tap(find.text(manageWorkspaceTrustTitle, findRichText: true));
    await waitFor(tester, _untrusted);

    await tester.tap(find.text(_add));
    await tester.pumpAndSettle();
    final folder = find.widgetWithText(TextFormField, '文件夹路径');
    await tester.enterText(folder, parent);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(grants(), isEmpty);
    expect(addHasFocus(tester), isTrue);

    await key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.enterText(folder, parent);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(tester, _trusted);
    expect(find.textContaining('信任来源：${grantPath(parent)}'), findsOneWidget);
    expect(find.text(_revoke), findsNothing);
    expect(grants(), {localFilePathKey(parent)});

    await close(tester);
    await mount(tester, project);
    await palette(tester, _trusted);
    final remove = find.byMaterialTooltip('移除 ${grantPath(parent)}');
    expect(remove, findsOneWidget);
    expect(addHasFocus(tester), isTrue);

    await key(tester, LogicalKeyboardKey.tab);
    await key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('移除信任条目？'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(grants(), {localFilePathKey(parent)});
    // Return from Escape to the same row action.
    await key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('移除信任条目？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '移除'));
    await waitFor(tester, _untrusted);
    expect(remove, findsNothing);
    expect(grants(), isEmpty);
    expect(addHasFocus(tester), isTrue);

    await tester.tap(find.text(_add));
    await tester.pumpAndSettle();
    await tester.enterText(folder, p.join(parent, 'does not exist'));
    await tester.tap(find.widgetWithText(FilledButton, '信任文件夹'));
    await waitFor(tester, '请输入存在的本地文件夹的绝对路径。');
    expect(grants(), isEmpty);

    await tester.tap(find.text(_add));
    await tester.pumpAndSettle();
    await tester.enterText(folder, parent);
    await tester.tap(find.widgetWithText(FilledButton, '信任文件夹'));
    await waitFor(tester, _trusted);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(grants(), {localFilePathKey(parent)});
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '移除'));
    await waitFor(tester, _untrusted);

    await close(tester);
    await mount(tester, project);
    await palette(tester, _untrusted);
    expect(find.text('尚无信任条目。'), findsOneWidget);
    await unmount(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('parity-cfg-17 confirms direct trust and revocation by keyboard',
      (tester) async {
    await mount(tester, project);
    await palette(tester, _untrusted);
    final primary = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await chord(tester, primary, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('信任当前工作区？'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(grants(), isEmpty);
    expect(addHasFocus(tester), isTrue);

    await chord(tester, primary, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.tab);
    await key(tester, LogicalKeyboardKey.enter);
    await waitFor(tester, _trusted);
    expect(grants(), {localFilePathKey(project)});
    expect(find.text(_revoke), findsOneWidget);

    await chord(tester, primary, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('撤销当前文件夹的信任？'), findsOneWidget);
    await key(tester, LogicalKeyboardKey.tab);
    await key(tester, LogicalKeyboardKey.enter);
    await waitFor(tester, _untrusted);
    expect(addHasFocus(tester), isTrue);
    expect(grants(), isEmpty);
    await unmount(tester);
  },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.macOS,
      }));

  testWidgets(
      'parity-cfg-17 saves all roots and manifest, then switches workspace',
      (tester) async {
    final other = p.join(scratch.path, 'other', 'project');
    Directory(other).createSync(recursive: true);
    final manifest = File(p.join(scratch.path, 'team.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': project},
          {'path': other}
        ],
      }));
    final second = File(p.join(scratch.path, 'second.code-workspace'))
      ..writeAsStringSync(manifest.readAsStringSync());

    await mount(tester, manifest.path);
    await palette(tester, _untrusted);
    await tester.tap(find.text(_trust));
    await tester.pumpAndSettle();
    expect(find.textContaining(manifest.path), findsAtLeastNWidgets(1));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(grants(), isEmpty);

    // Fail the multi-root write after confirmation and verify that no grant
    // was published. Reusing the same action succeeds after the I/O recovers.
    final obstruction = Directory(p.join(profile, 'workspace-trust.json.tmp'))
      ..createSync(recursive: true);
    await tester.tap(find.text(_trust));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '信任'));
    await waitFor(tester, '无法更新信任设置，请检查文件夹和应用数据目录后重试。');
    expect(grants(), isEmpty);
    expect(find.text(_untrusted), findsOneWidget);
    obstruction.deleteSync();

    await tester.tap(find.text(_trust));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '信任'));
    await waitFor(tester, _trusted);
    expect(grants(),
        {project, other, manifest.path}.map(localFilePathKey).toSet());
    expect(find.text(_revoke), findsNothing);
    expect(find.text(_trust), findsNothing);
    expect(addHasFocus(tester), isTrue);
    await close(tester);

    final open = commands.execute('workbench.action.openWorkspace');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, '.code-workspace 路径'),
      second.path,
    );
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    expect(await open, CommandExecutionStatus.executed);
    await palette(tester, _untrusted);
    expect(find.text('${second.path}\n信任来源：无'), findsOneWidget);
    expect(find.textContaining('信任来源：${grantPath(project)}'), findsOneWidget);
    expect(find.textContaining('信任来源：${grantPath(other)}'), findsOneWidget);
    expect(grants(), hasLength(3));
    await unmount(tester);
  });
}
