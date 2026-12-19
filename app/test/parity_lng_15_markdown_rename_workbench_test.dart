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
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

enum _Policy { prompt, always, never }

void main() {
  setUp(mockNativeDragDrop);
  final server = p.join('..', 'scripts', 'html-language-server');
  final native = Directory(
              p.join(server, 'node_modules', 'vscode-markdown-languageservice'))
          .existsSync() &&
      File(p.join(
              'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
          .existsSync();
  final policies = ValueVariant(_Policy.values.toSet());
  testWidgets('Markdown rename and Explorer moves share transactional history',
      (tester) async {
    final policy = policies.currentValue!;
    final data = jsonDecode(
        File(p.join(server, 'fixtures', 'markdown_link_moves.json'))
            .readAsStringSync()) as Map<String, Object?>;
    final scratch = Directory.systemTemp.createTempSync('alula-mdrename-ui-');
    final root = Directory(p.join(scratch.path, '文档😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File file(String relative) =>
        File(p.joinAll([root.path, ...relative.split('/')]));
    final texts = (data['files']! as Map).cast<String, String>();
    for (final entry in texts.entries) {
      file(entry.key)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(entry.value);
    }
    final guidePath = data['guide']! as String;
    final chapterPath = data['chapter']! as String;
    final otherPath = data['other']! as String;
    final original = texts[guidePath]!.substring(1);
    final chapter = file(chapterPath);
    final other = file(otherPath);
    final guide = file(guidePath);
    final imageMove = (data['imageMove']! as Map).cast<String, String>();
    final image = file(imageMove['from']!);
    final destination = file(imageMove['to']!).parent;
    final moved = File(p.join(destination.path, p.basename(image.path)));
    const encodedImage = 'Image%20%E5%9B%BE.png';
    const updatedImage = '<./media/deep/Image 图.png>';
    final draft = '$original\r\n😀 unsaved draft\r\n';
    const guideId = 452901;
    const chapterId = 452902;

    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'editor.quickSuggestions': false,
      'markdown.updateLinksOnFileMove.enabled': policy.name,
    }));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': guideId,
            'docs': [
              if (policy != _Policy.always) {'id': guideId, 'path': guide.path},
              if (policy == _Policy.prompt)
                {'id': chapterId, 'path': chapter.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1560, 1100);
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
      ),
    ));

    Future<void> until(bool Function() predicate, String reason) async {
      for (var attempt = 0; !predicate() && attempt < 440; attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 16)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(predicate(), isTrue, reason: reason);
    }

    final core = AlulaCore.load();
    final editor = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    AlulaDoc active() =>
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    Finder row(FileSystemEntity entry) =>
        find.byKey(ValueKey('explorer-node:${entry.path}'));
    const previewPrefix = 'workbench-bulk-edit-preview';
    Finder previewKey(String suffix) =>
        find.byKey(ValueKey('$previewPrefix-$suffix'));
    final preview = previewKey('dialog');
    final tree = find.byKey(const ValueKey('explorer-tree-focus'));
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    Future<void> shortcut(LogicalKeyboardKey key) async {
      tester.widget<Focus>(tree).focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }

    AlulaDoc? liveGuide;
    String? draftText() => liveGuide?.resync().content;
    if (policy != _Policy.always) {
      await until(
          () =>
              editor.evaluate().isNotEmpty &&
              active().id == guideId &&
              core.lsp.hasRenameProvider(guideId),
          'attach Markdown to the guide');
      liveGuide = active();
      await tester.showKeyboard(editable);
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      ));
      await until(
          () => draftText() == draft, 'keep an unsaved Markdown buffer');
    }

    Future<void> symbolRename(String text, String placeholder, String newName,
        String expected) async {
      await tester.showKeyboard(editable);
      final value = tester.widget<EditableText>(editable).controller.value;
      tester.testTextInput.updateEditingValue(value.copyWith(
        selection:
            TextSelection.collapsed(offset: value.text.indexOf(text) + 3),
      ));
      await tester.pump();
      final operation = commands.execute('editor.action.rename');
      final name = find.widgetWithText(TextField, '重命名符号');
      await until(() => name.evaluate().isNotEmpty, 'open semantic rename');
      expect(tester.widget<TextField>(name).controller!.text, placeholder);
      await tester.enterText(name, newName);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(
          () => preview.evaluate().isNotEmpty, 'preview semantic rename');
      await tester.tap(previewKey('apply'));
      await until(
          () => draftText()!.contains(expected), 'apply cross-file rename');
      expect(await operation, CommandExecutionStatus.executed);
      await until(
          () => preview.evaluate().isEmpty, 'close the applied preview');
      expect(await commands.execute('editor.undo'),
          CommandExecutionStatus.executed);
      await until(() => draftText() == draft, 'undo the cross-file rename');
    }

    if (policy == _Policy.prompt) {
      await tester.tap(find.byKey(const ValueKey('tab-$chapterId')));
      await until(
          () =>
              active().id == chapterId && core.lsp.hasRenameProvider(chapterId),
          'activate the target heading');
      await symbolRename(
          'Old Heading', 'Old Heading', 'Fresh Heading', '#fresh-heading');
      await tester.tap(find.byKey(const ValueKey('tab-$guideId')));
      await until(() => active().id == guideId, 'activate the reference label');
      await symbolRename('reference label', 'reference label',
          'different label', '[open][different label]');
    }

    await until(
        () =>
            row(image.parent).evaluate().isNotEmpty &&
            row(destination.parent).evaluate().isNotEmpty,
        'show parent folders');
    await tester.tap(row(image.parent));
    await tester.tap(row(destination.parent));
    await until(
        () =>
            row(image).evaluate().isNotEmpty &&
            row(destination).evaluate().isNotEmpty,
        'show the image and destination');

    Future<void> move() async {
      await tester.tap(row(image));
      await shortcut(LogicalKeyboardKey.keyX);
      await tester.tap(row(destination));
      await shortcut(LogicalKeyboardKey.keyV);
    }

    if (policy == _Policy.prompt) {
      moved.writeAsStringSync('existing destination');
      await move();
      await until(
          () => find.textContaining('目标位置已存在同名文件或文件夹').evaluate().isNotEmpty,
          'reject an unapproved destination conflict');
      expect(preview, findsNothing);
      expect(moved.readAsStringSync(), 'existing destination');
      expect(image.existsSync(), isTrue);
      moved.deleteSync();

      await move();
      await until(() => preview.evaluate().isNotEmpty, 'preview before moving');
      expect(moved.existsSync(), isFalse);
      other.writeAsStringSync('${texts[otherPath]!}concurrent disk change\r\n');
      await tester.tap(previewKey('apply'));
      await until(() => previewKey('error').evaluate().isNotEmpty,
          'reject stale target');
      expect(image.existsSync(), isTrue);
      expect(moved.existsSync(), isFalse);
      expect(draftText(), draft);
      await tester.tap(previewKey('close'));
      await until(() => preview.evaluate().isEmpty, 'cancel the stale preview');
      other.writeAsStringSync(texts[otherPath]!);
    }

    await move();
    if (policy == _Policy.prompt) {
      await until(
          () => preview.evaluate().isNotEmpty, 'reopen the link preview');
      final row = find.ancestor(
          of: find
              .descendant(
                  of: preview, matching: find.text(p.basename(other.path)))
              .first,
          matching: find.byType(ListTile));
      await tester
          .tap(find.descendant(of: row, matching: find.byType(Checkbox)));
      await tester.pump();
      await tester.tap(previewKey('apply'));
    }
    await until(moved.existsSync, 'move the image');
    expect(image.existsSync(), isFalse);
    expect(moved.readAsStringSync(), 'fixture');
    if (policy == _Policy.prompt) {
      final updated =
          draft.replaceFirst('(./pictures/$encodedImage)', '($updatedImage)');
      await until(() => draftText() == updated,
          'apply selected links and leave the draft unsaved');
      expect(other.readAsStringSync(), texts[otherPath]);
      expect(guide.readAsBytesSync(), utf8.encode(texts[guidePath]!));
      await shortcut(LogicalKeyboardKey.keyZ);
      await until(() => image.existsSync() && draftText() == draft,
          'undo links and the resource move');
      expect(moved.existsSync(), isFalse);
    } else if (policy == _Policy.always) {
      expect(preview, findsNothing);
      CommandExecutionStatus? saved;
      final save = commands
          .execute(saveAllEditorsCommandId)
          .then((value) => saved = value);
      await until(() => saved != null, 'save the updated Markdown documents');
      expect(await save, CommandExecutionStatus.executed);
      expect(guide.readAsStringSync(), contains(updatedImage));
      expect(other.readAsStringSync(), contains('<../media/deep/Image 图.png>'));
      await until(
        () =>
            core.lsp
                .workspaceStatus(root.path, family: WorkspaceLspFamily.markdown)
                .state !=
            'ready',
        'retire the temporary Markdown process',
      );
    } else {
      expect(preview, findsNothing);
      expect(draftText(), draft);
      expect(other.readAsStringSync(), texts[otherPath]);
      expect(guide.readAsBytesSync(), utf8.encode(texts[guidePath]!));
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
  }, variant: policies, skip: !native);
}
