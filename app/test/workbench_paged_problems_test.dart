import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/diagnostic_navigation_peek.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  final routes = ValueVariant({'panel', 'F8'});
  testWidgets('Problems reconciles paged diagnostics with fresh publications', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = Directory.systemTemp.createTempSync('alula-paged-problems');
    File fixture(String name, String contents) =>
        File(p.join(root.path, name))..writeAsStringSync(contents);
    const targetBytes = '\ufeff😀 selected target\r\n';
    final source = fixture('m_source.rs', '😀 source text\n');
    final target = fixture('z_target.rs', targetBytes);
    fixture('a_before.rs', '😀 first text\n');
    fixture('p_fill.rs', List.filled(132, '😀 filler text\n').join());
    final trust = WorkspaceTrustStore(applicationDataDirectory: root.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    final core = AlulaCore.load();
    final probe = core.openDoc(984654, '');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      core.lsp.shutdownWorkspace(root.path);
      probe.close();
      root.deleteSync(recursive: true);
    });
    final executable = p.join(
      Directory.current.parent.path,
      'target',
      'debug',
      Platform.isWindows
          ? 'async_completion_fake_lsp.exe'
          : 'async_completion_fake_lsp',
    );
    core.lsp.start(probe.id, root.path, [
      executable,
      p.join(root.path, 'process.log'),
      '0',
      'paged-diagnostics',
    ]);
    final session = SessionStore(path: p.join(root.path, 'session.json'));
    expect(
      session.save({
        'v': 1,
        'focused': 'editor',
        'workspace': root.path,
        'groups': [
          {
            'region': 'editor',
            'active': 3,
            'docs': [
              {'id': 3, 'path': source.path},
            ],
          },
        ],
      }),
      isTrue,
    );
    late CommandService commands;
    await tester.pumpWidget(
      MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          workspaceTrustStore: trust,
          onCommandServiceReady: (value) => commands = value,
          layoutStore: LayoutStore(path: p.join(root.path, 'layout.json')),
          sessionStore: session,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    Future<void> execute(String id) async {
      final result = commands.execute(id);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(await result, CommandExecutionStatus.executed);
    }

    Future<void> awaitCounts(int total) async {
      final received = await tester.runAsync(() async {
        final expiry = Stopwatch()..start();
        do {
          final page = core.lsp.unopenedDiagnosticsPage(
            probe.id,
            openUris: const [],
            limit: 1,
          );
          final counts = page['counts'] as Map<String, Object?>;
          if (counts.values.cast<int>().reduce((a, b) => a + b) == total) {
            return true;
          }
          await Future<void>.delayed(const Duration(milliseconds: 15));
        } while (expiry.elapsed < const Duration(seconds: 4));
        return false;
      });
      expect(received, isTrue);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
            .problems
            .total,
        total,
      );
    }

    final input = find.descendant(
      of: find.byType(RustTextInputField),
      matching: find.byType(TextField),
    );
    TextEditingController editor() =>
        tester.widget<TextField>(input).controller!;
    var startupCompleted = false;
    final startup = commands.execute('lsp.start').whenComplete(() {
      startupCompleted = true;
    });
    for (var attempt = 0; attempt < 200 && !startupCompleted; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(startupCompleted, true);
    expect(await startup, CommandExecutionStatus.executed);
    expect(commands.context['lspReady'], true);
    await awaitCounts(133);
    if (routes.currentValue == 'F8') {
      Future<void> moveBack() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f8);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
      }

      tester.widget<TextField>(input).focusNode!.requestFocus();
      await tester.pump();
      await moveBack();
      await awaitCounts(133);
      expect(editor().text, '😀 first text\n');
      await moveBack();
      await awaitCounts(132);
      final peek = find.byType(DiagnosticNavigationPeek);
      expect(
        tester.widget<DiagnosticNavigationPeek>(peek).message,
        'page beacon',
      );
      expect(tester.widget<DiagnosticNavigationPeek>(peek).ordinal, 132);
      expect(tester.widget<DiagnosticNavigationPeek>(peek).total, 132);
      expect(
        editor().selection,
        const TextSelection(baseOffset: 3, extentOffset: 8),
      );
      expect(
        tester.widget<TextField>(input).focusNode!.hasPrimaryFocus,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.f8);
      await tester.pumpAndSettle();
      expect(editor().text, '😀 first text\n');
      expect(tester.widget<DiagnosticNavigationPeek>(peek).ordinal, 1);
    } else {
      final filter = find.byKey(const ValueKey('problems-text-filter'));
      final next = find.byKey(const ValueKey('problems-workspace-next-page'));
      final first = find.byKey(const ValueKey('problems-workspace-first-page'));
      final results = find.byKey(const ValueKey('problems-results-focus'));
      Finder row(String message) => find.descendant(
        of: results,
        matching: find.text(message, findRichText: true),
      );
      final beacon = row('page beacon');
      await execute('workbench.actions.view.problems');
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(next, findsOneWidget);
      expect(beacon, findsNothing);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(beacon, findsOneWidget);
      expect(first, findsOneWidget);
      await tester.tap(first);
      await tester.pumpAndSettle();
      await tester.enterText(filter, 'page beacon');
      await tester.pumpAndSettle();
      expect(beacon, findsOneWidget);
      expect(
        tester.widget<TextField>(filter).focusNode!.hasPrimaryFocus,
        isTrue,
      );
      await execute(
        'workbench.actions.workbench.panel.markers.view.toggleActiveFile',
      );
      expect(beacon, findsNothing);
      await execute(
        'workbench.actions.workbench.panel.markers.view.toggleActiveFile',
      );
      await tester.pumpAndSettle();
      expect(beacon, findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.widget<Focus>(results).focusNode!.hasFocus, isTrue);
      await execute('workbench.actions.table.workbench.panel.markers.view.viewAsTable');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('problems-table')), findsOneWidget);
      expect(beacon, findsOneWidget);
      expect(tester.widget<Focus>(results).focusNode!.hasFocus, isTrue);
      core.lsp.setUri(
        probe.id,
        File(p.join(root.path, 'refresh.rs')).uri.toString(),
      );
      core.lsp.didOpen(probe.id, languageId: 'rust');
      await awaitCounts(135);
      expect(beacon, findsNothing);
      expect(find.text('没有匹配的诊断'), findsOneWidget);
      expect(editor().text, '😀 source text\n');
      expect(tester.widget<Focus>(results).focusNode!.hasFocus, isTrue);
      await tester.enterText(filter, 'replacement beacon');
      await tester.pumpAndSettle();
      expect(
        row('replacement beacon'),
        findsOneWidget,
      );
    }
    expect(target.readAsBytesSync(), utf8.encode(targetBytes));
  }, variant: routes);
}
