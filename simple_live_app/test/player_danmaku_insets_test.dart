import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Video extends VideoState {
  _Video(this.context);
  @override
  final BuildContext context;
}

class _Room extends Fake implements LiveRoomController {
  @override
  Widget? danmakuView = const SizedBox.expand(key: Key('danmaku'));
  @override
  final showDanmakuState = true.obs;
  @override
  final fullScreenState = false.obs;
}

void main() {
  tearDown(() => Get.reset());
  for (final fullscreen in [false, true]) {
    testWidgets(fullscreen ? '横屏弹幕避开左右刘海，保留全屏自设边距' : '内嵌弹幕顶部留白，不重复扣除外层安全区', (tester) async {
      Get.testMode = true;
      final settings = Get.put<AppSettingsController>(_Settings());
      final room = _Room()..fullScreenState.value = fullscreen;
      const insets = EdgeInsets.fromLTRB(32, 24, 16, 12);
      final player = Builder(
          builder: (context) => Stack(children: [
                const SizedBox.expand(key: Key('video')),
                buildDanmuView(_Video(context), room),
              ]));
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(padding: insets, viewPadding: insets),
          child: fullscreen ? player : SafeArea(child: player),
        ),
      ));
      Rect bounds(String key) => tester.getRect(find.byKey(Key(key)));
      expect(bounds('video'), fullscreen ? const Rect.fromLTRB(0, 0, 800, 600) : const Rect.fromLTRB(32, 24, 784, 588));
      expect(bounds('danmaku'), Rect.fromLTRB(32, fullscreen ? 24 : 32, 784, 588));
      settings.danmuTopMargin.value = 16;
      settings.danmuBottomMargin.value = 8;
      await tester.pump();
      expect(bounds('danmaku'), Rect.fromLTRB(32, fullscreen ? 40 : 32, 784, fullscreen ? 580 : 588));
    });
  }
}
