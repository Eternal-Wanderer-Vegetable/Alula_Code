import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/problems_table.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

const rootSource = '\ufeff#[path = "left/other.rs"] pub mod left;\r\n'
    '#[path = "right/other.rs"] pub mod right;\r\n';
const leftSource = '\ufeffpub fn left() -> u32 { /* 🦊 */ "mismatch" }\r\n'
    'pub fn second() -> bool { 7 }\r\n';
const otherSource = 'pub fn other() -> usize { /* 🐙 */ false }\r\n';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final profile = Platform.environment['ALULA_AUX_COMPACT_DIR']!;
  final workspace = Directory('$profile/workspace')..createSync();
  final sourceDir = Directory('${workspace.path}/src')..createSync();
  final root = File('${sourceDir.path}/lib.rs');
  if (!root.existsSync()) root.writeAsStringSync(rootSource);
  final leftDir = Directory('${sourceDir.path}/left')..createSync();
  final rightDir = Directory('${sourceDir.path}/right')..createSync();
  final left = File('${leftDir.path}/other.rs');
  if (!left.existsSync()) {
    final longFixture = Platform.environment['ALULA_P307_KIND'] == 'call';
    final previewPadding = List.filled(
      80,
      '// Preview viewport fixture\r\n',
    ).join();
    left.writeAsStringSync(
      longFixture
          ? leftSource.replaceFirst(
              'pub fn second',
              '${previewPadding}pub fn second',
            )
          : leftSource,
    );
  }
  final other = File('${rightDir.path}/other.rs');
  if (!other.existsSync()) other.writeAsStringSync(otherSource);
  final manifest = File('${workspace.path}/Cargo.toml');
  if (!manifest.existsSync()) {
    manifest.writeAsStringSync(
      '[package]\nname = "alula_diagnostics_fixture"\nversion = "0.1.0"\nedition = "2021"\n',
    );
  }
  final seed = defaultLayout();
  seed.children.first.weight = 0.48;
  final panel = seed.children.last as WbLeaf;
  panel.weight = 0.52;
  panel.lastWeight = 0.52;
  final layout = LayoutStore(path: '$profile/layout.json');
  if (!File('$profile/layout.json').existsSync()) layout.save(seed);
  final session = SessionStore(path: '$profile/session.json');
  if (!File('$profile/session.json').existsSync() &&
      !session.save({
        'v': 1,
        'workspace': workspace.path,
        'focused': 'editor',
        'groups': [
          {
            'region': 'editor',
            'active': 3,
            'preview': 3,
            'docs': [
              {'id': 2, 'path': root.path},
              {'id': 3, 'path': left.path},
              {'id': 4, 'path': other.path},
            ],
          },
        ],
      })) {
    throw StateError('Could not seed diagnostics fixture session');
  }
  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    const WindowOptions(
      title: 'Alula Problems Fixture',
      size: Size(920, 660),
      minimumSize: Size(620, 420),
      titleBarStyle: TitleBarStyle.hidden,
      windowButtonVisibility: true,
    ),
    () async {
      await windowManager.show();
      if (Platform.isWindows) {
        await windowManager.setBounds(const Rect.fromLTWH(770, 150, 990, 760));
      }
      await windowManager.focus();
    },
  );
  runApp(
    AlulaApp(
      layoutStore: layout,
      sessionStore: session,
      keybindingsStore: KeybindingsStore(path: '$profile/keybindings.json'),
      windowControls: true,
      autoLsp: true,
    ),
  );
  observe(profile);
}

void observe(String profile) {
  final requests = File('$profile/measure');
  final output = File('$profile/main.json');
  String? last;
  var reading = false;

  Timer.periodic(const Duration(milliseconds: 90), (_) async {
    if (reading || !requests.existsSync()) return;
    final step = requests.readAsStringSync();
    if (step.isEmpty || step == last) return;
    reading = true;
    try {
      final copyMenu = <String, List<double>>{};
      bool? panelCollapsed;
      int? panelTab;
      var problemsFocused = false;
      var resultsFocused = false;
      var resultsPrimary = false;
      List<double>? editorFindBounds;
      List<double>? collapseAllBounds;
      List<double>? modeBounds;
      String? modeTooltip;
      String? tableRole;
      String? tableLabel;
      final tableRows = <Map<String, Object?>>[];
      List<String>? columnLabels;
      List<List<double>> headerCells = const [];
      final columnSashes = <String, List<double>>{};
      final roles = <String, int>{};
      List<double>? problemsTabBounds;
      List<double>? completionTabBounds;
      var filterFocused = false;
      var noFilterResults = false;
      var noActiveFileProblems = false;
      String? filterText;
      int? filterCaret;
      String? filterCount;
      String? filterCountLabel;
      List<double>? filterBounds;
      List<double>? clearFilterBounds;
      List<double>? resetFiltersBounds;
      var resetFiltersFocused = false;
      final focusChain = <Element>{};
      final focusedElement = FocusManager.instance.primaryFocus?.context;
      if (focusedElement is Element) {
        focusChain.add(focusedElement);
        focusedElement.visitAncestorElements((ancestor) {
          focusChain.add(ancestor);
          return true;
        });
      }
      List<double>? optionsBounds;
      final filterOptions = <Map<String, Object?>>[];
      final inputs = <Element, TextField?>{};
      final problemRows = <Map<String, Object?>>[];
      final groupHeaders = <Map<String, Object?>>[];
      List<double>? bounds(Element? element) {
        final render = element?.findRenderObject();
        if (render is! RenderBox || !render.hasSize) return null;
        final origin = render.localToGlobal(Offset.zero);
        return [
          origin.dx,
          origin.dy,
          origin.dx + render.size.width,
          origin.dy + render.size.height,
        ];
      }

      List<List<double>> cellBounds(Element node, String role) {
        final cells = <List<double>>[];
        void visit(Element element) {
          final widget = element.widget;
          if (widget is Semantics && widget.properties.role?.name == role) {
            final cell = bounds(element);
            if (cell != null) cells.add(cell);
            return;
          }
          element.visitChildren(visit);
        }

        node.visitChildren(visit);
        return cells;
      }

      void walk(Element element, {Element? editor}) {
        final widget = element.widget;
        if (widget is PopupMenuItem && widget.key is ValueKey<String>) {
          final action = (widget.key! as ValueKey<String>).value;
          final rect = bounds(element);
          if (rect != null && action.startsWith('problems-table-copy')) {
            copyMenu[action] = rect;
          }
        }
        if (widget is PopupMenuButton<Object?> && widget.tooltip == '诊断筛选选项') {
          optionsBounds = bounds(element);
        }
        if (widget is CheckedPopupMenuItem<Object?> &&
            widget.child is Text &&
            widget.value is Enum) {
          filterOptions.add({
            'value': (widget.value as Enum).name,
            'label': (widget.child as Text).data,
            'checked': widget.checked,
            'bounds': bounds(element),
          });
        }
        if (widget is TextField &&
            widget.key == const ValueKey('problems-text-filter')) {
          filterText = widget.controller?.text;
          filterCaret = widget.controller?.selection.extentOffset;
          filterFocused = widget.focusNode?.hasFocus ?? false;
          filterBounds = bounds(element);
        }
        if (widget is Text &&
            widget.key == const ValueKey('problems-filter-count')) {
          filterCount = widget.data;
          filterCountLabel = widget.semanticsLabel;
        }
        if (widget is IconButton && widget.tooltip == '清除诊断文本筛选') {
          clearFilterBounds = bounds(element);
        }
        if (widget is TextButton &&
            widget.child is Text &&
            (widget.child as Text).data == '清除筛选') {
          resetFiltersBounds = bounds(element);
          resetFiltersFocused = focusChain.contains(element);
        }
        if (widget is Text && widget.data == '当前文件没有诊断') {
          noActiveFileProblems = true;
        }
        if (widget is Text && widget.data == '没有匹配的诊断') {
          noFilterResults = true;
        }
        if (widget is AlulaStatusBar) panelCollapsed = widget.panelCollapsed;
        if (widget is TabBarView && (widget.controller?.length ?? 0) >= 4) {
          final boundsInWindow = bounds(element);
          if (boundsInWindow != null &&
              boundsInWindow[2] > boundsInWindow[0] &&
              boundsInWindow[3] > boundsInWindow[1]) {
            panelTab = widget.controller!.index;
          }
        }
        if (widget is Focus &&
            widget.key == const ValueKey('problems-panel-focus')) {
          problemsFocused = widget.focusNode?.hasFocus ?? false;
        }
        if (widget is Focus &&
            widget.key == const ValueKey('problems-results-focus')) {
          resultsFocused = widget.focusNode?.hasFocus ?? false;
          resultsPrimary = widget.focusNode?.hasPrimaryFocus ?? false;
        }
        if (widget is TextField &&
            widget.key == const ValueKey('find-query-input')) {
          editorFindBounds = bounds(element);
        }
        if (widget is Offstage && widget.offstage) return;
        if (widget is RustTextInputField) {
          editor = element;
          inputs[element] = null;
        }
        if (editor != null && widget is TextField) inputs[editor] ??= widget;
        if (widget is IconButton &&
            widget.key == const ValueKey('problems-collapse-all')) {
          collapseAllBounds = bounds(element);
        }
        if (widget is IconButton &&
            widget.key == const ValueKey('problems-view-mode-toggle')) {
          modeBounds = bounds(element);
          modeTooltip = widget.tooltip;
        }
        if (widget is Semantics) {
          final role = widget.properties.role?.name;
          if (role != null) roles.update(role, (n) => n + 1, ifAbsent: () => 1);
          if (widget.key == const ValueKey('problems-table')) {
            tableRole = role;
            tableLabel = widget.properties.label;
          }
        }
        if (widget.key case ValueKey<String>(value: final name)
            when name.startsWith('problems-table-column-resize-')) {
          final sash = bounds(element);
          if (sash != null) columnSashes[name.split('-').last] = sash;
        }
        if (widget is ProblemsTableLine && widget.header) {
          headerCells = cellBounds(element, 'columnHeader');
          columnLabels = [
            (widget.code as Text).data!,
            (widget.message as Text).data!,
            (widget.file as Text).data!,
            (widget.source as Text).data!,
          ];
        }
        if (widget is ListTile && widget.title is ProblemsTableLine) {
          final cells = widget.title! as ProblemsTableLine;
          final key = widget.key;
          String label(Widget widget) {
            final text = (widget is Tooltip ? widget.child : widget) as Text;
            return text.data ?? text.textSpan!.toPlainText();
          }

          tableRows.add({
            'groupKey': key is ValueKey<(ValueKey<String>, int)>
                ? key.value.$1.value
                : null,
            'severity': (cells.severity as Semantics).properties.label,
            'code': label(cells.code),
            'message': label(cells.message),
            'file': label(cells.file),
            'source': label(cells.source),
            'cells': cellBounds(element, 'cell'),
            'canOpen': widget.onTap != null,
            'focused': focusChain.contains(element),
            'selected': widget.selected,
            'bounds': bounds(element),
          });
        }
        if (widget is Tab) {
          if (widget.text == '诊断') problemsTabBounds = bounds(element);
          if (widget.text == '补全') completionTabBounds = bounds(element);
        }
        final key = widget.key;
        if (widget is Semantics &&
            key is ValueKey<String> &&
            key.value.startsWith('problems-file-group-')) {
          groupHeaders.add({
            'key': key.value,
            'label': widget.properties.label,
            'header': widget.properties.header,
            'expanded': widget.properties.expanded,
            'button': widget.properties.button,
            'focused': focusChain.contains(element),
            'bounds': bounds(element),
          });
        }
        if (widget is ListTile &&
            widget.title is! ProblemsTableLine &&
            key is ValueKey<(ValueKey<String>, int)> &&
            key.value.$1.value.startsWith('problems-file-group-')) {
          final locations = <Text>[];
          void collect(Element item) {
            final child = item.widget;
            if (child is Text &&
                child.key == const ValueKey('problems-tree-location')) {
              locations.add(child);
            }
            item.visitChildren(collect);
          }

          element.visitChildren(collect);
          final location = locations.single;
          problemRows.add({
            'groupKey': key.value.$1.value,
            'row': key.value.$2,
            'location': location.data ?? location.textSpan!.toPlainText(),
            'locationLabel': location.semanticsLabel,
            'focused': focusChain.contains(element),
            'bounds': bounds(element)
          });
        }
        element.visitChildren((child) => walk(child, editor: editor));
      }

      WidgetsBinding.instance.rootElement?.visitChildren(walk);
      Element? editor;
      for (final item in inputs.entries) {
        editor ??= item.key;
        if (item.value?.focusNode?.hasFocus ?? false) {
          editor = item.key;
          break;
        }
      }
      final widget = editor?.widget as RustTextInputField?;
      final document = widget?.inputWindow.document;
      final selection = inputs[editor]?.controller?.selection;
      final scroll = widget?.scrollController;
      EditableTextState? editableState;
      void findEditable(Element node) {
        if (node is StatefulElement && node.state is EditableTextState) {
          editableState = node.state as EditableTextState;
          return;
        }
        node.visitChildren((child) {
          if (editableState == null) findEditable(child);
        });
      }

      if (editor != null) findEditable(editor);
      final renderEditable = editableState?.renderEditable;
      final caret =
          renderEditable != null && selection != null && selection.isValid
              ? renderEditable.localToGlobal(
                  renderEditable.getLocalRectForCaret(selection.extent).center,
                )
              : null;
      final start = widget?.inputWindow.startUtf16 ?? 0;
      final diagnostics = document?.core.lsp.diagnostics(3);
      final saved = jsonDecode(
        File('$profile/session.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final payload = saved['payload'] as Map<String, dynamic>;
      final savedGroups = payload['groups'] as List<dynamic>;
      final previewDocId = savedGroups
          .cast<Map<String, dynamic>>()
          .where((group) => group['region'] == 'editor')
          .firstOrNull?['preview'];

      output.writeAsStringSync(
        jsonEncode({
          'step': step,
          'windowCount': (await WindowController.getAll()).length,
          'nativeWindowFocused': await windowManager.isFocused(),
          'editorFocused': widget?.focusNode?.hasFocus,
          'editor': widget?.semanticsLabel,
          'editorBounds': bounds(editor),
          'editorScrollOffset':
              scroll != null && scroll.hasClients ? scroll.offset : null,
          'editorCaretY': caret?.dy,
          'abi': document?.core.abiVersion,
          'version': document?.version,
          'documentId': document?.id,
          'savedPreviewDocumentId': previewDocId,
          'text': document?.resync().content,
          'mirror': widget?.inputWindow.text,
          'selection': selection == null
              ? null
              : [selection.baseOffset + start, selection.extentOffset + start],
          'diagnostics': diagnostics,
          'otherDiagnostics': document?.core.lsp.diagnostics(4),
          'cleanDiagnostics': document?.core.lsp.diagnostics(2),
          'panelCollapsed': panelTab == null,
          'statusBarPanelCollapsed': panelCollapsed,
          'panelTab': panelTab,
          'problemsFocused': problemsFocused,
          'resultsFocused': resultsFocused,
          'resultsPrimary': resultsPrimary,
          'editorFindBounds': editorFindBounds,
          'collapseAllBounds': collapseAllBounds,
          'copyMenu': copyMenu,
          'modeBounds': modeBounds,
          'modeTooltip': modeTooltip,
          'tableRole': tableRole,
          'tableLabel': tableLabel,
          'tableRows': tableRows,
          'columnLabels': columnLabels,
          'headerCells': headerCells,
          'columnSashes': columnSashes,
          'roles': roles,
          'problemsTabBounds': problemsTabBounds,
          'completionTabBounds': completionTabBounds,
          'filterFocused': filterFocused,
          'filterText': filterText,
          'filterCaret': filterCaret,
          'filterCount': filterCount,
          'filterCountLabel': filterCountLabel,
          'filterBounds': filterBounds,
          'clearFilterBounds': clearFilterBounds,
          'resetFiltersBounds': resetFiltersBounds,
          'resetFiltersFocused': resetFiltersFocused,
          'optionsBounds': optionsBounds,
          'filterOptions': filterOptions,
          'noFilterResults': noFilterResults,
          'noActiveFileProblems': noActiveFileProblems,
          'problemRows': problemRows,
          'groupHeaders': groupHeaders,
        }),
      );
      last = step;
    } catch (error, stack) {
      File('$profile/main.errors.log')
          .writeAsStringSync('$step $error\n$stack\n', mode: FileMode.append);
      last = step;
    } finally {
      reading = false;
    }
  });
}
