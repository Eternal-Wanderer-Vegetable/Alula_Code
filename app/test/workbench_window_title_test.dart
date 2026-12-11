import 'package:alula_app/workbench/workbench_window_title.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('title omits missing editor and workspace values', () {
    expect(
      WorkbenchWindowTitle.compose(
        platform: TargetPlatform.linux,
        activeEditorName: null,
        dirty: false,
        workspaceName: null,
      ),
      'Alula Code',
    );
    expect(
      WorkbenchWindowTitle.compose(
        platform: TargetPlatform.windows,
        activeEditorName: '  ',
        dirty: true,
        workspaceName: '  ',
      ),
      'Alula Code',
    );
  });

  test('title includes workspace and optional profile with platform separator',
      () {
    expect(
      WorkbenchWindowTitle.compose(
        platform: TargetPlatform.windows,
        activeEditorName: null,
        dirty: false,
        workspaceName: 'sample',
        profileName: 'Work',
      ),
      'sample - Work - Alula Code',
    );
    expect(
      WorkbenchWindowTitle.compose(
        platform: TargetPlatform.macOS,
        activeEditorName: null,
        dirty: false,
        workspaceName: 'sample',
      ),
      'sample',
    );
  });

  test('title tracks saved, dirty, and untitled active documents', () {
    expect(
      WorkbenchWindowTitle.compose(
        platform: TargetPlatform.linux,
        activeEditorName: 'main.dart',
        dirty: false,
        workspaceName: 'sample',
      ),
      'main.dart - sample - Alula Code',
    );
    expect(
      WorkbenchWindowTitle.compose(
        platform: TargetPlatform.linux,
        activeEditorName: 'main.dart',
        dirty: true,
        workspaceName: 'sample',
      ),
      '● main.dart - sample - Alula Code',
    );
    expect(
      WorkbenchWindowTitle.compose(
        platform: TargetPlatform.linux,
        activeEditorName: '未命名-2',
        dirty: true,
        workspaceName: null,
      ),
      '● 未命名-2 - Alula Code',
    );
  });

  test('matches the pinned native platform defaults', () {
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    ]) {
      final mac = platform == TargetPlatform.macOS;
      expect(
        WorkbenchWindowTitle.compose(
          platform: platform,
          activeEditorName: 'main.rs',
          dirty: true,
          workspaceName: 'demo (Workspace)',
          profileName: 'Review',
        ),
        mac
            ? 'main.rs — demo (Workspace) — Review'
            : '● main.rs - demo (Workspace) - Review - Alula Code',
      );
      expect(
        WorkbenchWindowTitle.compose(
          platform: platform,
          activeEditorName: null,
          dirty: false,
          workspaceName: null,
        ),
        'Alula Code',
      );
    }
  });

  test('expands literal text and optional variables with one separator', () {
    String compose(String template, {String? separator}) =>
        WorkbenchWindowTitle.compose(
          platform: TargetPlatform.windows,
          activeEditorName: 'main.rs',
          dirty: true,
          workspaceName: null,
          profileName: 'Review',
          template: template,
          separator: separator,
          variables: const {
            'activeEditorLanguageId': 'rust',
            'activeRepositoryName': 'pair',
            'activeRepositoryBranchName': 'main',
            'activeEditorState': 'Modified',
            'focusedView': 'Explorer',
          },
        );

    expect(
      compose(
        r'${separator}A${separator}${remoteName}${separator}${profileName}${separator}',
        separator: ' | ',
      ),
      'A | Review',
    );
    expect(
      compose(r'${dirty}${activeEditorLanguageId}${separator}${focusedView}'),
      '● rust - Explorer',
    );
    expect(
      compose(
        r'${activeRepositoryName}/${activeRepositoryBranchName}${separator}${activeEditorState}',
      ),
      'pair/main - Modified',
    );
    expect(compose(r'A${separator}B', separator: ''), 'AB');
    expect(compose(r'${separator}${missing}${separator}'), 'Alula Code');
    expect(compose(r'prefix ${unfinished'), 'prefix ');
    expect(compose(' A\nB\t '), ' A B  ');
  });
}
