import 'commands.dart';

const runCommandsCommandId = 'runCommands';

typedef _CommandStep = ({String id, List<Object?> arguments});

Command createRunCommands(
  CommandService commands, {
  required void Function(String message, {required bool warning}) notify,
}) {
  Future<void> run(Object? arguments) async {
    final steps = _readSteps(arguments);
    if (steps == null) {
      notify('runCommands 需要一个包含命令数组 commands 的对象。', warning: false);
      return;
    }
    if (steps.isEmpty) {
      notify('runCommands 没有收到要执行的命令。', warning: true);
      return;
    }
    for (final (index, step) in steps.indexed) {
      final String? error;
      try {
        final status =
            await commands.executePositional(step.id, step.arguments);
        error = switch (status) {
          CommandExecutionStatus.executed => null,
          CommandExecutionStatus.unknown => '命令不存在',
          CommandExecutionStatus.hidden ||
          CommandExecutionStatus.disabled =>
            '命令当前不可用',
          CommandExecutionStatus.unsupportedArguments => '命令不接受参数',
        };
      } on Object catch (failure) {
        notify('runCommands 第 ${index + 1} 项（${step.id}）执行失败：$failure',
            warning: false);
        return;
      }
      if (error != null) {
        notify('runCommands 第 ${index + 1} 项（${step.id}）：$error',
            warning: false);
        return;
      }
    }
  }

  return Command(
    id: runCommandsCommandId,
    title: '运行多条命令',
    category: '查看',
    showInPalette: false,
    run: () => run(null),
    runWithArguments: run,
  );
}

List<_CommandStep>? _readSteps(Object? arguments) {
  if (arguments case {'commands': final List<Object?> entries}) {
    final steps = <_CommandStep>[];
    for (final entry in entries) {
      switch (entry) {
        case final String id:
          steps.add((id: id, arguments: const []));
        case {'command': final String id}:
          final map = entry as Map;
          final args = switch (map['args']) {
            final List<Object?> values => List<Object?>.of(values),
            final value when map.containsKey('args') => [value],
            _ => const <Object?>[],
          };
          steps.add((id: id, arguments: args));
        default:
          return null;
      }
    }
    return steps;
  }
  return null;
}
