import 'package:alula_app/terminal/terminal_run.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = 'parity-ter-12-runtext';
  test('$id selected range, trimmed line, blanks and execution delimiter', () {
    const line = '  中文🦊👩‍💻e\u0301  ';
    expect(terminalExecution(line), '$line\r');
    expect(terminalExecution(line, currentLine: true), '中文🦊👩‍💻e\u0301\r');
    expect(terminalExecution(' \t', currentLine: true), '\r');
    for (final eol in ['\n', '\r\n', '\r']) {
      expect(terminalExecution('a${eol}b$eol'), 'a\rb\r');
      expect(terminalExecution('a${eol}b$eol', bracketed: true),
          '\x1b[200~a\rb\r\x1b[201~\r');
    }
    expect(terminalExecution('a\x1b[201~', bracketed: true),
        '\x1b[200~a\u241b[201~\x1b[201~\r');
  });

  test(
      '$id path quoting protects shell metacharacters and rejects ambiguous input',
      () {
    String? quote(String path, [String shell = 'pwsh']) =>
        terminalFileCommand(path, shell, windows: true);
    expect(quote(r'C:\src\run.cmd'), r'C:\src\run.cmd');
    expect(quote(r"C:\a b\中'文&($x).cmd"), r"& 'C:\a b\中''文&($x).cmd'");
    expect(quote(r'C:\a&b.cmd'), r"& 'C:\a&b.cmd'");
    expect(quote(r'C:\a&b.cmd', 'cmd'), r'"C:\a&b.cmd"');
    expect(quote(r'C:\a b.cmd', 'cmd'), r'"C:\a b.cmd"');
    expect(quote(r'C:\%temp%.cmd', 'cmd'), isNull);
    expect(quote(r'C:\!var!.cmd', 'cmd'), isNull);
    expect(quote(r'C:\a.cmd', 'unknown'), isNull);
    expect(quote('test.cmd'), isNull);
    expect(quote('C:\\a\nb.cmd'), isNull);
    expect(quote(r'C:\foo’bar.cmd'), isNull);
    expect(quote(r'C:\a b.sh', 'bash'), "'C:/a b.sh'");
    expect(terminalFileCommand("/tmp/it's x.sh", 'sh', windows: false),
        r"'/tmp/it'\''s x.sh'");
  });
}
