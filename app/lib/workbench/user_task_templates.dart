import 'dart:convert';

enum UserTaskTemplate {
  msbuild(
    'MSBuild',
    '构建 MSBuild 项目',
    [
      {
        'label': 'build',
        'type': 'shell',
        'command': 'msbuild',
        'args': [
          '/property:GenerateFullPaths=true',
          '/t:build',
          '/consoleloggerparameters:NoSummary',
        ],
        'group': 'build',
        'presentation': {'reveal': 'silent'},
        'problemMatcher': r'$msCompile',
      },
    ],
  ),
  maven(
    'maven',
    '构建和测试 Maven 项目',
    [
      {
        'label': 'verify',
        'type': 'shell',
        'command': 'mvn -B verify',
        'group': 'build',
      },
      {
        'label': 'test',
        'type': 'shell',
        'command': 'mvn -B test',
        'group': 'test',
      },
    ],
  ),
  dotnet(
    '.NET Core',
    '构建 .NET Core 项目',
    [
      {
        'label': 'build',
        'type': 'shell',
        'command': 'dotnet',
        'args': [
          'build',
          '/property:GenerateFullPaths=true',
          '/consoleloggerparameters:NoSummary',
        ],
        'group': 'build',
        'presentation': {'reveal': 'silent'},
        'problemMatcher': r'$msCompile',
      },
    ],
  ),
  other(
    'Others',
    '创建外部命令示例',
    [
      {'label': 'echo', 'type': 'shell', 'command': 'echo Hello'},
    ],
  );

  const UserTaskTemplate(this.label, this.description, this.tasks);

  final String label;
  final String description;
  final List<Map<String, Object>> tasks;

  String get jsonc {
    final json = const JsonEncoder.withIndent('    ').convert({
      'version': '2.0.0',
      'tasks': tasks,
    });
    return json.replaceFirst(
      '{\n',
      '{\n    // Tasks reference https://go.microsoft.com/fwlink/?LinkId=733558\n',
    );
  }
}
