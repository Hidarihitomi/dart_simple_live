import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Offline implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final queue = <FutureOr<ResponseBody>>[];
  final pending = Completer<void>();

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancel) async {
    requests.add(options);
    final reply = queue.removeAt(0);
    if (reply is Future<ResponseBody>) pending.complete();
    return reply;
  }

  @override
  void close({bool force = false}) {}
}

const _cookie = 'yyuid=42; udb_biztoken=offline';
const _hd = {'iCodecType': 0, 'iBitRate': 2000, 'sDisplayName': '超清'};
const _original = {'iCodecType': 0, 'iBitRate': 0, 'sDisplayName': '原画'};
const _fourK = {'iCodecType': 0, 'iBitRate': 8000, 'sDisplayName': '4K', 'isVipOnly': 1};

Map<String, Object> _line(String cdn, {String name = 'synthetic', bool expired = false}) => {
      'sCdnType': cdn,
      'lChannelId': 111,
      'lSubChannelId': 222,
      'sFlvUrl': 'http://fixture.huya.com/$cdn',
      'sStreamName': name,
      'sFlvUrlSuffix': 'flv',
      'sFlvAntiCode': expired ? 'wsTime=1&wsSecret=fixture' : 'wsTime=f4865700&amp;wsSecret=fixture',
    };

// 只模拟网页中用于直播的三个数据对象。所有线路都是离线占位数据。
ResponseBody _page({
  Map<String, Object> status = const {},
  int streamRoom = 1234,
  List<Map<String, Object>> rates = const [_original, _hd],
  List<Map<String, Object>>? lines,
}) {
  final room = jsonEncode({
    'profileRoom': '1234',
    'isOn': true,
    'isPayRoom': 0,
    'isSecret': 0,
    'isRedirectHuya': 0,
    'introduction': '测试 } "直播间"',
    ...status,
  });
  final stream = jsonEncode({
    'data': [
      {
        'gameLiveInfo': {'profileRoom': streamRoom},
        'gameStreamInfoList': lines ?? [_line('HS')],
      }
    ],
    'vMultiStreamInfo': rates,
  });
  return ResponseBody.fromString('''<script>
    var TT_ROOM_DATA = $room;
    var TT_PROFILE_INFO = {"profileRoom":1234,"nick":"测试主播","yyid":123};
    var hyPlayerConfig = {stream: $stream, ignored: function(){}};
  </script>''', 200);
}

ResponseBody _redirect(String location) => ResponseBody.fromString('', 302, headers: {
      'location': [location]
    });

Matcher _status(int code) => throwsA(isA<CoreError>().having((e) => e.statusCode, 'statusCode', code));

void main() {
  late HuyaSite site;
  late _Offline offline;
  setUp(() {
    offline = _Offline();
    site = HuyaSite(roomAdapter: offline);
    addTearDown(site.clearAccount);
  });

  void login([String cookie = _cookie]) => site.setSiteAttrs(jsonEncode({'cookie': cookie}));
  Future<LiveRoomDetail> load([String room = '1234']) => site.getRoomDetail(roomId: room);
  Future<List<LivePlayQuality>> menu(LiveRoomDetail room) => site.getPlayQualities(detail: room);
  Future<LivePlayUrl> play(LiveRoomDetail room, LivePlayQuality quality) =>
      site.getPlayUrls(detail: room, quality: quality);

  test('虎牙首播复用房间页，登录后只显示官方可用档位，账号只用于官网房间请求', () async {
    offline.queue.addAll([
      _page(rates: [_fourK, _hd]),
      _page(rates: [
        {..._fourK, 'canPlay': true},
        _hd,
        _hd,
        {..._original, 'isLocked': true},
        {..._original, 'bEnable': false},
        {..._original, 'iCodecType': 1},
      ]),
      _page(),
    ]);
    final guest = await load();
    expect((await menu(guest)).map((q) => q.quality), ['超清']);
    login();
    final room = await load();
    expect(room.title, '测试 } "直播间"');
    final options = await menu(room);
    expect(options.map((q) => q.quality), ['4K', '超清']);
    final result = await play(room, options.first);
    expect(result.urls.single, 'https://fixture.huya.com/HS/synthetic.flv?wsTime=f4865700&wsSecret=fixture&ratio=8000');
    expect(result.headers!.keys, unorderedEquals(['User-Agent', 'Referer']));
    expect(offline.requests, hasLength(2));
    expect(await site.getLiveStatus(roomId: '1234'), isTrue);
    expect(offline.requests.map((r) => r.headers['Cookie']), [null, _cookie, null]);
    for (final request in offline.requests) {
      expect(request.uri.toString(), 'https://www.huya.com/1234');
      expect(request.followRedirects, isFalse);
    }
  });

  test('虎牙线路保持优先级并去重，失效和异常线路不影响其他线路，切档重新请求', () async {
    login();
    offline.queue.addAll([
      _page(lines: [
        _line('AL'),
        _line('TX'),
        _line('TX'),
        _line('HS', expired: true),
        {..._line('HS'), 'sFlvUrl': 'https://huya.com.invalid/live'},
        _line('HS'),
        _line('OTHER'),
      ]),
      _page(rates: [_hd], lines: [_line('TX', name: 'updated')]),
    ]);
    final room = await load();
    final options = await menu(room);
    final first = await play(room, options.first);
    expect(first.urls.map((url) => Uri.parse(url).pathSegments.first), ['HS', 'TX', 'OTHER', 'AL']);
    expect(first.urls, everyElement(isNot(contains('ratio='))));
    expect(offline.requests, hasLength(1));
    final second = await play(room, options.last);
    expect(first.refreshedRoom, isNull);
    expect((await menu(second.refreshedRoom!)).map((q) => q.quality), ['超清']);
    expect(second.urls.single, 'https://fixture.huya.com/TX/updated.flv?wsTime=f4865700&wsSecret=fixture&ratio=2000');
    expect(offline.requests.map((r) => r.headers['cookie']), [_cookie, _cookie]);
  });

  test('虎牙换档后目标档位已移除时要求刷新，不沿用旧地址', () async {
    offline.queue.addAll([
      _page(),
      _page(rates: [_original])
    ]);
    final room = await load();
    final options = await menu(room);
    await play(room, options.first);
    await expectLater(play(room, options.last), _status(410));
    expect(offline.requests, hasLength(2));
  });

  test('虎牙更换账号废弃旧菜单和在途切档，退出后恢复访客请求', () async {
    final pending = Completer<ResponseBody>();
    offline.queue.addAll([_page(), pending.future, _page(), _page()]);
    login();
    final first = await load();
    final options = await menu(first);
    await play(first, options.first);
    final switching = play(first, options.last);
    await offline.pending.future;
    const secondCookie = 'yyuid=88; udb_biztoken=mock';
    login(secondCookie);
    pending.complete(_page());
    await expectLater(switching, _status(410));
    await expectLater(menu(first), _status(410));
    final second = await load();
    await expectLater(play(second, options.first), _status(410));
    final current = await menu(second);
    site.clearAccount();
    await expectLater(play(second, current.first), _status(410));
    await load();
    expect(offline.requests.map((r) => r.headers['cookie']), [_cookie, _cookie, secondCookie, null]);
  });

  test('虎牙退出后丢弃迟到的房间信息，即使重新登录同一账号', () async {
    final pending = Completer<ResponseBody>();
    offline.queue.add(pending.future);
    login();
    final waiting = load();
    await offline.pending.future;
    site.clearAccount();
    login();
    pending.complete(_page());
    await expectLater(waiting, _status(410));
  });

  test('虎牙只允许别名转向同源房间号，外部跳转和限流均停止请求', () async {
    login();
    offline.queue.addAll([
      _redirect('/1234'),
      _page(),
      _redirect('https://example.invalid/1234'),
      _redirect('/1235'),
      ResponseBody.fromString('', 429),
    ]);
    expect((await load('yy/123')).roomId, '1234');
    await expectLater(load('alias'), _status(403));
    await expectLater(load(), _status(403));
    await expectLater(load(), _status(429));
    expect(offline.requests.map((r) => r.uri.path), ['/yy/123', '/1234', '/alias', '/1234', '/1234']);
    expect(offline.requests.map((r) => r.uri.origin), everyElement('https://www.huya.com'));
  });

  test('虎牙拒绝房间不符和受限房间，无有效菜单不虚构画质', () async {
    offline.queue.addAll([
      _page(),
      _page(streamRoom: 999),
      _page(status: {'isSecret': 1}),
      _page(status: {'isPayRoom': true}),
      _page(rates: []),
      _page(rates: [_fourK]),
    ]);
    await expectLater(load('999'), _status(404));
    await expectLater(load(), throwsA(isA<CoreError>()));
    await expectLater(load(), _status(403));
    await expectLater(load(), _status(403));
    await expectLater(load(), throwsA(isA<CoreError>()));
    await expectLater(load(), throwsA(isA<CoreError>()));
    expect(offline.requests, hasLength(6));
  });

  test('虎牙下播和轮播都不读取直播线路', () async {
    offline.queue.addAll([
      _page(status: {'isOn': false}),
      _page(status: {'isReplay': 1})
    ]);
    for (var i = 0; i < 2; i++) {
      final room = await load();
      expect(room.status, isFalse);
      expect(room.isRecord, isFalse);
      await expectLater(menu(room), throwsA(isA<CoreError>()));
    }
    expect(offline.requests, hasLength(2));
  });

  test('虎牙线路全部过期时报告过期，无线路时不误判为过期', () async {
    offline.queue.addAll([
      _page(lines: [_line('TX', expired: true)]),
      _page(lines: [])
    ]);
    final expired = await load();
    await expectLater(play(expired, (await menu(expired)).first), _status(410));
    final empty = await load();
    await expectLater(play(empty, (await menu(empty)).first), _status(0));
    expect(offline.requests, hasLength(2));
  });
}
