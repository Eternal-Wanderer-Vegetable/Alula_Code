import 'dart:async';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets(
      'watch bursts refresh affected Explorer listings and open buffers',
      (tester) async {
    final fixture = _Fixture(tester);
    File(p.join(fixture.temp.path, 'settings.json'))
        .writeAsStringSync(
            '{"explorer.compactFolders": false, "explorer.autoReveal": false}');
    final nested = Directory(p.join(fixture.first.path, 'nested', 'deep'))
      ..createSync(recursive: true);
    final peer = Directory(p.join(fixture.first.path, 'nested-peer'))
      ..createSync();
    final affected = _file(nested, 'changed.txt', 'original');
    final unrelated = _file(peer, 'unrelated.txt', 'unrelated original');
    await fixture.run([affected, unrelated], () async {
      await fixture.clickNode('nested');
      await fixture.clickNode('deep');
      await fixture.clickNode('nested-peer');
      expect(_node('changed.txt'), findsOneWidget);
      expect(_node('unrelated.txt'), findsOneWidget);

      // The fake stream reports only the first branch. Silent disk changes in
      // the peer expose accidental whole-tree enumeration or document reads.
      unrelated.writeAsStringSync('unrelated on disk');
      _file(peer, 'silent.txt', 'silent');
      final added = Directory(p.join(nested.path, 'added', 'leaf'))
        ..createSync(recursive: true);
      _file(added, 'new.txt', 'created');
      for (var edit = 0; edit < 30; edit++) {
        affected.writeAsStringSync('external $edit 😀');
        fixture.emit(FileSystemModifyEvent(affected.path, false, true));
      }
      fixture.emit(FileSystemCreateEvent(added.parent.path, true));
      await fixture.flush();

      expect(fixture.activeText, 'external 29 😀');
      expect(_node('silent.txt'), findsNothing);
      await fixture.clickNode('added');
      await fixture.clickNode('leaf');
      expect(_node('new.txt'), findsOneWidget);
      await fixture.activate(20);
      expect(fixture.activeText, 'unrelated original');
      fixture.emit(FileSystemModifyEvent(unrelated.path, false, true));
      await fixture.flush();
      expect(fixture.activeText, 'unrelated on disk');
      expect(_node('silent.txt'), findsOneWidget);

      await fixture.activate(10);
      await fixture.edit('unsaved local 😀');
      affected.writeAsStringSync('external conflict 😀');
      fixture.emit(FileSystemModifyEvent(affected.path, false, true));
      await fixture.flush();
      expect(fixture.activeText, 'unsaved local 😀');
      expect(find.textContaining('在磁盘上被外部修改'), findsWidgets);
      expect(affected.readAsStringSync(), 'external conflict 😀');

      final moved =
          nested.parent.renameSync(p.join(fixture.first.path, 'moved'));
      fixture.emit(FileSystemMoveEvent(
        p.join(fixture.first.path, 'nested'),
        false,
        moved.path,
      ));
      await fixture.flush();
      expect(_node('nested'), findsNothing);
      expect(_node('moved'), findsOneWidget);
      expect(_node('nested-peer'), findsOneWidget);
      expect(find.textContaining('已从磁盘删除或移动'), findsWidgets);
      expect(fixture.activeText, 'unsaved local 😀');

      await fixture.clickNode('moved');
      await fixture.clickNode('deep');
      expect(_node('changed.txt'), findsOneWidget);
      moved.deleteSync(recursive: true);
      fixture.emit(FileSystemDeleteEvent(moved.path, false));
      await fixture.flush();
      expect(_node('moved'), findsNothing);
      expect(_node('unrelated.txt'), findsOneWidget);
    });
  });

  testWidgets('changing roots drops pending old events and accepts new ones',
      (tester) async {
    final fixture = _Fixture(tester);
    final oldFile = _file(fixture.first, 'old.txt', 'old original');
    final newFile = _file(fixture.second, 'next.txt', 'new original');
    await fixture.run([oldFile, newFile], () async {
      final switching = fixture.commands.execute('file.openFolder');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.enterText(
        find.byWidgetPredicate((widget) =>
            widget is TextField && widget.decoration?.labelText == '文件夹路径'),
        fixture.second.path,
      );

      oldFile.writeAsStringSync('old on disk');
      fixture.emit(FileSystemModifyEvent(oldFile.path, false, true));
      fixture.stream(fixture.first.path).addError(const FileSystemException(
          'injected watch overflow before switching'));
      await tester.tap(find.widgetWithText(FilledButton, '打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(await switching, CommandExecutionStatus.executed);
      expect(fixture.stream(fixture.first.path).hasListener, isFalse);
      final secondStream = fixture.stream(fixture.second.path);
      for (var attempt = 0;
          attempt < 20 && !secondStream.hasListener;
          attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      expect(secondStream.hasListener, isTrue,
          reason: fixture._streams.keys.join(', '));
      expect(_node('old.txt'), findsNothing);
      expect(_node('next.txt'), findsOneWidget);

      final fresh = _file(fixture.second, 'new.txt', 'created');
      newFile.writeAsStringSync('new on disk');
      await fixture.flush();
      expect(_node('new.txt'), findsNothing);
      await fixture.activate(10);
      expect(fixture.activeText, 'old original');
      await fixture.activate(20);
      expect(fixture.activeText, 'new original');

      fixture.emit(FileSystemCreateEvent(fresh.path, false),
          root: fixture.second);
      fixture.emit(FileSystemModifyEvent(newFile.path, false, true),
          root: fixture.second);
      await fixture.flush();
      expect(_node('new.txt'), findsOneWidget);
      expect(fixture.activeText, 'new on disk');
      await fixture.activate(10);
      expect(fixture.activeText, 'old original');
    });
  });

  testWidgets(
      'FS-16 re-scans missed Explorer and editor changes after overflow',
      (tester) async {
    final fixture = _Fixture(tester);
    final clean = _file(fixture.first, 'clean.txt', 'original');
    final dirty = _file(fixture.first, 'dirty.txt', 'saved');
    await fixture.run([clean, dirty], () async {
      await fixture.activate(20);
      await fixture.edit('unsaved local 😀');
      await fixture.activate(10);
      clean.writeAsStringSync('missed change 😀');
      dirty.writeAsStringSync('external dirty change 😀');
      _file(fixture.first, 'missed.txt', 'missed create');
      final source = fixture.stream(fixture.first.path);
      source.addError(const FileSystemException('injected watch overflow'));
      await tester.pump();
      expect(find.textContaining('工作区文件监听中断'), findsWidgets);

      await tester.pump(const Duration(milliseconds: 810));
      for (var attempt = 0;
          attempt < 30 && _node('missed.txt').evaluate().isEmpty;
          attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      expect(_node('missed.txt'), findsOneWidget);
      expect(fixture.activeText, 'missed change 😀');
      expect(find.textContaining('工作区文件监听已恢复'), findsWidgets);
      await fixture.activate(20);
      expect(fixture.activeText, 'unsaved local 😀');
      expect(dirty.readAsStringSync(), 'external dirty change 😀');
      expect(find.textContaining('在磁盘上被外部修改'), findsWidgets);

      clean.writeAsStringSync('after reattach');
      fixture.emit(FileSystemModifyEvent(clean.path, false, true));
      await fixture.flush();
      await fixture.activate(10);
      expect(fixture.activeText, 'after reattach');
    });
  });
}

File _file(Directory dir, String name, String contents) =>
    File(p.join(dir.path, name))..writeAsStringSync(contents);

Finder _node(String name) => find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> &&
          key.value.startsWith('explorer-node:') &&
          p.basename(key.value.substring('explorer-node:'.length)) == name;
    });

class _Fixture {
  _Fixture(this.tester) {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      for (final source in _streams.values) {
        await source.close();
      }
      await tester.runAsync(() => temp.delete(recursive: true));
    });
  }

  final WidgetTester tester;
  final temp = Directory.systemTemp.createTempSync('alula-fs-15-');
  late final first = Directory(p.join(temp.path, 'first'))..createSync();
  late final second = Directory(p.join(temp.path, 'second'))..createSync();
  final _streams = <String, StreamController<FileSystemEvent>>{};
  late CommandService commands;

  StreamController<FileSystemEvent> stream(String path) => _streams.putIfAbsent(
      localFilePathKey(path),
      () => StreamController<FileSystemEvent>.broadcast(sync: true));

  Future<void> run(List<File> files, Future<void> Function() body) async {
    final session = SessionStore(path: p.join(temp.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workspace': first.path,
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              for (var i = 0; i < files.length; i++)
                {'id': (i + 1) * 10, 'path': files[i].path},
            ],
          },
        ],
      });
    await IOOverrides.runZoned(() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          sessionStore: session,
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
          keybindingsStore:
              KeybindingsStore(path: p.join(temp.path, 'keys.json')),
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
      expect(stream(first.path).hasListener, isTrue);
      await body();
    }, fsWatch: (path, events, recursive) => stream(path).stream);
  }

  void emit(FileSystemEvent event, {Directory? root}) =>
      stream((root ?? first).path).add(event);

  Future<void> flush() async {
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
  }

  Future<void> clickNode(String name) async {
    await tester.tap(_node(name));
    await tester.pumpAndSettle();
  }

  Future<void> activate(int id) async {
    await tester.tap(find.byKey(ValueKey('tab-$id')));
    await tester.pumpAndSettle();
  }

  RustTextInputField get _field => tester
      .widgetList<RustTextInputField>(find.byType(RustTextInputField))
      .last;

  String get activeText => _field.inputWindow.document.resync().content;

  Future<void> edit(String text) async {
    _field.focusNode!.requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await tester.pumpAndSettle();
    expect(activeText, text);
    expect(_field.inputWindow.document.isDirty, isTrue);
  }
}
