import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'terminal_integration.dart';

/// Resolve executable scripts relative to the application installation only.
/// Do not search the working directory, workspace, PATH or the user's profile.
class TerminalShellScripts {
  const TerminalShellScripts({this.assetRoot});
  final Directory? assetRoot;

  static const _powerShellDigest =
      '0bb71aafe2b039a35b4ad69fd5ffcbff5538597c13e08d010503ae61ee6d54a6';
  static const _bashDigest =
      'e8f9d5631ec7481d4f220288e05653bdd976c948f0ca5c6ffe7c2eee9ef5fdc0';

  Directory get _assets {
    if (assetRoot != null) return assetRoot!;
    final bin = File(Platform.resolvedExecutable).parent;
    return Directory(Platform.isMacOS
        ? p.join(bin.parent.path, 'Frameworks', 'App.framework', 'Resources',
            'flutter_assets')
        : p.join(bin.path, 'data', 'flutter_assets'));
  }

  Future<String?> _verified(String name, String digest) async {
    final file =
        File(p.join(_assets.path, 'assets', 'shell_integration', name));
    try {
      if (!file.isAbsolute ||
          await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await file.length() > 64 * 1024) {
        return null;
      }
      final bytes = await file.readAsBytes();
      if (sha256.convert(bytes).toString() != digest) return null;
      return Platform.isWindows ? file.path.replaceAll(r'\', '/') : file.path;
    } on FileSystemException {
      return null;
    }
  }

  Future<IntegrationLaunch> prepare(
      IntegrationLaunch plan, Map<String, String> env) async {
    final candidate = plan.candidate;
    if (candidate == null) return plan;
    if (candidate.shell == IntegrationShell.powershell) {
      final script = await _verified('shellIntegration.ps1', _powerShellDigest);
      if (script == null || script.contains(RegExp(r'[\u2018-\u201b\r\n]'))) {
        return plan;
      }
      // Dot-source from a literal path after normal profile startup. A policy
      // failure must leave the interactive shell open without launch secrets.
      final literal = script.replaceAll("'", "''");
      return IntegrationLaunch(
          IntegrationMode.injected,
          plan.timeout,
          List.unmodifiable([
            if (candidate.login) '-l',
            '-NoExit',
            '-Command',
            "try { . '$literal' } catch {} finally { "
                r'$env:VSCODE_NONCE = $null; $env:VSCODE_INJECTION = $null }',
          ]));
    }
    if (candidate.shell != IntegrationShell.bash) {
      return plan;
    }
    final script = await _verified('shellIntegration-bash.sh', _bashDigest);
    if (script == null) return plan;

    env.removeWhere((name, _) => const {
          'VSCODE_SHELL_INTEGRATION',
          'VSCODE_SHELL_LOGIN'
        }.contains(Platform.isWindows ? name.toUpperCase() : name));
    if (candidate.login) env['VSCODE_SHELL_LOGIN'] = '1';
    return IntegrationLaunch(IntegrationMode.injected, plan.timeout,
        List.unmodifiable(['--init-file', script]));
  }
}
