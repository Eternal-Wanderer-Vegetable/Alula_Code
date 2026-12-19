import 'package:material_ui/material_ui.dart';

const untrustedFilesSetting = 'security.workspace.trust.untrustedFiles';
const workspaceTrustEnabledSetting = 'security.workspace.trust.enabled';
const emptyWindowTrustSetting = 'security.workspace.trust.emptyWindow';

enum UntrustedFilesAction { open, newWindow }

Future<({UntrustedFilesAction action, bool remember})?>
    showUntrustedFilesPrompt(
  BuildContext context, {
  required bool empty,
}) {
  var remember = false;
  return showDialog(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void choose(UntrustedFilesAction action) =>
            Navigator.pop(context, (action: action, remember: remember));

        return AlertDialog(
          icon: const Icon(Icons.shield_outlined),
          title: Text(empty ? '允许在此窗口中打开不受信任的文件？' : '允许在此工作区中打开不受信任的文件？'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('可以在受限模式的新窗口中打开这些文件。'),
                CheckboxListTile(
                  key: const ValueKey('untrusted-files-remember'),
                  title: const Text('记住我对所有工作区的选择'),
                  contentPadding: EdgeInsets.zero,
                  value: remember,
                  onChanged: (value) =>
                      setState(() => remember = value ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            OutlinedButton(
              key: const ValueKey('untrusted-files-new-window'),
              onPressed: () => choose(UntrustedFilesAction.newWindow),
              child: const Text('在受限模式下打开'),
            ),
            FilledButton(
              key: const ValueKey('untrusted-files-open'),
              onPressed: () => choose(UntrustedFilesAction.open),
              child: const Text('打开'),
            ),
          ],
        );
      },
    ),
  );
}
