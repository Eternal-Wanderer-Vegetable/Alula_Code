import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'document symbol picker rebinds pending requests and restores focus',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('alula-picker-provider');
    const text = '// 😀\nfn navigation_target() {}\n';
    final bytes = [
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode(text.replaceAll('\n', '\r\n'))
    ];
    final left = File('${root.path}/left.rs')..writeAsBytesSync(bytes);
    final right = File('${root.path}/right.rs')
      ..writeAsStringSync('fn fallback() {}\n');
    final layout = defaultLayout();
    expect(layout.splitLeaf('editor', 'editor-2', Axis.horizontal), isNotNull);
    final layoutStore = LayoutStore(path: '${root.path}/layout.json')
      ..save(layout);
    final sessionStore = SessionStore(path: '${root.path}/session.json')
      ..save({
        'v': 1,
        'workspace': root.path,
        'focused': 'editor',
        'groups': [
          {
            'region': 'editor',
            'active': 2,
            'docs': [
              {'id': 2, 'path': left.path}
            ],
          },
          {
            'region': 'editor-2',
            'active': 3,
            'docs': [
              {'id': 3, 'path': right.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 700));
      await tester.runAsync(() => root.delete(recursive: true));
    });

    late CommandService commands;
    final requests = <_Request>[];
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        sessionStore: sessionStore,
        layoutStore: layoutStore,
        keybindingsStore: KeybindingsStore(path: '${root.path}/keys.json'),
        onCommandServiceReady: (service) => commands = service,
        documentSymbolRequest: (id, version, cancelSignal) {
          final request = _Request(id, version, cancelSignal);
          requests.add(request);
          return request.result.future;
        },
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));

    final picker = find.byKey(const ValueKey('quick-input'));
    final input = find.descendant(of: picker, matching: find.byType(TextField));
    TextField field(String region) => tester.widget<TextField>(find.descendant(
          of: find.byKey(ValueKey('wb-region-$region')),
          matching: find.byKey(const ValueKey('rust-bounded-text-input')),
        ));
    final original = field('editor').controller!.selection;
    final opening = commands.execute('workbench.action.gotoSymbol');
    await tester.pump(const Duration(milliseconds: 120));
    expect(requests.map((request) => request.id), [2]);
    await tester.enterText(input, '@:hit');
    await tester.pump();
    expect(requests, hasLength(1));

    await commands.execute(focusSecondEditorGroupCommandId);
    await tester.pump();
    expect(requests.map((request) => request.id), [2, 3]);
    expect(requests.first.cancelled, isTrue);
    expect(tester.widget<TextField>(input).controller!.text, '@:hit');
    requests[1].complete([]);
    requests.first
        .complete([_row('hitLate', text.indexOf('navigation_target'))]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('qi-hitLate')), findsNothing);
    expect(find.text('没有匹配的文档符号。'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).focusNode!.hasPrimaryFocus, isTrue);
    expect(field('editor').controller!.selection, original);

    await commands.execute(focusFirstEditorGroupCommandId);
    await tester.pump();
    expect(requests.map((request) => request.id), [2, 3, 2]);
    final symbolOffset = text.indexOf('navigation_target');
    requests.last.complete([_row('hitCurrent', symbolOffset)]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('qi-separator-function (1)')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('qi-hitCurrent')), findsOneWidget);
    expect(field('editor').controller!.selection.extentOffset, symbolOffset);
    await tester.enterText(input, '@:missing');
    await tester.pumpAndSettle();
    expect(field('editor').controller!.selection, original);
    expect(requests, hasLength(3));
    await tester.enterText(input, '@:hit');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(await opening, CommandExecutionStatus.executed);
    expect(field('editor').focusNode!.hasPrimaryFocus, isTrue);
    expect(field('editor').controller!.selection.extentOffset, symbolOffset);
    expect(left.readAsBytesSync(), bytes);

    final cancel = commands.execute('workbench.action.gotoSymbol');
    await tester.pump(const Duration(milliseconds: 120));
    await commands.execute(focusSecondEditorGroupCommandId);
    await tester.pump();
    final pending = requests.last;
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(await cancel, CommandExecutionStatus.executed);
    expect(pending.cancelled, isTrue);
    pending.complete([]);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(field('editor-2').focusNode!.hasPrimaryFocus, isTrue);
  });
}

Map<String, Object?> _row(String name, int offset) => {
      'name': name,
      'kind': 12,
      'parent_index': null,
      'start_utf16': offset,
      'range_start_utf16': offset - 3,
      'end_utf16': offset + 'navigation_target'.length,
      'line': 2,
      'end_line': 2,
    };

class _Request {
  _Request(this.id, this.version, Future<void> signal) {
    unawaited(signal.then((_) => cancelled = true));
  }

  final int id;
  final int version;
  final result = Completer<DocumentSymbolSnapshot?>();
  bool cancelled = false;

  void complete(List<Map<String, Object?>> symbols) =>
      result.complete((version: version, symbols: symbols));
}
