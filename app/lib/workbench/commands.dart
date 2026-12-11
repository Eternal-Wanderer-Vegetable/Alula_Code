/// 命令注册表（docs/09 W3-1）：菜单 / 键位 / 命令面板统一引用命令 id。
///
/// 模糊搜索是纯函数（可单测）：子序列匹配 + 连续命中加分 + 前缀加分，
/// 不引第三方包（低内存纪律）。
library;

import 'package:flutter/foundation.dart';

import 'context_keys.dart';

const openSettingsCommandId = 'workbench.action.openSettings';
const selectColorThemeCommandId = 'workbench.action.selectTheme';
const selectColorThemeTitle = '颜色主题';
const selectFileIconThemeCommandId = 'workbench.action.selectIconTheme';
const selectFileIconThemeTitle = '文件图标主题';
const selectProductIconThemeCommandId = 'workbench.action.selectProductIconTheme';
const selectProductIconThemeTitle = '产品图标主题';
const inspectEditorTokensCommandId = 'editor.action.inspectTMScopes';
const inspectEditorTokensTitle = 'Inspect Editor Tokens and Scopes';
const generateColorThemeCommandId = 'workbench.action.generateColorTheme';
const generateColorThemeTitle = 'Generate Color Theme From Current Settings';
const toggleLightDarkThemesCommandId = 'workbench.action.toggleLightDarkThemes';
const showCommandsCommandId = 'workbench.action.showCommands';
const commandPaletteCommandAliases = <String, String>{
  'view.commandPalette': showCommandsCommandId,
  'view.quickInput': showCommandsCommandId,
};

const focusActiveEditorGroupCommandId =
    'workbench.action.focusActiveEditorGroup';
const focusFirstEditorGroupCommandId = 'workbench.action.focusFirstEditorGroup';
const focusLastEditorGroupCommandId = 'workbench.action.focusLastEditorGroup';
const editorGroupEndTitles = {
  focusFirstEditorGroupCommandId: '将焦点移到第一个编辑器组',
  focusLastEditorGroupCommandId: '将焦点移到最后一个编辑器组',
};
const focusSecondEditorGroupCommandId =
    'workbench.action.focusSecondEditorGroup';
const focusThirdEditorGroupCommandId =
    'workbench.action.focusThirdEditorGroup';
const focusFourthEditorGroupCommandId =
    'workbench.action.focusFourthEditorGroup';
const focusFifthEditorGroupCommandId =
    'workbench.action.focusFifthEditorGroup';
const focusSixthEditorGroupCommandId =
    'workbench.action.focusSixthEditorGroup';
const focusSeventhEditorGroupCommandId =
    'workbench.action.focusSeventhEditorGroup';
const focusEighthEditorGroupCommandId =
    'workbench.action.focusEighthEditorGroup';
const numberedEditorGroupCommands = {
  focusSecondEditorGroupCommandId:
      (ordinal: 2, title: '将焦点移到第二个编辑器组'),
  focusThirdEditorGroupCommandId:
      (ordinal: 3, title: '将焦点移到第三个编辑器组'),
  focusFourthEditorGroupCommandId:
      (ordinal: 4, title: '将焦点移到第四个编辑器组'),
  focusFifthEditorGroupCommandId:
      (ordinal: 5, title: '将焦点移到第五个编辑器组'),
  focusSixthEditorGroupCommandId:
      (ordinal: 6, title: '将焦点移到第六个编辑器组'),
  focusSeventhEditorGroupCommandId:
      (ordinal: 7, title: '将焦点移到第七个编辑器组'),
  focusEighthEditorGroupCommandId:
      (ordinal: 8, title: '将焦点移到第八个编辑器组'),
};
const focusNextEditorGroupCommandId = 'workbench.action.focusNextGroup';
const focusPreviousEditorGroupCommandId = 'workbench.action.focusPreviousGroup';
const editorGroupCycleTitles = {
  focusNextEditorGroupCommandId: '将焦点移到下一个编辑器组',
  focusPreviousEditorGroupCommandId: '将焦点移到上一个编辑器组',
};
const focusLeftEditorGroupCommandId = 'workbench.action.focusLeftGroup';
const focusRightEditorGroupCommandId = 'workbench.action.focusRightGroup';
const focusAboveEditorGroupCommandId = 'workbench.action.focusAboveGroup';
const focusBelowEditorGroupCommandId = 'workbench.action.focusBelowGroup';
const directionalEditorGroupFocusTitles = {
  focusLeftEditorGroupCommandId: '将焦点移到左侧编辑器组',
  focusRightEditorGroupCommandId: '将焦点移到右侧编辑器组',
  focusAboveEditorGroupCommandId: '将焦点移到上方编辑器组',
  focusBelowEditorGroupCommandId: '将焦点移到下方编辑器组',
};
const quickOpenCommandId = 'workbench.action.quickOpen';
const openViewCommandId = 'workbench.action.openView';
const quickOpenViewCommandId = 'workbench.action.quickOpenView';
const showAllEditorsCommandId = 'workbench.action.showAllEditors';
const commandCenterQuickOpenCommandId = 'workbench.action.quickOpenWithModes';
const navigateBackCommandId = 'workbench.action.navigateBack';
const navigateForwardCommandId = 'workbench.action.navigateForward';
const quickAccessCommandAliases = <String, String>{
  ...commandPaletteCommandAliases,
  'view.quickOpen': quickOpenCommandId,
  'editor.gotoDef': 'editor.action.revealDefinition',
  'editor.action.goToDeclaration': 'editor.action.revealDefinition',
  'editor.action.openDeclarationToTheSide':
      'editor.action.revealDefinitionAside',
  'goToNextReferenceFromEmbeddedEditor': 'goToNextReference',
  'goToPreviousReferenceFromEmbeddedEditor': 'goToPreviousReference',
  'closeReferenceSearchEditor': 'closeReferenceSearch',
};

const toggleActivityBarVisibilityCommandId =
    'workbench.action.toggleActivityBarVisibility';
const toggleStatusBarVisibilityCommandId =
    'workbench.action.toggleStatusbarVisibility';
const toggleMenuBarCommandId = 'workbench.action.toggleMenuBar';
const togglePanelCommandId = 'workbench.action.togglePanel';
const togglePrimarySideBarVisibilityCommandId =
    'workbench.action.toggleSidebarVisibility';
const String toggleFullScreenCommandId = 'workbench.action.toggleFullScreen';
const customizeLayoutCommandId = 'workbench.action.customizeLayout';
const alignQuickInputTopCommandId = 'workbench.action.alignQuickInputTop';
const alignQuickInputCenterCommandId = 'workbench.action.alignQuickInputCenter';
const defaultLayoutDensityCommandId = 'workbench.action.setLayoutDensity.default';
const compactLayoutDensityCommandId =
    'workbench.action.setLayoutDensity.compact';
const movePrimarySideBarLeftCommandId = 'workbench.action.moveSideBarLeft';
const movePrimarySideBarRightCommandId = 'workbench.action.moveSideBarRight';
const showMultipleEditorTabsCommandId =
    'workbench.action.showMultipleEditorTabs';
const showSingleEditorTabCommandId = 'workbench.action.showEditorTab';
const hideEditorTabsCommandId = 'workbench.action.hideEditorTabs';
const zenShowMultipleEditorTabsCommandId =
    'workbench.action.zenShowMultipleEditorTabs';
const zenShowSingleEditorTabCommandId = 'workbench.action.zenShowEditorTab';
const zenHideEditorTabsCommandId = 'workbench.action.zenHideEditorTabs';
const separatePinnedEditorTabsCommandId =
    'workbench.action.toggleSeparatePinnedEditorTabs';
const saveFileCommandId = 'workbench.action.files.save';
const saveFileAsCommandId = 'workbench.action.files.saveAs';
const saveAllEditorsCommandId = 'workbench.action.files.saveAll';
const saveAllInGroupCommandId = 'workbench.files.action.saveAllInGroup';
const saveAllFilesCommandId = 'workbench.action.files.saveFiles';

const keybindingCommandAliases = <String, String>{
  'file.save': saveFileCommandId,
  'file.saveAs': saveFileAsCommandId,
  'saveAll': saveAllEditorsCommandId,
  ...quickAccessCommandAliases,
  'view.togglePanel': togglePanelCommandId,
  'view.toggleSidebar': togglePrimarySideBarVisibilityCommandId,
  'workbench.action.editorTabs.multiple': showMultipleEditorTabsCommandId,
  'workbench.action.editorTabs.single': showSingleEditorTabCommandId,
  'workbench.action.editorTabs.none': hideEditorTabsCommandId,
  'workbench.action.toggleEditorPinnedTabsSeparateRow':
      separatePinnedEditorTabsCommandId,
};

/// 一条可执行命令。
class Command {
  const Command({
    required this.id,
    required this.title,
    required this.category,
    required this.run,
    this.shortcut,
    this.when,
    this.enablement,
    this.runWithArguments,
    this.runWithPositionalArguments,
    this.showInPalette = true,
  });

  /// 全局唯一 id，形如 'file.save'。
  final String id;

  /// 展示名（不含分类），如 '保存'。
  final String title;

  /// 分类名，如 '文件'。
  final String category;

  /// 键位提示（仅展示，如 'Ctrl+S'）。
  final String? shortcut;

  /// Visibility condition; a false condition removes the command from UI lists.
  final String? when;

  /// Enablement condition; a false condition keeps the command visible but
  /// prevents invocation.
  final String? enablement;

  /// Whether this command contributes a row to Show All Commands.
  final bool showInPalette;

  final Future<void> Function() run;
  final Future<void> Function(Object? arguments)? runWithArguments;
  final Future<void> Function(List<Object?> arguments)?
      runWithPositionalArguments;

  Future<void> invoke(Object? arguments) =>
      runWithArguments?.call(arguments) ?? run();

  /// 面板里的完整展示名（对标 VS Code '分类: 名称'）。
  String get label => '$category: $title';
}

class CommandRegistry {
  CommandRegistry({Map<String, String> aliases = const {}})
      : _aliases = Map.unmodifiable(aliases);

  final Map<String, String> _aliases;
  final Map<String, Command> _commands = {};

  /// 注册；同 id 覆盖（页面在动作重建时重复注册是合法用法）。
  void register(Command command) => _commands[command.id] = command;

  void unregister(String id) => _commands.remove(id);

  /// Resolve an alternate ID to its registered command. Alternate IDs do not
  /// contribute duplicate entries to UI or search.
  Command? byId(String id) => _commands[id] ?? _commands[_aliases[id]];

  List<Command> get all => _commands.values.toList();

  /// 模糊搜索：返回按相关度排序的命令（不匹配的剔除）。
  List<Command> search(String query) {
    final q = query.trim();
    if (q.isEmpty) return all;
    final scored = <(Command, int)>[];
    for (final c in _commands.values) {
      final s = fuzzyScore(q, c.label);
      if (s != null) scored.add((c, s));
    }
    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      if (byScore != 0) return byScore;
      return a.$1.label.compareTo(b.$1.label);
    });
    return scored.map((e) => e.$1).toList();
  }
}

enum CommandExecutionStatus {
  executed,
  unknown,
  hidden,
  disabled,
  unsupportedArguments,
}

/// Shared command registration, context evaluation, and dispatch service.
/// Menus, the command palette, and keybindings all invoke commands by id here.
class CommandService extends ChangeNotifier {
  CommandService({CommandRegistry? registry, ContextKeyService? context})
      : registry = registry ?? CommandRegistry(),
        context = context ?? ContextKeyService() {
    this.context.addListener(_onContextChanged);
  }

  final CommandRegistry registry;
  final ContextKeyService context;

  /// Observes commands that pass dispatch checks, before user code runs.
  void Function(String id)? onWillExecute;

  void register(Command command) {
    registry.register(command);
    notifyListeners();
  }

  void unregister(String id) {
    registry.unregister(id);
    notifyListeners();
  }

  Command? byId(String id) => registry.byId(id);

  List<Command> get all => registry.all;

  List<Command> search(String query) => registry.search(query);

  bool isVisible(String id) {
    final command = registry.byId(id);
    return command != null && context.matches(command.when);
  }

  bool isEnabled(String id) {
    final command = registry.byId(id);
    return command != null &&
        context.matches(command.when) &&
        context.matches(command.enablement);
  }

  List<Command> get visibleCommands =>
      registry.all.where((command) => context.matches(command.when)).toList();

  Future<CommandExecutionStatus> execute(
    String id, {
    Object? arguments,
  }) =>
      _execute(id, arguments == null ? const [] : [arguments], strict: true);

  /// Calls a command with the positional arguments of a runCommands entry.
  /// Existing zero- and one-argument handlers use only the parameters they declare.
  Future<CommandExecutionStatus> executePositional(
    String id,
    List<Object?> arguments,
  ) =>
      _execute(id, arguments, strict: false);

  Future<CommandExecutionStatus> _execute(
    String id,
    List<Object?> arguments, {
    required bool strict,
  }) async {
    final command = registry.byId(id);
    if (command == null) return CommandExecutionStatus.unknown;
    if (!context.matches(command.when)) return CommandExecutionStatus.hidden;
    if (!context.matches(command.enablement)) {
      return CommandExecutionStatus.disabled;
    }
    final run = command.runWithPositionalArguments;
    if (run == null &&
        strict &&
        arguments.isNotEmpty &&
        command.runWithArguments == null) {
      return CommandExecutionStatus.unsupportedArguments;
    }
    onWillExecute?.call(command.id);
    if (run != null) {
      await run(arguments);
    } else {
      await command.invoke(arguments.firstOrNull);
    }
    return CommandExecutionStatus.executed;
  }

  void _onContextChanged() => notifyListeners();

  @override
  void dispose() {
    context
      ..removeListener(_onContextChanged)
      ..dispose();
    super.dispose();
  }
}

/// 模糊打分：[query] 是 [target] 的子序列时返回分数（越大越相关），否则 null。
///
/// 规则：每命中一个字符 +1；连续命中额外 +2；首字符即命中（前缀倾向）+3；
/// 大小写不敏感。
int? fuzzyScore(String query, String target) {
  if (query.isEmpty) return 0;
  final q = query.toLowerCase();
  final t = target.toLowerCase();
  var score = 0;
  var ti = 0;
  for (var qi = 0; qi < q.length; qi++) {
    final hit = t.indexOf(q[qi], ti);
    if (hit < 0) return null;
    score += 1;
    if (hit == ti && qi > 0) {
      score += 2; // 连续命中
    } else if (hit == 0 || hit == _afterSeparator(t, hit)) {
      score += 3; // 前缀或词首
    }
    ti = hit + 1;
  }
  return score;
}

/// 命中位置是否紧跟分隔符（词首）。
int _afterSeparator(String t, int index) {
  if (index == 0) return 0;
  final prev = t[index - 1];
  return (prev == ' ' || prev == ':' || prev == '.' || prev == '-')
      ? index
      : -1;
}
