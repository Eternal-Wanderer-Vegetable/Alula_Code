import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/editor_clipboard.dart';
import 'package:alula_app/editor/editor_native_text_drag_drop.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/editor/text_drag_drop.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/explorer_drag.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:super_clipboard/super_clipboard.dart'
    show AsyncValueChanged, DataReader, PlatformFormat, ReadProgress;
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _link = 'markdown.editor.insertLinkFromWorkspace';
const _image = 'markdown.editor.insertImageFromWorkspace';
const _paste = 'editor.action.clipboardPasteAction';
const _pasteAs = 'editor.action.pasteAs';
const _change = 'editor.changePasteType';
const _original = '😀 Label\n\n~~~md\ncode\n~~~\n';
const _label = '😀 Label';
const _url = 'https://example.com/guide_(copy)?x=%20#start';

enum _Mode { smart, preferred, readOnly }

class _DesktopModes extends ValueVariant<_Mode> {
  _DesktopModes() : super(_Mode.values.toSet());

  TargetPlatform? _previousPlatform;

  @override
  Future<_Mode> setUp(_Mode value) {
    _previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride =
        Platform.isWindows ? TargetPlatform.windows : TargetPlatform.linux;
    return super.setUp(value);
  }

  @override
  Future<void> tearDown(_Mode value, _Mode memento) {
    debugDefaultTargetPlatformOverride = _previousPlatform;
    return super.tearDown(value, memento);
  }
}

void main() {
  setUp(mockNativeDragDrop);
  final modes = _DesktopModes();
  testWidgets('Markdown source insert commands, Paste As and resource drops',
      (tester) async {
    final mode = modes.currentValue!;
    final scratch = Directory.systemTemp.createTempSync('alula-mdinsert-ui-');
    final root = Directory(p.join(scratch.path, '文档😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File from(String relative) =>
        File(p.joinAll([root.path, ...relative.split('/')]));
    File write(String relative, String text) => from(relative)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    final fixtureFile = File(p.join('..', 'scripts', 'html-language-server',
        'fixtures', 'markdown_link_moves.json'));
    final fixture =
        jsonDecode(fixtureFile.readAsStringSync()) as Map<String, Object?>;
    final files = (fixture['files']! as Map).cast<String, String>();
    for (final file in files.entries) {
      write(file.key, file.value);
    }
    final diskText = '\ufeff${_original.replaceAll('\n', '\r\n')}';
    final source = write('docs/notes.md', diskText);
    final collision = write('docs/Image 图.png', 'existing local image');
    final chart = from('pictures/Image 图.png');
    final chapter = from(fixture['chapter']! as String);
    const expectedImage = '![alt text](<../pictures/Image 图.png>)';
    const expectedImageAsLink = '[text](<../pictures/Image 图.png>)';
    const expectedChapter = '[text](<../manual/chapters/Target 文.md>)';

    void permissions(bool readOnly) {
      final result = Platform.isWindows
          ? Process.runSync('attrib.exe', [readOnly ? '+R' : '-R', source.path])
          : Process.runSync('chmod', [readOnly ? 'a-w' : 'u+w', source.path]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }

    if (mode == _Mode.readOnly) permissions(true);
    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'editor.quickSuggestions': false,
      if (mode == _Mode.preferred)
        'editor.pasteAs.preferences': ['markdown.link.uri'],
    }));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    const id = 453701;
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
    EditorPasteAsPayload? clipboard;
    final previous = EditorClipboard.readForPasteAsOverrideForTesting;
    EditorClipboard.readForPasteAsOverrideForTesting = () async => clipboard;
    tester.view.physicalSize = const Size(1540, 1060);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      EditorClipboard.readForPasteAsOverrideForTesting = previous;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      if (mode == _Mode.readOnly) permissions(false);
      await deleteWatchedFixture(scratch, tester: tester);
    });
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (value) => commands = value,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));
    Future<void> until(bool Function() predicate, String reason) async {
      for (var attempt = 0; !predicate() && attempt < 425; attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(predicate(), isTrue, reason: reason);
    }

    final editor = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    await until(() => editor.evaluate().isNotEmpty && document().id == id,
        'restore Markdown source');
    String text() => document().resync().content;
    Future<void> select(int start, [int? end]) async {
      await tester.showKeyboard(editable);
      final controller = tester.widget<EditableText>(editable).controller;
      controller.selection =
          TextSelection(baseOffset: start, extentOffset: end ?? start);
      await tester.pump();
    }

    Future<void> execute(String command, [Object? arguments]) async {
      CommandExecutionStatus? completed;
      final result = commands
          .execute(command, arguments: arguments)
          .then((status) => completed = status);
      await until(() => completed != null, command);
      expect(await result, CommandExecutionStatus.executed, reason: command);
    }

    Future<void> undo() async {
      await execute('editor.undo');
      expect(text(), _original);
    }

    Finder quickItem(String label) => find.byKey(ValueKey('qi-$label'));
    if (mode == _Mode.readOnly) {
      // The permissions are checked when the workbench first saves a buffer.
      await select(0);
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: 'draft$_original',
        selection: const TextSelection.collapsed(offset: 5),
      ));
      await until(() => text() == 'draft$_original',
          'edit before disk permission check');
      await execute(saveFileCommandId);
      await until(() => !commands.isEnabled(_link),
          'read-only source disables insertion');
      expect(await commands.execute(_image, arguments: [chart.uri]),
          CommandExecutionStatus.hidden);
      expect(
          tester
              .widget<EditorNativeTextDragDrop>(find.descendant(
                  of: editor, matching: find.byType(EditorNativeTextDragDrop)))
              .acceptExternalFiles,
          isFalse);
      expect(text(), 'draft$_original');
      expect(source.readAsBytesSync(), utf8.encode(diskText));
      return;
    }

    if (mode == _Mode.preferred) {
      clipboard = EditorPasteAsPayload(
          text: '', containsPlainText: false, uriList: chart.uri.toString());
      await select(0);
      await execute(_paste);
      expect(text(), '$expectedImageAsLink$_original');
      await execute(_change, 'markdown.link.image');
      expect(text(), '$expectedImage$_original');
      await undo();
      return;
    }

    clipboard = const EditorPasteAsPayload(text: _url, uriList: _url);
    await select(0);
    await execute(_paste);
    expect(text(), '$_url$_original');
    await undo();
    await select(0, _label.length);
    await execute(_paste);
    expect(text(), '[$_label]($_url)${_original.substring(_label.length)}');
    await execute(_change, 'text.plain');
    expect(text(), '$_url${_original.substring(_label.length)}');
    await execute(_change, 'markdown.link.uri');
    expect(text(), '[$_label]($_url)${_original.substring(_label.length)}');
    await undo();

    await select(_original.indexOf('code'), _original.indexOf('code') + 4);
    await execute(_paste);
    expect(text(), _original.replaceFirst('code', _url));
    await undo();

    await select(0);
    final pendingPaste = commands.execute(_pasteAs);
    await until(() => quickItem('插入 Markdown 链接').evaluate().isNotEmpty,
        'offer hyperlink in Paste As without a selection');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(() => quickItem('插入 Markdown 链接').evaluate().isEmpty,
        'close paste selector');
    expect(await pendingPaste, CommandExecutionStatus.executed);
    expect(text(), _original);

    await select(0);
    final pickImage = commands.execute(_image);
    await until(() => quickItem('Image 图.png').evaluate().isNotEmpty,
        'show workspace images');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(() => quickItem('Image 图.png').evaluate().isEmpty,
        'cancel resource picker');
    expect(await pickImage, CommandExecutionStatus.executed);
    expect(text(), _original);

    CommandExecutionStatus? picking;
    final pickLink = commands.execute(_link).then((value) => picking = value);
    final target = quickItem(p.basename(chapter.path));
    final guide = quickItem('guide.md');
    await until(
        () => target.evaluate().isNotEmpty && guide.evaluate().isNotEmpty,
        'offer Markdown workspace files');
    await tester.tap(target);
    await tester.tap(guide);
    final confirm = find.byKey(const ValueKey('quick-input-confirm'));
    await tester.tap(confirm);
    await until(() => picking != null, 'confirm selected files');
    expect(await pickLink, CommandExecutionStatus.executed);
    await until(
        () => text() == '$expectedChapter [text](../guide.md)$_original',
        'insert two selected relative paths');
    await undo();

    await select(0);
    await execute(_link, [chart.uri, chapter.uri]);
    expect(text(), '$expectedImageAsLink $expectedChapter$_original');
    await undo();
    await select(0);
    await execute(_image, [chart.uri, collision.uri]);
    expect(text(), '$expectedImage\n![alt text](<Image 图.png>)$_original');
    await undo();

    final drag = find.ancestor(
        of: editor, matching: find.byType(DragTarget<ExplorerResourceDrag>));
    expect(drag, findsOneWidget);
    final sourceRow =
        find.byKey(ValueKey('explorer-node:${chart.parent.path}'));
    await until(
        () => sourceRow.evaluate().isNotEmpty, 'show the Explorer folder');
    await tester.tap(sourceRow);
    final imageRow = find.byKey(ValueKey('explorer-node:${chart.path}'));
    await until(
        () => imageRow.evaluate().isNotEmpty, 'show the Explorer image');
    final atFirstLine = tester.getTopLeft(editable) + const Offset(3, 8);
    await tester.dragFrom(
        tester.getCenter(imageRow), atFirstLine - tester.getCenter(imageRow));
    await until(() => text().contains(expectedImage),
        'drop an Explorer resource on the editor');
    await undo();

    final dropRegion =
        find.descendant(of: editor, matching: find.byType(DropRegion));
    await until(
        () => dropRegion.evaluate().isNotEmpty, 'bind the native drop region');
    final region = tester.widget<DropRegion>(dropRegion);
    final position =
        DropPosition(local: const Offset(3, 8), global: atFirstLine);
    final items = [_FileItem(chart.uri), _FileItem(chapter.uri)];
    final moveOnly = _FileDrag(items, const {DropOperation.move});
    expect(
        await region
            .onDropOver(DropOverEvent(session: moveOnly, position: position)),
        DropOperation.none);
    final copy =
        _FileDrag(items, const {DropOperation.move, DropOperation.copy});
    expect(
        await region
            .onDropOver(DropOverEvent(session: copy, position: position)),
        DropOperation.copy);
    await region.onPerformDrop(PerformDropEvent(
      session: copy,
      position: position,
      acceptedOperation: DropOperation.copy,
    ));
    expect(text(), contains('$expectedImage $expectedChapter'));
    await undo();

    final dropWidget = tester.widget<EditorNativeTextDragDrop>(find.descendant(
        of: editor, matching: find.byType(EditorNativeTextDragDrop)));
    expect(dropWidget.acceptExternalFiles, isTrue);
    final stale = dropWidget.editorExternalTextDropTargetAt!(atFirstLine)!;
    await select(0);
    await execute(_image, [chart.uri]);
    dropWidget.onExternalTextDrop!(EditorExternalTextDropRequest(
      externalTextTarget: stale,
      plainText: '',
      fileUris: [chapter.uri],
    ));
    expect(text(), '$expectedImage$_original');
    await undo();
    expect(collision.readAsStringSync(), 'existing local image');
    expect(chart.readAsStringSync(), 'fixture');
    expect(source.readAsBytesSync(), utf8.encode(diskText));
  }, variant: modes);
}

class _FileDrag extends DropSession {
  _FileDrag(this.items, this.allowedOperations);

  @override
  final List<DropItem> items;
  @override
  final Set<DropOperation> allowedOperations;
  @override
  final Listenable onDisposed = ChangeNotifier();
}

class _FileItem extends DropItem {
  _FileItem(Uri uri) : dataReader = _FileReader(uri);

  @override
  final DataReader dataReader;
  @override
  Object? get localData => null;
  @override
  List<PlatformFormat> get platformFormats => const [];
  @override
  bool canProvide(DataFormat format) => format == Formats.fileUri;
}

class _FileReader extends Fake implements DataReader {
  _FileReader(this.uri);

  final Uri uri;
  @override
  bool canProvide(DataFormat format) => format == Formats.fileUri;
  @override
  ReadProgress? getValue<T extends Object>(
    ValueFormat<T> format,
    AsyncValueChanged<T?> onValue, {
    ValueChanged<Object>? onError,
  }) {
    if (!canProvide(format)) return null;
    onValue(uri as T);
    return _CompletedRead();
  }
}

class _CompletedRead extends Fake implements ReadProgress {}
