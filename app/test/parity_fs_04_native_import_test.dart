import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_window_transfer.dart';
import 'package:alula_app/workbench/explorer_native_drop.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import 'helpers/native_drag_drop.dart';

class _Session extends DropSession {
  _Session(Uri uri, {Object? localData}) : items = [_Item(uri, localData)];

  @override
  final List<DropItem> items;
  @override
  Set<DropOperation> get allowedOperations => const {DropOperation.copy};
  @override
  Listenable get onDisposed => const AlwaysStoppedAnimation(0);
}

class _Item extends DropItem {
  _Item(this.uri, this.localData);

  final Uri uri;
  @override
  final Object? localData;
  @override
  bool canProvide(DataFormat format) => format == Formats.fileUri;
  @override
  DataReader get dataReader => _Reader(uri);
  @override
  List<PlatformFormat> get platformFormats => const [];
}

class _Reader extends DataReader {
  _Reader(this.uri);

  final Uri uri;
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
  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/fs-04/native-import.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;
  for (final scenario
      in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    testWidgets('FS-04 native import ${scenario['name']}', (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-fs04-import-');
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          for (var attempt = 0;; attempt++) {
            try {
              await scratch.delete(recursive: true);
              break;
            } on PathAccessException {
              if (attempt == 20) rethrow;
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
          }
        });
      });
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String path(String relative) =>
          p.joinAll([scratch.path, ...relative.split('/')]);
      final workspace = Directory(path('workspace'));
      Directory(path('workspace/nested')).createSync(recursive: true);
      File(path('workspace/nested/marker.txt')).writeAsStringSync('marker');
      Directory(path('source')).createSync();
      final directory = scenario['directory'] == true;
      final crossWindow = scenario['crossWindow'] == true;
      final name = fixture[directory ? 'folder' : 'file'] as String;
      final saved = fixture['text'] as String;
      final previous = fixture['previous'] as String;
      final origin = path('source/$name');
      final target = scenario['target'] as String;
      final parent =
          target.startsWith('nested') ? 'workspace/nested' : 'workspace';
      final destination = File(path('$parent/$name'));
      if (directory) {
        Directory(p.join(origin, 'empty')).createSync(recursive: true);
        File(p.join(origin, 'data.bin')).writeAsBytesSync([0, 255]);
      } else {
        File(origin).writeAsBytesSync(utf8.encode(saved));
      }
      if (scenario['collision'] == true) {
        destination.writeAsStringSync(previous);
      }

      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
        autoFolder: workspace.path,
        startupFile: crossWindow ? origin : null,
        layoutStore: LayoutStore(path: path('layout.json')),
        sessionStore: SessionStore(path: path('session.json')),
        keybindingsStore: KeybindingsStore(path: path('keys.json')),
      )));
      await tester.pumpAndSettle();
      Future<void> until(bool Function() completed) async {
        for (var attempt = 0; attempt < 120 && !completed(); attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        expect(completed(), isTrue);
        await tester.pumpAndSettle();
      }

      Finder targetAt(String path) =>
          find.byKey(ValueKey('explorer-native-drop-$path'));
      final nested = targetAt(path('workspace/nested'));
      final input = find.byType(RustTextInputField);
      await until(() => nested.evaluate().isNotEmpty);
      const unsaved = '未保存 😀';
      int? originalId;
      if (crossWindow) {
        await until(() => input.evaluate().isNotEmpty);
        await tester.enterText(input, unsaved);
        await tester.pumpAndSettle();
        originalId =
            tester.widget<RustTextInputField>(input).inputWindow.document.id;
      }
      if (target == 'nested/marker.txt') {
        await tester.tap(nested);
        await tester.pumpAndSettle();
      }
      // A single-folder workspace normally hides its root row. Its empty
      // area resolves to the same root; multi-root rows use the same handler.
      final owner = target == '' || target == '.'
          ? targetAt('')
          : targetAt(path('workspace/$target'));
      final region = tester.widget<DropRegion>(find.descendant(
        of: owner,
        matching: find.byType(DropRegion),
      ));
      expect(tester.widget(owner), isA<ExplorerNativeDropTarget>());
      final session = _Session(
        Uri.file(origin),
        localData: crossWindow
            ? const AuxiliaryTabDragTicket('aux', 1).toLocalData()
            : null,
      );
      final box = tester.getRect(owner);
      final position =
          DropPosition(local: box.size.center(Offset.zero), global: box.center);
      expect(
          await region
              .onDropOver(DropOverEvent(session: session, position: position)),
          DropOperation.copy);
      await tester
          .runAsync(() => Future.value(region.onPerformDrop(PerformDropEvent(
                session: session,
                position: position,
                acceptedOperation: DropOperation.copy,
              ))));

      if ((directory && target == '.') || scenario['collision'] == true) {
        final dialog = find.byType(AlertDialog);
        await until(() => dialog.evaluate().isNotEmpty);
        if (scenario['collision'] == true) {
          expect(destination.readAsStringSync(), previous);
        } else {
          expect(Directory(destination.path).existsSync(), isFalse);
        }
        final button = scenario['replace'] == true
            ? '替换'
            : switch (scenario['folderChoice']) {
                'copy' => '复制文件夹',
                'add' => '添加到工作区',
                _ => null,
              };
        if (button == null) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await tester.tap(find.text(button));
        }
        await tester.pumpAndSettle();
        expect(dialog, findsNothing);
      }

      switch (scenario['result']) {
        case 'open':
          bool focusedCopy() =>
              input.evaluate().length == 1 &&
              tester
                  .widget<RustTextInputField>(input)
                  .focusNode!
                  .hasPrimaryFocus &&
              tester
                      .widget<RustTextInputField>(input)
                      .inputWindow
                      .document
                      .resync()
                      .content ==
                  'source 😀\n';
          await until(focusedCopy);
          expect(destination.readAsBytesSync(), utf8.encode(saved));
          if (crossWindow) {
            final originalTab =
                find.byKey(ValueKey('editor-tab-label-editor-$originalId'));
            await tester.tap(originalTab);
            await tester.pumpAndSettle();
            final document =
                tester.widget<RustTextInputField>(input).inputWindow.document;
            expect(document.id, originalId);
            expect(document.resync().content, unsaved);
          }
        case 'copy':
          await until(
              () => File(p.join(destination.path, 'data.bin')).existsSync());
          expect(
              Directory(p.join(destination.path, 'empty')).listSync(), isEmpty);
          expect(File(p.join(destination.path, 'data.bin')).readAsBytesSync(),
              [0, 255]);
        case 'add':
          await until(() => targetAt(origin).evaluate().isNotEmpty);
          expect(Directory(destination.path).existsSync(), isFalse);
        case 'unchanged':
          final tree = find.byKey(const ValueKey('explorer-tree-focus'));
          await until(
              () => Focus.of(tester.element(tree), scopeOk: true).hasFocus);
          if (scenario['collision'] == true) {
            expect(destination.readAsStringSync(), previous);
          } else {
            expect(Directory(destination.path).existsSync(), isFalse);
          }
      }
      if (directory) {
        expect(Directory(p.join(origin, 'empty')).listSync(), isEmpty);
        expect(File(p.join(origin, 'data.bin')).readAsBytesSync(), [0, 255]);
      } else {
        expect(File(origin).readAsBytesSync(), utf8.encode(saved));
      }
    });
  }
}
