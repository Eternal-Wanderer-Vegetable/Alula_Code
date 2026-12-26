import 'package:material_ui/material_ui.dart';

class GitInputWarning {
  const GitInputWarning(this.line, this.range, this.limit);

  final int line;
  final TextRange range;
  final num? limit;

  String get code => limit == null ? 'empty_message' : 'line_length';
  String get message {
    final max = limit;
    if (max == null) return '提交信息仅含空白字符';
    final where = line == 0 ? '主题' : '第 ${line + 1} 行';
    return '$where 超出 ${range.end - range.start - max} 个字符（上限 $max）';
  }
}

// Dart offsets and SCM document positions both count UTF-16 code units.
// Keep the original string so selecting a diagnostic also works after CRLF.
Iterable<GitInputWarning> gitInputWarnings(String text,
    {required num body, required num? subject}) sync* {
  if (text.isEmpty) return;
  if (RegExp(r'^\s+$').hasMatch(text)) {
    yield GitInputWarning(0, TextRange(start: 0, end: text.length), null);
    return;
  }
  int start = 0, line = 0;
  for (final newline in RegExp(r'\r\n?|\n|$').allMatches(text)) {
    final limit = line == 0 ? subject ?? body : body;
    if (newline.start - start > limit) {
      yield GitInputWarning(
          line, TextRange(start: start, end: newline.start), limit);
    }
    start = newline.end;
    line++;
  }
}

class GitCommitInput extends StatelessWidget {
  const GitCommitInput(
      {super.key,
      required this.controller,
      required this.focus,
      required this.setting,
      this.rebaseMessage,
      required this.changed});

  final TextEditingController controller;
  final FocusNode focus;
  final Object? Function(String) setting;
  final VoidCallback changed;
  final String? rebaseMessage;

  @override
  Widget build(BuildContext context) {
    int lines(String key, int fallback) => switch (setting(key)) {
          num n when n.isFinite => n.toInt().clamp(1, 50),
          _ => fallback,
        };
    final max = lines('scm.inputMaxLineCount', 10);
    return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
              child: TextField(
            key: const ValueKey('commit-input'),
            controller: controller,
            focusNode: focus,
            onChanged: (_) => changed(),
            minLines: lines('scm.inputMinLineCount', 1).clamp(1, max),
            maxLines: max,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            style: const TextStyle(fontSize: 12),
            decoration: const InputDecoration(
              hintText: '提交信息（暂存的更改）',
              isDense: true,
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.all(8),
            ),
          )),
          if (rebaseMessage != null)
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => value.text == rebaseMessage
                  ? const SizedBox.shrink()
                  : const Tooltip(
                      message: '变基期间不能更改提交消息。请先完成变基，再使用交互式变基修改消息。',
                      child: Text('变基期间将沿用原提交消息',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.orange, fontSize: 11)),
                    ),
            ),
          if (setting('git.inputValidation') == true)
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                // Keep a single row even for a large paste. Prefer the caret line.
                final body = setting('git.inputValidationLength');
                final subject = setting('git.inputValidationSubjectLength');
                GitInputWarning? first;
                GitInputWarning? current;
                int count = 0;
                for (final warning in gitInputWarnings(value.text,
                    body: body is num ? body : 72,
                    subject: subject is num ? subject : null)) {
                  first ??= warning;
                  count++;
                  final caret = value.selection.extentOffset;
                  if (caret >= warning.range.start &&
                      caret <= warning.range.end) {
                    current = warning;
                  }
                }
                final warning = current ?? first;
                if (warning == null) return const SizedBox.shrink();
                final label =
                    warning.message + (count > 1 ? ' · 共 $count 条' : '');
                return Tooltip(
                    message: label,
                    child: InkWell(
                      key: const ValueKey('commit-input-warning'),
                      onTap: () {
                        if (controller.text != value.text ||
                            controller.value.composing.isValid) {
                          return;
                        }
                        controller.selection = TextSelection(
                            baseOffset: warning.range.start,
                            extentOffset: warning.range.end);
                        focus.requestFocus();
                      },
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.orange, fontSize: 11)),
                    ));
              },
            ),
        ]);
  }
}
