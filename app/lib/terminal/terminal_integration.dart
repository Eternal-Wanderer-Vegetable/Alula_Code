import 'package:path/path.dart' as p;

/// Only bundled adapters supply replacements. Never treat a path from a
/// profile, user configuration or PTY output as an integration script.
enum IntegrationShell { bash, zsh, fish, powershell }

typedef ShellBootstrap = List<String>? Function(
    IntegrationShell shell, bool login);

enum IntegrationMode {
  disabled('自动注入已关闭'),
  strict('严格环境'),
  unsupported('不支持此 Shell'),
  arguments('不兼容的启动参数'),
  manual('可手动集成'),
  injected('等待握手');

  const IntegrationMode(this.description);
  final String description;
}

class IntegrationLaunch {
  const IntegrationLaunch(this.mode, this.timeout,
      [this.arguments, this.candidate]);
  final ({IntegrationShell shell, bool login})? candidate;
  final IntegrationMode mode;
  final Duration timeout;
  final List<String>? arguments;
  bool get injected => mode == IntegrationMode.injected;

  static IntegrationLaunch resolve({
    required bool windows,
    required String executable,
    required List<String> argv,
    String? raw,
    required bool enabled,
    required bool strict,
    required int timeout,
    ShellBootstrap? bootstrap,
  }) {
    final delay = Duration(
        milliseconds: timeout < 0
            ? (enabled ? 5000 : 2000)
            : timeout == 0
                ? 0
                : timeout.clamp(500, 60000));
    IntegrationLaunch fallback(IntegrationMode reason) =>
        IntegrationLaunch(reason, delay);
    if (strict) return fallback(IntegrationMode.strict);
    if (!enabled) return fallback(IntegrationMode.disabled);
    final name = windows
        ? p.windows.basename(executable).toLowerCase()
        : p.posix.basename(executable);
    final shell = switch ((windows, name)) {
      (true, 'pwsh.exe' || 'powershell.exe') ||
      (false, 'pwsh') =>
        IntegrationShell.powershell,
      (true, 'bash.exe') || (false, 'bash') => IntegrationShell.bash,
      (false, 'zsh') => IntegrationShell.zsh,
      (false, 'fish') => IntegrationShell.fish,
      _ => null
    };
    if (shell == null) return fallback(IntegrationMode.unsupported);
    final args =
        (raw == null ? argv : [raw]).map((s) => s.toLowerCase()).toList();
    var login = false;
    if (args.isNotEmpty) {
      if (shell == IntegrationShell.powershell) {
        final logins = args.where(const {'-l', '-login'}.contains).length;
        final implied = args.where(const {'-nol', '-nologo'}.contains).length;
        if (logins > 1 || implied > 1 || logins + implied != args.length) {
          return fallback(IntegrationMode.arguments);
        }
        login = logins == 1;
      } else {
        args.removeWhere(const {'-i', '--interactive'}.contains);
        if (args.length != 1 ||
            !const {'--login', '-l'}.contains(args.single)) {
          return fallback(IntegrationMode.arguments);
        }
        login = true;
      }
    }
    if (bootstrap == null) {
      return IntegrationLaunch(
          IntegrationMode.manual, delay, null, (shell: shell, login: login));
    }
    final replacement = bootstrap(shell, login);
    if (replacement == null ||
        replacement.isEmpty ||
        replacement.any((arg) => arg.contains('\x00'))) {
      return fallback(IntegrationMode.manual);
    }
    return IntegrationLaunch(
        IntegrationMode.injected, delay, List.unmodifiable(replacement));
  }
}

/// A field's trust applies only to its most recent observation. Missing
/// (null) and reported without a matching nonce (false) are distinct.
typedef ShellCapabilities = ({
  String protocol,
  bool commands,
  bool rich,
  bool marks,
  bool? cwd,
  bool? line,
  bool? env
});

ShellCapabilities shellCapabilities(Map<String, Object?>? data) => (
      protocol: data?['protocol'] as String? ?? 'off',
      commands: data?['commands'] == true,
      rich: data?['rich'] == true,
      marks: data?['marks'] == true,
      cwd: data?['cwd'] as bool?,
      line: data?['line'] as bool?,
      env: data?['env'] as bool?,
    );

extension ShellStatus on ShellCapabilities {
  bool get detected => protocol != 'off' || cwd != null || marks;
  Map<String, Object?> toJson() => {
        'protocol': protocol,
        'commands': commands,
        'rich': rich,
        'marks': marks,
        'cwd': cwd,
        'line': line,
        'env': env
      };

  String describe(IntegrationMode mode, bool timedOut) {
    if (!detected) {
      if (timedOut) return '握手超时，使用普通终端';
      return mode.description;
    }
    String field(String name, bool? verified) =>
        verified == true ? '$name（已验证）' : '$name（未验证）';
    return [
      if (protocol == '633')
        mode == IntegrationMode.injected ? 'OSC 633' : '手动集成 OSC 633'
      else if (protocol == '133')
        '兼容 OSC 133'
      else
        '部分支持',
      if (commands) rich ? '增强命令检测' : '命令检测',
      if (marks) '标记',
      if (cwd != null) field('工作目录', cwd),
      if (line != null) field('命令行', line),
      if (env != null) field('环境', env),
    ].join(' · ');
  }
}
