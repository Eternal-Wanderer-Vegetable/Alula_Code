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

void main() {
  setUp(mockNativeDragDrop);
  final native = Directory(p.join('..', 'scripts', 'html-language-server',
              'node_modules', 'vscode-json-languageservice'))
          .existsSync() &&
      File(p.join(
              'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
          .existsSync();

  testWidgets('remote JSON validation leaves edits and saves independent',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-json-remote-');
    final profile = p.join(scratch.path, 'profile');
    final root = p.join(scratch.path, 'work');
    final settings = File(p.join(root, '.vscode', 'settings.json'))
      ..parent.createSync(recursive: true);
    void configure(bool enabled) => settings.writeAsStringSync(jsonEncode({
          'json.schemaDownload.enable': enabled,
          'json.format.enable': enabled,
          'editor.quickSuggestions': false,
          'editor.wordBasedSuggestions': 'off',
        }));
    configure(true);
    final server = (await tester
        .runAsync(() => HttpServer.bind(InternetAddress.loopbackIPv4, 0)))!;
    final served = <String>[];
    final conditional = <String?>[];
    final held = <HttpResponse>[];
    var stall = true;
    var mode = 'remote-ok';
    server.listen((request) {
      served.add(request.uri.path);
      final previous = request.headers.value(HttpHeaders.ifNoneMatchHeader);
      conditional.add(previous);
      final response = request.response;
      switch (request.uri.path) {
        case '/schema':
          response.statusCode = HttpStatus.found;
          response.headers.set(HttpHeaders.locationHeader, '/schemas/main');
        case '/schemas/main':
          if (stall) {
            held.add(response);
            return;
          }
          response.headers.set(HttpHeaders.etagHeader, '"fixture"');
          if (previous == '"fixture"') {
            response.statusCode = HttpStatus.notModified;
          } else {
            response.write(jsonEncode({
              'properties': {
                'mode': {r'$ref': './mode'},
              },
            }));
          }
        case '/schemas/mode':
          response.headers.set(HttpHeaders.etagHeader, '"$mode"');
          response.write(jsonEncode({
            'enum': [mode],
          }));
        default:
          response.statusCode = HttpStatus.notFound;
      }
      response.close();
    });
    final uri = 'http://127.0.0.1:${server.port}/schema';
    final source = '{\n  "\$schema": "$uri",\n  "mode": "old 😀"\n}\n';
    String disk(String text) => '\uFEFF${text.replaceAll('\n', '\r\n')}';
    final file = File(p.join(root, 'remote.json'))
      ..writeAsStringSync(disk(source));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile);
    await tester.runAsync(() => trust.setTrustForPaths([root], trusted: true));
    final session = SessionStore(path: p.join(profile, 'session.json'))
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    final keys = KeybindingsStore(path: p.join(profile, 'keys.json'));
    final core = AlulaCore.load();

    tester.view.physicalSize = const Size(1560, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await server.close(force: true);
        await deleteWatchedFixture(scratch);
      });
    });

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: keys,
        recentHistoryPath: p.join(profile, 'recent.json'),
      ),
    ));

    Future<void> until(bool Function() ready, String reason) async {
      for (var count = 0; count < 400 && !ready(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(ready(), isTrue, reason: reason);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? result;
      final pending = commands.execute(id).then((value) => result = value);
      await until(() => result != null, id);
      expect(await pending, CommandExecutionStatus.executed);
    }

    final tab = find.text('remote.json').hitTestable();
    await until(
        () => tab.evaluate().isNotEmpty, 'Explorer displays remote.json');
    await tester.tap(tab.first);
    await until(() => held.isNotEmpty, 'the first redirected response is held');
    expect(served, ['/schema', '/schemas/main']);
    final field = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: field, matching: find.byType(EditableText)).first;
    final document =
        tester.widget<RustTextInputField>(field).inputWindow.document;
    bool hasFormatter() =>
        commands.context['editorHasDocumentFormattingProvider'] == true;
    bool hasDiagnostic(String text) => core.lsp.diagnostics(document.id).any(
          (item) => (item['message'] as String).contains(text),
        );
    await until(hasFormatter, 'initial resource setup supplies a formatter');
    final edited = source.replaceFirst('old 😀', 'saved 😀');
    await tester.enterText(editable, edited);
    await until(
        () => document.resync().content == edited, 'edited Rust buffer');
    await execute(saveFileCommandId);
    final expected = base64Encode(utf8.encode(disk(edited)));
    await until(() => base64Encode(file.readAsBytesSync()) == expected,
        'saved while the response remains held');
    expect(served, ['/schema', '/schemas/main']);

    configure(false);
    await until(
        () => !hasFormatter(), 'disabled settings reached the document');
    expect(core.lsp.diagnostics(document.id), isEmpty);
    expect(served, ['/schema', '/schemas/main']);

    stall = false;
    configure(true);
    await until(hasFormatter, 're-enabled settings reached the document');
    try {
      await until(() => hasDiagnostic('remote-ok'),
          'resource re-enable resolves redirected relative reference');
    } finally {
      printOnFailure(
          'Requests $served. Diagnostics ${core.lsp.diagnostics(document.id)}');
    }
    expect(served, [
      '/schema',
      '/schemas/main',
      '/schema',
      '/schemas/main',
      '/schemas/mode'
    ]);
    expect(conditional, everyElement(isNull));

    final cache = Directory(
        p.join(p.dirname(keys.userSettingsPath), 'cache', 'json-schemas'));
    expect(cache.listSync().whereType<File>().length, 2);
    configure(false);
    await until(() => !hasFormatter() && !hasDiagnostic('remote-ok'),
        'download disable clears the previous remote diagnostic');
    expect(served.length, 5);
    mode = 'remote-new';
    configure(true);
    await until(() => hasDiagnostic('remote-new'),
        'ETag revalidation updates the referenced diagnostic');
    expect(served.skip(5), ['/schema', '/schemas/main', '/schemas/mode']);
    expect(conditional.skip(5), [null, '"fixture"', '"remote-ok"']);

    await execute('json.clearCache');
    await until(() => served.length == 11, 'clear revalidates the open schema');
    expect(served.skip(8), ['/schema', '/schemas/main', '/schemas/mode']);
    expect(conditional.skip(8), everyElement(isNull));
    expect(File(p.join(cache.path, 'generation')).existsSync(), isTrue);
    expect(file.readAsBytesSync(), utf8.encode(disk(edited)));
    debugPrint('Remote schema workbench (path, If-None-Match): ${jsonEncode([
          for (var index = 0; index < served.length; index++)
            [served[index], conditional[index]],
        ])}');

    await tester.pumpWidget(const SizedBox.shrink());
    await until(
        () =>
            core.lsp
                .workspaceStatus(root, family: WorkspaceLspFamily.json)
                .state ==
            'idle',
        'the workspace releases its JSON service');
  }, skip: !native);
}
