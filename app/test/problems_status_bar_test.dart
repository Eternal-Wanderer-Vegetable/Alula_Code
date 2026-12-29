import 'dart:ui' show SemanticsAction;

import 'package:alula_app/workbench/product_icons.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/material_tooltip.dart';

void main() {
  final status = find.byKey(const ValueKey('status-problems'));

  Widget bar(
    ProblemsStatusCounts counts,
    VoidCallback toggle, {
    String detail = '就绪',
    WorkbenchColors? colors,
    bool hasWorkspace = false,
  }) {
    return MaterialApp(
      theme: colors == null ? null : ThemeData(extensions: [colors]),
      home: Scaffold(
        bottomNavigationBar: AlulaStatusBar(
          hasWorkspace: hasWorkspace,
          state: WbSyncState.synced,
          detail: detail,
          lspStatus: 'LSP 在线',
          problems: counts,
          tabCount: 1,
          abiVersion: 46,
          syncCount: 0,
          panelCollapsed: true,
          onTogglePanel: () {},
          onToggleProblems: toggle,
        ),
      ),
    );
  }

  List<String> countText(WidgetTester tester) => tester
      .widgetList<Text>(
          find.descendant(of: status, matching: find.byType(Text)))
      .map((text) => text.data!)
      .toList();

  test('counts errors, warnings and information from one diagnostic snapshot',
      () {
    final counts = ProblemsStatusCounts.fromDiagnostics(const [
      {'severity': 1},
      {'severity': 1},
      {'severity': 2},
      {'severity': 3},
      {},
      {'severity': 4},
      {'severity': 9},
    ]);

    expect((counts.errors, counts.warnings, counts.infos), (2, 1, 2));
    expect(counts.total, 5);
    expect(counts.description, '错误 2，警告 1，信息 2');
  });

  testWidgets('shows zero errors and warnings with an actionable status entry',
      (tester) async {
    var toggles = 0;
    await tester.pumpWidget(bar(const ProblemsStatusCounts(), () => toggles++));

    expect(countText(tester), ['0', '0']);
    expect(find.byIcon(ProductIcons.resolve('info')), findsNothing);
    expect(find.byMaterialTooltip('没有问题'), findsOneWidget);

    final label = find.bySemanticsLabel('没有问题');
    expect(label, findsOneWidget);
    expect(
        tester.getSemantics(label).getSemanticsData().hasAction(
              SemanticsAction.tap,
            ),
        isTrue);
    await tester.tap(status);
    expect(toggles, 1);
  });

  testWidgets('floating panels keep custom and high contrast borders only',
      (tester) async {
    Future<Color?> top(WorkbenchColors colors, {bool workspace = false}) async {
      await tester.pumpWidget(bar(
        const ProblemsStatusCounts(),
        () {},
        colors: colors,
        hasWorkspace: workspace,
      ));
      await tester.pumpAndSettle();
      final surface = tester.widget<Container>(
        find.byKey(const ValueKey('workbench-status-surface')),
      );
      final decoration = surface.foregroundDecoration as BoxDecoration?;
      return (decoration?.border as Border?)?.top.color;
    }

    final modern = WorkbenchColors.forTheme('Dark Modern');
    expect(modern['statusBar.border'], isNotNull);
    expect(await top(modern), isNull);
    expect(await top(modern, workspace: true), isNull);
    final custom = WorkbenchColors.forTheme('Dark Modern', customizations: {
      'statusBar.border': '#346789',
      'statusBar.noFolderBorder': '#123456',
    });
    expect(await top(custom), const Color(0xFF123456));
    expect(await top(custom, workspace: true), const Color(0xFF346789));
    final contrast = WorkbenchColors.forTheme('Default High Contrast');
    expect(await top(contrast), contrast['contrastBorder']);
  });

  testWidgets('diagnostics stay left while editor actions remain together',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final focus = StatusBarKeyboardFocus();
    addTearDown(focus.dispose);
    final position = find.byKey(const ValueKey('status-position'));
    final language = find.byKey(const ValueKey('status-language'));
    var jumps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: AlulaStatusBar(
          keyboardFocus: focus,
          state: WbSyncState.idle,
          detail: '核心已连接',
          detailIsDefault: true,
          lspStatus: 'LSP 未启动',
          lspIsIdle: true,
          problems: const ProblemsStatusCounts(),
          onToggleProblems: () {},
          tabCount: 3,
          abiVersion: 46,
          syncCount: 12,
          panelCollapsed: true,
          onTogglePanel: () {},
          positionLabel: const Text('行 2，列 3'),
          onPositionTap: () => jumps++,
          indentationLabel: '空格: 4',
          onIndentationTap: () {},
          encodingLabel: 'UTF-8',
          onEncodingTap: () {},
          lineEndingLabel: 'LF',
          onLineEndingTap: () {},
          languageLabel: 'Plain Text',
          onLanguageTap: () {},
          resourcePressure: 'normal',
          notificationButton: const SizedBox(width: 16),
        ),
      ),
    ));
    expect(find.text('核心已连接'), findsNothing);
    expect(find.text('LSP 未启动'), findsNothing);
    expect(find.byMaterialTooltip('核心已连接\nLSP 未启动 · 标签 3 · ABI v46 · 同步 12 次'),
        findsOneWidget);
    expect(find.byMaterialTooltip('资源正常'), findsOneWidget);
    for (final id in ['remote', 'error', 'warning', 'chip']) {
      final icon = tester.widget<Icon>(find.byIcon(ProductIcons.resolve(id)));
      expect(icon.size, 16, reason: id);
    }
    for (final width in [1200.0, 680.0]) {
      tester.view.physicalSize = Size(width, 480);
      await tester.pumpAndSettle();
      expect(
          tester.getCenter(find.byIcon(ProductIcons.resolve('remote'))).dx, 26);
      expect(tester.getTopLeft(status).dx, 48);
      expect(tester.getTopLeft(position).dx,
          greaterThan(tester.getRect(status).right));
      expect(
          tester.getRect(language).left - tester.getRect(find.text('LF')).right,
          closeTo(16, 0.01));
      expect(
          tester
              .renderObject<RenderParagraph>(find.text('Plain Text'))
              .didExceedMaxLines,
          isFalse);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(position);
    expect(jumps, 1);
    focus.entry(StatusBarEntry.problems).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focus.entry(StatusBarEntry.position).hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(jumps, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focus.entry(StatusBarEntry.indentation).hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('errors and pressure alerts stay visible without an editor',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: AlulaStatusBar(
          state: WbSyncState.error,
          detail: '保存失败',
          lspStatus: '语言服务已退出',
          problems: const ProblemsStatusCounts(infos: 1),
          onToggleProblems: () {},
          tabCount: 0,
          abiVersion: 46,
          syncCount: 0,
          panelCollapsed: true,
          onTogglePanel: () {},
          resourcePressure: 'critical',
        ),
      ),
    ));
    expect(find.byKey(const ValueKey('status-position')), findsNothing);
    expect(find.byIcon(ProductIcons.resolve('info')), findsOneWidget);
    expect(find.text('保存失败'), findsOneWidget);
    expect(find.text('语言服务已退出'), findsOneWidget);
    expect(find.text('资源紧张'), findsOneWidget);
    expect(find.byMaterialTooltip('资源紧张'), findsOneWidget);
    final chip = tester.widget<Icon>(find.byIcon(ProductIcons.resolve('chip')));
    expect(chip.color, Colors.redAccent);
  });

  testWidgets('ellipsizes a long status detail without losing its semantics',
      (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    try {
      const detail = r'工作区 E:\development\workspace-fixture\long-folder-name';
      await tester.pumpWidget(
        bar(const ProblemsStatusCounts(), () {}, detail: detail),
      );

      final label = find.text(detail);
      final paragraph = tester.renderObject<RenderParagraph>(label);
      expect(paragraph.maxLines, 1);
      expect(paragraph.didExceedMaxLines, isTrue);
      expect(find.bySemanticsLabel(detail), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('packs large counts while keeping exact hover and spoken totals',
      (tester) async {
    await tester.pumpWidget(bar(
      const ProblemsStatusCounts(errors: 999, warnings: 1000, infos: 9999),
      () {},
    ));

    expect(countText(tester), ['999', '1K', '9K']);
    const first = '错误 999，警告 1000，信息 9999';
    expect(find.byMaterialTooltip(first), findsOneWidget);
    expect(find.bySemanticsLabel(first), findsOneWidget);

    await tester.pumpWidget(bar(
      const ProblemsStatusCounts(errors: 0, warnings: 10000, infos: 12000),
      () {},
    ));
    expect(countText(tester), ['0', '10K+', '10K+']);
    const second = '警告 10000，信息 12000';
    expect(find.byMaterialTooltip(second), findsOneWidget);
    expect(find.bySemanticsLabel(second), findsOneWidget);
    expect(find.bySemanticsLabel(first), findsNothing);
  });
}
