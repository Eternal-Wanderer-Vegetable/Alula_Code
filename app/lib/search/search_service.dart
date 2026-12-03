/// 项目搜索服务（docs/09 W4「搜索视图」）。
///
/// 后端选择（探测顺序）：
/// 1. **ripgrep**（`rg --json`，流式 JSON 行，最快）；
/// 2. **git grep**（仓库内必有 git，速度足够）；
/// 3. 都不可用 → [detectBackend] 返回 null，UI 提示不可用。
///
/// search() 返回流式命中；取消订阅即终止子进程（防无界消耗）。
/// 解析函数独立导出（纯函数可单测）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../process/process_lifecycle.dart';

/// 一条搜索命中。
class SearchHit {
  const SearchHit({
    required this.path,
    required this.line,
    required this.lineText,
    this.matchRanges = const [],
  });

  /// 相对工作区根的路径（'/' 分隔）。
  final String path;

  /// 1-based 行号。
  final int line;

  /// 该行文本（已去行尾换行）。
  final String lineText;

  /// Relative UTF-16 match ranges. Backends that do not provide submatch
  /// offsets leave this empty; the editor can then mark the result line.
  final List<SearchHitRange> matchRanges;
}

/// A half-open match range relative to [SearchHit.lineText], in UTF-16 units.
class SearchHitRange {
  const SearchHitRange({required this.startUtf16, required this.endUtf16});

  final int startUtf16;
  final int endUtf16;
}

/// 解析 ripgrep `--json` 的单行输出；只关心 match 事件，其余返回 null。
SearchHit? parseRgJsonLine(String line) {
  if (line.trim().isEmpty) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(line);
  } catch (_) {
    return null;
  }
  if (decoded is! Map || decoded['type'] != 'match') return null;
  final data = decoded['data'];
  if (data is! Map) return null;
  final pathObj = data['path'];
  final linesObj = data['lines'];
  final lineNum = data['line_number'];
  final textObj = linesObj is Map ? linesObj['text'] : null;
  final pathText = pathObj is Map ? pathObj['text'] : null;
  if (pathText is! String || lineNum is! int || textObj is! String) return null;
  final lineText = textObj.endsWith('\n')
      ? textObj.substring(0, textObj.length - 1)
      : textObj;
  final submatches = data['submatches'];
  final ranges = <SearchHitRange>[];
  if (submatches is List) {
    for (final submatch in submatches) {
      if (submatch is! Map) continue;
      final startByte = submatch['start'];
      final endByte = submatch['end'];
      if (startByte is! int || endByte is! int || endByte <= startByte) {
        continue;
      }
      final start = _utf16OffsetAtUtf8Byte(lineText, startByte);
      final end = _utf16OffsetAtUtf8Byte(lineText, endByte);
      if (start == null || end == null || end <= start) continue;
      ranges.add(SearchHitRange(startUtf16: start, endUtf16: end));
    }
  }
  return SearchHit(
    path: pathText,
    line: lineNum,
    lineText: lineText,
    matchRanges: List.unmodifiable(ranges),
  );
}

/// Converts a UTF-8 byte boundary from ripgrep into Dart's UTF-16 offsets.
/// Returns null when the byte offset splits a UTF-8 code point.
int? _utf16OffsetAtUtf8Byte(String text, int byteOffset) {
  if (byteOffset < 0) return null;
  var bytes = 0;
  var utf16 = 0;
  for (final rune in text.runes) {
    if (bytes == byteOffset) return utf16;
    final runeBytes = rune <= 0x7f
        ? 1
        : rune <= 0x7ff
            ? 2
            : rune <= 0xffff
                ? 3
                : 4;
    if (byteOffset < bytes + runeBytes) return null;
    bytes += runeBytes;
    utf16 += rune > 0xffff ? 2 : 1;
  }
  return bytes == byteOffset ? utf16 : null;
}

/// 解析 `git grep -n` 输出行（path:line:text；路径内含冒号按前三段切）。
SearchHit? parseGitGrepLine(String line) {
  if (line.isEmpty) return null;
  final first = line.indexOf(':');
  if (first < 0) return null;
  final second = line.indexOf(':', first + 1);
  if (second < 0) return null;
  final path = line.substring(0, first);
  final lineNum = int.tryParse(line.substring(first + 1, second));
  if (lineNum == null) return null;
  return SearchHit(
      path: path, line: lineNum, lineText: line.substring(second + 1));
}

/// 进程启动器（与 Process.start 对齐，测试可注入）。
typedef StreamProcessStarter = Future<Process> Function(
  String executable,
  List<String> args, {
  String? workingDirectory,
});

/// 搜索后端。
enum SearchBackend { ripgrep, gitGrep }

class SearchService {
  SearchService({
    required this.root,
    this.starter = Process.start,
    this.maxHits = 500,
    this.defaultBackend,
    this.registerProcess,
    this.unregisterProcess,
  });

  final String root;
  final StreamProcessStarter starter;

  /// 单次搜索的命中上限（低内存纪律：结果列表有界）。
  final int maxHits;

  /// 固定后端（测试用）；null = 自动探测。
  final SearchBackend? defaultBackend;

  final ProcessRegistrar? registerProcess;
  final ProcessUnregistrar? unregisterProcess;

  Future<Process> _startTracked(
    String executable,
    List<String> args, {
    required String label,
  }) async {
    final process = await starter(executable, args, workingDirectory: root);
    try {
      registerProcess?.call(process.pid, 'search', label, root);
    } catch (_) {
      process.kill();
      rethrow;
    }
    unawaited(process.exitCode.then((_) {
      try {
        unregisterProcess?.call(process.pid);
      } catch (_) {}
    }, onError: (Object _) {
      try {
        unregisterProcess?.call(process.pid);
      } catch (_) {}
    }));
    return process;
  }

  /// 探测可用后端；都不可用返回 null。
  Future<SearchBackend?> detectBackend() =>
      _detectBackend((executable, args) async {
        final process = await _startTracked(executable, args,
            label: '$executable ${args.first}');
        return _probeSucceeded(process);
      });

  static Future<SearchBackend?> _detectBackend(
    Future<bool?> Function(String executable, List<String> args) probe,
  ) async {
    bool? rg = false;
    try {
      rg = await probe('rg', ['--version']);
    } on Exception {
      // rg 不存在或不可用，尝试 Git。
    }
    if (rg == true) return SearchBackend.ripgrep;
    if (rg == null) return null;
    try {
      if (await probe('git', ['rev-parse', '--is-inside-work-tree']) == true) {
        return SearchBackend.gitGrep;
      }
    } on Exception {
      // Git 不存在或当前目录不在工作树中。
    }
    return null;
  }

  static Future<bool> _probeSucceeded(Process process) async {
    final exitCode = await Future.wait<int>([
      process.exitCode,
      process.stdout.drain<int>(0),
      process.stderr.drain<int>(0),
    ]);
    return exitCode.first == 0;
  }

  /// 流式搜索。取消订阅会等待正在启动或运行的子进程退出。
  /// [onBackend] 在开始搜索前报告后端，null 表示没有可用后端。
  Stream<SearchHit> search(
    String query, {
    bool caseSensitive = false,
    SearchBackend? backend,
    void Function(SearchBackend?)? onBackend,
  }) {
    late final StreamController<SearchHit> controller;
    Future<void>? running;
    Process? activeProcess;
    var cancelled = false;

    Future<Process?> start(
      String executable,
      List<String> args, {
      required String label,
    }) async {
      if (cancelled) return null;
      final process = await _startTracked(executable, args, label: label);
      if (cancelled) {
        process.kill();
        await process.exitCode;
        return null;
      }
      activeProcess = process;
      return process;
    }

    Future<bool?> probe(String executable, List<String> args) async {
      final process =
          await start(executable, args, label: '$executable ${args.first}');
      if (process == null) return null;
      final result = await _probeSucceeded(process);
      activeProcess = null;
      return cancelled ? null : result;
    }

    Future<void> run() async {
      try {
        if (query.trim().isEmpty) return;
        final resolved =
            backend ?? defaultBackend ?? await _detectBackend(probe);
        if (cancelled) return;
        onBackend?.call(resolved);
        if (resolved == null) return;
        final isRipgrep = resolved == SearchBackend.ripgrep;
        final executable = isRipgrep ? 'rg' : 'git';
        final args = isRipgrep
            ? ['--json', if (!caseSensitive) '-i', '--', query, '.']
            : [
                'grep',
                '-n',
                '-I',
                '--untracked',
                if (!caseSensitive) '-i',
                '-e',
                query,
                '--',
                '.'
              ];
        final process = await start(executable, args,
            label: isRipgrep ? 'rg search' : 'git grep');
        if (process == null) return;

        final errorBytes = <int>[];
        const errorLimit = 2048;
        var count = 0;
        var hitLimit = false;
        final parse = isRipgrep ? parseRgJsonLine : parseGitGrepLine;
        final stdout = process.stdout
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter())
            .forEach((line) {
          if (cancelled || hitLimit) return;
          final hit = parse(line);
          if (hit == null) return;
          if (count >= maxHits) {
            hitLimit = true;
            process.kill();
            return;
          }
          count++;
          controller.add(hit);
        });
        final stderr = process.stderr.forEach(
          (chunk) =>
              errorBytes.addAll(chunk.take(errorLimit - errorBytes.length)),
        );

        await Future.wait<void>([stdout, stderr], eagerError: true);
        final exitCode = await process.exitCode;
        activeProcess = null;
        // Both backends use exit code 1 for a successful search with no hits.
        if (!cancelled && !hitLimit && exitCode != 0 && exitCode != 1) {
          final detail = utf8.decode(errorBytes, allowMalformed: true).trim();
          throw ProcessException(executable, const [], detail, exitCode);
        }
      } catch (error, stack) {
        if (!cancelled) controller.addError(error, stack);
      } finally {
        final process = activeProcess;
        if (process != null) {
          process.kill();
          await process.exitCode;
        }
        unawaited(controller.close());
      }
    }

    controller = StreamController<SearchHit>(
      onListen: () => running = run(),
      onCancel: () async {
        cancelled = true;
        activeProcess?.kill();
        await running;
      },
    );
    return controller.stream;
  }
}
