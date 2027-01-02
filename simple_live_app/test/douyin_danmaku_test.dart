import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user_block.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/platforms/douyin/proto/douyin.pb.dart' as pb;

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Room extends LiveRoomController {
  _Room() : super(pSite: Sites.allSites[Constant.kDouyin]!, pRoomId: '42');
  final overlay = <String>[];
  @override
  void addDanmaku(List<DanmakuContentItem> items) => overlay.addAll(items.map((e) => e.text));
}

class _Offline implements HttpClientAdapter {
  _Offline(this.replies);
  final List<FutureOr<ResponseBody>> replies;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancelFuture) async {
    requests.add(options);
    return replies.removeAt(0);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _html({String room = '9', bool denied = false}) {
  final state = {
    'roomStore': {
      'roomInfo': {
        'room': {'id_str': room, 'status': 2},
        if (denied) 'im_info': {'login_required': true},
      }
    },
    'userStore': {
      'odin': {'user_unique_id': '1234567890'}
    }
  };
  final line = 'd:${jsonEncode([
        {'state': state}
      ])}\n';
  return ResponseBody.fromString('self.__pace_f.push([1,${jsonEncode(line)}])', 200, headers: {
    'set-cookie': ['ttwid=public-test; Path=/; Secure', 'sessionid=unrelated; Secure']
  });
}

pb.Message _chat(int id, String text) => pb.Message(
      method: 'WebcastChatMessage',
      msgId: pb.Message().msgId + id,
      payload: pb.ChatMessage(user: pb.User(nickName: '甲'), content: text).writeToBuffer(),
    );
ResponseBody _batch(String cursor, List<pb.Message> messages, {int delay = 1000}) => ResponseBody.fromBytes(
      pb.Response(
              messagesList: messages,
              cursor: cursor,
              internalExt: 'context-$cursor',
              fetchInterval: pb.Response().fetchInterval + delay)
          .writeToBuffer(),
      200,
      headers: {
        'content-type': ['application/protobuffer; charset=binary']
      },
    );
DouyinDanmakuArgs _args([String id = '9']) =>
    DouyinDanmakuArgs(webRid: '42', roomId: id, userId: '23', cookie: 'ttwid=example');

// Dio 在事件队列中调度拦截器，模拟时钟需推进零时长任务后才能等待结果。
Future<T> _run<T>(WidgetTester tester, Future<T> pending) async {
  var finished = false;
  final value = pending.whenComplete(() => finished = true);
  await tester.pump(Duration.zero);
  expect(finished, isTrue);
  return value;
}

void main() {
  testWidgets('连接和重连只保留最新状态，不误删同文案聊天和轮播通知', (tester) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    Get.put<AppSettingsController>(_Settings());
    final room = _Room();
    room.addSysMsg('开始连接弹幕服务器', connectionStatus: true);
    final chat = LiveMessage(type: LiveMessageType.chat, userName: '用户', message: '开始连接弹幕服务器', color: LiveMessageColor.white);
    room.messages.add(chat);
    room.addSysMsg('正在轮播录像');
    room.onWSReady();
    room.onWSClose('断线');
    expect(room.messages.last.message, '断线');
    room.onWSReady();
    room.onWSReady();
    expect(room.messages.first, same(chat));
    expect(room.messages.map((m) => m.message), ['开始连接弹幕服务器', '正在轮播录像', '弹幕服务器连接正常']);
    await tester.pump();
  });

  testWidgets('抖音访客网页只传递本场次的访客标识，收到首批后更新聊天、屏幕弹幕和在线人数', (tester) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    final settings = Get.put<AppSettingsController>(_Settings());
    settings.shieldList.add('屏蔽');
    final offline = _Offline([
      ResponseBody.fromString('', 404),
      ResponseBody.fromString('', 200),
      ResponseBody.fromString('', 404),
      _html(),
      _batch('a', [
        pb.Message(method: 'WebcastChatMessage', payload: [255]),
        _chat(1, '正常文字'),
        _chat(2, '屏蔽内容'),
        pb.Message(
            method: 'WebcastRoomUserSeqMessage',
            payload: pb.RoomUserSeqMessage(total: pb.RoomUserSeqMessage().total + 350).writeToBuffer())
      ]),
    ]);
    final site = DouyinSite(loginAdapter: offline);
    final room = _Room()..liveDanmaku = site.getDanmaku();
    room.liveStatus.value = true;
    room.followUserBlock.value =
        FollowUserBlock(id: 'douyin_42', roomId: '42', siteId: 'douyin', blockAccounts: [], blockWords: []);
    room.initDanmau();
    final detail = await _run(tester, site.getRoomDetail(roomId: '42'));
    expect(detail.danmakuData.toString(), isNot(contains('public-test')));
    await _run(tester, room.liveDanmaku.start(detail.danmakuData));
    await tester.pump(Duration.zero);
    final request = offline.requests.last;
    expect(request.uri.host, 'live.douyin.com');
    expect(request.uri.path, '/webcast/im/fetch/');
    expect(request.followRedirects, isFalse);
    expect(request.headers['Cookie'], 'ttwid=public-test');
    expect(request.queryParameters['user_unique_id'], '1234567890');
    expect(room.messages.map((m) => m.message), ['弹幕服务器连接正常', '正常文字']);
    expect(room.overlay, ['正常文字']);
    expect(room.online.value, 350);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => const LiveRoomPage().buildMessageItem(room.messages.last, context),
    ))));
    expect(find.text('甲：正常文字', findRichText: true), findsOneWidget);
    await room.liveDanmaku.stop();
    await tester.pump(const Duration(seconds: 5));
    expect(offline.requests, hasLength(5));
  });

  testWidgets('按服务端间隔续取，重复批次和相同消息编号仅显示一次，退出停止请求', (tester) async {
    final offline = _Offline([
      _batch('a', [_chat(7, '第一条')], delay: 1500),
      _batch('a', [_chat(8, '重复批次')]),
      _batch('b', [_chat(7, '第一条'), _chat(9, '第二条')])
    ]);
    final live = DouyinSite(loginAdapter: offline).getDanmaku();
    final lines = <String>[];
    live.onReady = () => lines.add('已连接');
    live.onMessage = (m) => lines.add(m.message);
    await _run(tester, live.start(_args()));
    await tester.pump(const Duration(milliseconds: 1499));
    expect(offline.requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(lines, ['已连接', '第一条', '第二条']);
    expect(offline.requests.map((r) => r.queryParameters['cursor']), ['', 'a', 'a']);
    expect(offline.requests.last.queryParameters['internal_ext'], 'context-a');
    await live.stop();
  });
  testWidgets('换房取消旧响应并重置游标，退出后丢弃尚未完成的请求', (tester) async {
    final first = Completer<ResponseBody>();
    final lateReply = Completer<ResponseBody>();
    final offline = _Offline([
      first.future,
      _batch('b', [_chat(1, '新房间')]),
      lateReply.future
    ]);
    final live = DouyinSite(loginAdapter: offline).getDanmaku();
    final lines = <String>[];
    live.onMessage = (m) => lines.add(m.message);
    live.onClose = lines.add;
    final before = live.start(_args());
    await tester.pump(Duration.zero);
    await _run(tester, live.start(_args('10')));
    first.complete(_batch('a', [_chat(2, '旧房间')]));
    await _run(tester, before);
    await tester.pump(const Duration(seconds: 1));
    await live.stop();
    lateReply.complete(_batch('c', [_chat(3, '退出后的消息')]));
    await tester.pump(const Duration(seconds: 5));
    expect(lines, ['新房间']);
    expect(offline.requests.map((r) => r.queryParameters['room_id']), ['9', '10', '10']);
    expect(offline.requests.map((r) => r.queryParameters['cursor']), ['', '', 'b']);
  });

  testWidgets('房间接口只给视频时按需补齐访客信息，场次不匹配或明确受限时终止弹幕', (tester) async {
    for (final mode in ['normal', 'changed', 'denied', 'logout']) {
      final offline = _Offline([
        ResponseBody.fromString(
            jsonEncode({
              'status_code': 0,
              'data': {
                'data': [
                  {'id_str': '9', 'status': 2}
                ]
              }
            }),
            200),
        ResponseBody.fromString('', 404),
        _html(room: mode == 'changed' ? '15' : '9', denied: mode == 'denied'),
        _batch('a', [_chat(1, '新消息')]),
      ]);
      final site = DouyinSite(loginAdapter: offline)
        ..setSiteAttrs(jsonEncode({'cookie': 'sessionid=private; ttwid=known'}));
      final detail = await _run(tester, site.getRoomDetail(roomId: '42'));
      expect(offline.requests, hasLength(1));
      if (mode == 'logout') site.clearAccount();
      final live = site.getDanmaku();
      final lines = <String>[];
      live.onMessage = (msg) => lines.add(msg.message);
      await _run(tester, live.start(detail.danmakuData));
      expect(lines, mode == 'normal' ? ['新消息'] : isEmpty);
      if (mode == 'normal') {
        expect(offline.requests.last.headers['Cookie'], 'ttwid=known');
        expect(offline.requests.last.headers.toString(), isNot(contains('private')));
      } else {
        expect(offline.requests, hasLength(mode == 'logout' ? 1 : 3));
      }
      await live.stop();
    }
  });

  testWidgets('短暂网络故障按间隔恢复，平台拒绝、限流或非弹幕响应停止重试', (tester) async {
    for (final status in [200, 302, 401, 403, 429]) {
      final offline = _Offline([
        ResponseBody.fromString('', 503),
        _batch('a', [_chat(1, '恢复')]),
        ResponseBody.fromString('unavailable', status, headers: {
          'content-type': ['text/html']
        }),
      ]);
      final live = DouyinSite(loginAdapter: offline).getDanmaku();
      final lines = <String>[];
      live.onClose = lines.add;
      live.onReady = () => lines.add('已连接');
      live.onMessage = (msg) => lines.add(msg.message);
      await _run(tester, live.start(_args()));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 12));
      expect(lines.take(3), ['抖音弹幕连接中断，正在重试', '已连接', '恢复']);
      expect(lines, hasLength(4), reason: 'http $status, requests: ${offline.requests.length}');
      expect(offline.requests, hasLength(3));
      expect(lines.last, isNot(contains('ttwid')));
      await live.stop();
    }
  });

  testWidgets('无访客标识、混入账号字段或异常续取游标不会继续请求', (tester) async {
    final offline = _Offline([
      _batch('bad\nvalue', [_chat(1, '无效')])
    ]);
    final live = DouyinSite(loginAdapter: offline).getDanmaku();
    final lines = <String>[];
    live.onMessage = (msg) => lines.add(msg.message);
    for (final cookie in ['', 'ttwid=example;sessionid=private', 'ttwid=x\r\nvalue']) {
      await _run(tester, live.start(DouyinDanmakuArgs(webRid: '42', roomId: '9', userId: '23', cookie: cookie)));
    }
    expect(offline.requests, isEmpty);
    await _run(tester, live.start(_args()));
    await tester.pump(const Duration(seconds: 5));
    expect(offline.requests, hasLength(1));
    expect(lines, isEmpty);
    await live.stop();
  });
}
