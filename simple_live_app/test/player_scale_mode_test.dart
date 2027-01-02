import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Player extends Fake implements Player {
  @override
  PlayerState state = const PlayerState();
}

class _Room extends PlayerController {
  final _player = _Player();
  @override
  _Player get player => _player;
}

class _Key extends Fake implements GlobalKey<VideoState> {
  @override
  final VideoState currentState = VideoState();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => Get.reset());
  for (final source in [const PlayerState(), const PlayerState(width: 720, height: 1280)]) {
    test('视频宽高 ${source.width}×${source.height}：取消强制比例后跟随视频源，不锁定旧比例', () {
      Get.testMode = true;
      final settings = Get.put<AppSettingsController>(_Settings());
      settings.aspectByUser.value = 21 / 9;
      final room = _Room();
      room.player.state = source;
      final key = _Key();
      room.globalPlayerKey = key;
      final params = ValueNotifier(VideoViewParameters(
        width: 360,
        height: 640,
        fit: BoxFit.contain,
        fill: const Color(0xff123456),
        alignment: Alignment.topLeft,
        aspectRatio: null,
        filterQuality: FilterQuality.high,
        controls: null,
        subtitleViewConfiguration: const SubtitleViewConfiguration(),
      ));
      addTearDown(params.dispose);
      key.currentState.videoViewParametersNotifier = params;
      final initial = params.value;
      for (final (forced, ratio, mode, fit) in [
        (5, 21 / 9, 0, BoxFit.contain),
        (3, 16 / 9, 1, BoxFit.fill),
        (4, 4 / 3, 2, BoxFit.cover),
      ]) {
        settings.scaleMode.value = forced;
        room.updateScaleMode();
        expect(params.value.aspectRatio, ratio);
        settings.scaleMode.value = mode;
        room.updateScaleMode();
        expect(params.value.aspectRatio, isNull);
        expect(params.value, initial.copyWith(fit: fit));
      }
    });
  }
}
