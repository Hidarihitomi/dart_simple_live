import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';
// 离线替换核心库共享网络适配器，以检查实际发出的请求。
// ignore: implementation_imports
import 'package:simple_live_core/src/common/http_client.dart';

class _Offline implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final queue = <FutureOr<ResponseBody>>[];
  final pending = Completer<void>();
  int? redirect;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancel) async {
    requests.add(options);
    if (redirect == requests.length) {
      return ResponseBody.fromString('{}', 302, headers: {
        'location': ['https://example.invalid/']
      });
    }
    if (options.uri.path.endsWith('/getEncryption')) {
      return _reply({
        'error': 0,
        'data': {'key': 'offline', 'enc_data': 'fixture'}
      });
    }
    final result = queue.removeAt(0);
    if (result is Future<ResponseBody>) pending.complete();
    return result;
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _reply(Map body, {int http = 200}) => ResponseBody.fromString(jsonEncode(body), http, headers: {
      'content-type': ['application/json']
    });

ResponseBody _play([Map<String, dynamic> extra = const {}]) => _reply({
      'error': 0,
      'data': {
        'room_id': 42,
        'rate': '4',
        'rtmp_url': 'https://fixture.douyucdn2.cn/live/',
        'rtmp_live': 'room.flv?expire=300&amp;fcdn=ws',
        'multirates': [
          {'rate': 0, 'name': '原画'},
          {'rate': 8, 'name': '超清'},
          {'rate': 4, 'name': '蓝光'},
          {'rate': 4, 'name': '蓝光'},
          {'rate': 3, 'name': '高清'},
          {'rate': 2},
          {'rate': 2, 'diamondFan': 1}
        ],
        ...extra,
      },
    });

const _cookie = 'acf_uid=42; acf_auth=offline; acf_did=exampleDevice';
final _account = jsonEncode({'cookie': _cookie});
final _detail =
    LiveRoomDetail(roomId: '42', title: '', cover: '', userName: '', userAvatar: '', online: 1, status: true, url: '');
const _lines = {
  'rtmp_cdn': 'main',
  'cdnsWithName': [
    {'cdn': 'main'},
    {'cdn': 'scdn-2'},
    {'cdn': 'edge'},
    {'cdn': 'edge'},
    {'cdn': 'invalid/path'},
    {'cdn': 'private', 'need_login': true},
    {'cdn': 'second'},
    {'cdn': 'extra', 'ticket_required': 1},
  ]
};

void main() {
  late DouyuSite site;
  late _Offline offline;
  setUp(() {
    final dio = HttpClient.instance.dio;
    final original = dio.httpClientAdapter;
    final logging = CoreLog.enableLog;
    CoreLog.enableLog = false;
    offline = _Offline();
    dio.httpClientAdapter = offline;
    site = DouyuSite()..setSiteAttrs(_account);
    addTearDown(() {
      site.clearAccount();
      dio.httpClientAdapter = original;
      CoreLog.enableLog = logging;
    });
  });

  Future<List<LivePlayQuality>> menu() => site.getPlayQualities(detail: _detail);
  Future<LivePlayUrl> play() async => site.getPlayUrls(detail: _detail, quality: (await menu()).first);

  test('斗鱼只在官网两个 HTTPS 取流接口携带本人账号，公开房间和播放器不带账号', () async {
    offline.queue.addAll([
      _reply({
        'room': {'room_id': 42, 'show_status': '1', 'room_name': '示例'}
      }),
      _play(),
      _play()
    ]);
    final room = await site.getRoomDetail(roomId: 'alias');
    expect(room.status, isTrue);
    expect(room.roomId, '42');
    expect(offline.requests.single.headers['cookie'], isNull);
    final stream = await play();
    expect(offline.requests, hasLength(4));
    for (final request in offline.requests.skip(1)) {
      expect(request.uri.origin, 'https://www.douyu.com');
      expect(request.uri.path, anyOf(endsWith('/getEncryption'), '/lapi/live/getH5PlayV1/42'));
      expect(request.followRedirects, isFalse);
      expect(request.headers['cookie'], _cookie);
    }
    expect(offline.requests[1].uri.queryParameters['did'], 'exampleDevice');
    expect(stream.urls, ['https://fixture.douyucdn2.cn/live/room.flv?expire=300&fcdn=ws']);
    expect(stream.headers!.keys, unorderedEquals(['User-Agent', 'Referer']));
    expect(stream.toString(), isNot(contains('offline')));
  });

  test('斗鱼以平台实际分配画质为首项，排除重复、受限画质和无效线路', () async {
    offline.queue.add(_play(_lines));
    final options = await menu();
    expect(options.map((item) => item.quality), ['蓝光', '高清']);
    expect((options.first.data as DouyuPlayData).cdns, ['edge', 'second', 'scdn-2']);
    expect((options.first.data as DouyuPlayData).rate, 4);
    expect(options.first.toString(), isNot(contains('offline')));
  });

  test('斗鱼备用线路失败时保留可用地址，去重并跳过未授权域名', () async {
    offline.queue.addAll([
      _play(),
      _play({..._lines, 'rtmp_url': 'https://fixture.douyucdn2.cn.invalid'}),
      _reply({}, http: 503),
      _play(),
      _play()
    ]);
    final stream = await play();
    expect(stream.urls, ['https://fixture.douyucdn2.cn/live/room.flv?expire=300&fcdn=ws']);
    expect(offline.queue, isEmpty);
  });

  test('斗鱼备用请求遇到限流立即停止，不丢弃已有线路', () async {
    offline.queue.addAll([_play(), _play(_lines), _reply({}, http: 429)]);
    expect((await play()).urls, hasLength(1));
    expect(offline.requests, hasLength(4));
  });

  test('斗鱼不播放超时、错误画质、外部主机或含用户信息的候选地址', () async {
    for (final fields in [
      {'rtmp_live': 'room.flv?expire=300&amp;deadline=1'},
      {'rate': 3},
      {'rtmp_url': 'https://example.invalid'},
      {'rtmp_url': 'https://user@fixture.douyucdn2.cn'},
    ]) {
      offline.queue.addAll([_play(), _play(fields)]);
      expect((await play()).urls, isEmpty);
    }
  });

  test('斗鱼平台拒绝、房间不符和需要验证时不请求备用线路', () async {
    for (final fields in [
      {'need_login': true},
      {'ticket_required': 1},
      {'room_id': '44'},
      {'rtmp_url': null, 'rtmp_live': null},
      {
        'multirates': [
          {'rate': 4, 'is_paid': true}
        ]
      },
    ]) {
      offline.queue.addAll([
        _play(),
        _play({..._lines, ...fields})
      ]);
      await expectLater(play(), throwsA(isA<Error>()));
    }
    expect(offline.requests, hasLength(11));
  });

  test('斗鱼登录态切换后废弃未完成的请求，退出后按访客请求', () async {
    final waiting = Completer<ResponseBody>();
    offline.queue.addAll([_play(), waiting.future, _play()]);
    final old = (await menu()).first;
    final pending = site.getPlayUrls(detail: _detail, quality: old);
    await offline.pending.future;
    site.clearAccount();
    waiting.complete(_play(_lines));
    await expectLater(pending, throwsA(isA<Error>()));
    await expectLater(site.getPlayUrls(detail: _detail, quality: old), throwsA(isA<Error>()));
    await menu();
    expect(offline.requests, hasLength(5));
    for (final request in offline.requests.skip(3)) {
      expect(request.headers['cookie'], isNull);
      expect(request.uri.queryParameters['did'], isNot('exampleDevice'));
    }
  });

  test('斗鱼更换账号使用新设备信息，重新核验同一账号不会打断画质切换', () async {
    offline.queue.addAll([_play(), _play(), _play()]);
    final first = (await menu()).first;
    site.setSiteAttrs(_account);
    expect((await site.getPlayUrls(detail: _detail, quality: first)).urls, hasLength(1));
    const mobile = 'm_uid=43; acf_jwt_token=mobile; m_did=mobileDevice';
    site.setSiteAttrs(jsonEncode({'cookie': mobile}));
    await expectLater(site.getPlayUrls(detail: _detail, quality: first), throwsA(isA<Error>()));
    await menu();
    expect(offline.requests, hasLength(5));
    expect(offline.requests[3].uri.queryParameters['did'], 'mobileDevice');
    for (final request in offline.requests.skip(3)) {
      expect(request.headers['cookie'], mobile);
    }
  });

  test('斗鱼房间业务信息中的轮播和授权标记同样生效', () async {
    offline.queue.addAll([
      _reply({
        'room': {
          'room_id': 42,
          'show_status': 1,
          'room_biz_all': {'videoLoop': ' TRUE '}
        }
      }),
      _reply({
        'room': {
          'room_id': 42,
          'show_status': 1,
          'room_biz_all': {'need_login': 1}
        }
      }),
    ]);
    final replay = await site.getRoomDetail(roomId: '42');
    expect(replay.status, isFalse);
    expect(replay.isRecord, isTrue);
    expect(await site.getPlayQualities(detail: replay), isEmpty);
    await expectLater(site.getRoomDetail(roomId: '42'), throwsA(isA<Error>()));
    expect(offline.requests, hasLength(2));
  });

  test('斗鱼不跟随取流接口重定向，拒绝异常房间号且不对录像发起取流', () async {
    await expectLater(site.getRoomDetail(roomId: 'bad?token=1'), throwsA(isA<Error>()));
    expect(await site.getPlayQualities(detail: _detail.copyWith(isRecord: true)), isEmpty);
    expect(offline.requests, isEmpty);
    offline.redirect = 1;
    await expectLater(menu(), throwsA(isA<Error>()));
    expect(offline.requests.single.followRedirects, isFalse);
    offline.redirect = 3;
    await expectLater(menu(), throwsA(isA<Error>()));
    expect(offline.requests, hasLength(3));
    expect(offline.requests.last.followRedirects, isFalse);
  });
}
