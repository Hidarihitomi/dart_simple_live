import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/playback_recovery.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Accounts extends PlatformService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Player extends Fake implements Player {
  final opened = <Media>[];
  Future<void> Function()? beforeOpen;
  int stops = 0;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    await beforeOpen?.call();
    opened.add(playable as Media);
  }

  @override
  Future<void> stop() async => stops++;
}

final _detail = LiveRoomDetail(
  roomId: '1',
  title: '模拟房间',
  cover: '',
  userName: '',
  userAvatar: '',
  online: 1,
  status: true,
  url: '',
);
LivePlayQuality _quality(int id) => LivePlayQuality(quality: '画质$id', data: id);
LivePlayUrl _urls(int id) => LivePlayUrl(urls: ['http://example.invalid/$id.flv', 'http://example.invalid/$id.m3u8']);

class _Site extends LiveSite {
  var room = _detail;
  var menu = [
    for (final id in [2, 5, 1]) _quality(id)
  ];
  int reopens = 0;
  Completer<LiveRoomDetail>? pendingRoom;
  final requests = <int>[];
  Future<LivePlayUrl> Function(int)? fetch;

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    reopens++;
    return pendingRoom == null ? room : await pendingRoom!.future;
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async => menu;

  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async {
    final id = quality.data as int;
    requests.add(id);
    return fetch == null ? _urls(id) : await fetch!(id);
  }
}

class _Room extends LiveRoomController {
  _Room(_Site api, {String siteId = Constant.kBiliBili})
      : super(
          pSite: Site(id: siteId, liveSite: api, name: '模拟', logo: '', iconData: Icons.play_arrow),
          pRoomId: '1',
        ) {
    detail.value = _detail;
    liveStatus.value = true;
  }

  final fakePlayer = _Player();
  @override
  _Player get player => fakePlayer;
  int refreshes = 0;
  final notices = <String>[];
  @override
  Future<void> initializePlayer() async {}
  @override
  Future<int> getQualityLevel() async => AppSettingsController.instance.qualityLevel.value;
  @override
  void showPlaybackMessage(String message) => notices.add(message);
  @override
  void refreshRoom() => refreshes++;
}

void main() {
  late _Settings settings;
  late _Site api;
  late _Room room;
  setUp(() {
    Get.testMode = true;
    settings = _Settings();
    Get.put<AppSettingsController>(settings);
    settings.qualityLevel.value = 2;
    api = _Site();
    room = _Room(api);
  });
  tearDown(() => Get.reset());

  test('首播沿用平台菜单顺序和已有偏好，空地址只尝试下一档，不回写偏好', () async {
    settings.playerForceHttps.value = true;
    api.fetch = (id) async => id == 2
        ? LivePlayUrl(urls: [])
        : LivePlayUrl(urls: [
            'http://example.invalid/$id.flv'
          ], headers: {
            'Referer': 'https://example.invalid/',
            'Cookie': 'sample',
            'AUTHORIZATION': 'sample',
            'Origin': 'bad\nvalue'
          });
    await room.getPlayQualities();
    expect(api.requests, [2, 5]);
    expect(room.currentQuality, 1);
    expect(room.player.opened.single.uri, 'https://example.invalid/5.flv');
    expect(room.player.opened.single.httpHeaders, {'Referer': 'https://example.invalid/'});
    expect(settings.qualityLevel.value, 2);
    settings.qualityLevel.value = 0;
    await room.getPlayQualities();
    expect(room.currentQuality, 2);
    expect(api.requests.last, 1);
  });

  test('首播被拒不自动换档，保留菜单供手选且不显示失败的档位', () async {
    api.fetch = (id) async => throw CoreError('mock', statusCode: 403);
    await room.getPlayQualities();
    expect(api.requests, [2]);
    expect(room.currentQuality, -1);
    expect(room.qualities, api.menu);
    expect(room.playUrls, isEmpty);
    api.fetch = null;
    await room.getPlayUrl(qualityIndex: 2);
    expect(room.currentQuality, 2);
    expect(api.requests, [2, 1]);
  });

  test('失败切档和失败换线均保留原标签、线路和播放地址', () async {
    await room.getPlayQualities();
    await room.changePlayLine(1);
    api.fetch = (id) async => LivePlayUrl(urls: []);
    await room.getPlayUrl(qualityIndex: 1);
    expect(api.requests, [2, 5]);
    room.player.beforeOpen = () async => throw StateError('mock');
    await room.changePlayLine(0);
    expect(room.currentQualityInfo.value, '画质2');
    expect(room.currentLineInfo.value, '线路2');
    expect(room.currentLineIndex, 1);
    expect(room.playUrls, _urls(2).urls);
    expect(room.player.opened, hasLength(2));
    expect(room.notices, hasLength(2));
    expect(room.liveStatus.value, isTrue);
  });

  test('较早的画质请求即使最后返回也不能覆盖新选择或换线', () async {
    await room.getPlayQualities();
    final delayed = Completer<LivePlayUrl>();
    api.fetch = (id) async => id == 5 ? await delayed.future : _urls(id);
    final old = room.getPlayUrl(qualityIndex: 1);
    await room.getPlayUrl(qualityIndex: 2);
    await room.changePlayLine(1);
    delayed.complete(_urls(5));
    await old;
    expect(room.currentQuality, 2);
    expect(room.currentLineIndex, 1);
    expect(room.player.opened.last.uri, _urls(1).urls.last);
    expect(room.player.opened, hasLength(3));
    expect(room.notices, isEmpty);
  });

  test('410 只重开一次，按真实 ID 重选，重开失败保留原流', () async {
    await room.getPlayQualities();
    api.menu = [_quality(5), _quality(2)];
    api.fetch = (id) async {
      if (api.reopens == 0) throw CoreError('mock', statusCode: 410);
      return _urls(id);
    };
    await room.getPlayUrl(qualityIndex: 1);
    expect(api.requests, [2, 5, 5]);
    expect(room.currentQuality, 0);
    expect(room.currentQualityInfo.value, '画质5');
    expect(api.reopens, 1);
    api.fetch = (id) async => throw CoreError('mock', statusCode: 410);
    await room.getPlayUrl(qualityIndex: 1);
    expect(api.reopens, 2);
    expect(room.currentQualityInfo.value, '画质5');
    expect(room.player.opened, hasLength(2));
  });

  testWidgets('过期回调合并，缺档用新菜单首档，第二次过期停止', (tester) async {
    await room.getPlayQualities();
    api.menu = [_quality(4), _quality(1)];
    room.mediaError('HTTP error 410 Gone');
    room.mediaError('Server returned 410');
    room.mediaError('connection closed');
    await tester.pump(const Duration(seconds: 1));
    expect(room.currentQualityInfo.value, '画质4');
    expect(room.player.opened, hasLength(2));
    room.mediaError('HTTP error 410 Gone');
    await tester.pump(const Duration(seconds: 1));
    expect(api.reopens, 1);
    expect(room.notices.single, PlaybackFailure.expired.message);
    expect(room.liveStatus.value, isTrue);
  });

  testWidgets('拒绝访问和限流取消排队重试，手动重选成功后允许继续', (tester) async {
    await room.getPlayQualities();
    room.mediaError('HTTP 410');
    room.mediaError('HTTP error 429 Too Many Requests');
    room.mediaError('connection closed');
    await tester.pump(const Duration(seconds: 2));
    expect(api.reopens, 0);
    expect(room.player.opened, hasLength(1));
    expect(room.notices.single, PlaybackFailure.limited.message);
    api.fetch = (id) async => throw CoreError('mock', statusCode: 403);
    await room.getPlayUrl(qualityIndex: 1);
    expect(room.notices.last, PlaybackFailure.denied.message);
    expect(api.requests, [2, 5]);
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(seconds: 2));
    expect(api.reopens, 0);
    await room.changePlayLine(1);
    room.mediaError('connection closed');
    await tester.pump(const Duration(seconds: 1));
    expect(room.player.opened, hasLength(3));
  });

  testWidgets('过期重开过程中报告限流时丢弃迟到的房间信息', (tester) async {
    await room.getPlayQualities();
    api.pendingRoom = Completer<LiveRoomDetail>();
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(seconds: 1));
    expect(api.reopens, 1);
    room.mediaError('HTTP 429');
    api.pendingRoom!.complete(_detail);
    await tester.pump();
    expect(api.requests, [2]);
    expect(room.notices.single, PlaybackFailure.limited.message);
  });

  testWidgets('仅明确未开播的房间信息可以结束播放', (tester) async {
    await room.getPlayQualities();
    api.room = _detail.copyWith(status: false);
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(seconds: 1));
    expect(api.reopens, 1);
    expect(room.liveStatus.value, isFalse);
    expect(room.player.stops, 1);
    expect(room.playUrls, isEmpty);
    expect(room.qualities, isEmpty);
  });

  testWidgets('斗鱼轮播不请求直播线路', (tester) async {
    room = _Room(api, siteId: Constant.kDouyu);
    await room.getPlayQualities();
    api.room = _detail.copyWith(status: false, isRecord: true);
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(seconds: 1));
    expect(api.requests, [2]);
    expect(room.liveStatus.value, isFalse);
  });

  testWidgets('播放器打开期间报告 403 不提交错误选项，也不重试', (tester) async {
    await room.getPlayQualities();
    room.player.beforeOpen = () async => room.mediaError('HTTP/1.1 403 Forbidden');
    await room.changePlayLine(1);
    room.mediaError('HTTP 410');
    await tester.pump(const Duration(seconds: 2));
    expect(room.currentLineIndex, 0);
    expect(room.notices.single, PlaybackFailure.denied.message);
    expect(api.reopens, 0);
  });

  testWidgets('同一线路重试两次，末线环绕，错误与结束共用预算且不误报下播', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );
    await room.getPlayQualities();
    await room.changePlayLine(1);
    for (final delay in [450, 900, 1800]) {
      room.mediaError('network');
      room.mediaEnd();
      await tester.pump(Duration(milliseconds: delay));
    }
    expect(room.player.opened.map((e) => e.uri), [
      for (final i in [0, 1, 1, 1, 0]) _urls(2).urls[i]
    ]);
    room.mediaEnd();
    room.mediaError('network');
    await tester.pump(const Duration(seconds: 3));
    expect(room.player.opened, hasLength(5));
    expect(room.liveStatus.value, isTrue);
    expect(room.notices, hasLength(1));
  });

  testWidgets('退出当前账号立即移除旧菜单和在途画质请求，修改头像或其他站点无影响', (tester) async {
    final accounts = Get.put<PlatformService>(_Accounts()).accountList;
    final account = Account(id: '0', siteId: Constant.kBiliBili, credential: 'offline', createdAt: 0, updatedAt: 0);
    accounts.add(account);
    room.watchPlaybackAccount();
    await room.getPlayQualities();
    accounts.add(account.copyWith(siteId: Constant.kHuya));
    accounts[0] = account.copyWith(avatar: 'changed');
    await tester.pump();
    expect(room.refreshes, 0);
    final delayed = Completer<LivePlayUrl>();
    api.fetch = (_) => delayed.future;
    final pending = room.getPlayUrl(qualityIndex: 1);
    accounts[0] = account.copyWith(isActive: false, credential: '');
    await tester.pump();
    delayed.complete(_urls(5));
    await pending;
    expect(room.refreshes, 1);
    expect(room.qualities, isEmpty);
    expect(room.playUrls, isEmpty);
    expect(room.currentQuality, -1);
    expect(room.player.opened, hasLength(1));
    expect(room.player.stops, 1);
  });

  test('切档同时更新菜单和房间，按画质 ID 跟随平台新的排序', () async {
    room = _Room(api, siteId: Constant.kHuya);
    await room.getPlayQualities();
    final nextRoom = _detail.copyWith(title: '新房间数据');
    api.fetch = (id) async {
      api.menu = [_quality(5), _quality(4)];
      return LivePlayUrl(urls: _urls(id).urls, refreshedRoom: nextRoom);
    };
    await room.getPlayUrl(qualityIndex: 1);
    expect(room.detail.value, same(nextRoom));
    expect(room.currentQuality, 0);
    expect(room.currentQualityInfo.value, '画质5');
    expect(room.qualities.map((q) => q.data), [5, 4]);
    expect(api.reopens, 0);
    expect(api.requests, [2, 5]);
  });

  test('首播地址过期且重开被拒绝，仍可手选新房间返回的其他档位', () async {
    final nextRoom = api.room = _detail.copyWith(title: '新房间数据');
    api.fetch = (_) async {
      if (api.reopens == 0) {
        api.menu = [_quality(2), _quality(4)];
        throw CoreError('mock', statusCode: 410);
      }
      throw CoreError('mock', statusCode: 403);
    };
    await room.getPlayQualities();
    expect(room.detail.value, same(nextRoom));
    expect(room.qualities.map((q) => q.data), [2, 4]);
    expect(room.currentQuality, -1);
    expect(room.errorMsg.value, PlaybackFailure.denied.message);
    api.fetch = null;
    await room.getPlayUrl(qualityIndex: 1);
    expect(room.currentQualityInfo.value, '画质4');
    expect(room.errorMsg.value, isEmpty);
  });

  testWidgets('首播打开期间报网络错误，失败选项不提交，两次重试后改用备用线路', (tester) async {
    int opens = 0;
    room.player.beforeOpen = () async {
      if (++opens <= 3) room.mediaError('network');
    };
    final pending = room.getPlayQualities();
    await tester.pump();
    expect(room.currentQuality, -1);
    expect(room.playUrls, isEmpty);
    for (final delay in [450, 900, 1800]) {
      await tester.pump(Duration(milliseconds: delay));
    }
    await pending;
    expect(opens, 4);
    expect(room.currentLineIndex, 1);
    expect(room.currentQuality, 0);
    expect(room.player.opened.last.uri, _urls(2).urls.last);
    expect(api.requests, [2]);
    expect(room.notices, isEmpty);
  });

  testWidgets('自动重试中打开抛出异常，继续使用剩余次数，耗尽后停止', (tester) async {
    await room.getPlayQualities();
    int retries = 0;
    room.player.beforeOpen = () async {
      retries++;
      throw StateError('offline');
    };
    room.mediaError('network');
    for (final delay in [450, 900, 1800]) {
      await tester.pump(Duration(milliseconds: delay));
    }
    room.mediaError('network');
    await tester.pump(const Duration(seconds: 4));
    expect(retries, 3);
    expect(room.currentLineIndex, 0);
    expect(room.notices.single, PlaybackFailure.other.message);
    expect(room.errorMsg.value, PlaybackFailure.other.message);
  });

  testWidgets('首播重试等待期间收到限流，立即停止，不再打开播放器', (tester) async {
    room.player.beforeOpen = () async => room.mediaError('network');
    final pending = room.getPlayQualities();
    await tester.pump();
    room.mediaError('HTTP 429');
    room.mediaError('connection closed');
    await tester.pump();
    await pending;
    expect(room.notices.single, PlaybackFailure.limited.message);
    await tester.pump(const Duration(seconds: 5));
    expect(room.player.opened, hasLength(1));
    expect(room.currentQuality, -1);
  });

  testWidgets('手动换线取消在途自动重试，旧回调不能覆盖新选择', (tester) async {
    await room.getPlayQualities();
    room.player.beforeOpen = () async => room.mediaError('network');
    room.mediaError('network');
    await tester.pump(const Duration(milliseconds: 450));
    room.player.beforeOpen = null;
    await room.changePlayLine(1);
    await tester.pump(const Duration(seconds: 5));
    expect(room.player.opened, hasLength(3));
    expect(room.currentLineIndex, 1);
    expect(room.notices, isEmpty);
  });

  testWidgets('恢复后持续播放满 30 秒，下一次断线可重新尝试当前线路', (tester) async {
    await room.getPlayQualities();
    for (final delay in [450, 900, 1800]) {
      room.mediaError('network');
      await tester.pump(Duration(milliseconds: delay));
    }
    expect(room.currentLineIndex, 1);
    for (var second = 0; second <= 30; second++) {
      room.onPlaybackPosition(Duration(seconds: second));
    }
    room.mediaError('network');
    await tester.pump(const Duration(milliseconds: 450));
    expect(room.player.opened, hasLength(5));
    expect(room.currentLineIndex, 1);
    expect(room.notices, isEmpty);
  });

  test('暂停、跳变和短暂播放不清零重试次数，平台拒绝时不自动恢复', () {
    final plan = PlaybackRecovery();
    expect(plan.tryReopen(), isTrue);
    for (var i = 0; i < 60; i++) {
      plan.recordPosition(Duration.zero);
    }
    for (var i = 100; i < 130; i++) {
      plan.recordPosition(Duration(seconds: i));
    }
    expect(plan.tryReopen(), isFalse);
    plan.recordPosition(const Duration(seconds: 130));
    expect(plan.tryReopen(), isTrue);
    plan.blocked = true;
    for (var i = 0; i < 60; i++) {
      plan.recordPosition(Duration(seconds: i));
    }
    expect(plan.tryReopen(), isFalse);
    expect(plan.retry(0, 2), isNull);
  });

  test('画质 ID 不包含动态线路；地址中的普通数字不是 HTTP 错误', () {
    expect(PlaybackRecovery.qualityId(LivePlayQuality(quality: 'A', data: {'bitRate': 8})), 8);
    expect(PlaybackRecovery.qualityId(LivePlayQuality(quality: 'A', data: DouyuPlayData(9, []))), 9);
    expect(PlaybackRecovery.qualityId(LivePlayQuality(quality: 'B', data: ['mock'], sort: 3)), ('B', 3));
    expect(PlaybackFailure.classify('Could not open https://example.invalid/410?q=403'), PlaybackFailure.other);
    expect(PlaybackFailure.classify('Server returned 401 Unauthorized'), PlaybackFailure.denied);
  });
}
