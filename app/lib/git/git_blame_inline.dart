import 'package:flutter/widgets.dart';

import '../editor/editor_line_ends.dart';
import '../editor/rust_text_input_window.dart';
import 'git_blame.dart';
import 'git_blame_emoji.g.dart';
import 'git_blame_host.dart';

const defaultBlameTemplate = r'${subject}, ${authorName} (${authorDateAgo})';
final _token = RegExp(r'\$\{(.+?)\}');
final _emoji = RegExp(r':([-+_a-z0-9]+):');

String _shorten(String text, int limit) {
  if (text.length <= limit) return text;
  // Avoid splitting the final surrogate pair or a combining sequence.
  final result = StringBuffer();
  for (final c in text.characters) {
    if (result.length + c.length > limit) break;
    result.write(c);
  }
  return '$result…';
}

String _relative(DateTime date, DateTime now) {
  final delta = (now.difference(date).inMilliseconds / 1000).round();
  final seconds = delta.abs();
  if (seconds < 30) return '刚刚';
  for (final (unit, name) in const [
    (31536000, '年'),
    (2592000, '个月'),
    (604800, '周'),
    (86400, '天'),
    (3600, '小时'),
    (60, '分钟'),
    (1, '秒')
  ]) {
    if (seconds >= unit) {
      return '${seconds ~/ unit} $name${delta < 0 ? "后" : "前"}';
    }
  }
  return '刚刚';
}

String formatGitBlame(GitBlameLine line, String template, int shortLength,
    {DateTime? now}) {
  final commit = line.commit;
  if (commit == null) return line.staged ? '尚未提交（已暂存）' : '尚未提交';
  final date = DateTime.fromMillisecondsSinceEpoch(
      commit.timestamp.clamp(-8640000000000, 8640000000000) * 1000);
  final tokens = {
    'hash': commit.id,
    'hashShort': commit.id.substring(0, shortLength.clamp(1, commit.id.length)),
    'authorName': commit.author,
    'authorEmail': commit.email,
    'authorDate': date.toString().split('.').first,
    'authorDateAgo': _relative(date, now ?? DateTime.now()),
    'subject': _shorten(commit.subject, 50).replaceAllMapped(
        _emoji, (match) => gitBlameEmoji[match[1]] ?? match[0]!),
  };
  // Bound expansion even for a long custom template repeating a token.
  final source = _shorten(template, 2048);
  final message = StringBuffer();
  int offset = 0;
  for (final match in _token.allMatches(source)) {
    message.write(source.substring(offset, match.start));
    message.write(_shorten(tokens[match[1]] ?? match[0]!, 2048));
    offset = match.end;
    if (message.length >= 2048) break;
  }
  if (message.length < 2048) message.write(source.substring(offset));
  return _shorten(message.toString(), 2048).replaceAll(RegExp(r'[\r\n]+'), ' ');
}

class GitInlineBlame extends StatelessWidget {
  const GitInlineBlame(
      {super.key,
      required this.enabled,
      this.wrapLabel,
      required this.document,
      required this.window,
      required this.color,
      required this.shortLength,
      required this.template,
      required this.child});
  final bool enabled;
  final Widget Function(GitBlameFile file, int line, Widget label)? wrapLabel;
  final Object document;
  final RustTextInputWindow window;
  final Color color;
  final int shortLength;
  final String template;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final model = enabled ? GitBlameHost.of(context) : null;
    return AnimatedBuilder(
        animation: model ?? kAlwaysDismissedAnimation,
        child: child,
        builder: (context, editor) {
          final file = model?.value;
          final active = file != null && identical(file.document, document);
          return EditorLineEndScope(
              window: window,
              version: active ? file.version : null,
              color: color,
              wrap: active && wrapLabel != null
                  ? (line, label) => wrapLabel!(file, line, label)
                  : null,
              label: (line) {
                final item = file?.at(line);
                return item == null
                    ? null
                    : formatGitBlame(item, template, shortLength);
              },
              child: editor!);
        });
  }
}
