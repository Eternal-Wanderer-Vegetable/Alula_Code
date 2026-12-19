import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/document_symbols.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';

import 'helpers/native_drag_drop.dart';

final _outlineFocus = find.byKey(const ValueKey('outline-symbols-focus'));
Finder _symbol(String name) =>
    find.descendant(of: _outlineFocus, matching: find.text(name));

Finder _editor(String group) => find.descendant(
      of: find.byKey(ValueKey('wb-region-$group')),
      matching: find.byType(RustTextInputField),
    );

Finder _field(String group) => find.descendant(
      of: _editor(group),
      matching: find.byKey(const ValueKey('rust-bounded-text-input')),
    );

Future<CommandService> _open(
  WidgetTester tester,
  Directory root,
  List<Map<String, Object>> groups, {
  Future<DocumentSymbolSnapshot?> Function(int, int, Future<void>)? request,
  WorkspaceTrustStore? trust,
}) async {
  late CommandService commands;
  final session = SessionStore(path: '${root.path}/session.json')
    ..save({
      'v': 1,
      'workspace': root.path,
      'focused': 'editor',
      'groups': groups,
    });
  final layoutStore = LayoutStore(path: '${root.path}/layout.json');
  if (groups.length > 1) {
    final layout = defaultLayout();
    expect(layout.splitLeaf('editor', 'editor-2', Axis.horizontal), isNotNull);
    layoutStore.save(layout);
  }
  tester.view.physicalSize = const Size(1600, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 700));
    await tester.runAsync(() => root.delete(recursive: true));
  });
  await tester.pumpWidget(MaterialApp(
    home: WorkbenchPage(
      sessionStore: session,
      layoutStore: layoutStore,
      keybindingsStore: KeybindingsStore(path: '${root.path}/keys.json'),
      onCommandServiceReady: (value) => commands = value,
      documentSymbolRequest: request,
      workspaceTrustStore: trust,
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));
  await commands.execute('view.outline');
  await tester.pumpAndSettle();
  return commands;
}

Map<String, Object> _group(String region, int active, Map<int, File> files) => {
      'region': region,
      'active': active,
      'docs': [
        for (final entry in files.entries)
          {'id': entry.key, 'path': entry.value.path},
      ],
    };

Map<String, Object?> _row(
  String name,
  int offset, {
  int? parent,
  int kind = 12,
}) =>
    {
      'name': name,
      'kind': kind,
      'parent_index': parent,
      'start_utf16': offset,
      'range_start_utf16': offset,
      'end_utf16': offset + 1,
      'line': 1,
      'end_line': 1,
    };

class _Request {
  _Request(this.id, this.version, Future<void> signal) {
    unawaited(signal.then((_) => cancelled = true));
  }
  final int id;
  final int version;
  bool cancelled = false;
  final result = Completer<DocumentSymbolSnapshot?>();

  void complete(List<Map<String, Object?>> symbols, {int? asVersion}) =>
      result.complete((version: asVersion ?? version, symbols: symbols));
}

void main() {
  setUp(mockNativeDragDrop);

  testWidgets('Outline follows the active group and rejects late provider rows',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('alula-outline-owner');
    final left = File('${root.path}/left.rs')
      ..writeAsStringSync('fn left() {}\n');
    final right = File('${root.path}/right.rs')
      ..writeAsStringSync('// empty\n');
    final plain = File('${root.path}/plain.txt')..writeAsStringSync('plain\n');
    final requests = <_Request>[];
    await _open(tester, root, [
      _group('editor', 2, {2: left, 4: plain}),
      _group('editor-2', 3, {3: right}),
    ], request: (id, version, signal) {
      final request = _Request(id, version, signal);
      requests.add(request);
      return request.result.future;
    });

    final original = requests.single;
    expect(original.id, 2);
    expect(find.text('正在加载文档符号…'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tab-3')));
    await tester.pumpAndSettle();
    final empty = requests.last;
    expect(empty.id, 3);
    expect(original.cancelled, isTrue);
    empty.complete([]);
    await tester.pumpAndSettle();
    expect(find.text('未发现符号：right.rs'), findsOneWidget);
    expect(tester.widget<TextField>(_field('editor-2')).focusNode!.hasFocus,
        isTrue);

    await tester.tap(find.byKey(const ValueKey('tab-2')));
    await tester.pumpAndSettle();
    requests.last.complete([_row('leftCurrent', 3)]);
    await tester.pumpAndSettle();
    original.complete([_row('leftLate', 0)]);
    await tester.pumpAndSettle();
    expect(_symbol('leftCurrent'), findsOneWidget);
    expect(_symbol('leftLate'), findsNothing);

    final count = requests.length;
    await tester.tap(find.byKey(const ValueKey('tab-4')));
    await tester.pumpAndSettle();
    expect(find.text('当前编辑器不提供大纲信息'), findsOneWidget);
    expect(_symbol('leftCurrent'), findsNothing);
    expect(requests, hasLength(count));
  });

  testWidgets('Outline restores a collapsed branch across versions and sorting',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('alula-outline-state');
    final source = File('${root.path}/source.rs')
      ..writeAsStringSync('mod zebra { fn child() {} }\r\nfn alpha() {}\r\n');
    final other = File('${root.path}/other.rs')
      ..writeAsStringSync('// empty\n');
    final requests = <_Request>[];
    await _open(tester, root, [
      _group('editor', 2, {2: source, 3: other}),
    ], request: (id, version, signal) {
      final request = _Request(id, version, signal);
      requests.add(request);
      return request.result.future;
    });
    requests.single.complete([
      _row('zebra', 4, kind: 2),
      _row('child', 15, parent: 0),
      _row('alpha', 33),
    ]);
    await tester.pumpAndSettle();
    expect(_symbol('child'), findsOneWidget);
    await tester.tap(find.byMaterialTooltip('折叠符号'));
    await tester.pumpAndSettle();
    expect(_symbol('child'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('outline-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.ancestor(
      of: find.text('按名称排序'),
      matching: find.byType(CheckedPopupMenuItem<DocumentSymbolSort>),
    ));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_symbol('alpha')).dy,
        lessThan(tester.getTopLeft(_symbol('zebra')).dy));
    expect(_symbol('child'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('tab-3')));
    await tester.pumpAndSettle();
    requests.last.complete([]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tab-2')));
    await tester.pumpAndSettle();
    final beforeEdit = requests.last;
    final changed = '// 🦀\r\n${source.readAsStringSync()}';
    tester
        .widget<RustTextInputField>(_editor('editor'))
        .focusNode!
        .requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: changed,
      selection: TextSelection.collapsed(offset: changed.length),
    ));
    await tester.pump();
    await tester.pump();
    expect(
        tester
            .widget<RustTextInputField>(_editor('editor'))
            .inputWindow
            .document
            .resync()
            .content,
        changed);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    final latest = requests.last;
    expect(latest.version, greaterThan(beforeEdit.version));
    expect(beforeEdit.cancelled, isTrue);

    latest.complete([
      _row('alpha', 40),
      _row('zebra', 11, kind: 2),
      _row('child', 22, parent: 1),
    ]);
    await tester.pumpAndSettle();
    beforeEdit.complete([_row('obsolete', 0)]);
    await tester.pumpAndSettle();
    expect(_symbol('obsolete'), findsNothing);
    expect(_symbol('child'), findsNothing);
    expect(tester.getTopLeft(_symbol('alpha')).dy,
        lessThan(tester.getTopLeft(_symbol('zebra')).dy));
    await tester.tap(find.byMaterialTooltip('展开符号'));
    await tester.pumpAndSettle();
    expect(_symbol('child'), findsOneWidget);
    expect(source.readAsStringSync(), startsWith('mod zebra'));
  });

  testWidgets('real rust-analyzer Outline selects the current UTF-16 target',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('alula-outline-real');
    File('${root.path}/Cargo.toml').writeAsStringSync(
        '[package]\nname = "outline_probe"\nversion = "0.1.0"\nedition = "2021"\n');
    Directory('${root.path}/src').createSync();
    const source = '// 🦀\r\npub struct Shape { /* 🧪 */ pub field: i32 }\r\n';
    final file = File('${root.path}/src/lib.rs')
      ..writeAsBytesSync([0xef, 0xbb, 0xbf, ...utf8.encode(source)]);
    final originalBytes = file.readAsBytesSync();
    final trust = WorkspaceTrustStore(applicationDataDirectory: root.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    final commands = await _open(tester, root, [
      _group('editor', 2, {2: file}),
    ], trust: trust);
    expect(_symbol('field'), findsNothing);

    final start = commands.execute('lsp.start');
    Future<void> waitFor(Finder finder) async {
      for (var tries = 0; finder.evaluate().isEmpty && tries < 160; tries++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(finder, findsOneWidget);
    }

    await waitFor(_symbol('field'));
    await start;
    final editor = tester.widget<RustTextInputField>(_editor('editor'));
    final document = editor.inputWindow.document;
    final buffer = document.resync().content;
    expect(buffer, source.replaceAll('\r\n', '\n'));
    final expectedOffset = buffer.indexOf('field');
    final cancel = Completer<void>();
    final provider = await tester.runAsync(() => document.core.lsp
        .documentSymbols(document.id, cancelSignal: cancel.future));
    cancel.complete();
    expect(provider!.version, document.version);
    final field = provider.symbols.singleWhere((row) => row['name'] == 'field');
    expect(field['parent_index'], isNotNull);
    expect(field['start_utf16'], expectedOffset);

    await tester.tap(
        find.ancestor(of: _symbol('field'), matching: find.byType(ListTile)));
    await tester.pump();
    final input = tester.widget<TextField>(_field('editor'));
    expect(input.controller!.selection,
        TextSelection.collapsed(offset: expectedOffset));
    expect(
        tester.widget<Focus>(_outlineFocus).focusNode!.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(input.focusNode!.hasPrimaryFocus, isTrue);
    expect(input.controller!.selection,
        TextSelection.collapsed(offset: expectedOffset));
    final firstSelection = input.controller!.selection;

    final changed =
        '// moved\n${buffer.replaceFirst('field', 'renamed_field')}';
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: changed,
      selection: TextSelection.collapsed(offset: changed.length),
    ));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await waitFor(_symbol('renamed_field'));
    expect(_symbol('field'), findsNothing);
    final nextOffset = changed.indexOf('renamed_field');
    final nextCancel = Completer<void>();
    final revised = await tester.runAsync(() => document.core.lsp
        .documentSymbols(document.id, cancelSignal: nextCancel.future));
    nextCancel.complete();
    expect(revised!.version, greaterThan(provider.version));
    expect(revised.version, document.version);
    final newField =
        revised.symbols.singleWhere((row) => row['name'] == 'renamed_field');
    expect(newField['start_utf16'], nextOffset);
    expect(document.resync().content, changed);
    await tester.tap(find.ancestor(
        of: _symbol('renamed_field'), matching: find.byType(ListTile)));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(input.controller!.selection,
        TextSelection.collapsed(offset: nextOffset));
    expect(input.focusNode!.hasPrimaryFocus, isTrue);
    expect(file.readAsBytesSync(), originalBytes);
    stdout.writeln(jsonEncode({
      'provider': 'rust-analyzer',
      'bufferEol': 'LF',
      'diskEol': 'CRLF',
      'version': provider.version,
      'field': field,
      'selection': [firstSelection.baseOffset, firstSelection.extentOffset],
      'editedVersion': revised.version,
      'renamedField': newField,
      'editedSelection': [nextOffset, nextOffset],
      'focusAfterClick': 'outline',
      'focusAfterEnter': 'editor',
      'bomCrlfAndDiskBytesStable': true,
    }));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }, skip: Platform.environment['ALULA_TEST_REAL_OUTLINE'] != '1');
}
