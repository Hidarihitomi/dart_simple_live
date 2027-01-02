import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Player extends Fake implements Player {
  final opened = <Media>[];
  Completer<void>? pausing;
  Completer<void>? resuming;

  @override
  PlayerState get state => PlayerState(playlist: Playlist(opened));
  @override
  Future<void> open(Playable playable, {bool play = true}) async => opened.add(playable as Media);
  @override
  Future<void> pause() => pausing?.future ?? Future.value();
  @override
  Future<void> play() => resuming?.future ?? Future.value();
}

class _Api extends LiveSite {
  final room = LiveRoomDetail(
    roomId: '1',
    title: '本地模拟',
    cover: '',
    userName: '',
    userAvatar: '',
    online: 1,
    status: true,
    url: '',
  );
  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async =>
      [LivePlayQuality(quality: '原画', data: 1)];
  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async =>
      LivePlayUrl(urls: ['https://example.invalid/1.flv', 'https://example.invalid/2.flv']);
}

class _Room extends LiveRoomController {
  _Room(_Api api)
      : super(
            pSite: Site(id: 'offline', liveSite: api, name: '离线', logo: '', iconData: Icons.play_arrow), pRoomId: '1') {
    detail.value = api.room;
    liveStatus.value = true;
  }
  final _fake = _Player();
  final notices = <String>[];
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
  late _Room room;
  setUp(() {
    Get.testMode = true;
    Get.put<AppSettingsController>(_Settings());
    room = _Room(_Api());
  });
  tearDown(() => Get.reset());

  testWidgets('通知继续迟到失败不能将成功切换的新线路重新标为暂停或禁用恢复', (tester) async {
    await room.getPlayQualities();
    await room.pauseFromNotification();
    final delayed = room.player.resuming = Completer<void>();
    final old = room.resumeFromNotificationPause();
    await room.changePlayLine(1);
    delayed.completeError(StateError('old resume failed'));
    await old;
    expect(room.currentLineIndex, 1);
    expect(room.notificationPaused.value, isFalse);
    room.mediaError('network');
    await tester.pump(const Duration(milliseconds: 450));
    expect(room.player.opened, hasLength(3));
    expect(room.notices, isEmpty);
  });

  testWidgets('旧通知暂停迟到失败不能撤销换源后的新暂停意图', (tester) async {
    await room.getPlayQualities();
    final delayed = room.player.pausing = Completer<void>();
    final old = room.pauseFromNotification();
    await room.changePlayLine(1);
    room.player.pausing = null;
    await room.pauseFromNotification();
    expect(room.notificationPaused.value, isTrue);
    delayed.completeError(StateError('old pause failed'));
    await old;
    expect(room.notificationPaused.value, isTrue);
    room.mediaError('network');
    await tester.pump(const Duration(seconds: 2));
    expect(room.player.opened, hasLength(2));
    expect(room.notices, isEmpty);
  });
}
