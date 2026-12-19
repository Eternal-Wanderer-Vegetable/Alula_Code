import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_tab_drop_target.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

class _Session extends DropSession {
  _Session(this.items, {this.allowedOperations = const {DropOperation.copy}});

  @override
  final List<DropItem> items;
  @override
  final Set<DropOperation> allowedOperations;
  @override
  Listenable get onDisposed => const AlwaysStoppedAnimation(0);
}

class _Item extends DropItem {
  _Item(this.uri, {this.localData, this.fileFormat = true});

  final Uri? uri;
  final bool fileFormat;
  @override
  final Object? localData;
  @override
  bool canProvide(DataFormat format) =>
      format == Formats.plainText || (fileFormat && format == Formats.fileUri);
  @override
  DataReader get dataReader => _Reader(uri);
  @override
  List<PlatformFormat> get platformFormats => const [];
}

class _Reader extends DataReader {
  _Reader(this.uri);

  final Uri? uri;
  @override
  bool canProvide(DataFormat format) => format == Formats.fileUri;
  @override
  ReadProgress? getValue<T extends Object>(
    ValueFormat<T> format,
    AsyncValueChanged<T?> onValue, {
    ValueChanged<Object>? onError,
  }) {
    onValue(uri as T?);
    return _ReadProgress();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReadProgress extends ReadProgress {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets('native file drop places files once and routes editor input',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const dragInput = MethodChannel('alula/drag_input');
    messenger.setMockMethodCallHandler(dragInput, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(dragInput, null));
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final data = Directory.systemTemp.createTempSync('alula-resource-drop-');
    addTearDown(() => data.deleteSync(recursive: true));
    File.fromUri(data.uri.resolve('settings.json')).writeAsStringSync(
        '{"security.workspace.trust.untrustedFiles":"open"}');
    final text = File.fromUri(data.uri.resolve('文件%20%231.txt'))
      ..writeAsStringSync('\uFEFFa😀\r\nb\r\n');
    final other = File.fromUri(data.uri.resolve('second.txt'))
      ..writeAsStringSync('second');
    final absent = data.uri.resolve('absent.txt');
    final bytes = text.readAsBytesSync();
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore:
            LayoutStore(path: data.uri.resolve('layout.json').toFilePath()),
        sessionStore:
            SessionStore(path: data.uri.resolve('session.json').toFilePath()),
        keybindingsStore: KeybindingsStore(
          path: data.uri.resolve('keybindings.json').toFilePath(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final body = find.byKey(const ValueKey('editor-body-drop-editor'));
    final newBody = find.byKey(const ValueKey('editor-body-drop-editor-2'));
    Finder tabNamed(String name) => find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.data == name &&
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>)
                  .value
                  .startsWith('editor-tab-label-'),
        );
    DropPosition position(Finder owner, double x) {
      final rect = tester.getRect(owner);
      final local = Offset(rect.width * x, rect.height / 2);
      return DropPosition(local: local, global: rect.topLeft + local);
    }

    DropRegion region(String key) => tester.widget<DropRegion>(
          find
              .descendant(
                of: find.byWidgetPredicate(
                  (widget) =>
                      widget is AuxiliaryTabDropTarget &&
                      widget.keyPrefix == key,
                ),
                matching: find.byType(DropRegion),
              )
              .first,
        );
    const bodyKey = 'auxiliary-return-body-editor';
    const groupKey = 'auxiliary-return-group-editor';
    const splitKey = 'auxiliary-return-body-editor-2';
    Future<DropOperation> hover(DropSession session, DropPosition at,
        {String key = bodyKey}) async {
      final op = await region(key).onDropOver(
        DropOverEvent(session: session, position: at),
      );
      await tester.pumpAndSettle();
      return op;
    }

    Future<void> perform(DropSession session, DropPosition at,
        {String key = bodyKey,
        bool bubble = false,
        bool Function()? afterOpen}) async {
      await tester.runAsync(() async {
        final event = PerformDropEvent(
          session: session,
          position: at,
          acceptedOperation: DropOperation.copy,
        );
        await region(key).onPerformDrop(event);
        if (bubble) await region(groupKey).onPerformDrop(event);
      });
      if (afterOpen == null) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      } else {
        // Native transfer completion and the async filesystem opens are separate.
        for (var attempt = 0; attempt < 100 && !afterOpen(); attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }
        expect(afterOpen(), isTrue,
            reason: 'Dropped files and focus must settle');
      }
      await tester.pumpAndSettle();
    }

    final source = _Session([
      _Item(text.uri),
      _Item(text.uri),
      _Item(absent),
      _Item(other.uri),
    ]);
    final center = position(body, .5);
    final edge = position(body, .95);
    const overlay = ValueKey('auxiliary-return-body-editor-overlay-splitRight');
    expect(await hover(source, edge), DropOperation.copy);
    expect(find.byKey(overlay), findsOneWidget);
    region(bodyKey).onDropLeave!(DropEvent(session: source));
    await tester.pumpAndSettle();
    expect(find.byKey(overlay), findsNothing);
    expect(newBody, findsNothing);

    for (final invalid in [
      _Session([_Item(null, fileFormat: false)]),
      _Session([_Item(text.uri, localData: {})]),
      _Session([_Item(text.uri)],
          allowedOperations: const {DropOperation.move}),
    ]) {
      expect(await hover(invalid, center), DropOperation.none);
    }
    final unresolved = _Session([
      _Item(absent),
      _Item(data.uri),
      _Item(Uri.parse('https://example.invalid/a')),
    ]);
    expect(await hover(unresolved, edge), DropOperation.copy);
    await perform(unresolved, edge);
    expect(newBody, findsNothing);

    expect(await hover(source, edge), DropOperation.copy);
    final editor = find.descendant(
      of: newBody,
      matching: find.byType(RustTextInputField),
    );
    RustTextInputField editorState() =>
        tester.widget<RustTextInputField>(editor);
    bool splitFocused() =>
        editor.evaluate().length == 1 &&
        editorState().focusNode!.hasPrimaryFocus;
    await perform(source, edge,
        bubble: true,
        afterOpen: () =>
            tabNamed('second.txt').evaluate().length == 1 && splitFocused());
    expect(newBody, findsOneWidget);
    expect(
        tester.getRect(newBody).left, greaterThan(tester.getRect(body).right));
    expect(tabNamed('文件 #1.txt'), findsOneWidget);
    expect(editorState().focusNode!.hasPrimaryFocus, isTrue);
    expect(tabNamed('second.txt'), findsOneWidget);
    const original = 'a😀\nb\n';
    expect(editorState().inputWindow.document.resync().content, original);

    final reopen = _Session([_Item(text.uri)]);
    await tester.tap(body);
    await tester.pumpAndSettle();
    expect(splitFocused(), isFalse);
    final splitCenter = position(newBody, .5);
    expect(await hover(reopen, splitCenter, key: splitKey), DropOperation.copy);
    await perform(reopen, splitCenter, key: splitKey, afterOpen: splitFocused);
    final document = editorState().inputWindow.document;
    expect(document.resync().content, original);
    expect(tabNamed('文件 #1.txt'), findsOneWidget);
    expect(editorState().focusNode!.hasPrimaryFocus, isTrue);

    await tester.showKeyboard(find.descendant(
      of: editor,
      matching: find.byType(EditableText),
    ));
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '$original中',
      selection: TextSelection.collapsed(offset: original.length + 1),
      composing: TextRange(start: original.length, end: original.length + 1),
    ));
    await tester.pump();
    expect(document.resync().content, original);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '$original中文',
      selection: TextSelection.collapsed(offset: original.length + 2),
    ));
    await tester.pumpAndSettle();
    expect(document.resync().content, '$original中文');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(document.resync().content, original);
    expect(text.readAsBytesSync(), bytes);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('parity-cfg-17 routes a native file batch to one new window',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const dragInput = MethodChannel('alula/drag_input');
    messenger.setMockMethodCallHandler(dragInput, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(dragInput, null));
    final scratch = Directory.systemTemp.createTempSync('alula-loose-drop');
    addTearDown(() => deleteWatchedFixture(scratch));
    final one = File.fromUri(scratch.uri.resolve('first.txt'))..createSync();
    final two = File.fromUri(scratch.uri.resolve('second.txt'))..createSync();
    final launched = <List<String>>[];
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        useDesktopStartupEditor: true,
        sessionStore: SessionStore(
            path: scratch.uri.resolve('session.json').toFilePath()),
        layoutStore:
            LayoutStore(path: scratch.uri.resolve('layout.json').toFilePath()),
        keybindingsStore: KeybindingsStore(
            path: scratch.uri.resolve('keys.json').toFilePath()),
        workspaceWindowLauncher: (entry, {additionalFiles}) async {
          launched.add([entry.path, ...?additionalFiles]);
        },
      ),
    ));
    await tester.pumpAndSettle();

    final body = find.byKey(const ValueKey('editor-body-drop-editor'));
    final target = find.byWidgetPredicate((widget) =>
        widget is AuxiliaryTabDropTarget &&
        widget.keyPrefix == 'auxiliary-return-body-editor');
    final drop = tester.widget<DropRegion>(
        find.descendant(of: target, matching: find.byType(DropRegion)).first);
    final rect = tester.getRect(body);
    final local = Offset(3, rect.height / 2);
    final position = DropPosition(local: local, global: rect.topLeft + local);
    final session = _Session([_Item(one.uri), _Item(two.uri), _Item(one.uri)]);
    expect(
        await drop
            .onDropOver(DropOverEvent(session: session, position: position)),
        DropOperation.copy);
    await tester.runAsync(() => drop.onPerformDrop(PerformDropEvent(
          session: session,
          position: position,
          acceptedOperation: DropOperation.copy,
        )));
    final restricted = find.byKey(const ValueKey('untrusted-files-new-window'));
    for (var i = 0; i < 100 && restricted.evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(restricted, findsOneWidget);
    await tester.tap(restricted);
    for (var i = 0; i < 100 && launched.isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(launched, [
      [one.path, two.path]
    ]);
    expect(find.byType(RustTextInputField), findsNothing);
    expect(
        find.byKey(const ValueKey('editor-body-drop-editor-2')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
