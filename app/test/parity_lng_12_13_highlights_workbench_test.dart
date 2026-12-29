import 'dart:convert';
import 'dart:io';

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
  final native =
      Directory(p.join('..', 'scripts', 'html-language-server', 'node_modules'))
              .existsSync() &&
          File(p.join('native', 'tsserver',
                  Platform.isWindows ? 'node.exe' : 'node'))
              .existsSync();
  const read = Color(0x55123456);
  const write = Color(0x55654321);
  const textual = Color(0x55336699);
  const sources = {
    'txt':
        'Sample workspace\nSecond line\nSample Sampled sample 🌟 Sample_sample Sample',
    'html': '🌟<section>section<section>section</section></section>',
    'css': '/*🌟*/.item {}\n.item { content: ".item"; } /* .item */',
    'md': '[text][b]\n\n[b]: ./notes.md\n',
  };
  for (final MapEntry(key: ext, value: source) in sources.entries) {
    testWidgets('document highlights follow the active $ext buffer',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-word-');
      final root = Directory(p.join(scratch.path, 'site'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      final bytes = utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}');
      final file = File(p.join(root.path, 'test.$ext'))
        ..writeAsBytesSync(bytes);
      void settings(String mode, {bool markdown = false}) {
        File(p.join(profile.path, 'settings.json'))
            .writeAsStringSync(jsonEncode({
          'editor.occurrencesHighlight': mode,
          'editor.occurrencesHighlightDelay': 80,
          'editor.quickSuggestions': false,
          'markdown.occurrencesHighlight.enabled': markdown,
          'workbench.colorCustomizations': {
            'editor.wordHighlightBackground': '#12345655',
            'editor.wordHighlightStrongBackground': '#65432155',
            'editor.wordHighlightTextBackground': '#33669955',
            'editorOverviewRuler.wordHighlightTextForeground': '#446688cc',
          }
        }));
      }

      settings('singleFile');
      final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
      await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({
          'v': 1,
          'workspace': root.path,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 569,
              'docs': [
                {'id': 569, 'path': file.path}
              ]
            }
          ],
        });
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(scratch));
      });
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      )));
      final field = find.byType(RustTextInputField);
      final edit =
          find.descendant(of: field, matching: find.byType(EditableText));
      RustTextInputField editor() => tester.widget<RustTextInputField>(field);
      Future<void> until(bool Function() ready, String reason) async {
        for (var i = 0; i < 400 && !ready(); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 18));
        }
        expect(ready(), isTrue, reason: reason);
      }

      await until(
          () =>
              edit.evaluate().isNotEmpty &&
              (ext == 'txt' ||
                  commands.context['editorHasReferenceProvider'] == true),
          '$ext editor attached');
      final doc = editor().inputWindow.document;
      expect(doc.resync().content, source);
      Future<void> place(int offset, {String? text}) async {
        await tester.showKeyboard(edit);
        tester.testTextInput.updateEditingValue(TextEditingValue(
            text: text ?? source,
            selection: TextSelection.collapsed(offset: offset)));
        await tester.pump();
        await tester.pump();
      }

      List<(int, int, Color?)> marks() => [
            for (final range in editor().rangeDecorations)
              if (range.backgroundColor == textual ||
                  range.backgroundColor == read ||
                  range.backgroundColor == write)
                (range.startUtf16, range.endUtf16, range.backgroundColor),
          ];
      Future<void> verify(List<(int, int, Color)> expected) async {
        await until(
            () =>
                marks().length == expected.length &&
                (expected.isEmpty || marks().first == expected.first),
            '$ext expected $expected');
        expect(marks(), expected);
      }

      if (ext == 'txt') {
        final last = source.lastIndexOf('Sample');
        final samples = [
          (0, 6, textual),
          (29, 35, textual),
          (last, last + 6, textual)
        ];
        await place(0);
        await verify(samples);
        expect(
          editor().rangeDecorations
              .where((range) => range.backgroundColor == textual)
              .map((range) => range.overviewRulerColor),
          everyElement(const Color(0xcc446688)),
        );
        await place(7);
        await tester.pump(const Duration(milliseconds: 20));
        expect(marks(), isEmpty);
        await place(6);
        await verify(samples);
        final emoji = source.indexOf('🌟');
        await place(emoji);
        await verify([(emoji, emoji + 2, textual)]);
        tester
            .state<RustTextInputFieldState>(field)
            .setSelection(const TextSelection(baseOffset: 0, extentOffset: 8));
        await tester.pump(const Duration(milliseconds: 180));
        expect(marks(), isEmpty);
        await place(last);
        await verify(samples);
        settings('off');
        await verify([]);
        settings('singleFile');
        await verify(samples);
      } else if (ext == 'html') {
        await place(4);
        await verify([(3, 10, read), (46, 53, read)]);
        await place(21);
        await tester.pump(const Duration(milliseconds: 20));
        expect(marks(), isEmpty);
        await place(13);
        await tester.pump(const Duration(milliseconds: 200));
        expect(marks(), isEmpty,
            reason: 'ordinary text is not a matching HTML element');
        await place(21);
        await verify([(19, 26, read), (36, 43, read)]);
        final draft = '🦊$source';
        await place(23, text: draft);
        await verify([(21, 28, read), (38, 45, read)]);
        expect(doc.isDirty, isTrue);
        await commands.execute('editor.undo');
        await until(
            () => doc.resync().content == source && !doc.isDirty, 'one undo');
      } else if (ext == 'css') {
        await place(8);
        await verify([(6, 11, write), (15, 20, write)]);
        settings('off');
        await verify([]);
        settings('multiFile');
        await verify([(6, 11, write), (15, 20, write)]);
        await commands.execute('workbench.action.editor.changeLanguageMode',
            arguments: 'plaintext');
        await place(8);
        await verify([
          for (final match in 'item'.allMatches(source))
            (match.start, match.end, textual),
        ]);
        await commands.execute('workbench.action.editor.changeLanguageMode',
            arguments: 'css');
        await verify([(6, 11, write), (15, 20, write)]);
      } else {
        await place(7);
        await tester.pump(const Duration(milliseconds: 180));
        expect(marks(), isEmpty);
        settings('singleFile', markdown: true);
        await verify([(7, 8, read), (12, 13, write)]);
        settings('singleFile');
        await verify([]);
      }
      expect(doc.resync().content, source);
      expect(doc.isDirty, isFalse);
      expect(file.readAsBytesSync(), bytes);
    }, skip: ext != 'txt' && !native);
  }
}
