import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;

import 'jsonc.dart';
import 'textmate_theme.dart';
import 'workbench_color_recipes.g.dart';
import 'workbench_colors.dart';

const defaultFileIconThemeId = 'vs-seti';
const fileIconThemeSettingKey = 'workbench.iconTheme';
String editorLanguageIdForPath(String path) {
  if (path.endsWith('.rs')) return 'rust';
  if (path.endsWith('.py')) return 'python';
  if (path.endsWith('.ts') || path.endsWith('.js')) return 'typescript';
  return 'plaintext';
}

const _catalogAsset = 'assets/bundled_file_icons/catalog.json';

enum FileIconAppearance { dark, light, highContrast }

typedef BundledFileIconTheme = ({String id, String label, String path});

class FileIconThemeCatalog {
  FileIconThemeCatalog._(this.sourceRef, this.entries, this._assets);

  final String sourceRef;
  final Map<String, BundledFileIconTheme> entries;
  final AssetBundle _assets;

  static Future<FileIconThemeCatalog> read({AssetBundle? assets}) async {
    final bundle = assets ?? rootBundle;
    final value = jsonDecode(await bundle.loadString(_catalogAsset));
    if (value
        case {
          'sourceRef': final String sourceRef,
          'themes': final List<Object?> themes,
        }) {
      final entries = <String, BundledFileIconTheme>{};
      for (final entry in themes) {
        if (entry
            case {
              'id': final String id,
              'label': final String label,
              'asset': final String path,
            }) {
          entries[id] = (id: id, label: label, path: path);
        } else {
          throw const FormatException('无效的随附文件图标主题条目');
        }
      }
      return FileIconThemeCatalog._(
          sourceRef, Map.unmodifiable(entries), bundle);
    }
    throw const FormatException('无效的随附文件图标主题目录');
  }

  Future<EditorTabFileIconTheme> load(String id) async {
    final entry = entries[id];
    if (entry == null) throw FormatException('找不到文件图标主题：$id');
    return EditorTabFileIconTheme.fromJson(
      await _assets.loadString(entry.path),
      assetDirectory: p.posix.dirname(entry.path),
    );
  }
}

class EditorTabFileIconData {
  const EditorTabFileIconData.glyph({
    required this.definitionId,
    required String this.glyph,
    this.color,
  })  : imageAsset = null,
        usesCurrentColor = false;

  const EditorTabFileIconData.image({
    required this.definitionId,
    required String this.imageAsset,
    required this.usesCurrentColor,
  })  : glyph = null,
        color = null;

  final String definitionId;
  final String? glyph;
  final Color? color;
  final String? imageAsset;
  final bool usesCurrentColor;
}

/// File associations from the same document used by the pinned icon theme.
class EditorTabFileIconTheme {
  EditorTabFileIconTheme._(this._icons, this._variants, this._definitionOrder);

  final Map<String, EditorTabFileIconData> _icons;
  final Map<FileIconAppearance, _FileAssociations> _variants;
  final Map<String, int> _definitionOrder;

  static Future<FileIconThemeCatalog>? _catalog;
  static final _cached = <String, Future<EditorTabFileIconTheme>>{};

  static Future<EditorTabFileIconTheme> load(
      [String id = defaultFileIconThemeId]) {
    final resolved = switch (id) {
      'vs-minimal' || 'vscode-modern-icons' => id,
      _ => defaultFileIconThemeId,
    };
    return _cached.putIfAbsent(resolved, () async {
      final catalog = await (_catalog ??= FileIconThemeCatalog.read());
      return catalog.load(resolved);
    });
  }

  factory EditorTabFileIconTheme.fromJson(
    String source, {
    String assetDirectory = 'assets/seti',
  }) {
    final decoded = decodeJsonc(source);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('文件图标主题必须是对象');
    }
    final icons = <String, EditorTabFileIconData>{};
    final rawIcons = decoded['iconDefinitions'];
    if (rawIcons is Map<String, Object?>) {
      for (final MapEntry(:key, :value) in rawIcons.entries) {
        if (value is! Map<String, Object?>) continue;
        if (value['iconPath'] case final String path
            when !p.posix.isAbsolute(path) && !path.contains(r'\')) {
          final asset = p.posix.normalize(p.posix.join(assetDirectory, path));
          if (asset.startsWith('$assetDirectory/')) {
            icons[key] = EditorTabFileIconData.image(
              definitionId: key,
              imageAsset: asset,
              usesCurrentColor: decoded['usesCurrentColor'] == true,
            );
          }
        } else if (value['fontCharacter'] case final String rawGlyph) {
          final code = rawGlyph.startsWith(r'\')
              ? int.tryParse(rawGlyph.substring(1), radix: 16)
              : null;
          if (code != null && (code < 0 || code > 0x10ffff)) continue;
          final glyph = code == null ? rawGlyph : String.fromCharCode(code);
          if (glyph.isEmpty) continue;
          icons[key] = EditorTabFileIconData.glyph(
            definitionId: key,
            glyph: glyph,
            color: switch (value['fontColor']) {
              final String color => parseThemeTokenColor(color),
              _ => null,
            },
          );
        }
      }
    }

    final byAppearance = {
      FileIconAppearance.dark: decoded,
      if (decoded['light'] case final Map<String, Object?> light)
        FileIconAppearance.light: light,
      if (decoded['highContrast'] case final Map<String, Object?> highContrast)
        FileIconAppearance.highContrast: highContrast,
    };
    final order = <String, int>{};
    for (final associations in byAppearance.values) {
      _registerDefinitions(associations, order);
    }
    return EditorTabFileIconTheme._(
      icons,
      byAppearance.map((key, value) => MapEntry(key, _FileAssociations(value))),
      order,
    );
  }

  EditorTabFileIconData? lookup({
    required String fileName,
    String? languageId,
    FileIconAppearance appearance = FileIconAppearance.dark,
  }) {
    final pathParts = fileName.toLowerCase().replaceAll(r'\', '/').split('/');
    final name = pathParts.last;
    final parent =
        pathParts.length > 1 ? pathParts[pathParts.length - 2] : null;
    final segments = name.split('.');
    final candidates = <(String?, int)>[];
    void collect(_FileAssociations rules, int variant) {
      candidates.add((rules.file, variant));
      if (languageId != null) {
        candidates
            .add((rules.languageIds[languageId.toLowerCase()], 1 + variant));
      }
      if (name.length <= 255) {
        for (var i = 1; i < segments.length; i++) {
          final suffix = segments.skip(i).join('.');
          final score = segments.length - i + 1 + variant;
          candidates.add((rules.extensions[suffix], score));
          if (parent != null) {
            candidates.add((rules.extensions['$parent/$suffix'], score + 1));
          }
        }
      }
      // The name selector also includes every extension class of the name.
      if (name.isNotEmpty && (name.length <= 255 || segments.length == 1)) {
        final score = segments.length + 2 + variant;
        candidates.add((rules.names[name], score));
        if (parent != null) {
          candidates.add((rules.names['$parent/$name'], score + 1));
        }
      }
    }

    collect(_variants[FileIconAppearance.dark]!, 0);
    if (appearance != FileIconAppearance.dark) {
      if (_variants[appearance] case final variant?) collect(variant, 1);
    }
    return _highestMatch(candidates);
  }

  EditorTabFileIconData? lookupFolder({
    required String path,
    required bool workspaceRoot,
    required bool expanded,
    FileIconAppearance appearance = FileIconAppearance.dark,
  }) {
    final parts = path.toLowerCase().replaceAll(r'\', '/').split('/');
    final name = parts.last;
    final parent =
        parts.length > 1 && !workspaceRoot ? parts[parts.length - 2] : null;
    final candidates = <(String?, int)>[];
    void collect(_FileAssociations rules, int variant) {
      final folder = workspaceRoot ? rules.rootFolder : rules.folder;
      candidates
        ..add((folder.closed, variant))
        ..add((folder.closedNames[name], variant + 1));
      if (parent != null) {
        candidates.add((folder.closedNames['$parent/$name'], variant + 2));
      }
      if (!expanded) return;
      // The expanded selector adds three ancestor classes and :not(.collapsed).
      final open = variant + 4;
      candidates
        ..add((folder.open, open))
        ..add((folder.openNames[name], open + 1));
      if (parent != null) {
        candidates.add((folder.openNames['$parent/$name'], open + 2));
      }
    }

    collect(_variants[FileIconAppearance.dark]!, 0);
    if (appearance != FileIconAppearance.dark) {
      if (_variants[appearance] case final variant?) collect(variant, 1);
    }
    return _highestMatch(candidates);
  }

  EditorTabFileIconData? _highestMatch(List<(String?, int)> candidates) {
    EditorTabFileIconData? result;
    var specificity = -1;
    var order = -1;
    for (final (id, score) in candidates) {
      final icon = _icons[id];
      if (icon == null) continue;
      final position = _definitionOrder[id] ?? -1;
      if (score > specificity || (score == specificity && position > order)) {
        result = icon;
        specificity = score;
        order = position;
      }
    }
    return result;
  }
}

Map<String, String> _readAssociations(Object? raw) => switch (raw) {
      final Map<String, Object?> map => {
          for (final MapEntry(:key, :value) in map.entries)
            if (value is String) key.toLowerCase(): value,
        },
      _ => <String, String>{},
    };

Map<String, String> _languages(Object? raw) {
  final map = _readAssociations(raw);
  if (map['json'] case final json?) map.putIfAbsent('jsonc', () => json);
  return map;
}

class _FileAssociations {
  _FileAssociations(Map<String, Object?> raw)
      : file = raw['file'] as String?,
        names = _readAssociations(raw['fileNames']),
        extensions = _readAssociations(raw['fileExtensions']),
        languageIds = _languages(raw['languageIds']),
        folder = _FolderAssociations(raw),
        rootFolder = _FolderAssociations(raw, workspaceRoot: true);

  final String? file;
  final Map<String, String> names;
  final Map<String, String> extensions;
  final Map<String, String> languageIds;
  final _FolderAssociations folder;
  final _FolderAssociations rootFolder;
}

String? _iconId(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

class _FolderAssociations {
  _FolderAssociations(Map<String, Object?> raw, {bool workspaceRoot = false})
      : closed = (workspaceRoot ? _iconId(raw['rootFolder']) : null) ??
            _iconId(raw['folder']),
        open = (workspaceRoot ? _iconId(raw['rootFolderExpanded']) : null) ??
            _iconId(raw['folderExpanded']),
        closedNames = _readAssociations(
            raw[workspaceRoot ? 'rootFolderNames' : 'folderNames']),
        openNames = _readAssociations(
          raw[workspaceRoot
              ? 'rootFolderNamesExpanded'
              : 'folderNamesExpanded'],
        );

  final String? closed;
  final String? open;
  final Map<String, String> closedNames;
  final Map<String, String> openNames;
}

void _registerDefinitions(Map<String, Object?> raw, Map<String, int> order) {
  void register(Object? id) {
    if (id is String && id.isNotEmpty) {
      order.putIfAbsent(id, () => order.length);
    }
  }

  // The pinned loader emits CSS grouped by each definition's first use.
  for (final id in [
    raw['folder'],
    raw['folderExpanded'],
    raw['rootFolder'] ?? raw['folder'],
    raw['rootFolderExpanded'] ?? raw['folderExpanded'],
    raw['file'],
  ]) {
    register(id);
  }
  for (final key in [
    'folderNames',
    'folderNamesExpanded',
    'rootFolderNames',
    'rootFolderNamesExpanded',
    'languageIds',
    'fileExtensions',
    'fileNames'
  ]) {
    final map = key == 'languageIds' ? _languages(raw[key]) : raw[key];
    if (map is Map) {
      for (final id in map.values) {
        register(id);
      }
    }
  }
}

class FileIconThemeScope extends InheritedWidget {
  const FileIconThemeScope(
      {required this.themeId, required super.child, super.key});

  final String? themeId;

  static FileIconThemeScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FileIconThemeScope>();

  @override
  bool updateShouldNotify(FileIconThemeScope oldWidget) =>
      themeId != oldWidget.themeId;
}

/// Decorative leading slot for file labels.
class EditorTabFileIcon extends StatelessWidget {
  const EditorTabFileIcon({
    required this.fileName,
    this.languageId,
    this.width = slotWidth,
    this.foreground,
    super.key,
  });

  static const double slotWidth = 22;

  final String fileName;
  final String? languageId;
  final double width;
  final Color? foreground;

  @override
  Widget build(BuildContext context) => _ThemedFileIcon(
        width: width,
        foreground: foreground,
        lookup: (theme, appearance) => theme.lookup(
          fileName: fileName,
          languageId: languageId ?? editorLanguageIdForPath(fileName),
          appearance: appearance,
        ),
      );
}

/// The folder slot stays in the row even when the theme omits folder icons.
class ExplorerFolderIcon extends StatelessWidget {
  const ExplorerFolderIcon({
    required this.path,
    required this.workspaceRoot,
    required this.expanded,
    required this.foreground,
    super.key,
  });

  final String path;
  final bool workspaceRoot;
  final bool expanded;
  final Color foreground;

  @override
  Widget build(BuildContext context) => _ThemedFileIcon(
        width: 16,
        foreground: foreground,
        lookup: (theme, appearance) => theme.lookupFolder(
          path: path,
          workspaceRoot: workspaceRoot,
          expanded: expanded,
          appearance: appearance,
        ),
      );
}

class _ThemedFileIcon extends StatelessWidget {
  const _ThemedFileIcon({
    required this.width,
    required this.lookup,
    this.foreground,
  });

  final double width;
  final Color? foreground;
  final EditorTabFileIconData? Function(
    EditorTabFileIconTheme theme,
    FileIconAppearance appearance,
  ) lookup;

  @override
  Widget build(BuildContext context) {
    final scope = FileIconThemeScope.of(context);
    final themeId = scope == null ? defaultFileIconThemeId : scope.themeId;
    final colors = WorkbenchColors.of(context);
    final appearance = switch (workbenchThemeSchemes[colors.id]) {
      0 => FileIconAppearance.light,
      2 || 3 => FileIconAppearance.highContrast,
      _ => FileIconAppearance.dark,
    };
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: 16,
          child: themeId == null
              ? null
              : FutureBuilder<EditorTabFileIconTheme>(
                  key: ValueKey(themeId),
                  future: EditorTabFileIconTheme.load(themeId),
                  builder: (context, snapshot) {
                    final theme = snapshot.data;
                    final icon =
                        theme == null ? null : lookup(theme, appearance);
                    if (icon == null) return const SizedBox.shrink();
                    final tint = foreground ??
                        DefaultTextStyle.of(context).style.color ??
                        colors.foreground;
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: switch (icon.imageAsset) {
                        final String asset => SvgPicture.asset(
                            asset,
                            width: 16,
                            height: 16,
                            colorFilter: icon.usesCurrentColor
                                ? ColorFilter.mode(tint, BlendMode.srcIn)
                                : null,
                          ),
                        _ => Text(
                            icon.glyph!,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontFamily: 'AlulaSeti',
                              fontSize: 16,
                              height: 1,
                              color: icon.color ?? tint,
                            ),
                          ),
                      },
                    );
                  },
                ),
        ),
      ),
    );
  }
}
