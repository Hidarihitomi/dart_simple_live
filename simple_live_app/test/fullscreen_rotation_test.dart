import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/player/fullscreen_rotation.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';

class _Controller extends LiveRoomController {
  _Controller(String id) : super(pSite: Sites.allSites[id]!, pRoomId: '1');

  int qualitySheets = 0;
  int lineSheets = 0;
  @override
  void showQualitySheet() => qualitySheets++;
  @override
  void showPlayUrlsSheet() => lineSheets++;
  @override
  void exitFull() => fullScreenState.value = false;
}

class _Room extends LiveRoomPage {
  const _Room(this.controller);
  @override
  final _Controller controller;
  @override
  Widget buildPageUI() => Scaffold(body: buildMediaPlayer());
  @override
  Widget buildMediaPlayer() => SizedBox.expand(key: controller.globalPlayerKey);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('auto_orientation');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  setUp(() {
    Get.testMode = true;
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    Get.reset();
  });

  testWidgets('冷启动交还方向，但已挂载的全屏播放器不被覆盖', (tester) async {
    await FullscreenRotation.restoreUserOrientation();
    expect(calls.single.method, 'setScreenOrientationUser');
    await tester.pumpWidget(const FullscreenRotation(child: SizedBox()));
    await FullscreenRotation.restoreUserOrientation();
    expect(calls.map((c) => c.method), ['setScreenOrientationUser', 'setLandscapeAuto']);
    await tester.pumpWidget(const SizedBox());
  });

  for (final id in [Constant.kHuya, Constant.kDouyin]) {
    testWidgets('$id 仅全屏感应左右横屏，窗口变化不重复申请，退出后恢复用户方向', (tester) async {
      final room = _Controller(id);
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 840);
      await tester.pumpWidget(MaterialApp(home: _Room(room)));
      expect(calls, isEmpty);
      room.fullScreenState.value = true;
      await tester.pumpAndSettle();
      expect(calls.single.method, 'setLandscapeAuto');
      expect(calls.single.arguments, {'forceSensor': true});
      room.isVertical.value = false;
      expect(room.usePortraitControls, isTrue);
      showQualitesInfo(room);
      showLinesInfo(room);
      expect(room.qualitySheets, 1);
      expect(room.lineSheets, 1);
      room.isVertical.value = true;
      for (final size in [const Size(840, 390), const Size(390, 840), const Size(840, 390)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(room.usePortraitControls, size.height > size.width);
        expect(room.fullScreenState.value, isTrue);
        expect(calls, hasLength(1));
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(room.fullScreenState.value, isFalse);
      expect(calls.map((e) => e.method), ['setLandscapeAuto', 'setScreenOrientationUser']);
      await tester.pumpWidget(const SizedBox());
      expect(calls, hasLength(2));
    });
  }

  testWidgets('全屏退后台交还方向，返回同一直播间恢复横屏和沉浸模式，不重建播放器', (tester) async {
    final chrome = <MethodCall>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method.startsWith('SystemChrome.setEnabled')) chrome.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final room = _Controller(Constant.kHuya)
      ..fullScreenState.value = true
      ..lockControlsState.value = true;
    tester.binding.addObserver(room);
    addTearDown(() => tester.binding.removeObserver(room));
    await tester.pumpWidget(MaterialApp(home: _Room(room)));
    final original = room.globalPlayerKey.currentContext;
    expect(original, isNotNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(calls.single.method, 'setLandscapeAuto');
    expect(room.fullScreenState.value, isTrue);
    for (var i = 0; i < 2; i++) {
      chrome.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final beforeFrame = calls.last.method;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(beforeFrame, 'setScreenOrientationUser');
      expect(room.fullScreenState.value, isTrue);
      expect(room.lockControlsState.value, isTrue);
      expect(room.globalPlayerKey.currentContext, same(original));
      expect(find.byType(FullscreenRotation), findsOneWidget);
      expect(calls.last.method, 'setLandscapeAuto');
      expect(calls, hasLength(3 + 2 * i));
      expect(chrome.last.method, 'SystemChrome.setEnabledSystemUIOverlays');
      expect(chrome.last.arguments, isEmpty);
    }
    room.lockControlsState.value = false;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(room.fullScreenState.value, isFalse);
    expect(calls.last.method, 'setScreenOrientationUser');
    final count = calls.length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls, hasLength(count));
    expect(room.fullScreenState.value, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('恢复首帧前退出全屏或再切后台不会被旧回调拉回横屏', (tester) async {
    final room = _Controller(Constant.kHuya)..fullScreenState.value = true;
    tester.binding.addObserver(room);
    addTearDown(() => tester.binding.removeObserver(room));
    await tester.pumpWidget(MaterialApp(home: _Room(room)));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    room.exitFull();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['setLandscapeAuto', 'setScreenOrientationUser']);
    expect(find.byType(FullscreenRotation), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('竖向直播全屏也只请求左右横屏，退出再进入时继续强制感应', (tester) async {
    final room = _Controller(Constant.kDouyin)..isVertical.value = true;
    await tester.pumpWidget(MaterialApp(home: _Room(room)));
    expect(calls, isEmpty);
    for (var i = 0; i < 2; i++) {
      room.fullScreenState.value = true;
      await tester.pump();
      expect(calls.single.method, 'setLandscapeAuto');
      expect(calls.single.arguments, {'forceSensor': true});
      room.exitFull();
      await tester.pump();
      expect(calls, hasLength(2));
      expect(calls.last.method, 'setScreenOrientationUser');
      calls.clear();
    }
    await tester.pumpWidget(const SizedBox());
    expect(calls, isEmpty);
  });

  testWidgets('全屏组件被小窗取代后交还系统，回到全屏重新感应，关闭页面只恢复一次', (tester) async {
    final room = _Controller(Constant.kHuya)..fullScreenState.value = true;
    final pip = ValueNotifier(false);
    addTearDown(pip.dispose);
    await tester.pumpWidget(MaterialApp(
        home: ValueListenableBuilder<bool>(
      valueListenable: pip,
      builder: (_, enabled, child) => enabled ? const SizedBox() : child!,
      child: _Room(room),
    )));
    expect(calls.single.method, 'setLandscapeAuto');
    pip.value = true;
    await tester.pumpAndSettle();
    expect(calls.last.method, 'setScreenOrientationUser');
    pip.value = false;
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    expect(calls.map((e) => e.method), [
      'setLandscapeAuto',
      'setScreenOrientationUser',
      'setLandscapeAuto',
      'setScreenOrientationUser',
    ]);
    expect(calls[2].arguments, {'forceSensor': true});
  });

  testWidgets('前后两个全屏播放器交叠时，旧组件卸载不会抢回系统方向', (tester) async {
    const first = FullscreenRotation(key: ValueKey(1), child: SizedBox());
    const second = FullscreenRotation(key: ValueKey(2), child: SizedBox());
    await tester.pumpWidget(const Column(children: [first]));
    await tester.pumpWidget(const Column(children: [first, second]));
    await tester.pumpWidget(const Column(children: [second]));
    expect(calls.single.method, 'setLandscapeAuto');
    await tester.pumpWidget(const SizedBox());
    expect(calls.last.method, 'setScreenOrientationUser');
  });

  testWidgets('窗口已销毁时方向插件异常不会影响退出', (tester) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      throw PlatformException(code: 'NO_ACTIVITY');
    });
    await tester.pumpWidget(const FullscreenRotation(child: SizedBox()));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(calls, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('其他平台不请求 Android 强制感应模式', (tester) async {
    await tester.pumpWidget(const FullscreenRotation(child: SizedBox()));
    await tester.pumpWidget(const SizedBox());
    expect(calls, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
