import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/editor/configured_indentation.dart';
import 'package:alula_app/editor/indentation.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Code-OSS default indentation', () {
    test(
        'document configuration keeps independent widths and language overrides',
        () {
      const settings = ConfigurationLayers(user: {
        'editor.tabSize': 6,
        'editor.indentSize': 3,
        'editor.detectIndentation': false,
        '[rust]': {
          'editor.tabSize': 100,
          'editor.indentSize': 'tabSize',
          'editor.insertSpaces': false,
        }
      });
      expect(readEditorIndentation(settings, 'python'), (
        options: (tabSize: 6, indentSize: 3, insertSpaces: true),
        detectIndentation: false,
      ));
      expect(readEditorIndentation(settings, 'rust'), (
        options: (tabSize: 100, indentSize: 100, insertSpaces: false),
        detectIndentation: false,
      ));
      expect(indentationTabText('\ta😀', tabSize: 6, indentSize: 3), '   ');
    });

    test('content detection matches the fixed Code OSS reference cases', () {
      for (final (sample, defaultWidth, defaultSpaces, width, spaces) in [
        ('', 7, false, 7, false),
        (
          'fn main() {\n\tlet value = "😀";\n\t\tprintln!("ok");\n}',
          5,
          true,
          5,
          false
        ),
        ('root:\n  child:\n    value: 1\n  adjacent: 2', 8, false, 2, true),
        (
          'alpha\n  \n\t\n    beta\n        gamma\n    delta',
          7,
          false,
          4,
          true
        ),
        (
          'fn go() {\n\tprintln!("hi");\n    let value = 1;\n}',
          4,
          true,
          4,
          true
        ),
        ('const a = 1,\n      b = 2;\nconst c = 3;', 4, true, 4, true),
        (
          'a\n  b\n    c\n        d\n            e\n                f',
          4,
          true,
          2,
          true
        ),
      ]) {
        final defaults =
            (tabSize: defaultWidth, indentSize: 1, insertSpaces: defaultSpaces);
        expect(detectEditorIndentation(sample, defaults),
            (tabSize: width, indentSize: width, insertSpaces: spaces));
      }
    });

    test('Tab inserts to the next four-column stop', () {
      expect(indentationTabText(''), '    ');
      expect(indentationTabText('ab'), '  ');
      expect(indentationTabText('\t'), '    ');
      expect(indentationTabText('a😀'), ' ');
      expect(indentationTabText('a👩‍💻'), ' ');
      expect(indentationVisibleColumn('é'), 1);
      expect(indentationVisibleColumn('汉'), 2);
    });

    test('line indent rounds existing whitespace to the next stop', () {
      expect(shiftLineIndentation('x', outdent: false), '    ');
      expect(shiftLineIndentation('  x', outdent: false), '    ');
      expect(shiftLineIndentation('    x', outdent: false), '        ');
      expect(shiftLineIndentation('\tx', outdent: false), '        ');
    });

    test('line outdent removes one indentation stop and leaves plain lines',
        () {
      expect(shiftLineIndentation('  x', outdent: true), '');
      expect(shiftLineIndentation('    x', outdent: true), '');
      expect(shiftLineIndentation('      x', outdent: true), '    ');
      expect(shiftLineIndentation('x', outdent: true), isNull);
    });

    test('insert-tabs mode uses tab characters and display tab stops', () {
      expect(
        indentationTabText('a', insertSpaces: false),
        '\t',
      );
      expect(
        shiftLineIndentation('    x', outdent: false, insertSpaces: false),
        '\t\t',
      );
      expect(
        shiftLineIndentation('\t\tx', outdent: true, insertSpaces: false),
        '\t',
      );
    });

    test('line command chords follow Ctrl on Windows/Linux and Cmd on macOS',
        () {
      for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
        final keys = KeybindingSet.load(platform: platform);
        expect(
          keys.commandForChord(parseChord('ctrl+bracketright')!),
          'editor.action.indentLines',
        );
        expect(
          keys.commandForChord(parseChord('ctrl+bracketleft')!),
          'editor.action.outdentLines',
        );
      }
      final mac = KeybindingSet.load(platform: TargetPlatform.macOS);
      expect(
        mac.commandForChord(parseChord('cmd+bracketright')!),
        'editor.action.indentLines',
      );
      expect(
        mac.commandForChord(parseChord('cmd+bracketleft')!),
        'editor.action.outdentLines',
      );
      expect(parseChord('ctrl+bracketright')!.key,
          LogicalKeyboardKey.bracketRight);
    });
  });
}
