import '../configuration/configuration_defaults.dart';

class SettingsCategory {
  const SettingsCategory(this.id, this.label, this.patterns,
      [this.children = const []]);

  final String id;
  final String label;
  final List<String> patterns;
  final List<SettingsCategory> children;
}

// Order and key patterns are based on the pinned Code - OSS settingsLayout.ts.
// The catalog is the bundled desktop registry, including platform differences.
const settingsCategories = [
  SettingsCategory('common', '常用', []),
  SettingsCategory('editor', '文本编辑器', [
    'editor.*'
  ], [
    SettingsCategory('cursor', '光标', ['editor.cursor*']),
    SettingsCategory('find', '查找', ['editor.find.*']),
    SettingsCategory('font', '字体', ['editor.font*']),
    SettingsCategory('format', '格式化', ['editor.format*']),
    SettingsCategory('diff', '差异编辑器', ['diffEditor.*']),
    SettingsCategory('multiDiff', '多文件差异', ['multiDiffEditor.*']),
    SettingsCategory('minimap', '缩略图', ['editor.minimap.*']),
    SettingsCategory('suggestions', '建议', ['editor.*suggest*']),
    SettingsCategory('files', '文件', ['files.*']),
  ]),
  SettingsCategory('workbench', '工作台', [
    'workbench.*'
  ], [
    SettingsCategory('appearance', '外观', [
      'workbench.activityBar.*',
      'workbench.*color*',
      'workbench.iconTheme',
      'workbench.sidebar.location',
      'workbench.*.visible',
      'workbench.tree.*',
      'workbench.view.*',
      'workbench.fontAliasing',
      'workbench.tips.enabled',
    ]),
    SettingsCategory('breadcrumbs', '面包屑', ['breadcrumbs.*']),
    SettingsCategory('editorManagement', '编辑器管理', ['workbench.editor.*']),
    SettingsCategory('settings', '设置编辑器', ['workbench.settings.*']),
    SettingsCategory('zen', '禅模式', ['zenMode.*']),
    SettingsCategory('screencast', '屏幕演示模式', ['screencastMode.*']),
    SettingsCategory('browser', '浏览器', ['workbench.browser.*']),
  ]),
  SettingsCategory('window', '窗口', [
    'window.*'
  ], [
    SettingsCategory('newWindow', '新建窗口', ['window.*newWindow*']),
  ]),
  SettingsCategory('chat', '聊天', [
    'chat.*',
    'inlineChat.*',
    'mcp.*',
    'mcp'
  ], [
    SettingsCategory('chatAgent', '代理', ['chat.agent.*']),
    SettingsCategory('chatAppearance', '外观', ['chat.editor.*', 'chat.font*']),
    SettingsCategory(
        'chatSessions', '会话', ['chat.sessions.*', 'chat.viewSessions.*']),
    SettingsCategory(
        'chatTools', '工具', ['chat.tools.*', 'chat.extensionTools.*']),
    SettingsCategory('mcp', 'MCP', ['mcp', 'chat.mcp.*', 'mcp.*']),
    SettingsCategory('inlineChat', '内联聊天', ['inlineChat.*']),
  ]),
  SettingsCategory('features', '功能', [], [
    SettingsCategory(
        'accessibilitySignals', '辅助功能信号', ['accessibility.signal*']),
    SettingsCategory('accessibility', '辅助功能', ['accessibility.*']),
    SettingsCategory('explorer', '资源管理器', ['explorer.*', 'outline.*']),
    SettingsCategory('search', '搜索', ['search.*']),
    SettingsCategory('debug', '调试', ['debug.*', 'launch']),
    SettingsCategory('testing', '测试', ['testing.*']),
    SettingsCategory('scm', '源代码管理', ['scm.*']),
    SettingsCategory('extensions', '扩展', ['extensions.*']),
    SettingsCategory('terminal', '终端', ['terminal.*']),
    SettingsCategory('task', '任务', ['task.*']),
    SettingsCategory('problems', '问题', ['problems.*']),
    SettingsCategory('output', '输出', ['output.*']),
    SettingsCategory('comments', '评论', ['comments.*']),
    SettingsCategory('remote', '远程', ['remote.*']),
    SettingsCategory('timeline', '时间线', ['timeline.*']),
    SettingsCategory('notebook', '笔记本', ['notebook.*', 'interactiveWindow.*']),
    SettingsCategory('merge', '合并编辑器', ['mergeEditor.*']),
  ]),
  SettingsCategory('application', '应用程序', [
    'application.*'
  ], [
    SettingsCategory('proxy', '代理服务器', ['http.*']),
    SettingsCategory('keyboard', '键盘', ['keyboard.*']),
    SettingsCategory('update', '更新', ['update.*']),
    SettingsCategory('telemetry', '遥测', ['telemetry.*']),
    SettingsCategory('sync', '设置同步', ['settingsSync.*']),
    SettingsCategory('network', '网络', ['network.*']),
    SettingsCategory('experimental', '实验功能', ['application.experimental.*']),
  ]),
  SettingsCategory('security', '安全', [
    'security.*'
  ], [
    SettingsCategory('workspaceTrust', '工作区信任', ['security.workspace.*']),
  ]),
  SettingsCategory('other', '其他', []),
];

const _commonlyUsed = [
  'editor.fontSize',
  'editor.formatOnSave',
  'files.autoSave',
  'GitHub.copilot-chat.manageExtension',
  'editor.defaultFormatter',
  'editor.fontFamily',
  'editor.wordWrap',
  'chat.agent.maxRequests',
  'files.exclude',
  'workbench.colorTheme',
  'editor.tabSize',
  'editor.mouseWheelZoom',
  'editor.formatOnPaste',
];

Map<String, List<String>> settingsCategoryKeys(ConfigurationDefaults catalog) {
  final keys = catalog.keys.where((key) => !key.startsWith('[')).toList()
    ..sort();
  final remaining = keys.toSet();
  List<String> match(List<String> patterns) {
    final matchers = patterns.map((pattern) {
      final wildcard = pattern.split('*').map(RegExp.escape).join('.*');
      return RegExp('^$wildcard\$', caseSensitive: false);
    }).toList();
    final result = remaining
        .where((key) => matchers.any((matcher) => matcher.hasMatch(key)))
        .toList();
    remaining.removeAll(result);
    return result;
  }

  final groups = <String, List<String>>{
    'common':
        _commonlyUsed.where((key) => catalog.lookup(key) != null).toList(),
  };
  for (final category in settingsCategories.skip(1)) {
    if (category.id == 'other') {
      groups[category.id] = remaining.toList();
      break;
    }
    final assigned = <String>[];
    for (final child in category.children) {
      final matches = groups[child.id] = match(child.patterns);
      assigned.addAll(matches);
    }
    groups[category.id] = [...match(category.patterns), ...assigned];
  }
  return groups;
}
