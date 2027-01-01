import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:alula_app/terminal/terminal_paste.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

const _id = 'parity-ter-03-paste';

String _large() =>
    '${'a' * 8185}🦊👩‍💻e\u0301中文\r${('b' * 8188 + '👩‍💻e\u0301中文') * 19}';

void main() {
  test('$_id bounded retries never split UTF-8 or reorder following input', () {
    final q = TerminalInputQueue();
    expect(q.add(utf8.encode('first')), isTrue);
    final input = _large();
    expect(q.addPaste(input, true), isTrue);
    expect(q.addPaste(input, true), isFalse);
    expect(q.add(utf8.encode('end')), isTrue);
    final expected = 'first\x1b[200~$input\x1b[201~end';
    expect(q.pendingBytes, utf8.encode(expected).length);
    final result = StringBuffer();
    while (q.isNotEmpty) {
      final head = q.head;
      expect(head.length, inInclusiveRange(1, 8192));
      final count = q.pendingBytes;
      expect(q.head, orderedEquals(head));
      expect(q.pendingBytes, count);
      result.write(utf8.decode(head));
      q.accept(head.length);
      expect(q.pendingBytes, count - head.length);
    }
    expect(result.toString(), expected);
    expect(q.addPaste('x' * (TerminalPaste.maxUnits + 1), false), isFalse);
    expect(q.add(Uint8List(100001)), isFalse);
    expect(q.add(Uint8List(100000)), isTrue);
    expect(q.addPaste(input, true), isTrue);
    q.clear();
    expect(q.pendingBytes, 0);
    expect(q.length, 0);
  });
  if (!Platform.isWindows) return;

  test(
      '$_id Windows ConPTY reads exact plain and bracketed bytes across high water',
      () async {
    final raw = _large();
    const plain = '单行🦊e\u0301\t\r';
    const tricky = 'A\x1b[201~B\r\nC\n';
    final expected = utf8.encode('$plain\x1b[200~A\u241b[201~B\rC\r\x1b[201~'
        '\x1b[200~$raw\x1b[201~END');
    final digest = base64Encode(sha256.convert(expected).bytes);
    // ReadConsoleA under CP65001 can encode the two surrogate halves as
    // two replacement characters. Read W and encode once after assembling.
    final script = r'''
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class RawPasteInput {
  [DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int h);
  [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, uint flags);
  [DllImport("kernel32.dll",CharSet=CharSet.Unicode,ExactSpelling=true)]
  static extern bool ReadConsoleW(IntPtr h, [Out] char[] data, int size, out int received, IntPtr reserved);
  public static string Receive(IntPtr h, int count) {
    var data=new char[4096];
    var text=new System.Text.StringBuilder();
    while(text.Length<count){
      int n;
      if(!ReadConsoleW(h,data,Math.Min(count-text.Length,data.Length),out n,IntPtr.Zero) || n<=0)throw new Exception("ReadConsoleW");
      text.Append(data,0,n);
    }
    return text.ToString();
  }
}
"@
$h=[RawPasteInput]::GetStdHandle(-10)
if (![RawPasteInput]::SetConsoleMode($h,512)){throw "raw input unavailable"}
[Console]::Write("READY")
$a=[RawPasteInput]::Receive($h,PLAIN_COUNT)
[Console]::WriteLine("UTF8-"+[BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($a)))
[Console]::Write("$([char]27)[?2004hBRACKET")
$b=[RawPasteInput]::Receive($h,REST_COUNT)
$data=[Text.Encoding]::UTF8.GetBytes($a+$b)
[Console]::WriteLine("TOTAL-"+$data.Length)
[Console]::WriteLine([Convert]::ToBase64String([Security.Cryptography.SHA256]::Create().ComputeHash($data)))
[RawPasteInput]::Receive($h,1)|Out-Null
'''
        .replaceAll('REST_COUNT',
            (utf8.decode(expected).length - plain.length).toString())
        .replaceAll('PLAIN_COUNT', plain.length.toString());
    final encoded = base64Encode(
        Uint16List.fromList(script.codeUnits).buffer.asUint8List());
    final bridge = await TerminalBridge.open(
        window: 863,
        terminal: 1,
        generation: 1,
        workspace: 'paste',
        executable: Platform.environment['SystemRoot']! +
            r'\System32\WindowsPowerShell\v1.0\powershell.exe',
        arguments: '-NoLogo -NoProfile -EncodedCommand $encoded',
        cwd: Directory.current.path,
        cols: 110,
        rows: 10);
    final owner = TerminalViewController(bridge);
    addTearDown(() async {
      await owner.close();
      owner.dispose();
    });
    Future<void> wait(String marker) async {
      final clock = Stopwatch()..start();
      while (!owner.screen.visibleText.contains(marker)) {
        if (owner.closed || clock.elapsed > const Duration(seconds: 20)) {
          fail(
              'missing $marker / ${owner.screen.visibleText} / ${owner.error}');
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    }

    await wait('READY');
    expect(owner.sendPaste(plain, bracketed: false), isTrue);
    await wait('BRACKET');
    expect(owner.screen.visibleText,
        contains('UTF8-E5-8D-95-E8-A1-8C-F0-9F-A6-8A-65-CC-81-09-0D'));
    expect(owner.screen.modes['paste'], isTrue);
    expect(owner.sendPaste('wrong mode', bracketed: false), isFalse);
    final text =
        TerminalPaste.prepare(tricky, bracketed: true, policy: 'auto')!;
    expect(owner.sendPaste(text.normalized(), bracketed: true), isTrue);
    expect(owner.sendPaste(raw, bracketed: true), isTrue);
    expect(owner.pendingBytes, greaterThan(100000));
    expect(owner.send('END'), isTrue);
    await wait('TOTAL-${expected.length}');
    await wait(digest);
    expect(owner.screen.visibleText, contains(digest));
    expect(owner.pendingBytes, 0);
    expect(owner.error, isNull);
    debugPrint('$_id bytes=${expected.length} digest=$digest');
  }, timeout: const Timeout(Duration(seconds: 75)));
}
