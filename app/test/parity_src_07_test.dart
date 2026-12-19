import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  testWidgets('SRC-07 navigates UTF-16 matches and rejects stale locations',
      (tester) async {
    mockNativeDragDrop();
    final fixture = jsonDecode(File(
      '../tools/vscode-parity/fixtures/src-07/result-navigation.json',
    ).readAsStringSync()) as Map<String, dynamic>;
    final root = Directory.systemTemp.createTempSync('alula-src07-');
    tester.view.physicalSize = const Size(1360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => root.delete(recursive: true));
    });
    for (final entry in (fixture['files'] as Map<String, dynamic>).entries) {
      File(p.join(root.path, entry.key))
          .writeAsStringSync(entry.value as String);
    }
    var clipboard = '';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    late CommandService commands;
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          autoLsp: false,
          layoutStore: LayoutStore(path: p.join(root.path, 'layout.json')),
          sessionStore: SessionStore(path: p.join(root.path, 'session.json')),
          keybindingsStore:
              KeybindingsStore(path: p.join(root.path, 'keys.json')),
          onCommandServiceReady: (value) => commands = value,
        ),
      ));
      await commands.execute('view.search');
      await tester.pump();
      await tester.tap(find.byMaterialTooltip('使用正则表达式'));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('search-input')),
          fixture['query'] as String);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      final status = find.byKey(const ValueKey('search-status'));
      await _wait(tester,
          () => tester.widget<Text>(status).data?.contains('4 个匹配') ?? false);
      final name = fixture['unicodeFile'] as String;
      Finder row(String file, int line) => find.ancestor(
          of: find.text('$file · 行 $line'), matching: find.byType(ListTile));
      final editor = find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byWidgetPredicate((widget) =>
            widget is EditableText &&
            widget.controller.text.startsWith('开头😀')),
      );
      bool selected(int index) {
        final [start, end] =
            (fixture['normalizedOffsets'] as List)[index] as List;
        return tester.widgetList<EditableText>(editor).any((field) =>
            field.controller.selection.start == start &&
            field.controller.selection.end == end &&
            field.controller.selection.textInside(field.controller.text) ==
                fixture['selected']);
      }

      final first = row(name, 1);
      await tester.tap(first);
      await _wait(tester, () => selected(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await _wait(tester, () => selected(1));
      expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await _wait(tester, () => selected(0));

      Future<void> rowAction(Finder target, String label) async {
        await tester.ensureVisible(target);
        await tester.pump();
        await tester.tap(target, buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await rowAction(first, '复制匹配');
      expect(clipboard, fixture['clipboard']);
      await rowAction(first, '复制路径');
      expect(clipboard, p.join(root.path, name));
      await rowAction(first, '在侧边打开');
      await _wait(tester, () => editor.evaluate().length == 2 && selected(0));
      expect(
        tester
            .widgetList<EditableText>(editor)
            .where((field) => field.focusNode.hasFocus),
        hasLength(1),
      );

      final stale = fixture['staleFile'] as String;
      File(p.join(root.path, stale)).writeAsStringSync('内容已改变\r\n');
      await tester.tap(row(stale, 1));
      await _wait(tester,
          () => tester.widget<Text>(status).data?.contains('搜索结果已过期') ?? false);
      final missing = fixture['missingFile'] as String;
      File(p.join(root.path, missing)).deleteSync();
      await tester.tap(row(missing, 1));
      await _wait(tester,
          () => tester.widget<Text>(status).data?.contains('文件已失效') ?? false);
    });
  }, skip: !_hasRipgrep());
}

Future<void> _wait(WidgetTester tester, bool Function() predicate) async {
  for (var attempt = 0; attempt < 100 && !predicate(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(predicate(), isTrue);
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
