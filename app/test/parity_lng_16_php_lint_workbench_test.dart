import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _broken = '<?php\n// 😀\n"😀"; echo ;\n';
const _fixed = '<?php\n// 😀\n"😀"; echo 1;\n';

void main() {
  setUp(mockNativeDragDrop);
  final php = Platform.environment['ALULA_TEST_PHP'];
  final slowPhp = Platform.environment['ALULA_TEST_PHP_LINT_FIXTURE'];

  testWidgets('PHP lint opens its executable setting after a launch error',
      (tester) async {
    final fixture = await _Fixture.open(tester, trusted: true);
    final warning = find.textContaining('无法启动配置的 PHP');
    await fixture.until(
        () => warning.evaluate().isNotEmpty, 'invalid path notice');
    expect(fixture.lintProcessCount(), 0);
    await tester.tap(find.text('打开设置').first);
    await fixture.until(
      () => find.text('@id:php.validate.executablePath').evaluate().isNotEmpty,
      'the action opens the executable setting',
    );
  });

  testWidgets('restricted PHP workspace skips external validation',
      (tester) async {
    final fixture = await _Fixture.open(tester, trusted: false);
    await fixture.tick(24);
    expect(find.textContaining('无法启动配置的 PHP'), findsNothing);
    expect(fixture.lintProcessCount(), 0);
    expect(fixture.source.readAsBytesSync(),
        utf8.encode(_Fixture.onDisk(_broken)));
  });

  testWidgets('PHP CLI lints Unicode files on save and buffers on type',
      (tester) async {
    final fixture = await _Fixture.open(tester, trusted: true, executable: php);
    await fixture.execute('workbench.actions.view.problems');
    final error = fixture.problem('unexpected token');
    await fixture.until(() => error.evaluate().isNotEmpty, 'lint on open');
    await tester.tap(error.first);
    await fixture.until(
        () => fixture.selection.start == _broken.indexOf('"😀"'),
        'navigate to the third line');
    expect(fixture.selection.end, _broken.lastIndexOf('\n'));

    await fixture.edit(_fixed);
    await fixture.tick(22);
    expect(fixture.source.readAsBytesSync(),
        utf8.encode(_Fixture.onDisk(_broken)));
    await fixture.save();
    await fixture.until(
        () => error.evaluate().isEmpty, 'successful save clears markers');
    expect(
        fixture.source.readAsBytesSync(), utf8.encode(_Fixture.onDisk(_fixed)));

    await fixture.edit(_broken);
    await fixture.tick(22);
    expect(error, findsNothing);
    await fixture.save();
    await fixture.until(
        () => error.evaluate().isNotEmpty, 'save publishes disk parse error');

    await fixture.edit(_fixed);
    await fixture.save();
    await fixture.edit(_broken);
    await fixture.save();
    await fixture.edit(_fixed);
    await fixture.save();
    await fixture.until(() => error.evaluate().isEmpty,
        'consecutive saves settle on the latest file');
    expect(
        fixture.source.readAsBytesSync(), utf8.encode(_Fixture.onDisk(_fixed)));

    fixture.configure(onType: true);
    await fixture.edit(_broken);
    await fixture.until(
        () => error.evaluate().isNotEmpty, 'onType lints the unsaved buffer');
    expect(
        fixture.source.readAsBytesSync(), utf8.encode(_Fixture.onDisk(_fixed)));
    await fixture.edit(_fixed);
    await fixture.until(
        () => error.evaluate().isEmpty, 'repair clears the buffer marker');

    await fixture.edit(_broken);
    await fixture.until(
        () => error.evaluate().isNotEmpty, 'invalid buffer is marked again');
    fixture.configure(onType: true, enabled: false);
    await fixture.until(() => error.evaluate().isEmpty,
        'disabling validation clears its owner');
    expect(fixture.lintProcessCount(), 0);
  }, skip: php == null);

  testWidgets(
      'PHP lint replaces in-flight work and reaps it on timeout and close',
      (tester) async {
    final fixture = await _Fixture.open(
      tester,
      trusted: true,
      executable: slowPhp,
      onType: true,
    );
    Set<int> validatorTree() => fixture.lintProcesses(executableOnly: true);
    await fixture.until(
        () => validatorTree().length >= 2, 'start the lint process tree');
    final previous = validatorTree();
    await fixture.edit(_fixed);
    expect(fixture.activeDoc.resync().content, _fixed);
    await fixture.until(() {
      final current = validatorTree();
      return current.length >= 2 && !current.any(previous.contains);
    }, 'replace the cancelled process tree with the new buffer request');

    final timeout = find.textContaining('PHP 语法验证超时');
    await fixture.until(
        () => timeout.evaluate().isNotEmpty, 'report a timeout');
    expect(fixture.lintProcesses(), isEmpty);
    await tester.tap(find.text('重试验证').first);
    await fixture.until(
        () => validatorTree().length >= 2, 'retry starts a new tree');
    await tester.pumpWidget(const SizedBox.shrink());
    await fixture.until(() => fixture.lintProcesses().isEmpty,
        'closing the editor reaps its tree');
  }, skip: slowPhp == null);
}

final class _Fixture {
  _Fixture(this.tester, this.scratch, this.workspace, this.source,
      this.settings, this.executable);

  final WidgetTester tester;
  final Directory scratch;
  final Directory workspace;
  final File source;
  final File settings;
  final String executable;
  late CommandService commands;

  static String onDisk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';

  static Future<_Fixture> open(
    WidgetTester tester, {
    required bool trusted,
    String? executable,
    bool onType = false,
  }) async {
    final scratch = Directory.systemTemp.createTempSync('alula-php-lint-');
    final workspace = Directory(p.join(scratch.path, '项目 😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final source = File(p.join(workspace.path, '诊断 😀.php'))
      ..writeAsStringSync(onDisk(_broken));
    final settings = File(p.join(workspace.path, '.vscode', 'settings.json'));
    settings.parent.createSync(recursive: true);
    final fixture = _Fixture(tester, scratch, workspace, source, settings,
        executable ?? p.join(scratch.path, 'missing-php.exe'));
    fixture.configure(onType: onType);
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    if (trusted) {
      await tester
          .runAsync(() => trust.setTrust(workspace.path, trusted: true));
    }
    const id = 453821;
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': id,
            'docs': [
              {'id': id, 'path': source.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1540, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: false,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
        onCommandServiceReady: (service) => fixture.commands = service,
      ),
    ));
    await fixture.until(
      () =>
          fixture.editor.evaluate().isNotEmpty &&
          tester
                  .widget<RustTextInputField>(fixture.editor)
                  .inputWindow
                  .document
                  .id ==
              id,
      'restore PHP document',
    );
    return fixture;
  }

  void configure({bool onType = false, bool enabled = true}) {
    settings.writeAsStringSync(jsonEncode({
      'php.validate.executablePath': executable,
      'php.validate.run': onType ? 'onType' : 'onSave',
      'php.validate.enable': enabled,
      'editor.quickSuggestions': false,
    }));
  }

  AlulaDoc get activeDoc =>
      tester.widget<RustTextInputField>(editor).inputWindow.document;

  Finder get editor => find.byType(RustTextInputField).first;
  Finder get editable =>
      find.descendant(of: editor, matching: find.byType(EditableText)).first;
  TextSelection get selection =>
      tester.widget<EditableText>(editable).controller.selection;

  Finder problem(String text) => find.descendant(
        of: find.byKey(const ValueKey('problems-results-focus')),
        matching: find.textContaining(text, findRichText: true),
      );

  Future<void> tick(int steps) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)));
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> until(bool Function() condition, String reason) async {
    for (var attempt = 0; !condition() && attempt < 500; attempt++) {
      await tick(1);
    }
    expect(condition(), isTrue, reason: reason);
  }

  Future<void> execute(String command) async {
    CommandExecutionStatus? status;
    final pending = commands.execute(command).then((value) => status = value);
    await until(() => status != null, command);
    expect(await pending, CommandExecutionStatus.executed);
  }

  Future<void> edit(String text) async {
    await tester.showKeyboard(editable);
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await tester.pump();
  }

  Future<void> save() => execute('workbench.action.files.save');

  int lintProcessCount() => lintProcesses().length;

  Set<int> lintProcesses({bool executableOnly = false}) => AlulaCore.load()
      .runtime
      .processSnapshot()
      .where((row) =>
          row.label == 'PHP lint' &&
          p.equals(row.workspace ?? '', workspace.path) &&
          (!executableOnly ||
              p.equals(p.basenameWithoutExtension(row.name),
                  p.basenameWithoutExtension(executable))))
      .map((row) => row.pid)
      .toSet();
}
