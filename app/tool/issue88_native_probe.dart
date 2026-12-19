import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/secondary_sidebar_layout.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/sidebar_view_locations.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:alula_app/workbench/desktop_window.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final directory = Platform.environment['ALULA88_PROFILE']!;
  final current = await WindowController.fromCurrentEngine();
  final payload = AuxiliaryWindowPayload.fromArguments(current.arguments);
  if (payload.isAuxiliary) {
    await runAlulaAuxiliaryEngine(payload.toArguments());
  } else {
    final layout = LayoutStore(path: '$directory/layout.json');
    final seed = WorkbenchLayout()
      ..moveSidebarView('search', secondarySidebarViewLocation)
      ..setRegionCollapsed('panel', false)
      ..setRegionCollapsed(secondarySidebarRegion, false);
    if (!File('$directory/layout.json').existsSync()) layout.save(seed.root);
    seed.dispose();
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        title: 'Alula 88 Target',
        size: Size(990, 660),
        minimumSize: Size(700, 480),
        titleBarStyle: TitleBarStyle.hidden,
      ),
      () async {
        await windowManager.setPosition(const Offset(480, 80));
        await windowManager.show();
        await windowManager.focus();
      },
    );
    runApp(AlulaApp(
      useDesktopStartupEditor: false,
      windowControls: true,
      autoFolder: '$directory/destination',
      recentHistoryPath: '$directory/recent.json',
      sessionStore: SessionStore(path: '$directory/session.json'),
      layoutStore: layout,
      keybindingsStore: KeybindingsStore(path: '$directory/keybindings.json'),
    ));
  }
  final output =
      File('$directory/${payload.isAuxiliary ? 'aux' : 'main'}.json');
  Timer.periodic(const Duration(milliseconds: 125), (_) {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return;
    final keys = <String, List<double>>{};
    final texts = <String, List<double>>{};
    final docs = <Object?>[];
    final focusPath = <String>[];
    final focused = FocusManager.instance.primaryFocus;
    var focusElement = focused?.context as Element?;
    if (focusElement != null) {
      focusPath.add(focusElement.widget.toStringShort());
      focusElement.visitAncestorElements((element) {
        final key = element.widget.key;
        if (key is ValueKey) focusPath.add(key.value.toString());
        return true;
      });
    }
    void visit(Element element, [String? region]) {
      final widget = element.widget;
      final id = widget.key is ValueKey
          ? (widget.key! as ValueKey).value.toString()
          : null;
      if (id != null &&
          (id.startsWith('editor-body-drop-') ||
              id.startsWith('auxiliary-group-body-'))) {
        region = id;
      }
      if (widget is RustTextInputField) {
        final input = widget.inputWindow;
        docs.add({
          'region': region,
          'id': input.document.id,
          'committed': input.document.resync().content,
          'displayed': input.presentedText,
          'focused': widget.focusNode?.hasPrimaryFocus,
        });
      }
      final object = element.findRenderObject();
      if (object is RenderBox && object.attached && object.hasSize) {
        final point = object.localToGlobal(Offset.zero);
        final rect = [
          point.dx,
          point.dy,
          object.size.width,
          object.size.height
        ];
        if (id != null) keys[id] = rect;
        if (widget is Text && widget.data != null) texts[widget.data!] = rect;
      }
      element.visitChildren((child) => visit(child, region));
    }

    try {
      visit(root);
      output.writeAsStringSync(jsonEncode({
        'keys': keys,
        'texts': texts,
        'docs': docs,
        'focus': focused?.debugLabel,
        'focusPath': focusPath,
        'dpr': WidgetsBinding
            .instance.platformDispatcher.views.first.devicePixelRatio,
      }));
    } on Object {
      // The next snapshot will see the new layout after a window transition.
    }
  });
}
