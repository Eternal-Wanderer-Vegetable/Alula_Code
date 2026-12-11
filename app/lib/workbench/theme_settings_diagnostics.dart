import 'bundled_color_themes.dart';
import 'color_theme_settings.dart';
import 'generated_theme_color_registry.g.dart';
import 'semantic_token_theme.dart';
import 'settings_jsonc_tree.dart';

typedef ThemeSettingsFinding = void Function(
  String code,
  String message,
  SettingsJsonNode node,
);

final _themeGroup = RegExp(r'^\[[^\]]*(?:\]\s*\[[^\]]*)*\]$');
final _transparentColor = RegExp(
  r'^#(?:[0-9a-fA-F]{3}[0-9a-eA-E]|[0-9a-fA-F]{6}(?![fF]{2})[0-9a-fA-F]{2})$',
);
final _textMateFontStyle =
    RegExp(r'^(?:\s*\b(?:italic|bold|underline|strikethrough))*\s*$');
final _semanticFontStyle =
    RegExp(r'^(?:\s*(?:italic|bold|underline|strikethrough))*\s*$');
const _semanticSelectorPart = r'[\w][\w+_-]*';
final _semanticSelector = RegExp(
  '^(?:$_semanticSelectorPart|\\*)(?:\\.$_semanticSelectorPart)*(?::$_semanticSelectorPart)?\$',
);

/// Validates the theme-specific schema branches missing from generic settings
/// metadata. Individual findings retain the setting's original JSONC offsets.
bool diagnoseThemeCustomization(
  String key,
  SettingsJsonNode node,
  ThemeSettingsFinding report,
) {
  if (key != colorCustomizationsSettingKey &&
      key != tokenColorCustomizationsSettingKey &&
      key != semanticTokenCustomizationsKey) {
    return false;
  }
  final validator = _ThemeCustomizationDiagnostics(report);
  switch (key) {
    case colorCustomizationsSettingKey:
      validator.groups(node, validator.workbenchColor, scoped: (key, property) {
        validator.workbenchColor(key, property, requireKnown: true);
      });
    case tokenColorCustomizationsSettingKey:
      validator.groups(node, validator.textMateOption);
    case semanticTokenCustomizationsKey:
      validator.groups(node, validator.semanticOption);
  }
  return true;
}

typedef _CheckProperty = void Function(
    String key, SettingsJsonProperty property);

class _ThemeCustomizationDiagnostics {
  _ThemeCustomizationDiagnostics(this.report);

  final ThemeSettingsFinding report;

  void groups(
    SettingsJsonNode node,
    _CheckProperty check, {
    _CheckProperty? scoped,
  }) {
    object(node, (key, property) {
      final value = property.value!;
      if (_themeGroup.hasMatch(key)) {
        object(value, scoped ?? check);
      } else {
        check(key, property);
      }
    });
  }

  void object(
    SettingsJsonNode node,
    _CheckProperty check,
  ) {
    if (!expectKind(node, '{', '对象')) return;
    for (final property in node.properties) {
      if (property.key.scalar case final String key
          when property.value != null) {
        check(key, property);
      }
    }
  }

  bool expectKind(SettingsJsonNode node, String kind, String description) {
    if (node.kind == kind) return true;
    report('type', '类型错误，应为$description。', node);
    return false;
  }

  void unknown(SettingsJsonNode node) {
    report('theme-property', '此处不允许属性 ${node.scalar}。', node);
  }

  void color(SettingsJsonNode node) {
    if (node.scalar case final String value when isThemeHexColor(value)) return;
    report('theme-color', '颜色应为十六进制颜色。', node);
  }

  void workbenchColor(String key, SettingsJsonProperty property,
      {bool requireKnown = false}) {
    final value = property.value!;
    if (!themeColorRecipes.containsKey(key)) {
      if (requireKnown) unknown(property.key);
      return;
    }
    if (themeDeprecatedColors.contains(key)) {
      report('deprecated', '此工作台颜色已弃用。', property.key);
    }
    if (value.scalar case final String literal) {
      if (literal == 'default') return;
      if (isThemeHexColor(literal) &&
          themeTransparentColors.contains(key) &&
          !_transparentColor.hasMatch(literal)) {
        report('theme-transparency', '此颜色须包含透明度，以免遮挡内容。', value);
        return;
      }
    }
    color(value);
  }

  void textMateOption(String key, SettingsJsonProperty property) {
    final node = property.value!;
    if (textMateTokenGroupScopes.containsKey(key)) {
      if (node.kind == '{') {
        style(node, semantic: false);
      } else {
        color(node);
      }
      return;
    }
    switch (key) {
      case 'textMateRules':
        if (!expectKind(node, '[', '数组')) return;
        for (final item in node.items) {
          if (item.kind == '{' &&
              !item.properties
                  .any((property) => property.key.scalar == 'settings')) {
            report('theme-property', 'TextMate 规则缺少 settings。', item);
          }
          object(item, textMateRuleField);
        }
      case 'semanticHighlighting':
        expectKind(node, 'boolean', '布尔值');
        report(
            'deprecated',
            '请使用 editor.semanticTokenColorCustomizations 的 enabled。',
            property.key);
      default:
        unknown(property.key);
    }
  }

  void textMateRuleField(String key, SettingsJsonProperty property) {
    final node = property.value!;
    switch (key) {
      case 'name':
        expectKind(node, 'string', '字符串');
      case 'scope':
        if (node.kind == '[') {
          for (final item in node.items) {
            expectKind(item, 'string', '字符串');
          }
        } else {
          expectKind(node, 'string', '字符串或字符串数组');
        }
      case 'settings':
        style(node, semantic: false);
      default:
        unknown(property.key);
    }
  }

  void semanticOption(String key, SettingsJsonProperty property) {
    final node = property.value!;
    switch (key) {
      case 'enabled':
        expectKind(node, 'boolean', '布尔值');
      case 'rules':
        object(node, (selector, property) {
          if (!_semanticSelector.hasMatch(selector)) {
            report('theme-semantic-selector', '语义词元选择器格式无效。', property.key);
            return;
          }
          final rule = property.value!;
          if (rule.kind == '{') {
            style(rule, semantic: true);
          } else {
            color(rule);
          }
        });
      default:
        unknown(property.key);
    }
  }

  void style(SettingsJsonNode node, {required bool semantic}) {
    object(node, (key, property) {
      final value = property.value!;
      switch (key) {
        case 'foreground':
          color(value);
        case 'fontStyle':
          final pattern = semantic ? _semanticFontStyle : _textMateFontStyle;
          if (value.scalar case final String text when pattern.hasMatch(text)) {
            return;
          }
          report('theme-font-style',
              '字形应为 italic、bold、underline、strikethrough 的组合或空字符串。', value);
        case 'bold' || 'italic' || 'underline' || 'strikethrough' when semantic:
          expectKind(value, 'boolean', '布尔值');
        case 'background':
          expectKind(value, 'string', '字符串');
          report('deprecated', '词元样式的背景颜色已弃用。', property.key);
        case 'fontFamily' when !semantic:
          expectKind(value, 'string', '字符串');
        case 'fontSize' || 'lineHeight' when !semantic:
          expectKind(value, 'number', '数字');
        default:
          if (!semantic) unknown(property.key);
      }
    });
  }
}
