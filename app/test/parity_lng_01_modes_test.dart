import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/editor_highlight_tokens.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

typedef _Json = Map<String, dynamic>;

void main() {
  setUp(mockNativeDragDrop);
  _Json load(String path) => jsonDecode(File(path).readAsStringSync()) as _Json;
  final recognition =
      load('../tools/vscode-parity/fixtures/lng-01/recognition.json')['cases']
          as _Json;
  final cases =
      load('test/fixtures/parity_lng_02_colors.json')['cases'] as _Json;
  final manifests =
      load('../docs/plans/vscode-builtin-manifests.json')['manifests'] as List;
  final labels = <String, String>{};
  final grammar = <String, String>{};
  final rootScope = <String, String>{};
  for (final manifest in manifests.cast<_Json>()) {
    for (final entry in (manifest['languages'] as List).cast<_Json>()) {
      final aliases = entry['aliases'] as List?;
      if (aliases != null && aliases.isNotEmpty) {
        labels[entry['id'] as String] = aliases.first as String;
      }
    }
    // The last declaration for the language wins (notably C++ and PHP).
    final grammars = (manifest['grammars'] as List).cast<_Json>();
    for (final (index, entry) in grammars.indexed) {
      final id = entry['language'];
      if (id is String) {
        grammar[id] = "${manifest['path']}#/contributes/grammars/$index";
        rootScope[id] = entry['scopeName'] as String;
      }
    }
  }
  final report = Platform.environment['ALULA_LNG_MODE_REPORT'];
  final ids = recognition.keys.toList();
  const batchSize = 10;
  for (var start = 0; start < ids.length; start += batchSize) {
    final batch = ids.skip(start).take(batchSize).toList();
    testWidgets('LNG modes ${batch.first} to ${batch.last} open and restore',
        (tester) async {
      expect(recognition, hasLength(74));
      expect(grammar, hasLength(72));
      final home = Directory.systemTemp.createTempSync('alula-modes-');
      final root = Directory(p.join(home.path, 'workspace'))..createSync();
      tester.view.physicalSize = const Size(1500, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Future<void> unmount() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }

      addTearDown(() async {
        await unmount();
        await tester.runAsync(() => deleteWatchedFixture(home));
      });

      final files = <String, File>{};
      final text = <String, String>{};
      final associations = <String, String>{};
      List<int> bytes(String id) =>
          utf8.encode('\uFEFF${text[id]!.replaceAll('\n', '\r\n')}');
      for (final id in batch) {
        final fixture = recognition[id] as _Json;
        final name = fixture['path'] as String? ?? '$id.alula-mode';
        if (fixture['registeredId'] == true) {
          // These four registered IDs have no path rule or picker label.
          associations[name] = id;
        }
        final prefix = fixture['firstLine'] as String?;
        final sample = cases[grammar[id]]?['source'] as String? ?? '# $id\n';
        text[id] = [
          if (prefix != null) prefix.replaceFirst('\uFEFF', ''),
          sample.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n'),
          if (id == 'markdown') r'Math $x^2$ and `$literal$`.',
          '👩‍💻 e\u0301 $id',
          '',
        ].join('\n');
        files[id] = File(p.joinAll([root.path, id, ...name.split('/')]))
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(bytes(id));
      }
      String path(String name) => p.join(home.path, name);
      File(path('settings.json')).writeAsStringSync(jsonEncode({
        'window.title': r'${activeEditorLanguageId}',
        'files.associations': associations,
        'workbench.editor.languageDetection': false,
        'editor.semanticHighlighting.enabled': false,
        // Request no minimap. This fixture measures syntax, not minimap readiness.
        'editor.minimap.enabled': false,
        'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
      }));

      late CommandService commands;
      Future<void> launch() async {
        await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
            autoFolder: root.path,
            useDesktopStartupEditor: true,
            layoutStore: LayoutStore(path: path('layout.json')),
            sessionStore: SessionStore(path: path('session.json')),
            keybindingsStore: KeybindingsStore(path: path('keys.json')),
            recentHistoryPath: path('recent.json'),
            onCommandServiceReady: (service) => commands = service,
          ),
        ));
        await tester.pumpAndSettle();
      }

      final editor = find.byType(RustTextInputField);
      RustTextInputField field() => tester.widget<RustTextInputField>(editor);
      AlulaStatusBar status() =>
          tester.widget<AlulaStatusBar>(find.byType(AlulaStatusBar));
      Future<void> execute(String command, [String? argument]) async {
        expect(await commands.execute(command, arguments: argument),
            CommandExecutionStatus.executed,
            reason: '$command $argument');
        await tester.pumpAndSettle();
      }

      void expectMode(String id) {
        expect(field().languageId, id, reason: 'editor language $id');
        expect(
            tester
                .widget<AlulaTitleBar>(find.byType(AlulaTitleBar))
                .windowTitle,
            id,
            reason: 'title $id');
        expect(status().languageLabel,
            id == 'plaintext' ? 'Plain Text' : labels[id] ?? id,
            reason: 'status $id');
      }

      Future<_Json> observe(String id) async {
        expectMode(id);
        expect(status().encodingLabel, 'UTF-8 BOM', reason: id);
        expect(status().lineEndingLabel, 'CRLF', reason: id);
        final doc = field().inputWindow.document;
        expect(doc.resync().content, text[id], reason: id);
        expect(files[id]!.readAsBytesSync(), bytes(id), reason: id);
        // An asynchronous local syntax request completes with a version, even
        // if it returns an empty list. No request leaves the sentinel at -1.
        expect(supportsLocalEditorSyntax(id), grammar.containsKey(id),
            reason: id);
        if (grammar.containsKey(id)) {
          for (var attempt = 0;
              attempt < 200 && field().syntaxVersion != doc.version;
              attempt++) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 20)));
            await tester.pump(const Duration(milliseconds: 25));
          }
          expect(field().syntaxVersion, doc.version, reason: id);
          expect(field().syntaxTokens, isNotEmpty, reason: id);
        } else {
          expect(field().syntaxVersion, -1, reason: id);
          expect(field().syntaxTokens, isEmpty, reason: id);
        }
        final tokens = field().syntaxTokens;
        var previousEnd = 0;
        for (final token in tokens) {
          final start = token['start_utf16'] as int;
          final end = token['end_utf16'] as int;
          expect(start >= previousEnd && start < end && end <= text[id]!.length,
              isTrue,
              reason: '$id [$start,$end)');
          expect((token['scopes'] as List).first, rootScope[id], reason: id);
          previousEnd = end;
        }
        final languages = tokens
            .map((token) => token['language_id'])
            .whereType<String>()
            .toSet();
        if (id == 'html') {
          expect(languages, containsAll(['html', 'javascript', 'css']));
        }
        if (id == 'markdown') {
          expect(languages, containsAll(['markdown', 'javascript', 'latex']));
        }
        return {
          'label': status().languageLabel,
          'version': doc.version,
          'syntaxVersion': field().syntaxVersion,
          'tokens': tokens.length,
          'languages': languages.toList()..sort(),
        };
      }

      await launch();
      final opened = <String, _Json>{};
      final pending = <String, String>{};
      for (final id in batch) {
        final opening = commands.execute('workbench.action.files.openFile');
        await tester.pumpAndSettle();
        await tester.enterText(
            find.descendant(
                of: find.byType(AlertDialog), matching: find.byType(TextField)),
            files[id]!.path);
        await tester.tap(find.widgetWithText(FilledButton, '打开'));
        await tester.pumpAndSettle();
        expect(await opening, CommandExecutionStatus.executed, reason: id);
        await execute('workbench.action.pinEditor');
        opened[id] = await observe(id);
        final doc = field().inputWindow.document;
        final version = doc.version;
        pending[text[id]!] = id;
        // A transient manual change must not write the document. On re-opening
        // the workspace Alula derives the mode again from the saved resource.
        await tester.tap(find.byKey(const ValueKey('rust-bounded-text-input')));
        await tester.pumpAndSettle();
        await execute(
            'workbench.action.editor.changeLanguageMode', 'plaintext');
        expectMode('plaintext');
        expect(field().syntaxTokens, isEmpty, reason: id);
        expect(doc.version, version, reason: id);
        expect(doc.resync().content, text[id], reason: id);
      }
      expect(pending, hasLength(batch.length));
      await unmount();
      await launch();
      // Identify each sample by its full contents, independent of transient
      // document IDs, MRU and tab ordering.
      for (var i = 0; i < batch.length; i++) {
        final doc = field().inputWindow.document;
        final id = pending.remove(doc.resync().content);
        expect(id, isNotNull, reason: 'restored document ${doc.id}');
        final restored = await observe(id!);
        expect(restored, opened[id], reason: id);
        if (report != null && report.isNotEmpty) {
          final row = jsonEncode({
            'id': id,
            'input': recognition[id]['registeredId'] == true
                ? 'files.associations'
                : recognition[id]['firstLine'] == null
                    ? 'path'
                    : 'firstLine',
            'grammar': grammar[id],
            'open': opened[id],
            'switched': 'plaintext',
            'restored': restored,
          });
          File(report).writeAsStringSync('$row\n', mode: FileMode.append);
        }
        await execute('workbench.action.closeActivePinnedEditor');
      }
      expect(pending, isEmpty);
    });
  }
}
