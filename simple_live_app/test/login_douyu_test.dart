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
  final started = Completer<void>();

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancel) async {
    requests.add(options);
    final reply = replies.removeAt(0);
    if (reply is Future<ResponseBody>) started.complete();
    return reply;
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _reply(Map<String, dynamic> data, {int http = 200, List<String> cookies = const [], String? location}) =>
    ResponseBody.fromString(jsonEncode(data), http, headers: {
      'set-cookie': cookies,
      if (location != null) 'location': [location],
    });

const _sample = 'acf_uid=42; acf_auth=offline';
final _web = jsonEncode({'cookie': _sample});
final _previous = jsonEncode({'cookie': 'acf_uid=17; acf_auth=previous', 'dy_did': 'old'});
const _callback = 'https://www.douyu.com/api/passport/login?code=offline';
ResponseBody _begin([String key = 'fixture']) => _reply({
      'error': 0,
      'data': {'code': key, 'url': 'https://m.douyu.com/topic/scan-login-middle-page?scan_code=$key'},
    });
ResponseBody _approved([String url = _callback]) => _reply({
      'error': 0,
      'data': {'url': url},
    }, cookies: [
      'dy_did=fixture; Secure',
      'LTP0=legacy; HttpOnly'
    ]);
ResponseBody _confirmed() => _reply({}, cookies: ['acf_uid=42; Secure', 'acf_auth=offline; HttpOnly', 'other=ignored']);
ResponseBody _profile({int id = 42}) => _reply({
      'error': 0,
      'data': {'uid': id, 'nickname': '示例'},
    });

void main() {
  test('斗鱼网页登录不提前覆盖现有账号，兼容旧版附加字段', () async {
    final offline = _Offline([_profile(), _profile()]);
    final site = DouyuSite(loginAdapter: offline)..setSiteAttrs(_previous);
    final web = await site.getAccountInfo(credential: _web);
    expect(web.isValid, isTrue);
    expect(web.name, '示例');
    expect(web.uid, '42');
    expect(web.credential, _web);
    expect(site.accountUid, '17');
    expect(offline.requests.single.uri.toString(), 'https://www.douyu.com/member/cp/getUserInfo');
    expect(offline.requests.single.headers['Cookie'], _sample);
    final legacy = await site.getAccountInfo(
        credential: jsonEncode({'cookie': '$_sample; unrelated=x', 'dy_did': 'new', 'ltp0': 'old-key'}));
    expect(jsonDecode(legacy.credential), {'cookie': _sample, 'dy_did': 'new', 'LTP0': 'old-key'});
    expect(site.accountUid, '17');
    site.setSiteAttrs(legacy.credential);
    expect(site.accountUid, '42');
    site.clearAccount();
    expect(site.accountUid, isNull);
  });

  test('斗鱼移动站优先只读核验，会员中心缺失时也能回退', () async {
    ResponseBody follow() => _reply({
          'code': '0',
          'data': {'list': []}
        });
    final offline = _Offline([follow(), _reply({}, http: 404), follow()]);
    final site = DouyuSite(loginAdapter: offline);
    const mobile = 'm_uid=42; acf_jwt_token=offline; m_nickname=%E7%A4%BA%E4%BE%8B';
    expect(DouyuSite.isLoginCookieReady(mobile), isTrue);
    final verified = await site.getAccountInfo(credential: jsonEncode({'cookie': mobile}));
    expect(verified.name, '示例');
    expect(verified.isValid, isTrue);
    expect(offline.requests.single.uri.path, '/wgapi/livenc/liveweb/follow/list');
    expect(offline.requests.single.uri.queryParameters, {'page': '1', 'limit': '1'});
    final fallback = await site.getAccountInfo(credential: _web);
    expect(fallback.isValid, isTrue);
    expect(fallback.name, '斗鱼用户 42');
    expect(offline.requests.last.uri, offline.requests.first.uri);
    expect(site.accountUid, isNull);
  });

  test('斗鱼拒绝不完整、冲突或含换行的账号信息，完全不发请求', () async {
    final offline = _Offline([]);
    final site = DouyuSite(loginAdapter: offline);
    for (final cookie in [
      'acf_uid=42',
      'm_uid=0; acf_jwt_token=x',
      '$_sample; m_uid=17',
      '$_sample; acf_uid=17',
      '$_sample\nother=ignored'
    ]) {
      expect(DouyuSite.isLoginCookieReady(cookie), isFalse);
      expect((await site.getAccountInfo(credential: jsonEncode({'cookie': cookie}))).isValid, isFalse);
    }
    expect(offline.requests, isEmpty);
  });

  test('斗鱼官方要求登录及身份不符均返回失效，不覆盖当前账号', () async {
    final offline = _Offline([
      _reply({}, http: 401),
      _reply({}, http: 302, location: '/member/login'),
      _reply({'error': '1001'}),
      _profile(id: 99)
    ]);
    final site = DouyuSite(loginAdapter: offline)..setSiteAttrs(_previous);
    for (var i = 0; i < 4; i++) {
      final info = await site.getAccountInfo(credential: _web);
      expect(info.isValid, isFalse);
      expect(info.credential, isEmpty);
      expect(site.accountUid, '17');
    }
    expect(offline.requests.every((r) => !r.followRedirects), isTrue);
  });

  test('斗鱼临时限流、维护或网络中断不能误判为账号失效，错误不含响应原文', () async {
    final pending = Completer<ResponseBody>();
    final offline = _Offline([
      _reply({}, http: 302, location: 'https://example.org/member/login'),
      _reply({}, http: 403),
      _reply({}, http: 429),
      _reply({}, http: 503),
      _reply({'error': 123, 'message': 'private-response'}),
      pending.future,
    ]);
    final site = DouyuSite(loginAdapter: offline)..setSiteAttrs(_previous);
    final masked = throwsA(predicate((Object error) => !error.toString().contains('private-response')));
    for (var i = 0; i < 5; i++) {
      await expectLater(site.getAccountInfo(credential: _web), masked);
    }
    final request = expectLater(site.getAccountInfo(credential: _web), masked);
    await offline.started.future;
    pending.completeError(StateError('private-response'));
    await request;
    expect(site.accountUid, '17');
    expect(offline.requests, hasLength(6));
  });

  test('斗鱼只有成功状态码时不能证实登录，保留旧账号', () async {
    final offline = _Offline([
      _reply({'error': 0}),
      _reply({'code': 0, 'data': {}}),
    ]);
    final site = DouyuSite(loginAdapter: offline)..setSiteAttrs(_previous);
    await expectLater(site.getAccountInfo(credential: _web), throwsA(isA<Error>()));
    final mobile = jsonEncode({'cookie': 'm_uid=42; acf_jwt_token=offline'});
    await expectLater(site.getAccountInfo(credential: mobile), throwsA(isA<Error>()));
    expect(site.accountUid, '17');
    expect(offline.requests, hasLength(2));
  });

  test('斗鱼清除已失效账号不打断新二维码，主动取消才终止轮询', () async {
    final offline = _Offline([_begin(), _reply({'error': -2})]);
    final site = DouyuSite(loginAdapter: offline);
    final qr = await site.getQRCode();
    site.clearAccount();
    expect((await site.getQRPollResult(qrcodeKey: qr.key)).status, QRStatus.unscanned);
    site.cancelQRCode();
    expect((await site.getQRPollResult(qrcodeKey: qr.key)).status, QRStatus.expired);
    expect(offline.requests, hasLength(2));
  });

  test('斗鱼扫码确认仅可使用一次，确认后还需要账号核验', () async {
    final offline = _Offline([
      _begin(),
      _reply({'error': -2}),
      _reply({'error': 1}),
      _approved(),
      _confirmed(),
      _profile()
    ]);
    final site = DouyuSite(loginAdapter: offline)..setSiteAttrs(_previous);
    final qr = await site.getQRCode();
    Future<QRPollResult> poll() => site.getQRPollResult(qrcodeKey: qr.key);
    expect((await poll()).status, QRStatus.unscanned);
    final waiting = await poll();
    expect(waiting.status, QRStatus.scanned);
    expect(waiting.credential, isEmpty);
    final confirmed = await poll();
    expect(confirmed.status, QRStatus.scanned);
    expect(confirmed.credential, isNot(contains('other')));
    expect((await poll()).status, QRStatus.expired);
    expect(offline.requests.last.uri.toString(), '$_callback&callback=appClient_json_callback');
    expect(offline.requests.every((r) => !r.followRedirects && !r.headers.containsKey('Cookie')), isTrue);
    final info = await site.getAccountInfo(credential: confirmed.credential);
    expect(info.uid, '42');
    expect(info.isValid, isTrue);
    expect(jsonDecode(info.credential)['LTP0'], 'legacy');
    expect(site.accountUid, '17');
  });

  test('斗鱼刷新时废弃未完成的扫码确认，旧请求不能覆盖新二维码', () async {
    final delayed = Completer<ResponseBody>();
    final offline = _Offline([
      _begin(),
      _approved(),
      delayed.future,
      _begin('next'),
      _reply({'error': 1})
    ]);
    final site = DouyuSite(loginAdapter: offline)..setSiteAttrs(_previous);
    final first = await site.getQRCode();
    final old = site.getQRPollResult(qrcodeKey: first.key);
    await offline.started.future;
    final next = await site.getQRCode();
    delayed.complete(_confirmed());
    expect((await old).status, QRStatus.expired);
    expect((await site.getQRPollResult(qrcodeKey: next.key)).status, QRStatus.scanned);
    site.cancelQRCode();
    expect((await site.getQRPollResult(qrcodeKey: next.key)).status, QRStatus.expired);
    expect(site.accountUid, '17');
    expect(offline.requests, hasLength(5));
  });

  test('斗鱼取消正在生成的二维码及轮询时，晚到的响应不能触发确认', () async {
    final generating = Completer<ResponseBody>();
    final offline = _Offline([generating.future]);
    final site = DouyuSite(loginAdapter: offline)..setSiteAttrs(_previous);
    final failed = expectLater(site.getQRCode(), throwsA(isA<Error>()));
    await offline.started.future;
    site.cancelQRCode();
    generating.complete(_begin());
    await failed;
    expect(site.accountUid, '17');
    final poll = Completer<ResponseBody>();
    final adapter = _Offline([_begin(), poll.future]);
    final other = DouyuSite(loginAdapter: adapter)..setSiteAttrs(_previous);
    final qr = await other.getQRCode();
    final pending = other.getQRPollResult(qrcodeKey: qr.key);
    await adapter.started.future;
    other.cancelQRCode();
    poll.complete(_approved());
    expect((await pending).status, QRStatus.expired);
    expect(adapter.requests, hasLength(2));
    expect(other.accountUid, '17');
  });

  test('斗鱼只接受官方确认地址，过期扫码不能再确认', () async {
    for (final reply in [
      _approved('https://example.org/api/passport/login?code=fixture'),
      _approved('$_callback&callback=other'),
      _reply({'error': -1})
    ]) {
      final offline = _Offline([_begin(), reply]);
      final site = DouyuSite(loginAdapter: offline);
      final qr = await site.getQRCode();
      final result = await site.getQRPollResult(qrcodeKey: qr.key);
      expect(result.status, anyOf(QRStatus.failed, QRStatus.expired));
      expect(result.credential, isEmpty);
      expect((await site.getQRPollResult(qrcodeKey: qr.key)).status, QRStatus.expired);
      expect(offline.requests, hasLength(2));
    }
  });
}
