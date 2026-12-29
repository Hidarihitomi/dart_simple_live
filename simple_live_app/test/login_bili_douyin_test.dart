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
  final pendingStarted = Completer<void>();

  @override
  Future<ResponseBody> fetch(
      RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final next = replies.removeAt(0);
    if (next is Future<ResponseBody>) pendingStarted.complete();
    return next;
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _reply(Map<String, dynamic> body, {int http = 200, List<String> cookies = const []}) =>
    ResponseBody.fromString(jsonEncode(body), http, headers: {'set-cookie': cookies});

ResponseBody _profile(Map<String, dynamic> body) => _reply({'code': 0, 'data': body});
ResponseBody _douyin(Map<String, dynamic> body) => _reply({'status_code': 0, 'data': body});
const _qrUrl = 'https://passport.bilibili.com/h5-app/passport/login/scan?qrcode_key=offline';
ResponseBody _qr([String url = _qrUrl]) => _profile({'qrcode_key': 'offline', 'url': url});
ResponseBody _poll(int code, {List<String> cookies = const []}) => _reply({
      'code': 0,
      'data': {'code': code}
    }, cookies: cookies);

final _biliAuth = jsonEncode({'cookie': 'SESSDATA=offline', 'ignored': 'extra'});
final _douyinAuth = jsonEncode({'cookie': 'sessionid_ss=offline', 'hlsFirst': true});

void main() {
  test('B 站仅核验，应用保存结果才切换用户，旧登录也可恢复弹幕用户 ID', () async {
    final offline = _Offline([
      _profile({'mid': '42', 'uname': '  用户  ', 'userid': 'other'}),
    ]);
    final site = BiliBiliSite(loginAdapter: offline);
    site.setSiteAttrs(jsonEncode({'cookie': 'DedeUserID=7; SESSDATA=previous'}));
    site.accessId = 'previous';
    final info = await site.getAccountInfo(credential: _biliAuth);
    expect(info.isValid, isTrue);
    expect(info.name, '用户');
    expect(info.uid, '42');
    expect(info.avatar, isNull);
    expect(site.userId, 7);
    expect(site.accessId, 'previous');
    expect(site.cookie, contains('previous'));
    final request = offline.requests.single;
    expect(request.uri.host, 'api.bilibili.com');
    expect(request.uri.scheme, 'https');
    expect(request.followRedirects, isFalse);
    expect(request.headers['Cookie'], 'SESSDATA=offline');
    expect(request.headers, isNot(contains('ignored')));
    site.setSiteAttrs(info.credential);
    expect(site.userId, 42);
    expect(site.accessId, isEmpty);
    expect(site.cookie, 'SESSDATA=offline');
    site.clearAccount();
    expect(site.cookie, isEmpty);
    expect(site.userId, 0);
  });

  test('B 站仅明确过期返回失效，异常响应或用户 ID 不符时上报错误', () async {
    final offline = _Offline([
      _reply({'code': -101}),
      _reply({'code': -102}),
      _reply({'code': -509}),
      _reply({}, http: 503),
      _reply({}, http: 302),
      _profile({'mid': 0, 'uname': '用户'}),
      _profile({'mid': 4}),
      ResponseBody.fromString('not-json', 200),
      _profile({'mid': 3, 'uname': '用户'}),
    ]);
    final site = BiliBiliSite(loginAdapter: offline);
    Future<AccountInfo> verify() => site.getAccountInfo(credential: _biliAuth);
    for (var i = 0; i < 2; i++) {
      expect((await verify()).isValid, isFalse);
    }
    for (var i = 0; i < 6; i++) {
      await expectLater(verify(), throwsA(isA<Error>()));
    }
    final mismatch = jsonEncode({'cookie': 'DedeUserID=4; SESSDATA=offline'});
    await expectLater(site.getAccountInfo(credential: mismatch), throwsA(isA<Error>()));
    expect(site.userId, 0);
    expect(offline.replies, isEmpty);
  });

  test('哔哩哔哩清除已失效账号不打断新二维码，主动取消才终止轮询', () async {
    final offline = _Offline([_qr(), _poll(86101)]);
    final site = BiliBiliSite(loginAdapter: offline);
    final qr = await site.getQRCode();
    site.clearAccount();
    expect((await site.getQRPollResult(qrcodeKey: qr.key)).status, QRStatus.unscanned);
    site.cancelQRCode();
    expect((await site.getQRPollResult(qrcodeKey: qr.key)).status, QRStatus.expired);
    expect(offline.requests, hasLength(2));
  });

  test('B 站扫码仅手机确认后返回有效登录结果，授权缺失或过期即停止', () async {
    final offline = _Offline([
      _qr(),
      _poll(86101),
      _poll(86090, cookies: ['SESSDATA=offline']),
      _poll(0, cookies: ['SESSDATA=offline; Secure', 'irrelevant=discard']),
      _qr(),
      _poll(0, cookies: ['buvid3=offline']),
      _qr(),
      _poll(86038),
      _qr(),
      _poll(999),
    ]);
    final site = BiliBiliSite(loginAdapter: offline);
    final qr = await site.getQRCode();
    Future<QRPollResult> poll() => site.getQRPollResult(qrcodeKey: qr.key);
    expect((await poll()).status, QRStatus.unscanned);
    final scanned = await poll();
    expect(scanned.status, QRStatus.scanned);
    expect(scanned.credential, isEmpty);
    final confirmed = await poll();
    expect(confirmed.status, QRStatus.scanned);
    expect(jsonDecode(confirmed.credential), {'cookie': 'SESSDATA=offline'});
    expect((await poll()).status, QRStatus.expired);
    for (final status in [QRStatus.failed, QRStatus.expired, QRStatus.failed]) {
      await site.getQRCode();
      final result = await poll();
      expect(result.status, status);
      expect(result.credential, isEmpty);
    }
    for (final request in offline.requests) {
      expect(request.uri.host, 'passport.bilibili.com');
      expect(request.uri.scheme, 'https');
      expect(request.followRedirects, isFalse);
    }
    expect(offline.replies, isEmpty);
  });

  test('B 站扫码拒绝跳往其他域名、重复标识和取消后返回的结果', () async {
    final pending = Completer<ResponseBody>();
    final offline = _Offline([
      _qr('https://example.org/?qrcode_key=offline'),
      _qr('$_qrUrl&qrcode_key=another'),
      _qr('https://account.bilibili.com/h5/account-h5/auth/scan-web?qrcode_key=offline'),
      pending.future,
    ]);
    final site = BiliBiliSite(loginAdapter: offline);
    await expectLater(site.getQRCode(), throwsA(isA<Error>()));
    await expectLater(site.getQRCode(), throwsA(isA<Error>()));
    final qr = await site.getQRCode();
    final poll = site.getQRPollResult(qrcodeKey: qr.key);
    await offline.pendingStarted.future;
    site.cancelQRCode();
    pending.complete(_poll(0, cookies: ['SESSDATA=offline']));
    final result = await poll;
    expect(result.status, QRStatus.expired);
    expect(result.credential, isEmpty);
  });

  test('抖音兼容缺失头像、次选用户 ID 和异常昵称，核验后才应用账号', () async {
    final offline = _Offline([
      _douyin({'id_str': '45', 'nickname': ' 用户 '}),
      _douyin({'id_str': '0', 'sec_uid': 'test-id', 'id': 9, 'nickname': 11, 'avatar_thumb': {}}),
      _douyin({
        'id': 123,
        'avatar_thumb': {'url_list': []},
        'avatar_medium': {
          'url_list': [null, '', 'https://example.org/image']
        },
      }),
    ]);
    final site = DouyinSite(loginAdapter: offline);
    Future<AccountInfo> verify() => site.getAccountInfo(credential: _douyinAuth);
    final info = await verify();
    expect(info.isValid, isTrue);
    expect(info.avatar, isNull);
    expect(info.uid, '45');
    expect(info.name, '用户');
    expect(site.headers.containsKey('cookie'), isFalse);
    site.setSiteAttrs(info.credential);
    expect(site.headers['cookie'], 'sessionid_ss=offline');
    expect(site.hlsFirst, isFalse);
    final alternate = await verify();
    expect(alternate.uid, 'test-id');
    expect(alternate.name, '抖音用户 test-id');
    final numeric = await verify();
    expect(numeric.uid, '123');
    expect(numeric.avatar, 'https://example.org/image');
    for (final request in offline.requests) {
      expect(request.uri.host, 'live.douyin.com');
      expect(request.uri.scheme, 'https');
      expect(request.followRedirects, isFalse);
      expect(request.headers['Cookie'], 'sessionid_ss=offline');
      expect(request.headers, isNot(contains('hlsFirst')));
    }
    site.clearAccount();
    expect(site.headers.containsKey('cookie'), isFalse);
  });

  test('抖音明确过期才返回失效，缺少状态码、无有效 ID、限流等异常保留原账号', () async {
    final offline = _Offline([
      _reply({}, http: 401),
      for (final code in [20003, 401, 8])
        _reply({
          'status_code': code,
          'data': {'id': 1}
        }),
      _reply({
        'data': {'id': 1}
      }),
      _douyin({'id_str': '0', 'id': -1}),
      _douyin({'id_str': [], 'sec_uid': ' '}),
      _reply({
        'status_code': 429,
        'data': {'id': 1}
      }),
      _reply({}, http: 429),
      _reply({}, http: 503),
      ResponseBody.fromString('error', 200),
    ]);
    final site = DouyinSite(loginAdapter: offline);
    site.setSiteAttrs(jsonEncode({'cookie': 'sessionid=previous'}));
    Future<AccountInfo> verify() => site.getAccountInfo(credential: _douyinAuth);
    for (var i = 0; i < 4; i++) {
      expect((await verify()).isValid, isFalse);
    }
    for (var i = 0; i < 7; i++) {
      await expectLater(verify(), throwsA(isA<Error>()));
    }
    expect(site.headers['cookie'], 'sessionid=previous');
    expect(offline.replies, isEmpty);
  });

  test('空凭据、格式异常或只有访客信息不发送登录请求', () async {
    final offline = _Offline([]);
    for (final site in [BiliBiliSite(loginAdapter: offline), DouyinSite(loginAdapter: offline)]) {
      for (final invalid in ['', '[]', '{}', '{"cookie":42}', '{"cookie":"ttwid=visitor"}']) {
        expect((await site.getAccountInfo(credential: invalid)).isValid, isFalse);
      }
    }
    expect(offline.requests, isEmpty);
  });
}
