import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/markdown_media_hover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart' as kit;
import 'package:media_kit_video/media_kit_video.dart' as kit_video;
import 'package:video_player/video_player.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const fixture = String.fromEnvironment('ALULA_LOCAL_MP4');
  testWidgets('local Markdown MP4 plays inline, muted and looping',
      (tester) async {
    final file = File(fixture).absolute;
    expect(file.existsSync(), isTrue);
    final source = file.uri.toString();
    Widget preview() => MaterialApp(
            home: Scaffold(
                body: markdownMediaHover([
          HoverContent(HoverFormat.markdown,
              '<video width="300" src="$source" autoplay loop controls muted></video>')
        ], roots: [
          file.parent.path
        ], canRead: () => true)));
    if (Platform.isLinux) {
      final video = find.byType(kit_video.Video);
      for (var turn = 0; turn < 2; turn++) {
        await tester.pumpWidget(preview());
        for (var n = 0; n < 120 && video.evaluate().isEmpty; ++n) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        expect(video, findsOneWidget);
        final player = tester.widget<kit_video.Video>(video).controller.player;
        final native = player.platform! as kit.NativePlayer;
        expect(native.configuration.protocolWhitelist, ['file']);
        expect(player.state.playlistMode, kit.PlaylistMode.single);
        expect(player.state.volume, 0);
        expect(player.state.playing, isTrue);
        await tester.pump(const Duration(milliseconds: 600));
        expect(player.state.position, greaterThan(Duration.zero));
        await tester.tap(find.byIcon(Icons.pause));
        await tester.pump(const Duration(milliseconds: 120));
        expect(player.state.playing, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
        for (var n = 0; n < 80 && !native.disposed; ++n) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(native.disposed, isTrue);
        expect(tester.takeException(), isNull);
      }
      return;
    }
    await tester.pumpWidget(preview());
    final video = find.byType(VideoPlayer);
    for (var n = 0; n < 120 && video.evaluate().isEmpty; ++n) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(video, findsOneWidget);
    final controller = tester.widget<VideoPlayer>(video).controller;
    expect(controller.value.isInitialized, isTrue);
    expect(controller.value.isLooping, isTrue);
    expect(controller.value.volume, 0);
    expect(controller.value.isPlaying, isTrue);
    await tester.pump(const Duration(milliseconds: 600));
    expect(controller.value.position, greaterThan(Duration.zero));
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump(const Duration(milliseconds: 120));
    expect(controller.value.isPlaying, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
  }, skip: fixture.isEmpty);
}
