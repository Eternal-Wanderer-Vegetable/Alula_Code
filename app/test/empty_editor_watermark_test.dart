import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/product_icon_theme.dart';
import 'package:alula_app/workbench/welcome_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Finder action(String id) => find.byKey(ValueKey('watermark-action-$id'));
  final mark = find.byKey(const ValueKey('watermark-letterpress'));
  final welcome = find.byKey(const ValueKey('watermark-show-welcome'));

  Widget group({
    required List<String> invoked,
    Map<String, String> shortcuts = const {},
    Size size = const Size(500, 550),
    bool recent = false,
    String? hidden,
  }) =>
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox.fromSize(
              size: size,
              child: EmptyEditorGroupWatermark(
                isCommandVisible: (id) => id != hidden,
                hasRecent: recent,
                shortcutFor: (id) => shortcuts[id],
                onRunCommand: invoked.add,
                onShowWelcome: () => invoked.add('welcome'),
              ),
            ),
          ),
        ),
      );

  testWidgets('empty editor aligns actions and renders only bound shortcuts',
      (tester) async {
    final invoked = <String>[];
    await tester.pumpWidget(group(invoked: invoked, shortcuts: const {
      showCommandsCommandId: 'Ctrl+Shift+P',
      'file.openFolder': 'Ctrl+K Ctrl+O',
    }));
    final commands = action(showCommandsCommandId);
    expect(tester.getSize(mark), const Size.square(256));
    expect(tester.getSize(commands), const Size(320, 28));
    expect(tester.getTopLeft(commands).dy - tester.getBottomLeft(mark).dy, 24);
    expect(
        tester.getTopLeft(action(quickOpenCommandId)).dy -
            tester.getTopLeft(commands).dy,
        28);
    expect(
        tester
            .widget<ProductIcon>(find.descendant(
                of: commands, matching: find.byType(ProductIcon)))
            .id,
        'watermark-commands');
    expect(find.text('Ctrl'), findsNWidgets(3));
    expect(find.text('Shift'), findsOneWidget);
    expect(find.text('K'), findsOneWidget);
    expect(find.text('O'), findsOneWidget);
    expect(action('file.openRecent'), findsNothing);

    await tester.pumpWidget(group(
        invoked: invoked,
        recent: true,
        shortcuts: const {showCommandsCommandId: 'F1'}));
    expect(find.text('Ctrl'), findsNothing);
    expect(find.text('F1'), findsOneWidget);
    await tester.tap(action('file.openRecent'));
    await tester.tap(action(quickOpenCommandId));
    await tester.tap(action('workbench.action.files.newUntitledFile'));
    await tester.tap(welcome);
    expect(invoked, [
      'file.openRecent',
      quickOpenCommandId,
      'workbench.action.files.newUntitledFile',
      'welcome'
    ]);
  });

  testWidgets('Space stays named when the group hides its keycaps',
      (tester) async {
    const chord = KeyChord(key: LogicalKeyboardKey.space, control: true);
    final shortcuts = {showCommandsCommandId: chord.display};
    await tester.pumpWidget(group(invoked: [], shortcuts: shortcuts));
    expect(find.text('Space'), findsOneWidget);
    for (final width in [200.0, 201.0]) {
      await tester.pumpWidget(
          group(invoked: [], shortcuts: shortcuts, size: Size(width, 550)));
      expect(tester.getSize(action(showCommandsCommandId)).width, 200);
      expect(find.text('Space'), findsNothing);
      expect(tester.getSemantics(action(showCommandsCommandId)).label,
          contains('Ctrl+Space'));
    }
  });

  testWidgets('short narrow groups preserve the visible actions and scroll',
      (tester) async {
    final invoked = <String>[];
    await tester.pumpWidget(group(
      invoked: invoked,
      size: const Size(112, 85),
      hidden: 'file.openFolder',
      shortcuts: const {showCommandsCommandId: 'Ctrl+Shift+P'},
    ));
    expect(tester.takeException(), isNull);
    expect(mark, findsNothing);
    expect(find.text('Ctrl'), findsNothing);
    expect(action('file.openFolder'), findsNothing);
    await tester.tap(action(showCommandsCommandId));
    await tester.ensureVisible(welcome);
    await tester.pumpAndSettle();
    await tester.tap(welcome);
    expect(invoked, [showCommandsCommandId, 'welcome']);
  });
}
