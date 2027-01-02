import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Offline implements HttpClientAdapter {
  _Offline(this.replies);
  final List<FutureOr<ResponseBody>> replies;
  final requests = <RequestOptions>[];
  final waiting = Completer<void>();

  @override
  Future<ResponseBody> fetch(
      RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final next = replies.removeAt(0);
    if (next is Future<ResponseBody>) waiting.complete();
    return next;
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _reply(Map body) => ResponseBody.fromString(jsonEncode(body), 200);
LiveRoomDetail _room([Object? data]) => LiveRoomDetail(
    roomId: '42', title: '测试', cover: '', userName: '', userAvatar: '', online: 1, status: true, url: '', data: data);

Map _biliStream(int qn, {bool protected = false, bool hls = false}) => {
      'protocol_name': hls ? 'http_hls' : 'http_stream',
      'format': [
        {
          'format_name': hls ? 'ts' : 'flv',
          'codec': [
            {},
            {
              'codec_name': hls ? 'hevc' : 'avc',
              'current_qn': qn,
              'accept_qn': [10000, qn, '150', 80, 80],
              'drm': protected,
              'base_url': hls ? '/main.m3u8' : '/main.flv',
              'url_info': [
                if (!hls) {'host': 'https://mcdn.bilivideo.com'},
                {'host': 'https://expired.bilivideo.com', 'extra': '?deadline=1'},
                {'host': 'https://stream.bilivideo.com.invalid'},
                {'host': 'https://live.bilivideo.cn', 'extra': '?type=original'},
                {'host': 'https://live.bilivideo.cn', 'extra': '?type=original'},
              ]
            }
          ]
        }
      ]
    };
ResponseBody _bili({int qn = 250, bool locked = false}) => _reply({
      'code': 0,
      'data': {
        'room_id': 42,
        'live_status': 1,
        'is_locked': locked,
        'playurl_info': {
          'playurl': {
            'g_qn_desc': [
              {'qn': 250, 'desc': '超清'}
            ],
            'stream': [null, _biliStream(10000, protected: true), _biliStream(qn, hls: true), _biliStream(qn)],
          },
        }
      }
    });

const _flv = 'https://live.douyincdn.com/main.flv?mode=1';
const _hls = 'https://live.douyinliving.com/main.m3u8?mode=2';
const _second = 'https://backup.douyincdn.com/main.flv';
final _douyinUser = jsonEncode({'cookie': 'sessionid=offline; ttwid=known', 'hlsFirst': true});
final _biliUser = jsonEncode({'cookie': 'SESSDATA=offline; DedeUserID=7; bili_jct=other; buvid3=device'});

Map _sdk({bool asText = false}) {
  final data = {
    'data': {
      'origin': {
        'main': {'flv': _flv}
      },
      'sd': {
        'is_paid': true,
        'main': {'flv': _flv}
      },
      'hd': {
        'main': {'flv': _flv, 'hls': _hls},
        'backup': {'flv': _second, 'm3u8_url': _hls}
      },
      'ld': {
        'main': {'flv': '$_flv&expire=1', 'hls': 'https://test.invalid/video.m3u8'}
      },
    }
  };
  return {
    'live_core_sdk_data': {
      'pull_data': {
        'options': {
          'qualities': [
            {'level': 5, 'sdk_key': 'origin', 'disable': 1},
            {'level': '3', 'sdk_key': 'hd', 'name': '可用画质'},
            {'level': 2, 'sdk_key': 'sd'},
            {'level': 1, 'sdk_key': 'ld'},
          ]
        },
        'stream_data': asText ? jsonEncode(data) : data,
      }
    }
  };
}

String _frame(String data) => '<script>self.__pace_f.push([1,${jsonEncode(data)}])</script>';

String _page({String reference = r'$1a', bool restricted = false, bool web = false, String? payload}) {
  final stream = _sdk();
  final pull = stream['live_core_sdk_data']['pull_data'];
  final data = payload ?? jsonEncode({'title': '中文 🎵', ...pull['stream_data'] as Map});
  pull['stream_data'] = reference;
  final state = {
    'roomStore': {
      'roomInfo': {
        'room': {
          'id_str': '9',
          'status': 2,
          'title': '直播 "标题" 🎵',
          if (restricted) 'login_required': true,
          if (!web) 'stream_url': stream,
        },
        if (web) 'web_stream_url': stream,
      }
    }
  };
  final line = jsonEncode([
    r'$',
    'component',
    null,
    {'state': state, 'children': []}
  ]);
  const other = '前一段\n1a:T2,[]';
  final records =
      '1:I[]\n3:T${utf8.encode(other).length.toRadixString(16)},${other}1a:T${utf8.encode(data).length.toRadixString(16)},${data}d:$line\n';
  // 跨块断开编号、长度、内容及字段名，覆盖 UTF-8 字节计长和无换行的相邻记录。
  final split = records.lastIndexOf('1a:T');
  final store = records.lastIndexOf('roomStore');
  final points = [0, split + 1, split + 5, split + 12, store + 4, records.length];
  return [for (int i = 1; i < points.length; i++) _frame(records.substring(points[i - 1], points[i]))].join();
}

_Offline _guestPage(String page, {int head = 404}) => _Offline([
      ResponseBody.fromString('', 404),
      ResponseBody.fromString('', 200),
      ResponseBody.fromString('', head),
      ResponseBody.fromString(page, 200),
    ]);

void main() {
  test('抖音访客遇到空房间接口和不支持 HEAD 的网页，按引用读取当前房间的分块画质', () async {
    for (final code in [404, 405, 501]) {
      final offline = _guestPage(_page(web: code == 405), head: code);
      final site = DouyinSite(loginAdapter: offline);
      final detail = await site.getRoomDetail(roomId: '42');
      expect(detail.status, isTrue);
      expect(detail.title, '直播 "标题" 🎵');
      final levels = await site.getPlayQualities(detail: detail);
      expect(levels.single.quality, '可用画质');
      final urls = await site.getPlayUrls(detail: detail, quality: levels.single);
      expect(urls.urls, [_flv, _second, _hls]);
      expect(offline.requests.map((r) => r.method), ['HEAD', 'GET', 'HEAD', 'GET']);
      expect(offline.requests.last.uri.path, '/42');
    }
  });

  test('抖音房间网页预检暂时失败不阻断正常 GET，保留原房号', () async {
    for (final code in [408, 500, 502, 503, 504]) {
      final offline = _guestPage(_page(), head: code);
      final site = DouyinSite(loginAdapter: offline);
      final room = await site.getRoomDetail(roomId: '126833924894');
      expect(room.roomId, '126833924894');
      expect(room.status, isTrue);
      expect(offline.requests.last.uri.path, '/126833924894');
      expect(offline.requests, hasLength(4));
    }
  });

  test('抖音房间网页 GET 短暂失败只重试一次，不重复请求接口和预检', () async {
    final offline = _guestPage('');
    offline.replies.removeLast();
    offline.replies.addAll([ResponseBody.fromString('', 502), ResponseBody.fromString(_page(), 200)]);
    final room = await DouyinSite(loginAdapter: offline).getRoomDetail(roomId: '126833924894');
    expect(room.status, isTrue);
    expect(offline.requests.map((r) => r.method), ['HEAD', 'GET', 'HEAD', 'GET', 'GET']);
    expect(offline.requests.last.uri, offline.requests[3].uri);
    expect(offline.requests.last.followRedirects, isFalse);
  });

  test('抖音房间网页持续故障仅重试一次，按阶段提示且不泄漏响应', () async {
    final offline = _guestPage('')..replies.removeLast();
    offline.replies.addAll(List.generate(2, (_) => ResponseBody.fromString('private-value', 503)));
    await expectLater(
        DouyinSite(loginAdapter: offline).getRoomDetail(roomId: '42'),
        throwsA(isA<CoreError>()
            .having((e) => e.message, '原因', allOf(contains('网页'), contains('503'), isNot(contains('private-value'))))));
    expect(offline.requests, hasLength(5));
  });

  test('抖音网页重定向、授权、限流和明确要求等待时不重试，也不展示请求或响应', () async {
    for (final code in [302, 401, 403, 404, 429, 503]) {
      final offline = _guestPage('')..replies.removeLast();
      offline.replies.add(ResponseBody.fromString('private-value', code, headers: {
        if (code == 503) 'retry-after': ['60'],
        if (code == 302) 'location': ['https://invalid.example/private-value'],
      }));
      await expectLater(
          DouyinSite(loginAdapter: offline).getRoomDetail(roomId: '42'),
          throwsA(isA<CoreError>()
              .having((e) => e.message, '原因', allOf(contains('$code'), isNot(contains('private-value'))))));
      expect(offline.requests, hasLength(4));
    }
  });

  test('抖音网页预检超时不阻塞正文，证书失败则停止', () async {
    for (final type in [DioExceptionType.receiveTimeout, DioExceptionType.badCertificate]) {
      final offline = _guestPage(_page());
      final head = Completer<ResponseBody>();
      offline.replies[2] = head.future;
      final request = DouyinSite(loginAdapter: offline).getRoomDetail(roomId: '42');
      await offline.waiting.future;
      head.completeError(DioException(requestOptions: offline.requests.last, type: type));
      if (type == DioExceptionType.receiveTimeout) {
        expect((await request).status, isTrue);
        expect(offline.requests, hasLength(4));
      } else {
        await expectLater(request, throwsA(isA<CoreError>().having((e) => e.message, '原因', contains('安全连接'))));
        expect(offline.requests, hasLength(3));
      }
    }
  });

  test('网页重试等待期间切换账号，不再发旧请求', () async {
    final offline = _guestPage('');
    final page = Completer<ResponseBody>();
    offline.replies[3] = page.future;
    final site = DouyinSite(loginAdapter: offline);
    final request = site.getRoomDetail(roomId: '42');
    await offline.waiting.future;
    page.complete(ResponseBody.fromString('', 502));
    await Future<void>.delayed(Duration.zero);
    site.clearAccount();
    await expectLater(request, throwsA(isA<CoreError>().having((e) => e.message, '原因', contains('账号已切换'))));
    expect(offline.requests, hasLength(4));
  });

  test('抖音网页预检要求登录、拒绝、跳转或限流时停止请求', () async {
    for (final code in [302, 401, 403, 429]) {
      final offline = _guestPage('', head: code);
      final site = DouyinSite(loginAdapter: offline);
      await expectLater(site.getRoomDetail(roomId: '42'), throwsA(isA<CoreError>()));
      expect(offline.requests, hasLength(3));
    }
  });

  test('抖音网页不会从错误引用、截断、动态脚本或受限房间获取线路', () async {
    final page = _page();
    for (final html in [
      _page(reference: r'$1b'),
      _page(restricted: true),
      page.replaceFirst('"a:T', '"a:Tffff'),
      page.replaceFirst('</script>', '</script><script>self.__pace_f.push([1,fn()])</script>'),
      page + _frame('1a:T2,{}'),
    ]) {
      final site = DouyinSite(loginAdapter: _guestPage(html));
      await expectLater(site.getRoomDetail(roomId: '42'), throwsA(isA<CoreError>()));
    }
    final site = DouyinSite(loginAdapter: _guestPage(_page(payload: jsonEncode({'drm': true}))));
    final detail = await site.getRoomDetail(roomId: '42');
    await expectLater(site.getPlayQualities(detail: detail), throwsA(isA<CoreError>()));
  });

  test('抖音带 keeptime 的线路按有效时长判断，兼容独立截止时间并保持播放地址原样', () async {
    final site = DouyinSite(loginAdapter: _Offline([]));
    final stamp = (DateTime.now().millisecondsSinceEpoch ~/ 1000 - 60).toRadixString(16);
    final active = '$_flv&keeptime=0000012c&wsTime=$stamp';
    Future<List<LivePlayQuality>> levels(String url) => site.getPlayQualities(
            detail: _room({
          'flv_pull_url': {'HD1': url}
        }));
    expect((await levels(active)).single.data, [active]);
    for (final invalid in [
      '$_flv&wsTime=$stamp',
      '$_flv&wsTime=$stamp&keeptime=10',
      '$active&deadline=1',
      '$_flv&wsTime=$stamp&keeptime=oops',
      '$_flv&wsTime=1&keeptime=00093a80'
    ]) {
      expect(await levels(invalid), isEmpty);
    }
  });

  test('B 站只显示实际下发画质和明确低档，按稳定顺序保留备用线路', () async {
    final offline = _Offline([_bili(), _bili(), _bili(qn: 80), _bili()]);
    final site = BiliBiliSite(loginAdapter: offline)..setSiteAttrs(_biliUser);
    final detail = _room();
    final levels = await site.getPlayQualities(detail: detail);
    expect(levels.map((q) => q.data), [250, 150, 80]);
    expect(levels.first.quality, '超清');
    final urls = await site.getPlayUrls(detail: detail, quality: levels.first);
    expect(urls.urls, [
      'https://live.bilivideo.cn/main.flv?type=original',
      'https://live.bilivideo.cn/main.m3u8?type=original',
      'https://mcdn.bilivideo.com/main.flv',
    ]);
    expect(urls.headers!.keys, unorderedEquals(['referer', 'user-agent']));
    expect((await site.getPlayUrls(detail: detail, quality: levels.first)).urls, isEmpty);
    expect(offline.requests.first.queryParameters['qn'], 10000);
    expect(offline.requests.last.queryParameters['qn'], 250);
    for (final request in offline.requests) {
      expect(request.uri.host, 'api.live.bilibili.com');
      expect(request.uri.scheme, 'https');
      expect(request.followRedirects, isFalse);
      expect(request.headers['Cookie'], 'SESSDATA=offline; buvid3=device');
      expect(request.queryParameters['format'], '0,1,2');
      expect(request.queryParameters['codec'], '0,1');
    }
    expect(site.buvid3, 'device');
    site.clearAccount();
    expect(site.buvid3, isEmpty);
    await site.getPlayQualities(detail: detail);
    expect(offline.requests.last.headers.containsKey('Cookie'), isFalse);
  });

  test('B 站拦截受限房间，退出后忽略延迟返回的原账号画质', () async {
    final pending = Completer<ResponseBody>();
    final offline = _Offline([_bili(locked: true), pending.future]);
    final site = BiliBiliSite(loginAdapter: offline)..setSiteAttrs(_biliUser);
    await expectLater(site.getPlayQualities(detail: _room()), throwsA(isA<Error>()));
    final request = site.getPlayQualities(detail: _room());
    await offline.waiting.future;
    site.clearAccount();
    pending.complete(_bili());
    await expectLater(request, throwsA(isA<Error>()));
  });

  test('抖音识别 SDK 对象和文本，过滤受限、禁用、过期和重复线路，退出保留 HLS 配置', () async {
    final site = DouyinSite(loginAdapter: _Offline([]))..setSiteAttrs(_douyinUser);
    for (final asText in [true, false]) {
      final detail = _room(_sdk(asText: asText));
      final levels = await site.getPlayQualities(detail: detail);
      expect(levels.single.quality, '可用画质');
      final urls = await site.getPlayUrls(detail: detail, quality: levels.single);
      expect(urls.urls, [_hls, _flv, _second]);
      expect(urls.headers!.keys, unorderedEquals(['referer', 'user-agent']));
      site.clearAccount();
      expect(site.hlsFirst, isTrue);
      await expectLater(site.getPlayUrls(detail: detail, quality: levels.single), throwsA(isA<Error>()));
    }
  });

  test('抖音旧版直链按明确的档位键匹配，缺一种协议仍可播放', () async {
    final site = DouyinSite(loginAdapter: _Offline([]));
    final detail = _room({
      'flv_pull_url': {'SD1': _second, 'HD1': _flv},
      'hls_pull_url_map': {'HD1': _hls}
    });
    final levels = await site.getPlayQualities(detail: detail);
    expect(levels.map((q) => q.quality), ['超清', '标清']);
    expect(levels.first.data, [_flv, _hls]);
    expect(levels.last.data, [_second]);
    final protected = _room({
      'drm': 1,
      'flv_pull_url': {'HD1': _flv}
    });
    await expectLater(site.getPlayQualities(detail: protected), throwsA(isA<Error>()));
  });

  test('抖音官方接口和网页回退使用当前账号，网页补齐访客字段，显式受限不回退', () async {
    final room = {
      'id_str': '9',
      'status': 2,
      'title': '直播',
      'owner': {'nickname': '主播'}
    };
    final info = {'room': room, 'web_stream_url': _sdk()};
    final html = jsonEncode({
      'state': {
        'appStore': {},
        'roomStore': {'roomInfo': info}
      }
    }).replaceAll('"', r'\"');
    final offline = _Offline([
      _reply({
        'status_code': 0,
        'data': {
          'data': [room],
          'web_stream_url': _sdk()
        }
      }),
      _reply({'status_code': 0, 'data': {}}),
      ResponseBody.fromString('', 200, headers: {
        'set-cookie': ['ttwid=new; Secure', 'msToken=visit; Secure']
      }),
      ResponseBody.fromString(html + r']\n', 200),
      _reply({'status_code': 403}),
    ]);
    final site = DouyinSite(loginAdapter: offline)..setSiteAttrs(_douyinUser);
    for (var i = 0; i < 2; i++) {
      final detail = await site.getRoomDetail(roomId: '42');
      expect(detail.status, isTrue);
      expect(detail.toString(), isNot(contains('sessionid')));
      expect((await site.getPlayQualities(detail: detail)).single.quality, '可用画质');
    }
    expect(offline.requests.last.headers['cookie'], 'sessionid=offline; ttwid=known; msToken=visit');
    await expectLater(site.getRoomDetail(roomId: '42'), throwsA(isA<Error>()));
    expect(offline.requests, hasLength(5));
    for (final request in offline.requests) {
      expect(request.uri.host, 'live.douyin.com');
      expect(request.uri.scheme, 'https');
      expect(request.followRedirects, isFalse);
      expect(request.headers['cookie'], contains('sessionid=offline'));
    }
  });

  test('抖音退出后迟到的访客字段不会恢复旧账号或替换当前请求头', () async {
    final delayed = Completer<ResponseBody>();
    final offline = _Offline([delayed.future]);
    final site = DouyinSite(loginAdapter: offline)..setSiteAttrs(jsonEncode({'cookie': 'sessionid=offline'}));
    final request = site.getRequestHeaders();
    await offline.waiting.future;
    site.clearAccount();
    delayed.complete(ResponseBody.fromString('', 200, headers: {
      'set-cookie': ['ttwid=old; Secure']
    }));
    await expectLater(request, throwsA(isA<Error>()));
    expect(site.headers.containsKey('cookie'), isFalse);
  });
  test('抖音按长房间号解析当前场次，仅主页请求带当前登录', () async {
    const longId = '1234567890123456789';
    final offline = _Offline([
      _reply({
        'status_code': 0,
        'data': {
          'room': {
            'id_str': longId,
            'owner': {'web_rid': '42'}
          }
        }
      }),
      _reply({
        'status_code': 0,
        'data': {
          'data': [
            {'status': 2, 'id_str': '7', 'stream_url': _sdk()}
          ]
        }
      }),
    ]);
    final site = DouyinSite(loginAdapter: offline)..setSiteAttrs(_douyinUser);
    final detail = await site.getRoomDetail(roomId: longId);
    expect(detail.roomId, '42');
    expect(offline.requests.first.uri.host, 'webcast.amemv.com');
    expect(offline.requests.first.headers.containsKey('cookie'), isFalse);
    expect(offline.requests.last.uri.host, 'live.douyin.com');
    expect(offline.requests.last.headers['cookie'], contains('sessionid=offline'));
  });
}
