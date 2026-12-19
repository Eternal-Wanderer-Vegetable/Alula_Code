import 'package:material_ui/material_ui.dart';

import 'profile_import_payload.dart';
import 'profile_url_request.dart';

class ProfileUrlImportPicker extends StatefulWidget {
  const ProfileUrlImportPicker({
    super.key,
    required this.enabled,
    required this.onPreview,
    required this.onClose,
  });

  final bool enabled;
  final ValueChanged<ProfileImportDraft> onPreview;
  final VoidCallback onClose;

  @override
  State<ProfileUrlImportPicker> createState() => _ProfileUrlImportPickerState();
}

class _ProfileUrlImportPickerState extends State<ProfileUrlImportPicker> {
  final _url = TextEditingController();
  ProfileUrlRequest? _request;
  ProfileImportDraft? _draft;
  String? _error;

  @override
  void dispose() {
    _request?.cancel();
    _url.dispose();
    super.dispose();
  }

  void _clear() {
    _request?.cancel();
    setState(() {
      _request = null;
      _draft = null;
      _error = null;
    });
  }

  Future<void> _fetch() async {
    if (!widget.enabled) return;
    _clear();
    final ProfileUrlRequest request;
    try {
      request = ProfileUrlRequest(_url.text);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }

    setState(() => _request = request);
    ProfileImportDraft? draft;
    String? errorMessage;
    try {
      final payload = await request.result;
      draft = (payload: payload, source: request.sourceLabel);
    } on FormatException catch (error) {
      errorMessage = error.message;
    }
    if (!mounted || !identical(request, _request)) return;
    setState(() {
      _request = null;
      _draft = draft;
      _error = errorMessage;
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('profile-import-url'),
            autofocus: true,
            controller: _url,
            enabled: widget.enabled,
            keyboardType: TextInputType.url,
            decoration:
                const InputDecoration(labelText: '配置档案 URL 或 GitHub Gist 标识'),
            onChanged: (_) => _clear(),
            onSubmitted: (_) => _fetch(),
          ),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonal(
                key: const ValueKey('profile-import-url-fetch'),
                onPressed: widget.enabled ? _fetch : null,
                child: const Text('读取 URL'),
              ),
              if (_request != null) ...[
                Semantics(liveRegion: true, child: const Text('正在读取档案…')),
                TextButton(
                  key: const ValueKey('profile-import-url-cancel'),
                  onPressed: _clear,
                  child: const Text('取消读取'),
                ),
              ],
              if (draft != null)
                FilledButton(
                  key: const ValueKey('profile-import-url-preview'),
                  onPressed:
                      widget.enabled ? () => widget.onPreview(draft) : null,
                  child: const Text('预览档案'),
                ),
              TextButton(
                onPressed: widget.onClose,
                child: const Text('关闭 URL 输入'),
              ),
            ],
          ),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                key: const ValueKey('profile-import-url-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
