import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/playback_recovery.dart';
import 'package:simple_live_app/rust/api/danmaku_mask.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Mask extends Fake implements DanmakuMask {
  @override
  void reset() {}
}

class _Player extends Fake implements Player {
  final opened = <String>[];
  int pauses = 0;
  int plays = 0;
  @override
  PlayerState get state => PlayerState(playlist: Playlist(opened.map((e) => Media(e)).toList()));
  @override
  Future<void> pause() async => pauses++;
  @override
  Future<void> play() async => plays++;
  void Function()? duringOpen;
  final stopping = Completer<void>();

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    opened.add((playable as Media).uri);
    duringOpen?.call();
  }

  @override
  Future<void> stop() => stopping.future;
}

class _Api extends LiveSite {
  final room = LiveRoomDetail(
    roomId: '1',
    title: '直播',
    cover: '',
    userName: '',
    userAvatar: '',
    online: 1,
    status: true,
    url: '',
  );
  int refreshes = 0;
  Completer<LiveRoomDetail>? pending;

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) {
    refreshes++;
    return pending?.future ?? Future.value(room);
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async =>
      [LivePlayQuality(quality: '高清', data: 1)];

  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async =>
      LivePlayUrl(urls: ['https://example.invalid/$refreshes.flv', 'https://example.invalid/$refreshes.m3u8']);
}

class _Room extends LiveRoomController {
  _Room(_Api api)
      : super(
          pSite: Site(id: 'offline', liveSite: api, name: '离线', logo: '', iconData: Icons.play_arrow),
          pRoomId: '1',
        ) {
    detail.value = api.room;
    liveStatus.value = true;
    rustDanmakuMask = _Mask();
  }

  final notices = <String>[];
  final _fake = _Player();
  @override
  _Player get player => _fake;
  @override
  Future<void> initializePlayer() async {}
  @override
  Future<int> getQualityLevel() async => 2;
  @override
  void showPlaybackMessage(String message) => notices.add(message);
}

void main() {
  late _Api api;
  late _Room room;
  setUp(() {
    Get.testMode = true;
    Get.put<AppSettingsController>(_Settings());
    api = _Api();
    room = _Room(api);
  });
  tearDown(() => Get.reset());

  testWidgets('通知暂停取消重试，回前台不自动播放，只有手动继续才恢复原流', (tester) async {
    await room.getPlayQualities();
    room.didChangeAppLifecycleState(AppLifecycleState.paused);
    room.mediaError('network');
    await room.pauseFromNotification();
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(minutes: 15));
    room.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(room.notificationPaused.value, isTrue);
    expect(room.player.pauses, 1);
    expect(room.player.plays, 0);
    await room.resumeFromNotificationPause();
    expect(room.notificationPaused.value, isFalse);
    expect(room.player.plays, 1);
    expect(room.player.opened, hasLength(1));
  });

  testWidgets('后台播放进度持续推进时，短暂错误不重开正在播放的流，回前台也不刷新', (tester) async {
    await room.getPlayQualities();
    room.didChangeAppLifecycleState(AppLifecycleState.paused);
    room.onPlaybackPosition(const Duration(seconds: 8));
    room.mediaError('network');
    for (var i = 1; i <= 20; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      room.onPlaybackPosition(Duration(milliseconds: 8000 + i * 250));
    }
    room.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 8));
    expect(room.player.opened, hasLength(1));
    expect(api.refreshes, 0);
  });

  testWidgets('后台真正断流、仅一次迟到的进度也能恢复，切回不重开', (tester) async {
    await room.getPlayQualities();
    room.didChangeAppLifecycleState(AppLifecycleState.paused);
    room.onPlaybackPosition(const Duration(seconds: 2));
    room.mediaError('network');
    room.onPlaybackPosition(const Duration(milliseconds: 2050));
    await tester.pump(const Duration(seconds: 5));
    expect(room.player.opened, hasLength(2));
    room.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));
    expect(room.player.opened, hasLength(2));
  });

  testWidgets('自动暂停时已排队的重试不能在后台重新播放，恢复后只执行一次', (tester) async {
    AppSettingsController.instance.playerAutoPause.value = true;
    await room.getPlayQualities();
    room.mediaError('network');
    room.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 2));
    expect(room.player.opened, hasLength(1));
    room.didChangeAppLifecycleState(AppLifecycleState.resumed);
    room.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));
    expect(room.player.opened, hasLength(2));
  });

  testWidgets('等待自动暂停恢复时切换房间，前台恢复不播放旧地址', (tester) async {
    AppSettingsController.instance.playerAutoPause.value = true;
    await room.getPlayQualities();
    room.didChangeAppLifecycleState(AppLifecycleState.paused);
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(seconds: 2));
    expect(room.player.opened, hasLength(1));
    room.resetRoom(room.site, '2');
    room.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));
    expect(room.player.opened, hasLength(1));
  });

  testWidgets('后台普通错误观察期内收到明确过期仍刷新一次，限流则停止', (tester) async {
    await room.getPlayQualities();
    room.didChangeAppLifecycleState(AppLifecycleState.paused);
    room.mediaError('network');
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(milliseconds: 450));
    expect(api.refreshes, 1);
    expect(room.player.opened, hasLength(2));
    room.mediaError('network');
    room.mediaError('HTTP 429');
    await tester.pump(const Duration(seconds: 10));
    expect(room.player.opened, hasLength(2));
    expect(room.notices.single, PlaybackFailure.limited.message);
  });

  testWidgets('断线后先收到网络错误再收到 410，取消的换线不占最后一次重开机会', (tester) async {
    await room.getPlayQualities();
    for (final delay in [450, 900]) {
      room.mediaError('network');
      await tester.pump(Duration(milliseconds: delay));
    }
    expect(room.player.opened, hasLength(3));
    room.mediaError('network');
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(milliseconds: 450));
    expect(api.refreshes, 1);
    expect(room.player.opened.last, 'https://example.invalid/1.flv');
    expect(room.notices, isEmpty);
    room.mediaError('network');
    await tester.pump(const Duration(seconds: 5));
    expect(room.player.opened, hasLength(4));
    expect(room.notices.single, PlaybackFailure.other.message);
  });

  testWidgets('首播重试等待时补报 410，改用刷新后的地址且仍限四次打开', (tester) async {
    room.player.duringOpen = () => room.mediaError('network');
    final opening = room.getPlayQualities();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 900));
    expect(room.player.opened, hasLength(3));
    room.player.duringOpen = null;
    room.mediaError('HTTP 410');
    await tester.pump();
    await opening;
    await tester.pump(const Duration(seconds: 3));
    expect(api.refreshes, 1);
    expect(room.player.opened, hasLength(4));
    expect(room.player.opened.last, 'https://example.invalid/1.flv');
    expect(room.currentLineIndex, 0);
    expect(room.notices, isEmpty);
  });

  testWidgets('连续重复的 410 不推迟已经排队的重开', (tester) async {
    await room.getPlayQualities();
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(milliseconds: 300));
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(milliseconds: 150));
    expect(api.refreshes, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(room.player.opened, hasLength(2));
    expect(room.notices, isEmpty);
  });

  testWidgets('首播过期重开期间收到限流，终止在途请求并显示明确错误', (tester) async {
    api.pending = Completer<LiveRoomDetail>();
    room.player.duringOpen = () => room.mediaError('HTTP 410');
    final opening = room.getPlayQualities();
    await tester.pump();
    expect(api.refreshes, 1);
    room.mediaError('HTTP 429');
    api.pending!.complete(api.room);
    await opening;
    expect(room.player.opened, hasLength(1));
    expect(room.errorMsg.value, PlaybackFailure.limited.message);
    expect(room.notices.single, PlaybackFailure.limited.message);
  });

  testWidgets('换房后旧房间的延期重开结果和错误回调不提交', (tester) async {
    await room.getPlayQualities();
    api.pending = Completer<LiveRoomDetail>();
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(milliseconds: 450));
    expect(api.refreshes, 1);
    room.resetRoom(room.site, '2');
    room.mediaError('HTTP 429');
    api.pending!.complete(api.room);
    await tester.pump(const Duration(seconds: 3));
    expect(room.roomId, '2');
    expect(room.detail.value, isNull);
    expect(room.playUrls, isEmpty);
    expect(room.player.opened, hasLength(1));
    expect(room.errorMsg.value, isEmpty);
    expect(room.notices, isEmpty);
  });
}
