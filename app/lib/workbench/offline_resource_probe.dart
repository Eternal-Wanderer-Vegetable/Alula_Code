import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;

import '../editor/rust_text_input_field.dart';
import 'bundled_color_themes.dart';
import 'bundled_grammars.dart';
import 'editor_tab_file_icon.dart';
import 'product_icon_theme.dart';
import 'product_icons.dart';
import 'profile_extension_state.dart';
import 'user_data_profile.dart';
import 'user_data_profile_store.dart';
import 'window_user_data_profiles.dart';
import 'workbench_colors.dart';

const _overrideTheme = 'alula-offline-resource-fixture';
const _sampleFont = 'assets/outline_symbols/codicon.ttf';
const _explorerIcon = 'explorer-view-icon';
const _overrideGlyph = 0xea87;
const _isolatedProfileName = '.alula';

typedef OfflineResourceWorkbench = Widget Function(
  File sample,
  WindowUserDataProfiles profiles,
);

/// Exercises a workbench from the installed executable and its actual bundle.
/// The enclosing release job controls network isolation.
Future<void> runOfflineResourceProbe(
  Directory home,
  Directory evidence,
  OfflineResourceWorkbench buildWorkbench,
) async {
  if (home.existsSync() && home.listSync().isNotEmpty) {
    throw StateError('The offline profile must be empty');
  }
  home.createSync(recursive: true);
  evidence.createSync(recursive: true);
  final workspace = Directory(p.join(home.path, 'workspace'))..createSync();
  final rust = File(p.join(workspace.path, 'sample.rs'))
    ..writeAsStringSync('fn offline_demo() { let answer = 42; }\n');
  final jsonc = File(p.join(workspace.path, 'sample.jsonc'))
    ..writeAsStringSync(
        '{\n  // offline fixture\n  "offline_demo": true,\n}\n');
  final profile = UserDataProfile.defaultProfile(
    p.join(home.path, _isolatedProfileName),
  );
  final store = UserDataProfileStore(profile);
  final profiles = await WindowUserDataProfiles.load(
    store,
    p.join(profile.location, 'probe-profiles-session.json'),
  );
  final settings = File(profile.settingsPath);
  final boundaryKey = GlobalKey();
  final rows = <Map<String, Object?>>[];
  final frames = <List<int>>[];
  final colors = await ColorThemeCatalog.read();
  final fileIcons = await FileIconThemeCatalog.read();
  final grammars = await BundledGrammarCatalog.read();
  if (colors.sourceRef != grammars.sourceRef ||
      fileIcons.sourceRef != grammars.sourceRef) {
    throw StateError('The installed catalogs were built from different pins');
  }
  final grammarReport = await grammars.probe('text.html.basic');
  await File(p.join(evidence.path, 'grammar.json')).writeAsString(
    jsonEncode(grammarReport),
    flush: true,
  );
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final requiredAssets = manifest.listAssets().toSet();

  Future<void> setThemes(String color, String file, String product) async {
    await settings.parent.create(recursive: true);
    await settings.writeAsString(
        jsonEncode({
          'workbench.colorTheme': color,
          'workbench.iconTheme': file,
          'workbench.productIconTheme': product,
          'window.autoDetectColorScheme': false,
          'window.autoDetectHighContrast': false,
        }),
        flush: true);
  }

  Future<void> record(
    String label,
    File sample,
    String scope,
    String color,
    String fileIcons,
    String productIcons,
  ) async {
    final captured = await _captureState(
      boundaryKey,
      sample.uri.pathSegments.last,
      scope,
      color,
      fileIcons,
      productIcons,
      frames,
    );
    final imagePath = '$label.png';
    await File(p.join(evidence.path, imagePath)).writeAsBytes(
      captured.image,
      flush: true,
    );
    frames.add(captured.image);
    rows.add({'state': label, ...captured.report, 'image': imagePath});
  }

  runApp(RepaintBoundary(
    key: boundaryKey,
    child: buildWorkbench(rust, profiles),
  ));
  await record('clean-defaults', rust, 'source.rust', 'Dark 2026', 'vs-seti',
      defaultProductIconThemeId);

  await _installIconFixture(store, profile.id);
  await setThemes('Light+', 'vscode-modern-icons', _overrideTheme);
  await record('local-overrides', rust, 'source.rust', 'Light+',
      'vscode-modern-icons', _overrideTheme);

  await setThemes('Dark+', 'vs-minimal', defaultProductIconThemeId);
  await record('bundled-restored', rust, 'source.rust', 'Dark+', 'vs-minimal',
      defaultProductIconThemeId);
  final openJsonc = _elements(boundaryKey.currentContext! as Element)
      .map((element) => element.widget)
      .whereType<InkWell>()
      .where((row) {
        final key = row.key;
        return key == ValueKey('explorer-node:${jsonc.path}') ||
            (key is ValueKey<(String, String)> &&
                p.equals(key.value.$2, jsonc.path));
      })
      .firstOrNull
      ?.onTap;
  if (openJsonc == null) {
    throw StateError('The JSONC fixture is missing from the Explorer');
  }
  openJsonc();
  await record('jsonc-document', jsonc, 'source.json.comments', 'Dark+',
      'vs-minimal', defaultProductIconThemeId);

  final bundledFonts =
      (jsonDecode(await rootBundle.loadString('FontManifest.json')) as List)
          .map((entry) => entry['family'])
          .toList();
  await File(p.join(evidence.path, 'release-resources.json')).writeAsString(
    const JsonEncoder.withIndent('  ').convert({
      'sourceRef': grammars.sourceRef,
      'platform': Platform.operatingSystem,
      'cleanProfile': true,
      'colorThemes': colors.themes.keys.toList(),
      'fileIconThemes': fileIcons.entries.keys.toList(),
      'defaultProductIconGlyphs': ProductIcons.registeredIds.length,
      'fonts': bundledFonts,
      'assetCount': requiredAssets.length,
      'samples': rows,
    }),
    flush: true,
  );
}

Future<void> _installIconFixture(
    UserDataProfileStore store, String profileId) async {
  final folder = Directory(p.join(
    store.localExtensionsDirectory,
    'alula-parity.release-icon-fixture-1.0.0',
  ));
  await folder.create(recursive: true);
  await File(p.join(folder.path, 'package.json')).writeAsString(jsonEncode({
    'publisher': 'alula-parity',
    'name': 'release-icon-fixture',
    'version': '1.0.0',
    'contributes': {
      'productIconThemes': [
        {
          'id': _overrideTheme,
          'label': 'Offline resource fixture',
          'path': './theme.json'
        },
      ],
    },
  }));
  final font = await rootBundle.load(_sampleFont);
  await File(p.join(folder.path, 'fixture.ttf')).writeAsBytes(
    font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes),
  );
  await File(p.join(folder.path, 'theme.json')).writeAsString(jsonEncode({
    'fonts': [
      {
        'id': 'fixture',
        'src': [
          {'path': 'fixture.ttf', 'format': 'truetype'}
        ],
      },
    ],
    'iconDefinitions': {
      _explorerIcon: {'fontCharacter': '\\${_overrideGlyph.toRadixString(16)}'},
    },
  }));
  await store.setExtensionEnabled(
    profileId,
    const ProfileExtensionSelection(
        id: 'alula-parity.release-icon-fixture', version: '1.0.0'),
    true,
  );
}

Iterable<Element> _elements(Element root) sync* {
  yield root;
  final children = <Element>[];
  root.visitChildren(children.add);
  for (final child in children) {
    yield* _elements(child);
  }
}

Future<({List<int> image, Map<String, Object?> report})> _captureState(
  GlobalKey boundaryKey,
  String filename,
  String expectedScope,
  String expectedColor,
  String expectedFileIcon,
  String expectedProductIcon,
  List<List<int>> previousFrames,
) async {
  var lastState = 'workbench frame unavailable';
  for (var attempt = 0; attempt < 120; attempt++) {
    // Let the storage watcher, asset loading, and raster frame complete.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await WidgetsBinding.instance.endOfFrame;
    final root = boundaryKey.currentContext;
    if (root == null || !root.mounted) continue;
    final elements = _elements(root as Element).toList(growable: false);
    final editor = elements
        .where((element) => element.widget is RustTextInputField)
        .firstOrNull;
    if (editor == null) {
      lastState = 'no editor view';
      continue;
    }
    final colors = WorkbenchColors.of(editor);
    if (colors.id != expectedColor) {
      lastState = 'color theme ${colors.id}';
      continue;
    }
    final field = editor.widget as RustTextInputField;
    final scopes = field.syntaxTokens
        .expand((token) =>
            (token['scopes'] as List?)?.whereType<String>() ?? const <String>[])
        .toSet();
    if (!scopes.contains(expectedScope)) {
      lastState = 'missing syntax scope $expectedScope';
      continue;
    }
    final file = elements.where((element) {
      final widget = element.widget;
      return widget is EditorTabFileIcon &&
          p.basename(widget.fileName) == filename;
    }).firstOrNull;
    if (file == null ||
        FileIconThemeScope.of(file)?.themeId != expectedFileIcon) {
      lastState = 'file icon scope not ready';
      continue;
    }
    final icons = _elements(file).map((element) => element.widget).toList();
    final glyph = icons
        .whereType<Text>()
        .where((widget) => widget.style?.fontFamily == 'AlulaSeti')
        .firstOrNull;
    final svg = icons.whereType<SvgPicture>().firstOrNull?.bytesLoader;
    final asset = svg is SvgAssetLoader ? svg.assetName : null;
    if (glyph?.data == null && asset == null) {
      lastState = 'file icon has no asset or glyph';
      continue;
    }
    final explorer = elements.where((element) {
      final widget = element.widget;
      return widget is ProductIcon && widget.id == _explorerIcon;
    }).firstOrNull;
    if (explorer == null) {
      lastState = 'Explorer product icon not found';
      continue;
    }
    final override = ProductIconThemeScope.of(explorer).glyphFor(_explorerIcon);
    final usesOverride = expectedProductIcon != defaultProductIconThemeId;
    if (usesOverride
        ? override?.codePoint != _overrideGlyph
        : override != null) {
      lastState = 'Explorer product icon style not applied';
      continue;
    }
    final productGlyph =
        override?.codePoint ?? ProductIcons.resolve(_explorerIcon).codePoint;
    final productPaint = _elements(explorer).map((node) => node.widget);
    if (usesOverride) {
      final matches = productPaint.whereType<RichText>().any((node) =>
          node.text.toPlainText() == String.fromCharCode(productGlyph) &&
          node.text.style?.fontFamily == override?.fontFamily);
      if (!matches) {
        lastState = 'Explorer override glyph not rendered';
        continue;
      }
    } else if (!productPaint.whereType<Icon>().any((node) =>
        node.icon?.codePoint == productGlyph &&
        node.icon?.fontFamily == ProductIcons.fontFamily)) {
      lastState = 'Explorer default glyph not rendered';
      continue;
    }

    if (asset != null) {
      final svgData = await rootBundle.load(asset);
      if (svgData.lengthInBytes == 0 || !root.mounted || !editor.mounted) {
        continue;
      }
    }
    final frame = root.findRenderObject()! as RenderRepaintBoundary;
    final editorBox = editor.findRenderObject()! as RenderBox;
    final background = colors['editor.background'];
    final samplePoint = editorBox.localToGlobal(
      Offset(editorBox.size.width * 0.75, editorBox.size.height * 0.70),
      ancestor: frame,
    );
    final image = await frame.toImage();
    try {
      if (background == null ||
          !await _hasBackgroundPixel(image, samplePoint, background)) {
        lastState = 'captured pixels do not match $expectedColor';
        continue;
      }
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final png =
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
      if (previousFrames.any((previous) => listEquals(previous, png))) {
        lastState = 'captured frame still matches a previous state';
        continue;
      }
      return (
        image: png,
        report: {
          'file': filename,
          'syntaxScope': expectedScope,
          'syntaxTokenCount': field.syntaxTokens.length,
          'colorTheme': colors.id,
          'editorBackgroundArgb': background.toARGB32(),
          'fileIconTheme': expectedFileIcon,
          'fileIconAsset': asset,
          'fileIconGlyph': glyph?.data?.runes.single,
          'productIconTheme': expectedProductIcon,
          'explorerGlyph': productGlyph,
          'explorerFont': override?.fontFamily ?? ProductIcons.fontFamily,
          'imageSize': [image.width, image.height],
        },
      );
    } finally {
      image.dispose();
    }
  }
  throw StateError(
      'Cannot capture $filename with $expectedColor, $expectedFileIcon and $expectedProductIcon ($lastState)');
}

Future<bool> _hasBackgroundPixel(
    ui.Image image, Offset point, Color color) async {
  final x = point.dx.floor();
  final y = point.dy.floor();
  if (x < 0 || x >= image.width || y < 0 || y >= image.height) return false;
  final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (pixels == null) return false;
  final rgba = pixels.getUint32((y * image.width + x) * 4);
  final argb = (rgba >> 8) | ((rgba & 0xff) << 24);
  return argb == color.toARGB32();
}
