import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:floating/floating.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Player extends Fake implements Player {
  @override
  PlayerState get state => const PlayerState(width: 720, height: 1280);
}

class _Room extends PlayerController {
  final transitions = <(bool, bool)>[];
  @override
  void onPipTransitionChanged() => transitions.add((pipActiveOrPending, pipActive.value));

  int fullscreenRequests = 0;
  @override
  void enterFullScreen() {
    fullscreenRequests++;
    fullScreenState.value = true;
  }

  final _player = _Player();
  @override
  Player get player => _player;
}

class _Overlay extends Fake implements DanmakuController {
  int cleared = 0;
  int resumed = 0;
  @override
  VoidCallback get clear => () => cleared++;
  @override
  VoidCallback get resume => () => resumed++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('floating');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Room room;
  late _Overlay overlay;
  late AppSettingsController settings;

  setUp(() {
    Get.testMode = true;
    settings = Get.put<AppSettingsController>(_Settings());
    overlay = _Overlay();
    room = _Room()
      ..showDanmakuState.value = true
      ..showControlsState.value = true
      ..danmakuController = overlay;
  });
  tearDown(() {
    room.disposeStream();
    Floating().reset(); // 仅清理各用例之间的设备支持状态缓存。
    messenger.setMockMethodCallHandler(channel, null);
    Get.reset();
  });

  testWidgets('自动全屏限首次有效尺寸，退出后重连不再触发，进入新房间才重置', (tester) async {
    settings.autoFullScreen.value = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    room.onFirstVideoSize();
    expect(room.fullscreenRequests, 1);
    room.suppressAutoFullscreenOnResume();
    room.onFirstVideoSize();
    expect(room.fullScreenState.value, isTrue);
    room.fullScreenState.value = false;
    room.onFirstVideoSize();
    expect(room.fullScreenState.value, isFalse);
    expect(room.fullscreenRequests, 1);
    room.resetRoomFullscreen();
    room.onFirstVideoSize();
    expect(room.fullscreenRequests, 2);
  });

  testWidgets('普通布局退后台后首个视频尺寸才到，恢复时不擅自全屏', (tester) async {
    settings.autoFullScreen.value = true;
    room.suppressAutoFullscreenOnResume();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    room.onFirstVideoSize();
    expect(room.fullscreenRequests, 0);
    expect(room.fullScreenState.value, isFalse);
  });

  testWidgets('普通播放切到后台不启动小窗探测', (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return false;
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    room.suppressAutoFullscreenOnResume();
    await tester.pump(const Duration(minutes: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(calls, isEmpty);
    expect(room.pipActiveOrPending, isFalse);
    expect(room.transitions, isEmpty);
  });

  testWidgets('画中画切换中不强制退出用户选择的全屏模式', (tester) async {
    final pending = Completer<bool>();
    var inPip = false;
    var probes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'enablePip') return pending.future;
      if (call.method == 'inPipAlready') {
        probes++;
        return inPip;
      }
      return true;
    });
    room.fullScreenState.value = true;
    final request = room.enablePIP();
    await tester.pump(const Duration(milliseconds: 500));
    expect(probes, 0);
    room.suppressAutoFullscreenOnResume();
    expect(room.fullScreenState.value, isTrue);
    pending.complete(true);
    await request;
    await tester.pump();
    room.suppressAutoFullscreenOnResume();
    expect(room.fullScreenState.value, isTrue);
    expect(room.transitions, [(true, false)]);
    inPip = true;
    await tester.pump(const Duration(milliseconds: 150));
    room.suppressAutoFullscreenOnResume();
    expect(room.fullScreenState.value, isTrue);
    expect(room.transitions.last, (true, true));
    room.disposeStream();
  });

  for (final failure in ['拒绝', '异常']) {
    testWidgets('设备支持小窗，但进入时系统$failure：弹幕、控件及自动隐藏计时不受影响', (tester) async {
      await tester.pumpWidget(MaterialApp(builder: FlutterSmartDialog.init(), home: const Scaffold()));
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'enablePip') return true;
        attempts++;
        if (failure == '异常') throw PlatformException(code: 'error');
        return false;
      });
      room.showControls();
      final timer = room.hideControlsTimer;
      await room.enablePIP();
      expect(attempts, 1);
      expect(room.transitions, [(false, false)]);
      expect(room.showDanmakuState.value, isTrue);
      expect(room.showControlsState.value, isTrue);
      expect(overlay.cleared, 0);
      expect(room.hideControlsTimer, same(timer));
      expect(timer!.isActive, isTrue);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(room.showControlsState.value, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('实际进出小窗才隐藏和恢复；连点、首个未进入状态和多次进出不覆盖用户的选择', (tester) async {
    var inPip = false;
    var attempts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'inPipAlready') return inPip;
      if (call.method == 'enablePip') {
        attempts++;
        expect(call.arguments, {'numerator': 9, 'denominator': 16, 'autoEnable': false});
      }
      return true;
    });
    Future<void> probe(bool enabled) async {
      inPip = enabled;
      await tester.pump(enabled ? const Duration(milliseconds: 150) : const Duration(seconds: 1));
    }

    await Future.wait([room.enablePIP(), room.enablePIP()]);
    expect(attempts, 1);
    await probe(false);
    await room.enablePIP();
    expect(attempts, 1);
    expect(overlay.resumed, 0);
    expect(overlay.cleared, 0);
    await probe(true);
    expect(room.showDanmakuState.value, isFalse);
    expect(room.showControlsState.value, isFalse);
    await room.enablePIP();
    expect(attempts, 1);
    await probe(false);
    expect(room.showDanmakuState.value, isTrue);
    expect(overlay.resumed, 1);
    expect(room.transitions, [(true, false), (true, true), (false, false)]);
    room.showDanmakuState.value = false;
    await room.enablePIP();
    await probe(true);
    await probe(false);
    expect(room.showDanmakuState.value, isFalse);
    settings.pipHideDanmu.value = false;
    room.showDanmakuState.value = true;
    await room.enablePIP();
    await probe(true);
    expect(room.showDanmakuState.value, isTrue);
    expect(overlay.cleared, 3);
    room.disposeStream();
    await probe(false);
    expect(overlay.resumed, 2);
  });

  testWidgets('小窗内低频探测，退出即停止', (tester) async {
    var inPip = true;
    var probes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'inPipAlready') return true;
      probes++;
      return inPip;
    });
    await room.enablePIP();
    await tester.pump();
    expect(room.pipActive.value, isTrue);
    expect(probes, 1);
    await tester.pump(const Duration(milliseconds: 950));
    expect(probes, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(probes, 5);
    expect(overlay.cleared, 1);
    inPip = false;
    await tester.pump(const Duration(seconds: 1));
    expect(room.pipActiveOrPending, isFalse);
    expect(room.pipActive.value, isFalse);
    await tester.pump(const Duration(minutes: 1));
    expect(probes, 6);
    expect(overlay.resumed, 1);
  });

  testWidgets('系统受理却始终未进入，超时后释放后台豁免并停止探测', (tester) async {
    var probes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'inPipAlready') return true;
      probes++;
      return false;
    });
    await room.enablePIP();
    await tester.pump(const Duration(seconds: 2));
    expect(room.pipActiveOrPending, isTrue);
    expect(room.pipActive.value, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(room.transitions, [(true, false), (false, false)]);
    final count = probes;
    expect(count, inInclusiveRange(2, 21));
    await tester.pump(const Duration(minutes: 1));
    expect(probes, count);
    expect(room.showDanmakuState.value, isTrue);
    expect(room.showControlsState.value, isTrue);
    expect(overlay.cleared, 0);
    expect(overlay.resumed, 0);
  });

  testWidgets('慢探测不并发，超时结果不能污染下一次请求', (tester) async {
    final first = Completer<bool>();
    var probes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'inPipAlready') return true;
      if (++probes == 1) return first.future;
      return false;
    });
    await room.enablePIP();
    await tester.pump(const Duration(seconds: 4));
    expect(probes, 1);
    expect(room.pipActiveOrPending, isFalse);
    await room.enablePIP();
    first.complete(true);
    await tester.pump();
    expect(probes, 2);
    expect(room.pipActiveOrPending, isTrue);
    expect(room.pipActive.value, isFalse);
    expect(overlay.cleared, 0);
    room.disposeStream();
    await tester.pump(const Duration(seconds: 5));
    expect(probes, 2);
    expect(room.transitions, [(true, false), (false, false), (true, false)]);
  });

  for (final pending in ['pipAvailable', 'enablePip', 'inPipAlready']) {
    testWidgets('关闭播放器后忽略迟到的 $pending 结果', (tester) async {
      final result = Completer<bool>();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == pending) return result.future;
        return true;
      });
      final entering = room.enablePIP();
      await tester.pump();
      expect(calls.last, pending);
      final count = calls.length;
      final transitions = room.transitions.length;
      room.disposeStream();
      result.complete(true);
      await entering;
      await tester.pump(const Duration(seconds: 5));
      expect(calls.length, count);
      expect(room.transitions.length, transitions);
      expect(room.pipActiveOrPending, isFalse);
      expect(room.showDanmakuState.value, isTrue);
      expect(room.showControlsState.value, isTrue);
      expect(overlay.cleared, 0);
    });
  }
}
