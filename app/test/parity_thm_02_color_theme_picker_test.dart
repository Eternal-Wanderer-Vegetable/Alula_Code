import 'dart:convert';
import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/bundled_color_themes.dart';
import 'package:alula_app/workbench/color_theme_picker.dart';
import 'package:alula_app/workbench/command_history_store.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/quick_input.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

const _pickerDuration = Duration(milliseconds: 220);
const _windows = TargetPlatformVariant({TargetPlatform.windows});
Finder _key(String id) => find.byKey(ValueKey(id));
final _picker = _key('quick-input');
final _input = find.descendant(of: _picker, matching: find.byType(TextField));

void main() => colorThemePickerTests();

void colorThemePickerTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  testWidgets('parity-thm-02 installed group ordering and current item',
      (tester) async {
    final catalog = await tester.runAsync(ColorThemeCatalog.read);
    final items = colorThemePickerItems(
      catalog!,
      currentId: 'Dark+',
      onPreview: (_) {},
      onAccept: (_) {},
    );
    final groups = <String, List<String>>{};
    String? label;
    for (final item in items) {
      if (item.kind == QuickItemKind.separator) {
        label = item.label;
        groups[label] = [];
      } else {
        groups[label]!.add(item.label);
      }
    }
    expect(groups.keys, ['浅色主题', '深色主题', '高对比度主题']);
    expect(groups['浅色主题'], [
      'Light 2026',
      'Light (Visual Studio)',
      'Light Modern',
      'Light+',
      'Quiet Light',
      'Solarized Light',
    ]);
    expect(groups['深色主题'], [
      'Dark 2026',
      'Abyss',
      'Dark (Visual Studio)',
      'Dark Modern',
      'Dark+',
      'Kimbie Dark',
      'Monokai',
      'Monokai Dimmed',
      'Red',
      'Solarized Dark',
      'Tomorrow Night Blue',
    ]);
    expect(groups['高对比度主题'], [
      'Dark High Contrast',
      'Light High Contrast',
    ]);
    expect(items.singleWhere((item) => item.initiallyActive).label, 'Dark+');
  }, variant: _windows);

  testWidgets('parity-thm-02 keyboard preview, cancel, menu and user save',
      (tester) async {
    final fixture = _ThemeWindowFixture(tester);
    const original = '\uFEFF{\r\n  // user\r\n'
        '  "workbench.colorTheme": "Dark 2026",\r\n'
        '  "editor.tabSize": 7,\r\n}\r\n';
    fixture.user.writeAsStringSync(original);
    await fixture.open(fixture.project.path);
    final editor = find.byType(EditableText).first;
    await tester.tap(editor);
    await tester.pumpAndSettle();
    final editorFocus = tester.widget<EditableText>(editor).focusNode;
    expect(editorFocus.hasPrimaryFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    await tester.enterText(_input, selectColorThemeCommandId);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _waitForThemePicker(tester);
    expect(fixture.theme, 'Dark 2026');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(_pickerDuration);
    await tester.pumpAndSettle();
    expect(fixture.theme, 'Abyss');
    expect(fixture.user.readAsBytesSync(), utf8.encode(original));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 350));
    expect(_picker, findsNothing);
    expect(fixture.theme, 'Dark 2026');
    expect(fixture.user.readAsBytesSync(), utf8.encode(original));
    expect(editorFocus.hasPrimaryFocus, isTrue);

    await tester.tap(find.byMaterialTooltip('Manage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('主题'));
    await tester.pumpAndSettle();
    await tester.tap(_key('activity-bar-manage-color-theme'));
    await _waitForThemePicker(tester);
    await _chooseTheme(tester, 'Light 2026');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fixture.theme, 'Light 2026');
    expect(fixture.user.readAsBytesSync(),
        utf8.encode(original.replaceFirst('Dark 2026', 'Light 2026')));
    expect(fixture.folderSettings.existsSync(), isFalse);

    await fixture.open(fixture.project.path);
    expect(fixture.theme, 'Light 2026');
    await _openThemeChord(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fixture.user.readAsBytesSync(),
        utf8.encode(original.replaceFirst('Dark 2026', 'Light 2026')));
  }, variant: _windows);

  testWidgets('parity-thm-02 workspace override and failed write rollback',
      (tester) async {
    final fixture = _ThemeWindowFixture(tester);
    const user = '{ "workbench.colorTheme": "Dark 2026" }\n';
    const workspace = '{\r\n  "folders": [{"path": "project"}],\r\n'
        '  "settings": {\r\n'
        '    // Workspace keeps its own theme\r\n'
        '    "workbench.colorTheme": "Abyss",\r\n'
        '  },\r\n}\r\n';
    fixture.user.writeAsStringSync(user);
    fixture.workspace.writeAsStringSync(workspace);
    fixture.folderSettings.parent.createSync();
    const folder = '{ "workbench.colorTheme": "Red" }\n';
    fixture.folderSettings.writeAsStringSync(folder);

    await fixture.open(fixture.workspace.path);
    expect(fixture.theme, 'Abyss');
    await _openThemeChord(tester);
    await _chooseTheme(tester, 'Light 2026');
    expect(fixture.theme, 'Light 2026');
    expect(fixture.workspace.readAsBytesSync(), utf8.encode(workspace));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final saved = workspace.replaceFirst('Abyss', 'Light 2026');
    expect(fixture.workspace.readAsBytesSync(), utf8.encode(saved));
    expect(fixture.user.readAsStringSync(), user);
    expect(fixture.folderSettings.readAsStringSync(), folder);

    await fixture.open(fixture.workspace.path);
    expect(fixture.theme, 'Light 2026');
    await fixture.open(null);
    expect(fixture.theme, 'Dark 2026');

    await fixture.open(fixture.workspace.path);
    await _openThemeChord(tester);
    await _chooseTheme(tester, 'Dark 2026');
    expect(fixture.theme, 'Dark 2026');

    final broken = saved.replaceFirst(
        '"Light 2026",', '"Light 2026",\r\n    invalidProperty,');
    fixture.workspace.writeAsStringSync(broken, flush: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fixture.theme, 'Light 2026');
    expect(fixture.workspace.readAsBytesSync(), utf8.encode(broken));
    expect(fixture.user.readAsStringSync(), user);
    expect(fixture.notifications.items.single.message, contains('无法修改'));

    fixture.workspace.writeAsStringSync(saved, flush: true);
    await fixture.open(fixture.project.path);
    expect(fixture.theme, 'Red');
    await _openThemeChord(tester);
    await _chooseTheme(tester, 'Dark 2026');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fixture.folderSettings.readAsStringSync(),
        folder.replaceFirst('Red', 'Dark 2026'));
    expect(fixture.workspace.readAsStringSync(), saved);
  }, variant: _windows);
}

Future<void> _openThemeChord(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _waitForThemePicker(tester);
}

Future<void> _waitForThemePicker(WidgetTester tester) async {
  for (var i = 0; i < 30 && _picker.evaluate().isEmpty; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
  expect(tester.widget<TextField>(_input).decoration!.hintText, '选择颜色主题');
}

Future<void> _chooseTheme(WidgetTester tester, String label) async {
  await tester.enterText(_input, label);
  await tester.pump();
  await tester.pump(_pickerDuration);
  await tester.pumpAndSettle();
  expect(_key('qi-$label'), findsOneWidget);
}

class _ThemeWindowFixture {
  _ThemeWindowFixture(this.tester) {
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    project.createSync();
    document.writeAsStringSync('file for focus restoration\n');
    addTearDown(() async {
      await _close();
      await tester.runAsync(() => temp.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  final WidgetTester tester;
  final temp = Directory.systemTemp.createTempSync('thm02-');
  late NotificationCenter notifications;
  int _window = 0;
  String _path(String name) => p.join(temp.path, name);
  Directory get project => Directory(_path('project'));
  File get document => File(p.join(project.path, 'sample.txt'));
  File get user => File(_path('settings.json'));
  File get workspace => File(_path('sample.code-workspace'));
  File get folderSettings =>
      File(p.join(project.path, '.vscode', 'settings.json'));

  String get theme => WorkbenchColors.of(
        tester.element(_key('workbench-title-surface')),
      ).id;

  Future<void> _close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 550));
  }

  Future<void> open(String? target) async {
    if (_window > 0) await _close();
    notifications = NotificationCenter();
    await tester.pumpWidget(AlulaApp(
      autoFolder: target,
      startupFile: target == null ? null : document.path,
      commandHistoryStore:
          CommandHistoryStore(path: _path('command-history.json')),
      recentHistoryPath: _path('recent.json'),
      keybindingsStore: KeybindingsStore(path: _path('keybindings.json')),
      sessionStore: SessionStore(path: _path('session-${_window++}.json')),
      layoutStore: LayoutStore(path: _path('layout.json')),
      notificationCenter: notifications,
    ));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
  }
}
