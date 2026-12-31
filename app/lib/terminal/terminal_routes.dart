import 'dart:io';

import 'package:path/path.dart' as p;

import '../configuration/configuration_layers.dart';

/// Explorer has explicit navigation order. SCM uses its own commands
/// in the terminal group, ordered by the pinned English menu titles.
enum TerminalRoute {
  integrated('openInIntegratedTerminal', scm: false, external: false),
  externalApp('openInTerminal', scm: false, external: true),
  repositoryExternal('scm.openInTerminal', scm: true, external: true),
  repositoryIntegrated('scm.openInIntegratedTerminal',
      scm: true, external: false);

  const TerminalRoute(this.id, {required this.scm, required this.external});
  final String id;
  final bool scm;
  final bool external;
  String get title => external ? '在外部终端中打开' : '在集成终端中打开';

  String menuTitle(ConfigurationLayers settings) {
    if (this == externalApp && Platform.isWindows) {
      final program = settings.getValue('terminal.external.windowsExec');
      if (program is String &&
          const {'wt', 'wt.exe'}.contains(p.basename(program))) {
        return '在 Windows 终端中打开';
      }
    }
    return title;
  }

  static List<TerminalRoute> menu(ConfigurationLayers settings,
      {required bool scm}) {
    final kind = settings.getValue(scm
        ? 'terminal.sourceControlRepositoriesKind'
        : 'terminal.explorerKind');
    return [
      for (final route in values)
        if (route.scm == scm &&
            (kind == 'both' ||
                kind == (route.external ? 'external' : 'integrated')))
          route
    ];
  }
}
