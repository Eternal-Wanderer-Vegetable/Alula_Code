import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:media_kit/media_kit.dart' as kit;
import 'package:media_kit_video/media_kit_video.dart' as kit_video;
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

import '../bridge/alula_core.dart';
import '../workspace/local_file_uri.dart';

// Accept only the two exact descriptions emitted by the bundled Markdown
// service. Other hover Markdown continues through the ordinary text renderer.
final _image =
    RegExp(r'^\[!\[\]\(<?([^<>]+)\|width=300>?\)\]\(<?([^<>]+)>?\)$');
final _video = RegExp(
    r'^<video width="300" src="([^"]+)" autoplay loop controls muted></video>$');

Widget? markdownMediaHover(
  List<HoverContent> contents, {
  required List<String> roots,
  required bool Function() canRead,
}) {
  if (contents.length != 1 || contents.single.format != HoverFormat.markdown) {
    return null;
  }
  final text = contents.single.text;
  final image = _image.firstMatch(text);
  final video = _video.firstMatch(text);
  if (image != null && image[1] != image[2]) return null;
  final source = image?[1] ?? video?[1];
  if (source == null) return null;
  final uri = Uri.tryParse(source);
  if (uri == null || uri.pathSegments.isEmpty) return null;
  return _Preview(
      key: UniqueKey(),
      uri: uri,
      video: video != null,
      roots: roots,
      canRead: canRead);
}

class _Preview extends StatefulWidget {
  const _Preview(
      {super.key,
      required this.uri,
      required this.video,
      required this.roots,
      required this.canRead});

  final Uri uri;
  final bool video;
  final List<String> roots;
  final bool Function() canRead;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  static const _imageBytes = 4 * 1024 * 1024;
  static const _videoBytes = 32 * 1024 * 1024;
  static const _startupLimit = Duration(seconds: 5);
  // One Linux preview at a time. A replacement must not race the previous
  // native texture's teardown, even when its open request is still pending.
  static kit.Player? _linuxPlayer;
  static Future<void>? _linuxClosing;
  Future<void> Function()? _release;
  late final Future<Widget?> _media = _load();

  bool get _current => mounted && widget.canRead();

  Future<Widget?> _load() async {
    final uri = widget.uri;
    if (uri.scheme != 'file' ||
        uri.authority.isNotEmpty ||
        uri.path.startsWith('//') ||
        uri.hasQuery ||
        !_current) {
      return null;
    }
    try {
      final path =
          p.normalize(localPathFromFileUri(uri.removeFragment().toString()));
      final root = widget.roots.where((r) => p.isWithin(r, path)).firstOrNull;
      if (root == null || root.startsWith(r'\\') || root.startsWith('//')) {
        return null;
      }
      final base = await Directory(root).resolveSymbolicLinks();
      if (!_current) return null;
      final resolved = await File(path).resolveSymbolicLinks();
      if (!_current || !p.isWithin(base, resolved)) return null;
      final file = File(resolved);
      final stat = await file.stat();
      final max = widget.video ? _videoBytes : _imageBytes;
      if (!_current ||
          stat.type != FileSystemEntityType.file ||
          stat.size < 1 ||
          stat.size > max) {
        return null;
      }
      final handle = await file.open();
      late Uint8List data;
      try {
        data = await handle.read(widget.video ? 12 : max + 1);
      } finally {
        await handle.close();
      }
      if (!_current || data.length > max) return null;
      if (widget.video) {
        // Never submit a playlist disguised as a local MP4 to a player.
        if (data.length != 12 || ascii.decode(data.sublist(4, 8)) != 'ftyp') {
          return null;
        }
        final video = Platform.isLinux
            ? await _openLinuxVideo(file)
            : await _openVideo(file);
        if (video != null && _current) return video;
        _releaseVideo();
        return null;
      }
      if (p.extension(path).toLowerCase() == '.svg') {
        if (data.length > 512 * 1024) return null;
        final svg = utf8.decode(data);
        if (RegExp(
                r'<!|<\s*(?:image|script|foreignObject)\b|href\s*=|@import|url\s*\(\s*[^#]',
                caseSensitive: false)
            .hasMatch(svg)) {
          return null;
        }
        return SvgPicture.memory(data,
            fit: BoxFit.contain,
            errorBuilder: (_, error, stack) => _fallback());
      }
      return Image.memory(data,
          cacheWidth: 300,
          fit: BoxFit.contain,
          errorBuilder: (_, error, stack) => _fallback());
    } catch (_) {
      // Missing media, invalid data and unavailable platform codecs leave
      // only a label. They must not close the editor's other hover sections.
      _releaseVideo();
      return null;
    }
  }

  Future<Widget?> _openVideo(File file) async {
    final controller = VideoPlayerController.file(file);
    _release = controller.dispose;
    await controller.initialize().timeout(_startupLimit);
    if (!_current) return null;
    await controller.setVolume(0);
    if (!_current) return null;
    await controller.setLooping(true);
    if (!_current) return null;
    await controller.play();
    return _frame(
      controller.value.aspectRatio,
      VideoPlayer(controller),
      ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, _) =>
            _toggle(value.isPlaying, controller.play, controller.pause),
      ),
    );
  }

  Future<Widget?> _openLinuxVideo(File file) async {
    if (_linuxClosing case final closing?) {
      await closing.timeout(_startupLimit);
    }
    if (!_current || _linuxPlayer != null) return null;
    kit.MediaKit.ensureInitialized();
    final player = _linuxPlayer = kit.Player(
      configuration: const kit.PlayerConfiguration(
        muted: true,
        bufferSize: _imageBytes,
        protocolWhitelist: ['file'],
      ),
    );
    _release = () => _linuxClosing = player.dispose().whenComplete(() {
          _linuxPlayer = null;
          _linuxClosing = null;
        });
    final controller = kit_video.VideoController(player);
    bool current() => _current && _release != null;
    Future<Widget?> start() async {
      final native = player.platform as kit.NativePlayer;
      // Only the checked MP4 is in scope, without sibling files or playlists.
      await native.setProperty('sub-auto', 'no');
      await native.setProperty('audio-file-auto', 'no');
      await native.setProperty('access-references', 'no');
      await native.setProperty('cache-on-disk', 'no');
      if (!current()) return null;
      await player.open(kit.Media(file.uri.toString()), play: false);
      if (!current()) return null;
      await player.setPlaylistMode(kit.PlaylistMode.single);
      if (!current()) return null;
      await player.play();
      await controller.waitUntilFirstFrameRendered;
      if (!current()) return null;
      bool sized(kit.VideoParams p) => (p.dw ?? 0) > 0 && (p.dh ?? 0) > 0;
      final params = sized(player.state.videoParams)
          ? player.state.videoParams
          : await player.stream.videoParams.firstWhere(sized);
      return _frame(
        params.dw! / params.dh!,
        kit_video.Video(
          controller: controller,
          controls: kit_video.NoVideoControls,
          wakelock: false,
        ),
        StreamBuilder(
          stream: player.stream.playing,
          initialData: player.state.playing,
          builder: (context, state) =>
              _toggle(state.data == true, player.play, player.pause),
        ),
      );
    }

    return start().timeout(_startupLimit);
  }

  Widget _frame(double ratio, Widget video, Widget control) => AspectRatio(
        aspectRatio: ratio,
        child: Stack(
          alignment: Alignment.bottomLeft,
          children: [video, control],
        ),
      );

  Widget _toggle(bool playing, VoidCallback play, VoidCallback pause) =>
      IconButton.filledTonal(
        tooltip: playing ? '暂停' : '播放',
        onPressed: playing ? pause : play,
        icon: Icon(playing ? Icons.pause : Icons.play_arrow),
      );

  void _releaseVideo() {
    final release = _release;
    _release = null;
    if (release != null) {
      unawaited(release().catchError((Object error) {
        debugPrint('Markdown video cleanup failed: $error');
      }));
    }
  }

  Widget _fallback() => Text(widget.video ? '视频预览不可用' : '图片预览不可用',
      key: const ValueKey('markdown-media-unavailable'));

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.uri.pathSegments.last,
              key: ValueKey(widget.video
                  ? 'markdown-video-hover'
                  : 'markdown-image-hover')),
          if (widget.uri.scheme != 'file')
            const Text('不自动加载远程媒体')
          else if (!widget.canRead())
            const Text('未受信任的工作区不加载媒体')
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300, maxHeight: 200),
              child: FutureBuilder<Widget?>(
                future: _media,
                builder: (context, snapshot) =>
                    snapshot.connectionState == ConnectionState.done
                        ? snapshot.data ?? _fallback()
                        : const LinearProgressIndicator(),
              ),
            ),
        ],
      );

  @override
  void dispose() {
    _releaseVideo();
    super.dispose();
  }
}
