import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user_block.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';
import 'package:simple_live_app/widgets/coui/coui_segmented.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Player extends PlayerController {
  @override
  void enterFullScreen() => fullScreenState.value = true;
}

class _Room extends LiveRoomPage {
  const _Room(this.controller);
  @override
  final LiveRoomController controller;
}

void main() {
  testWidgets('历史空白屏蔽词不误伤普通消息，正常关键词和正则仍生效', (tester) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    final settings = Get.put<AppSettingsController>(_Settings());
    final room = LiveRoomController(pSite: Sites.allSites.values.first, pRoomId: '1');
    settings.shieldList.addAll(['', ' ', '全局关键词']);
    room.followUserBlock.value = FollowUserBlock(
        id: 'site_1', siteId: 'site', roomId: '1', blockWords: ['', ' ', '/广告[0-9]+/'], blockAccounts: []);
    for (final text in ['你好 世界', '全局关键词', '广告42', '普通消息']) {
      room.onWSMessage(
          LiveMessage(type: LiveMessageType.chat, userName: '甲', message: text, color: LiveMessageColor.white));
    }
    expect(room.messages.map((msg) => msg.message), ['你好 世界', '普通消息']);
  });

  testWidgets('横屏窄侧栏大字模式仍显示实时更新的人气值', (tester) async {
    final room = LiveRoomController(pSite: Sites.allSites.values.first, pRoomId: '1');
    await tester.pumpWidget(MaterialApp(
        theme: CouiTheme.build(brightness: Brightness.dark),
        home: Scaffold(
            body: Center(
                child: MediaQuery(
                    data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                    child: SizedBox(width: 252, child: Builder(builder: _Room(room).buildUserProfile)))))));
    expect(find.text('0'), findsOneWidget);
    room.onWSMessage(LiveMessage(
        type: LiveMessageType.online, userName: '', message: '', data: 98765432, color: LiveMessageColor.white));
    await tester.pumpAndSettle();
    expect(find.text('9876.5万'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('极矮分屏临时收起聊天区域，恢复后保留已选栏目', (tester) async {
    Future<void> resize(Size size) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Center(
                child: SizedBox.fromSize(
          size: size,
          child: LiveRoomLayout(
            landscape: size.width > size.height,
            player: const SizedBox.expand(),
            profile: const SizedBox(height: 80),
            messages: const DefaultTabController(
              length: 2,
              child: Column(children: [
                CouiSegmented(tabs: [Text('聊天'), Text('设置')]),
                Expanded(child: TabBarView(children: [Text('消息'), Text('聊天设置')])),
              ]),
            ),
          ),
        ))),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await resize(const Size(320, 540));
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await resize(const Size(320, 72));
    expect(find.byType(CouiSegmented), findsNothing);
    await resize(const Size(640, 220));
    expect(DefaultTabController.of(tester.element(find.byType(CouiSegmented))).index, 1);
  });

  testWidgets('横屏侧栏不占用播放器右侧音量手势区', (tester) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    Get.put<AppSettingsController>(_Settings());
    final player = _Player();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Padding(
      padding: const EdgeInsets.only(top: 100),
      child: SizedBox(
          width: 320,
          height: 180,
          child: PlayerGestureArea(
            controller: player,
            child: const ColoredBox(color: Colors.black),
          )),
    ))));
    final right = await tester.startGesture(const Offset(220, 215));
    await right.moveBy(const Offset(0, -20));
    expect(player.verticalDragging, isTrue);
    expect(player.leftVerticalDrag, isFalse);
    await right.cancel();
    expect(player.verticalDragging, isFalse);
    final left = await tester.startGesture(const Offset(98, 167));
    await left.moveBy(const Offset(0, -20));
    expect(player.verticalDragging, isTrue);
    expect(player.leftVerticalDrag, isTrue);
    await left.up();
    expect(player.verticalDragging, isFalse);
    final edge = await tester.startGesture(const Offset(98, 238));
    await edge.moveBy(const Offset(0, 20));
    expect(player.verticalDragging, isFalse);
    await edge.up();
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('系统退出锁定全屏后双击可重新进入全屏', (tester) async {
    final player = _Player();
    player.fullScreenState.value = true;
    player.setLockState();
    player.onDoubleTap(TapDownDetails());
    expect(player.fullScreenState.value, isTrue);
    player.fullScreenState.value = false;
    player.onDoubleTap(TapDownDetails());
    expect(player.fullScreenState.value, isTrue);
  });

  testWidgets('弹幕层未挂载前可以安全清理', (tester) async {
    final player = _Player();
    player.disposeDanmakuController();
    expect(player.danmakuController, isNull);
  });
}
