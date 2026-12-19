import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_defaults.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() => menuKeyboardSettingsTests();

void menuKeyboardSettingsTests({bool desktop = false}) {
  testWidgets(
    'CFG-07 applies the two user menu settings independently',
    (tester) async {
      const menuChannel = MethodChannel('flutter/menu');
      final messenger = tester.binding.defaultBinaryMessenger;
      if (!desktop) {
        mockNativeDragDrop();
        messenger.setMockMethodCallHandler(menuChannel, (_) async => null);
      }
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final home = Directory.systemTemp.createTempSync('alula-menu-settings-');
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        if (!desktop) messenger.setMockMethodCallHandler(menuChannel, null);
        await tester.runAsync(() => deleteWatchedFixture(home));
      });

      const mnemonicKey = 'window.enableMenuBarMnemonics';
      const altFocusKey = 'window.customMenuBarAltFocus';
      final platform = switch (defaultTargetPlatform) {
        TargetPlatform.windows => ConfigurationPlatform.windows,
        TargetPlatform.linux => ConfigurationPlatform.linux,
        TargetPlatform.macOS => ConfigurationPlatform.macOS,
        _ => throw StateError('Unsupported desktop test platform'),
      };
      final mac = platform == ConfigurationPlatform.macOS;
      final catalog = ConfigurationDefaults(platform);
      for (final key in [mnemonicKey, altFocusKey]) {
        expect(catalog.lookup(key)?.value, mac ? isNull : isTrue);
      }

      final document = File(p.join(home.path, 'note.txt'))
        ..writeAsStringSync('menu fixture\n');
      final userDirectory = Directory(p.join(home.path, 'profile'))
        ..createSync();
      final settings = File(p.join(userDirectory.path, 'settings.json'))
        ..writeAsStringSync('{}');
      final keys = File(p.join(userDirectory.path, 'keybindings.json'))
        ..writeAsStringSync(jsonEncode([
          {
            'key': 'alt+f',
            'command': 'fixture.menuAltF',
            'when': 'editorTextFocus'
          }
        ]));
      final session = SessionStore(path: p.join(home.path, 'session.json'))
        ..save({
          'v': 1,
          'workbench.editor.useModal': 'off',
          'workbench.startupEditor': 'none',
          'groups': [],
        });
      final layout = LayoutStore(path: p.join(home.path, 'layout.json'));
      var editorChords = 0;
      final titleBar = find.byType(AlulaTitleBar);
      final input = find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byType(EditableText),
      );
      bool editorFocused() =>
          tester.widget<EditableText>(input).focusNode.hasFocus;

      Future<void> mount() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
            startupFile: document.path,
            useDesktopStartupEditor: true,
            layoutStore: layout,
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: keys.path),
            onCommandServiceReady: (commands) => commands.register(Command(
              id: 'fixture.menuAltF',
              title: 'Editor Alt+F',
              category: 'Test',
              run: () async => editorChords++,
            )),
          ),
        ));
        await tester.pumpAndSettle();
        await tester.showKeyboard(input);
        await tester.pumpAndSettle();
        expect(editorFocused(), isTrue);
      }

      Future<void> pressAlt([LogicalKeyboardKey? chord]) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        if (chord != null) await tester.sendKeyEvent(chord);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pumpAndSettle();
      }

      Future<void> writeSettings(bool mnemonics, bool focus) async {
        await tester.runAsync(() => settings.writeAsString(jsonEncode({
              mnemonicKey: mnemonics,
              altFocusKey: focus,
            })));
      }

      Future<void> expectSettings(bool mnemonics, bool focus) async {
        for (var i = 0; i < 75; i++) {
          final title = tester.widget<AlulaTitleBar>(titleBar);
          if (title.enableMenuBarMnemonics == mnemonics &&
              title.customMenuBarAltFocus == focus) {
            return;
          }
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 100));
        }
        final title = tester.widget<AlulaTitleBar>(titleBar);
        expect((title.enableMenuBarMnemonics, title.customMenuBarAltFocus),
            (mnemonics, focus));
      }

      if (mac) {
        for (final configured in [true, false]) {
          await writeSettings(configured, configured);
          await mount();
          await expectSettings(false, false);
          expect(find.byType(PlatformMenuBar), findsOneWidget);
          expect(find.byType(MenuBar), findsNothing);
          await pressAlt();
          expect(editorFocused(), isTrue);
          await pressAlt(LogicalKeyboardKey.keyF);
          expect(editorFocused(), isTrue);
          expect(find.byType(MenuBar), findsNothing);
        }
        return;
      }

      await mount();
      await expectSettings(true, true);
      final fileMenu = find.ancestor(
        of: find.text('文件(F)'),
        matching: find.byType(SubmenuButton),
      );
      bool fileMenuOpen() =>
          tester.widget<SubmenuButton>(fileMenu.first).controller!.isOpen;
      for (final (mnemonics, focus) in [
        (true, true),
        (true, false),
        (false, true),
        (false, false),
      ]) {
        await writeSettings(mnemonics, focus);
        await expectSettings(mnemonics, focus);
        await pressAlt();
        expect(editorFocused(), !focus);
        expect(FocusManager.instance.primaryFocus?.debugLabel,
            focus ? 'Alula menu bar focus' : isNot('Alula menu bar focus'));
        expect(fileMenuOpen(), isFalse);
        if (focus) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(editorFocused(), isTrue);
        }

        final before = editorChords;
        await pressAlt(LogicalKeyboardKey.keyF);
        expect(fileMenuOpen(), mnemonics);
        expect(editorChords, before + (mnemonics ? 0 : 1));
        if (mnemonics) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(fileMenuOpen(), isFalse);
        }
        expect(editorFocused(), isTrue);
      }
      await mount();
      await expectSettings(false, false);
      await pressAlt();
      expect(editorFocused(), isTrue);
    },
    variant: desktop
        ? const DefaultTestVariant()
        : const TargetPlatformVariant({
            TargetPlatform.windows,
            TargetPlatform.linux,
            TargetPlatform.macOS,
          }),
  );
}
