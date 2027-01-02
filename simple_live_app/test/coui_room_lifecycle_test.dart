import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user_block.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/rust/api/danmaku_mask.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Player extends Fake implements Player {
  final stopping = Completer<void>();
  @override
  Future<void> stop() => stopping.future;
  @override
  Future<void> dispose() async {}
}

class _Mask extends Fake implements DanmakuMask {
  @override
  void reset() {}
  @override
  void dispose() {}
}

class _Overlay extends Fake implements DanmakuController {
  int resumed = 0;
  int cleared = 0;
  @override
  VoidCallback get resume => () => resumed++;
  @override
  VoidCallback get clear => () => cleared++;
}

class _Site extends LiveSite {
  int loads = 0;
  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    loads++;
    if (loads == 1) throw CoreError('房间暂不可用');
    throw TimeoutException('https://example.invalid/private');
  }

  late final pending = Completer<List<LiveSuperChatMessage>>();
  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({required String roomId}) => pending.future;
}

class _Room extends LiveRoomController {
  _Room(_Site api)
      : super(
            pSite: Site(
                id: Constant.kBiliBili,
                liveSite: api,
                name: '哔哩哔哩',
                logo: 'assets/images/bilibili_2.png',
                iconData: Icons.play_arrow),
            pRoomId: '1') {
    rustDanmakuMask = _Mask();
    detail.value = LiveRoomDetail(
        roomId: '1', title: '第一间直播', cover: '', userName: '夜间电台', userAvatar: '', online: 123, status: true, url: '');
    followUserBlock.value = FollowUserBlock(id: 'a', roomId: '1', siteId: site.id, blockAccounts: [], blockWords: []);
    liveStatus.value = true;
    online.value = 123;
  }
  final _player = _Player();
  @override
  _Player get player => _player;
  @override
  Future<void> resetSystem() async {}
}

class _Page extends LiveRoomPage {
  const _Page(this.controller);
  @override
  final _Room controller;
  @override
  Widget buildMediaPlayer() => const ColoredBox(color: Colors.black, child: SizedBox.expand());
  @override
  Widget buildFollowList() => const SizedBox.shrink();
}

LiveMessage _chat(int i) =>
    LiveMessage(type: LiveMessageType.chat, color: LiveMessageColor.white, message: '消息$i', userName: '听众');

void main() {
  late _Site api;
  late _Room room;
  setUp(() {
    Get.testMode = true;
    Get.put<AppSettingsController>(_Settings()).danmakuMaskEnable.value = false;
    api = _Site();
    room = _Room(api);
  });
  tearDown(() => Get.reset());

  testWidgets('退出全屏保留设置分段', (tester) async {
    await tester.pumpWidget(GetMaterialApp(home: _Page(room)));
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    expect(find.text('聊天区'), findsOneWidget);
    room.fullScreenState.value = true;
    await tester.pumpAndSettle();
    room.fullScreenState.value = false;
    await tester.pumpAndSettle();
    expect(find.text('聊天区'), findsOneWidget);
  });

  testWidgets('退出全屏保留手动上翻的聊天位置', (tester) async {
    room.messages.addAll(List.generate(80, _chat));
    await tester.pumpWidget(GetMaterialApp(home: _Page(room)));
    await tester.pumpAndSettle();
    room.disableAutoScroll.value = true;
    room.scrollController.jumpTo(240);
    await tester.pumpAndSettle();
    room.fullScreenState.value = true;
    await tester.pumpAndSettle();
    room.fullScreenState.value = false;
    await tester.pumpAndSettle();
    expect(room.scrollController.offset, closeTo(240, 1));
  });

  testWidgets('后台清空屏幕弹幕，重新进入前台时恢复一次', (tester) async {
    final overlay = _Overlay();
    room.danmakuController = overlay;
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    room.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(room.isBackground, isTrue);
    expect(overlay.cleared, 1);
    room.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(room.isBackground, isFalse);
    room.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(overlay.resumed, 1);
  });

  testWidgets('切换到竖屏平台立即重置滚动、主播信息和方向', (tester) async {
    room.disableAutoScroll.value = true;
    room.resetRoom(Sites.allSites[Constant.kDouyin]!, '2');
    expect(room.disableAutoScroll.value, isFalse);
    expect(room.detail.value, isNull);
    expect(room.online.value, 0);
    expect(room.liveStatus.value, isFalse);
    expect(room.isVertical.value, isTrue);
  });

  testWidgets('旧房间延迟到达的消息、在线人数和连接状态不会进入新房间', (tester) async {
    room.initDanmau();
    final old = room.liveDanmaku;
    final ready = old.onReady!;
    final close = old.onClose!;
    final emit = old.onMessage!;
    room.resetRoom(Sites.allSites[Constant.kDouyin]!, '2');
    ready();
    close('旧连接已断开');
    emit(_chat(1));
    emit(
        LiveMessage(type: LiveMessageType.online, color: LiveMessageColor.white, message: '', userName: '', data: 999));
    await tester.pump();
    expect(room.messages, isEmpty);
    expect(room.online.value, isNot(999));
  });

  for (final fail in [false, true]) {
    testWidgets('换房后忽略上一房间的醒目留言请求，失败状态 $fail', (tester) async {
      room.getSuperChatMessage();
      room.resetRoom(Sites.allSites[Constant.kDouyin]!, '2');
      if (fail) {
        api.pending.completeError(Exception('已过期'));
      } else {
        final now = DateTime.now();
        api.pending.complete([
          LiveSuperChatMessage(
              backgroundBottomColor: '#EEEEEE',
              backgroundColor: '#FFFFFF',
              endTime: now.add(const Duration(minutes: 1)),
              face: '',
              message: '旧留言',
              price: 30,
              startTime: now,
              userName: '旧房间')
        ]);
      }
      await tester.pump();
      expect(room.messages, isEmpty);
      expect(room.superChats, isEmpty);
    });
  }

  testWidgets('本房间的醒目留言能正常到达', (tester) async {
    room.getSuperChatMessage();
    final now = DateTime.now();
    api.pending.complete([
      LiveSuperChatMessage(
          backgroundBottomColor: '#EEEEEE',
          backgroundColor: '#FFFFFF',
          endTime: now.add(const Duration(minutes: 1)),
          face: '',
          message: '当前留言',
          price: 30,
          startTime: now,
          userName: '当前房间')
    ]);
    await tester.pump();
    expect(room.superChats.single.message, '当前留言');
  });

  testWidgets('开启去重时突发 5000 条聊天，等待队列只保留最新 450 条', (tester) async {
    AppSettingsController.instance.danmakuMaskEnable.value = true;
    room.messages.addAll(List.generate(51, _chat));
    for (var i = 0; i < 5000; i++) {
      room.onWSMessage(_chat(i));
    }
    expect(room.danmakuBuffer.length, 450);
    expect(room.danmakuBuffer.first.message, '消息4550');
    expect(room.danmakuBuffer.last.message, '消息4999');
    expect(room.messages.length, 51);
  });

  testWidgets('暂停自动滚动后恢复最新消息时立即收回超量缓存', (tester) async {
    room.disableAutoScroll.value = true;
    for (var i = 0; i < 600; i++) {
      room.onWSMessage(_chat(i));
    }
    expect(room.messages, hasLength(450));
    room.disableAutoScroll.value = false;
    room.chatScrollToBottom();
    expect(room.messages, hasLength(150));
    expect(room.messages.first.message, '消息450');
    room.onWSMessage(_chat(600));
    expect(room.messages, hasLength(150));
    expect(room.messages.last.message, '消息600');
  });

  testWidgets('离开直播间释放设置事件订阅', (tester) async {
    Get.put(HistoryService());
    final changes = StreamController<double>.broadcast();
    room.subscription = changes.stream.listen((_) {});
    room.onClose();
    await tester.pump();
    expect(changes.hasListener, isFalse);
    await changes.close();
  });

  testWidgets('错误页刷新后展示本次超时原因，不复用上次错误或显示请求地址', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 540);
    addTearDown(tester.view.reset);
    room.loadError.value = true;
    await tester.pumpWidget(GetMaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      builder: FlutterSmartDialog.init(),
      home: _Page(room),
    ));
    for (final expected in ['房间暂不可用', '连接超时，请检查网络后刷新']) {
      await tester.tap(find.widgetWithText(FilledButton, '刷新'));
      await tester.pumpAndSettle();
      expect(find.text(expected), findsOneWidget);
      expect(find.textContaining('example.invalid'), findsNothing);
    }
    expect(api.loads, 2);
    expect(find.text('房间暂不可用'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('网络错误卡片在大字号下适配窄屏和短横屏，操作可滚动到达 $brightness', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      room.error = const FormatException('模拟错误');
      room.loadError.value = true;
      for (final size in [const Size(280, 520), const Size(600, 265)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(GetMaterialApp(
            theme: CouiTheme.build(brightness: brightness),
            builder: (context, child) =>
                MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)), child: child!),
            home: _Page(room)));
        await tester.pumpAndSettle();
        expect(find.text('直播间加载失败'), findsOneWidget);
        expect(find.text('直播间信息格式异常，请稍后刷新'), findsOneWidget);
        for (final label in ['刷新', '复制信息']) {
          final button = find.widgetWithText(FilledButton, label);
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          expect(button.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('横屏窄侧栏双倍字号聊天、关注和设置保持单行并能切换 $brightness', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(540, 332);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
          theme: CouiTheme.build(brightness: brightness),
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)), child: child!),
          home: _Page(room)));
      await tester.pumpAndSettle();
      final platform = tester.renderObject<RenderParagraph>(find.text('哔哩哔哩'));
      expect(platform.didExceedMaxLines, isFalse);
      expect(tester.getRect(find.text('哔哩哔哩')).right, lessThan(tester.getRect(find.text('123')).left));
      for (final tab in ['聊天', '关注', '设置']) {
        final label = find.text(tab).first;
        final text = tester.renderObject<RenderParagraph>(label);
        final boxes = text.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 2));
        expect(boxes.map((box) => box.top).toSet(), hasLength(1), reason: tab);
        await tester.tap(label);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(find.text('聊天区'), findsOneWidget);
    });
  }
}
