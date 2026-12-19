import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/local_language_detection.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

class _ModelAssets extends CachingAssetBundle {
  final loads = <String>[];
  Completer<ByteData>? pending;

  @override
  Future<ByteData> load(String key) {
    loads.add(key);
    if (pending case final request?) return request.future;
    throw FlutterError('Missing test model');
  }
}

LanguageDetectionTarget _target(Object doc, {int version = 1}) =>
    (document: doc, version: version, path: null);

const _sample = 'use std::collections::HashMap;\nfn main() {\n'
    '    let mut map = HashMap::<String, usize>::new();\n'
    '    map.insert(String::from("answer"), 42);\n'
    '    println!("{:?}", map);\n}\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fixed worker candidates map to registered modes through the real ABI',
      () async {
    final fixture = jsonDecode(File(
      '../tools/vscode-parity/fixtures/lng-04/detection.json',
    ).readAsStringSync()) as Map<String, Object?>;
    for (final row in (fixture['rows']! as List).cast<Map<String, Object?>>()) {
      final content = (row['sample']! as String) * (row['repeat']! as int) +
          (row['suffix']! as String);
      final sample = content.length > languageDetectionSampleUtf16
          ? content.substring(0, languageDetectionSampleUtf16)
          : content;
      expect(await detectEditorLanguage(sample, () => true), row['expected'],
          reason: row['name']! as String);
    }
  });

  test('missing asset is ignored and skipped for disabled or short samples',
      () async {
    final bundle = _ModelAssets();
    expect(await detectEditorLanguage(_sample, () => false, assets: bundle),
        isNull);
    expect(await detectEditorLanguage('let a = 1;', () => true, assets: bundle),
        isNull);
    expect(await detectEditorLanguage(' ' * 100, () => true, assets: bundle),
        isNull);
    expect(bundle.loads, isEmpty);
    expect(await detectEditorLanguage(_sample, () => true, assets: bundle),
        isNull);
    expect(bundle.loads, hasLength(1));
  });

  test('invalidation while loading prevents native evaluation', () async {
    final bundle = _ModelAssets()..pending = Completer<ByteData>();
    var current = true;
    final pending =
        detectEditorLanguage(_sample, () => current, assets: bundle);
    expect(bundle.loads, hasLength(1));
    current = false;
    // A valid shard would detect Rust if the cancelled request reached FFI.
    bundle.pending!.complete(await rootBundle.load(bundle.loads.single));
    expect(await pending, isNull);
  });

  testWidgets(
      'rapid switches and edits share one worker and discard old results',
      (tester) async {
    final calls = <({Completer<String?> result, bool Function() current})>[];
    final applied = <String>[];
    final detector = LocalLanguageDetection(detector: (_, current) {
      final result = Completer<String?>();
      calls.add((result: result, current: current));
      return result.future;
    });
    addTearDown(detector.cancel);
    final first = Object();
    final second = Object();
    void update(LanguageDetectionTarget? target) =>
        detector.update(target, readSample: () => _sample, apply: applied.add);
    update(_target(first));
    await tester.pump(LocalLanguageDetection.delay);
    expect(calls, hasLength(1));
    update(_target(second));
    await tester.pump(const Duration(milliseconds: 400));
    update(_target(second, version: 2));
    await tester.pump(LocalLanguageDetection.delay);
    expect(calls, hasLength(1));
    expect(calls.first.current(), isFalse);
    calls.first.result.complete('python');
    await tester.pump();
    expect(applied, isEmpty);
    expect(calls, hasLength(2));
    expect(calls.last.current(), isTrue);
    update(null);
    calls.last.result.complete('rust');
    await tester.pump();
    expect(applied, isEmpty);
    update(_target(second, version: 3));
    await tester.pump(LocalLanguageDetection.delay);
    calls.last.result.complete('rust');
    await tester.pump();
    expect(applied, ['rust']);
  });

  testWidgets(
      'manual mode or disabled setting cancels queued work before reading',
      (tester) async {
    final detector = LocalLanguageDetection(detector: (_, current) async {
      fail('Cancelled detection reached the worker');
    });
    addTearDown(detector.cancel);
    void update(LanguageDetectionTarget? target) => detector.update(
          target,
          readSample: () => fail('Cancelled detection read the editor'),
          apply: (_) => fail('Cancelled detection changed the language'),
        );
    update(_target(Object()));
    update(null);
    await tester.pump(const Duration(seconds: 1));
    update(_target(Object()));
    detector.cancel();
    await tester.pump(const Duration(seconds: 1));
  });

  for (final enabled in [true, false]) {
    testWidgets('workbench respects detection setting (enabled=$enabled)',
        (tester) async {
      mockNativeDragDrop();
      tester.view.physicalSize = const Size(1440, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final root = Directory.systemTemp.createTempSync('alula-lng-04');
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(root));
      });
      final workspace = Directory(p.join(root.path, 'work'))..createSync();
      final settings = File(p.join(workspace.path, '.vscode', 'settings.json'))
        ..createSync(recursive: true);
      settings.writeAsStringSync(jsonEncode({
        'files.associations': {'forced': 'plaintext'},
        '[plaintext]': {'workbench.editor.languageDetection': enabled},
      }));
      for (final name in ['guess', 'known.txt', 'forced', 'manual']) {
        File(p.join(workspace.path, name)).writeAsStringSync(_sample);
      }
      final session = p.join(root.path, 'session.json');
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: LayoutStore(path: '$session.layout'),
        sessionStore: SessionStore(path: session),
        keybindingsStore: KeybindingsStore(path: '$session.keybindings'),
        recentHistoryPath: '$session.recent',
        onCommandServiceReady: (service) => commands = service,
      )));
      await tester.pumpAndSettle();

      String? language() => tester
          .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
          .languageLabel;
      Future<void> open(String name) async {
        await tester.tap(find.text(name).first);
        await tester.pump();
      }

      Future<void> allowBackgroundWork() async {
        await tester.pump(LocalLanguageDetection.delay);
        for (var i = 0; i < 16; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)));
          await tester.pump();
        }
      }

      if (!enabled) {
        await open('guess');
        await allowBackgroundWork();
        expect(language(), 'Plain Text');
        return;
      }
      await open('known.txt');
      await allowBackgroundWork();
      expect(language(), 'Plain Text');
      await open('forced');
      await allowBackgroundWork();
      expect(language(), 'Plain Text');
      await open('manual');
      await commands.execute('workbench.action.editor.changeLanguageMode',
          arguments: 'python');
      await allowBackgroundWork();
      expect(language(), 'Python');
      await open('guess');
      await allowBackgroundWork();
      expect(language(), 'Rust');
      await commands.execute('workbench.action.files.newUntitledFile');
      await tester.pumpAndSettle();
      expect(language(), 'Plain Text');
      await tester.enterText(
        find.byKey(const ValueKey('rust-bounded-text-input')).last,
        _sample,
      );
      await tester.pumpAndSettle();
      await allowBackgroundWork();
      expect(language(), 'Rust');
    });
  }
}
