import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/auxiliary_window_transfer.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:alula_app/workbench/desktop_window.dart';

const _original = 'Line 😀\r\nTail\r\n';
const _bom = [0xef, 0xbb, 0xbf];

/// Run with ALULA_AUXILIARY_EDITOR_SMOKE_DIR set to an isolated directory.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final self = await WindowController.fromCurrentEngine();
  if (AuxiliaryWindowPayload.fromArguments(self.arguments).isAuxiliary) {
    await runAlulaAuxiliaryEngine(self.arguments);
    return;
  }

  final directory = Platform.environment['ALULA_AUXILIARY_EDITOR_SMOKE_DIR'];
  if (directory == null || directory.isEmpty) {
    throw StateError('Missing smoke directory');
  }
  final session = SessionStore(path: '$directory/session.json');
  final file = File('$directory/file.txt');
  file.writeAsBytesSync([..._bom, ...utf8.encode(_original)]);
  _expect(
      session.save({
        'v': 1,
        'focused': 'editor',
        'groups': [
          {
            'region': 'editor',
            'docs': [
              {'id': 7001, 'path': file.path}
            ],
            'active': 7001,
          },
        ],
      }),
      'seed main session');
  final started = Completer<void>();
  final commands = Completer<CommandService>();
  final workbench = GlobalKey();
  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    const WindowOptions(title: 'Alula Auxiliary Editor Smoke'),
    () async => windowManager.show(),
  );
  runApp(MaterialApp(
    home: WorkbenchPage(
      key: workbench,
      windowControls: true,
      layoutStore: LayoutStore(path: '$directory/layout.json'),
      sessionStore: session,
      keybindingsStore: KeybindingsStore(path: '$directory/keybindings.json'),
      onCommandServiceReady: commands.complete,
      onAuxiliaryFocusContextChanged: (snapshot) {
        if (!started.isCompleted) started.complete();
      },
    ),
  ));

  final steps = <String>[];
  try {
    await started.future.timeout(const Duration(seconds: 15));
    await _verify(
      self,
      directory,
      file,
      session,
      workbench,
      await commands.future,
      steps,
    ).timeout(const Duration(seconds: 40));
    File('$directory/result.json').writeAsStringSync(jsonEncode({
      'platform': Platform.operatingSystem,
      'passed': true,
      'steps': steps,
    }));
    exit(0);
  } on Object catch (error, stack) {
    File('$directory/result.json').writeAsStringSync(jsonEncode({
      'platform': Platform.operatingSystem,
      'passed': false,
      'steps': steps,
      'error': '$error',
      'stack': '$stack',
    }));
    exit(1);
  }
}

Future<void> _verify(
  WindowController main,
  String directory,
  File file,
  SessionStore session,
  GlobalKey workbench,
  CommandService commands,
  List<String> steps,
) async {
  final core = AlulaCore.load();
  final decoded = core.workspace.readFileDocument(file.path);
  AlulaDoc? visibleFile;
  await _until(() async {
    try {
      visibleFile = core.retainDocumentView(7001);
      return true;
    } on AlulaException {
      return false;
    }
  }, 'main journal restores the named Rust document');
  final fileDoc = visibleFile!;
  await _sample(directory, 'main');
  final draft = core.openDoc(7002, 'Draft 🦊\r\n');
  draft.setSavepoint('');
  try {
    AuxiliaryWindowPayload payload(AlulaDoc doc) =>
        AuxiliaryWindowPayload.forDocument(
          mainWindowId: main.windowId,
          path: doc == fileDoc ? file.path : null,
          documentId: doc.id,
          sharedDocument: true,
          name: doc == fileDoc ? 'file.txt' : 'Draft',
          text: '',
          dirty: doc.isDirty,
        );
    Map<String, Object?> snapshot(AlulaDoc doc) => payload(doc).toMap()
      ..['version'] = doc.version
      ..['selectionBase'] = 5
      ..['selectionExtent'] = 5;

    Future<WindowController> create(AlulaDoc doc) async {
      final controller = await WindowController.create(
        WindowConfiguration(arguments: payload(doc).toArguments()),
      );
      await controller.show();
      await _until(() async {
        try {
          return await controller.invokeMethod<bool>(
                auxiliaryViewReadyMethod,
                doc.id,
              ) ==
              true;
        } on Object {
          return false;
        }
      }, 'native auxiliary attaches document ${doc.id}');
      return controller;
    }

    await commands.execute('workbench.action.moveEditorToNewWindow');
    final first = (await WindowController.getAll()).singleWhere(
      (window) =>
          AuxiliaryWindowPayload.fromArguments(window.arguments).documentId ==
          fileDoc.id,
    );
    final second = await create(draft);
    await _sample(directory, 'three-windows');
    _expect(first.windowId != second.windowId, 'two distinct native windows');
    steps.add('Both native engines retained the existing Rust documents');

    Future<bool> send(
      WindowController source,
      WindowController destination,
      String group,
      AlulaDoc doc,
    ) async =>
        await destination.invokeMethod<bool>(
          auxiliaryReceiveViewMethod,
          {
            'windowId': source.windowId,
            'group': group,
            'document': snapshot(doc)
          },
        ) ==
        true;

    _expect(await send(second, first, '0', draft), 'append a second tab');
    _expect(await send(first, second, 'new', fileDoc), 'split a second group');
    final groups =
        await second.invokeMethod<List<Object?>>(auxiliaryEditorGroupsMethod);
    _expect(
        groups != null &&
            groups.whereType<Map>().any((group) => group['id'] == '1'),
        'second native window lists its new group');
    _expect(!await send(first, second, 'stale-group', fileDoc),
        'reject a stale target');
    _expect(
        await first.invokeMethod<bool>(auxiliaryViewReadyMethod, draft.id) ==
            true,
        'keep the source after rejection');
    steps.add(
        'Native channels append tabs, create and select groups, and reject stale targets');

    final before = fileDoc.version;
    const edit = TextOp.insert(0, '编辑 ');
    const inverse = TextOp.delete(0, 3);
    fileDoc.apply([edit]);
    await main.invokeMethod<void>(auxiliaryDocumentChangedMethod, {
      'windowId': first.windowId,
      'documentId': fileDoc.id,
      'name': 'file.txt',
      'path': file.path,
      'version': fileDoc.version,
      'before': 0,
      'after': 3,
      'operations': [edit.toJson()],
      'inverse': [inverse.toJson()],
    });

    Future<bool> action(String name, WindowController source) async =>
        await main.invokeMethod<bool>(auxiliaryDocumentActionMethod, {
          'windowId': source.windowId,
          'documentId': fileDoc.id,
          'version': fileDoc.lineOffset(0).version,
          'action': name,
        }) ==
        true;
    _expect(await action('undo', second), 'undo from the shared native view');
    _expect(
        fileDoc.resync().content == decoded.content && fileDoc.version > before,
        'undo kept the Rust identity and restored the buffer');
    _expect(await action('redo', first), 'redo from the original native view');
    _expect(
        fileDoc.resync().content == '编辑 ${decoded.content}', 'redo readback');
    _expect(await action('save', second), 'save from the shared native view');
    _expect(
      file.readAsBytesSync().join(',') ==
          [..._bom, ...utf8.encode('编辑 $_original')].join(','),
      'disk readback preserved BOM, CRLF and the surrogate pair',
    );
    steps.add(
        'Shared document undo, redo and save preserve document ID and exact disk bytes');

    AlulaTitleBar? titleBar;
    void findTitleBar(Element element) {
      if (element.widget case final AlulaTitleBar bar) {
        titleBar = bar;
      } else {
        element.visitChildren(findTitleBar);
      }
    }

    workbench.currentContext!.visitChildElements(findTitleBar);
    final close = titleBar?.closeWindow;
    _expect(close != null, 'main workbench supplies its native close hook');
    var mainCloseRequests = 0;
    await close!(() async => mainCloseRequests++);
    _expect(
        mainCloseRequests == 1, 'main close follows the auxiliary handoffs');
    final survivingWindows = await WindowController.getAll();
    _expect(
      !survivingWindows.any((window) =>
          window.windowId == first.windowId ||
          window.windowId == second.windowId),
      'both auxiliary native windows close before the owner',
    );
    await _until(() async {
      final groups = session.tryLoad()?['groups'];
      if (groups is! List) return false;
      final docs = groups
          .whereType<Map>()
          .expand((group) => (group['docs'] as List).whereType<Map>());
      return docs.any(
              (doc) => doc['id'] == fileDoc.id && doc['path'] == file.path) &&
          docs.any(
              (doc) => doc['id'] == draft.id && doc['text'] == 'Draft 🦊\r\n');
    }, 'journal readback contains the named file and dirty draft');
    await _sample(directory, 'after-handoff');
    steps.add(
        'Both native windows close after handoff and the main journal retains the file and draft');
  } finally {
    draft.close();
    fileDoc.close();
  }
}

void _expect(bool condition, String description) {
  if (!condition) throw StateError(description);
}

Future<void> _until(Future<bool> Function() test, String description) async {
  final deadline = DateTime.now().add(const Duration(seconds: 6));
  while (DateTime.now().isBefore(deadline)) {
    if (await test()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  throw TimeoutException(description);
}

Future<void> _sample(String directory, String phase) async {
  final sampler = Platform.environment['ALULA_AUXILIARY_EDITOR_MEM_PROBE'];
  if (sampler == null) return;
  final result = await Process.run(sampler, ['tree', '--pid', '$pid']);
  if (result.exitCode != 0) throw StateError('Memory probe failed at $phase');
  File('$directory/memory-$phase.json')
      .writeAsStringSync(result.stdout as String);
}
