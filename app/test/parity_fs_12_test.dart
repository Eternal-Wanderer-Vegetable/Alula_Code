import 'dart:async';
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

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets('renamed and deleted roots stay configured and can reconnect',
      (tester) async {
    final fixture = _Fixture(tester);
    final config = File(p.join(fixture.temp.path, 'sample.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': fixture.first.path, 'name': 'Recoverable root'},
          {'path': fixture.second.path, 'name': 'Healthy root'},
        ],
      }));
    await fixture.mount(config.path);
    await fixture.editFirst();
    await fixture.startSearch();
    await fixture.waitForIo(() => false, attempts: 6);

    final movedPath = p.join(fixture.temp.path, 'renamed');
    fixture.first.renameSync(movedPath);
    await fixture
        .waitForIo(() => find.textContaining('无法读取').evaluate().isNotEmpty);
    expect(find.text('Recoverable root'), findsOneWidget);
    expect(find.text('Healthy root'), findsOneWidget);
    expect(fixture.node(fixture.secondFile), findsOneWidget);
    expect(fixture.node(fixture.firstFile), findsNothing);
    expect(fixture.activeText, 'unsaved 🐙');
    expect(fixture.searchWorkers.single.kills, 1);

    final survivor = File(p.join(fixture.second.path, 'still-watched.txt'))
      ..writeAsStringSync('healthy');
    await fixture.waitForIo(() => fixture.node(survivor).evaluate().isNotEmpty);
    expect(fixture.node(survivor), findsOneWidget);

    Directory(movedPath).renameSync(fixture.first.path);
    await fixture
        .waitForIo(() => fixture.node(fixture.firstFile).evaluate().isNotEmpty);
    expect(fixture.node(fixture.firstFile), findsOneWidget);
    expect(fixture.activeText, 'unsaved 🐙');
    expect(fixture.firstFile.readAsStringSync(), 'first');

    fixture.first.deleteSync(recursive: true);
    await fixture
        .waitForIo(() => fixture.node(fixture.firstFile).evaluate().isEmpty);
    expect(fixture.node(fixture.firstFile), findsNothing);
    expect(find.text('Recoverable root'), findsOneWidget);
    expect(fixture.node(survivor), findsOneWidget);

    // Reopen the saved session while its first root is still unavailable.
    await fixture.unmount();
    await fixture.mount();
    expect(fixture.activeText, 'unsaved 🐙');
    expect(fixture.node(survivor), findsOneWidget);
    fixture.first.createSync();
    fixture.firstFile.writeAsStringSync('changed while offline');
    await fixture
        .waitForIo(() => fixture.node(fixture.firstFile).evaluate().isNotEmpty);
    expect(fixture.node(fixture.firstFile), findsOneWidget);
    expect(fixture.activeText, 'unsaved 🐙');
    expect(fixture.firstFile.readAsStringSync(), 'changed while offline');
    await fixture.unmount();
  });

  testWidgets(
      'switch cancellation and target loss leave the old workspace live',
      (tester) async {
    final fixture = _Fixture(tester);
    await fixture.mount(fixture.first.path);
    await fixture.editFirst();
    final realLsp = Platform.environment['ALULA_FS12_REAL_LSP'] == '1';
    List<AlulaManagedProcess> oldLanguageServers() => AlulaCore.load()
        .runtime
        .processSnapshot()
        .where((entry) =>
            entry.kind == 'languageServer' &&
            entry.workspace == fixture.first.path)
        .toList();
    if (realLsp) {
      File(p.join(fixture.first.path, 'Cargo.toml')).writeAsStringSync(
        '[package]\nname = "fs12-fixture"\nversion = "0.0.0"\nedition = "2024"\n',
      );
      final src = Directory(p.join(fixture.first.path, 'src'))..createSync();
      File(p.join(src.path, 'lib.rs'))
          .writeAsStringSync('pub fn fixture() {}\n');
      final start = fixture.commands.execute('lsp.start');
      await fixture.waitForIo(() => oldLanguageServers().isNotEmpty,
          attempts: 600);
      await start;
      expect(oldLanguageServers(), isNotEmpty);
    }

    await fixture.switchTo(fixture.second.path, decision: 'cancel');
    expect(fixture.activeText, 'unsaved 🐙');
    expect(fixture.node(fixture.firstFile), findsOneWidget);
    if (realLsp) expect(oldLanguageServers(), isNotEmpty);

    await fixture.switchTo(
      fixture.second.path,
      decision: 'discard',
      beforeDecision: () => fixture.second.deleteSync(recursive: true),
    );
    expect(fixture.activeText, 'unsaved 🐙');
    expect(fixture.node(fixture.firstFile), findsOneWidget);
    expect(fixture.firstFile.readAsStringSync(), 'first');

    final afterCancel = File(p.join(fixture.first.path, 'after-cancel.txt'))
      ..writeAsStringSync('still watching');
    await fixture
        .waitForIo(() => fixture.node(afterCancel).evaluate().isNotEmpty);
    expect(fixture.node(afterCancel), findsOneWidget);

    fixture.second.createSync();
    fixture.secondFile.writeAsStringSync('second');
    await fixture.switchTo(fixture.second.path, decision: 'discard');
    expect(fixture.activeText, isNull);
    expect(fixture.node(fixture.firstFile), findsNothing);
    expect(fixture.node(fixture.secondFile), findsOneWidget);
    if (realLsp) {
      await fixture.waitForIo(() => oldLanguageServers().isEmpty);
      expect(oldLanguageServers(), isEmpty);
    }
    await fixture.unmount();
  });
}

class _Fixture {
  _Fixture(this.tester) {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await unmount();
      await tester.runAsync(() => temp.delete(recursive: true));
    });
  }

  final WidgetTester tester;
  final temp = Directory.systemTemp.createTempSync('alula-fs-12-');
  late final first = Directory(p.join(temp.path, 'first'))..createSync();
  late final second = Directory(p.join(temp.path, 'second'))..createSync();
  late final firstFile = File(p.join(first.path, 'first.txt'))
    ..writeAsStringSync('first');
  late final secondFile = File(p.join(second.path, 'second.txt'))
    ..writeAsStringSync('second');
  late final session = SessionStore(path: p.join(temp.path, 'session.json'));
  late CommandService commands;
  final searchWorkers = <_SearchProcess>[];

  Finder node(File file) => find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key == ValueKey('explorer-node:${file.path}') ||
            key == ValueKey((file.parent.path, file.path));
      });

  String? get activeText {
    final editor = find.byType(RustTextInputField);
    if (editor.evaluate().isEmpty) return null;
    return tester
        .widget<RustTextInputField>(editor)
        .inputWindow
        .document
        .resync()
        .content;
  }

  Future<void> mount([String? path]) async {
    // Materialize both fixture files before the initial Explorer listing.
    expect(firstFile.path, isNot(secondFile.path));
    final trust = WorkspaceTrustStore(applicationDataDirectory: temp.path);
    if (path != null && Platform.environment['ALULA_FS12_REAL_LSP'] == '1') {
      await tester.runAsync(() => trust.setTrust(path, trusted: true));
    }
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: path,
        workspaceTrustStore: trust,
        workspaceWindowLauncher: (_, {additionalFiles}) async {},
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        sessionStore: session,
        searchProcessStarter: (_, arguments, {workingDirectory}) async {
          expect(workingDirectory, first.path);
          final process = _SearchProcess();
          if (arguments.first == '--version') {
            process.finish(0);
          } else {
            searchWorkers.add(process);
          }
          return process;
        },
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  Future<void> waitForIo(bool Function() ready, {int attempts = 60}) async {
    for (var i = 0; i < attempts && !ready(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> editFirst() async {
    await tester.tap(node(firstFile));
    await tester.pumpAndSettle();
    await commands.execute(focusActiveEditorGroupCommandId);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('unsaved 🐙');
    await tester.pumpAndSettle();
    expect(activeText, 'unsaved 🐙');
  }

  Future<void> startSearch() async {
    await commands.execute('view.search');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('search-input')), 'needle');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await waitForIo(() => searchWorkers.isNotEmpty);
    expect(searchWorkers, hasLength(1));
    await commands.execute('workbench.view.explorer');
    await tester.pump();
  }

  Future<void> switchTo(String path,
      {required String decision, VoidCallback? beforeDecision}) async {
    final opening = commands.execute('file.openFolder');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.labelText == '文件夹路径'),
      path,
    );
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('editor-close-dirty-dialog')),
        findsOneWidget);
    beforeDecision?.call();
    await tester.tap(find.byKey(ValueKey('editor-close-$decision')));
    await tester.pumpAndSettle();
    await opening;
  }
}

class _SearchProcess implements Process {
  final _out = StreamController<List<int>>();
  final _err = StreamController<List<int>>();
  final _exit = Completer<int>();
  int kills = 0;

  @override
  int get pid => 2000000000;

  @override
  Stream<List<int>> get stdout => _out.stream;

  @override
  Stream<List<int>> get stderr => _err.stream;

  @override
  IOSink get stdin => throw UnsupportedError('Search has no stdin');

  @override
  Future<int> get exitCode => _exit.future;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    kills++;
    if (_exit.isCompleted) return false;
    finish(-1);
    return true;
  }

  void finish(int code) {
    unawaited(_out.close());
    unawaited(_err.close());
    _exit.complete(code);
  }
}
