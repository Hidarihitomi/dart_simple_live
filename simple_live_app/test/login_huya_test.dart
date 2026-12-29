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

ResponseBody _reply(Map<String, dynamic> json, {int http = 200, List<String> cookies = const []}) =>
    ResponseBody.fromString(jsonEncode(json), http, headers: {'set-cookie': cookies});

ResponseBody _begin({String key = 'offline', bool binding = true}) => _reply({
      'returnCode': '0',
      'data': {'qrId': key},
    }, cookies: [
      if (binding) 'web_qrlogin_confirm_id=test-binding; Secure',
      'unrelated=unused'
    ]);

ResponseBody _stage(int stage, {bool complete = false}) => _reply({
      'returnCode': 0,
      'data': {'stage': stage},
    }, cookies: [
      'yyuid=42; Secure',
      if (complete) 'udb_biztoken=offline; HttpOnly',
      'udb_n=${base64.encode(utf8.encode('测试用户'))}',
      'unrelated=unused'
    ]);

const _example = 'yyuid=42; udb_biztoken=offline';
final _credential = jsonEncode({'cookie': _example});

void main() {
  test('虎牙清除已失效账号不打断新二维码，主动取消才终止轮询', () async {
    final offline = _Offline([_begin(), _stage(0)]);
    final site = HuyaSite(loginAdapter: offline);
    final qr = await site.getQRCode();
    site.clearAccount();
    expect((await site.getQRPollResult(qrcodeKey: qr.key)).status, QRStatus.unscanned);
    site.cancelQRCode();
    expect((await site.getQRPollResult(qrcodeKey: qr.key)).status, QRStatus.expired);
    expect(offline.requests, hasLength(2));
  });

  test('虎牙仅当手机确认后才能核验登录，二维码绑定和其他字段不进入账号', () async {
    final offline = _Offline([
      _begin(),
      _stage(0),
      _stage(1, complete: true),
      _stage(2, complete: true),
      _reply({'status': 1000})
    ]);
    final site = HuyaSite(loginAdapter: offline);
    addTearDown(site.clearAccount);
    addTearDown(site.cancelQRCode);
    final qr = await site.getQRCode();
    expect(qr.url, 'https://aq.huya.com/r/confirm.html?k=offline&id');
    Future<QRPollResult> poll() => site.getQRPollResult(qrcodeKey: qr.key);
    expect((await poll()).status, QRStatus.unscanned);
    final scanned = await poll();
    expect(scanned.status, QRStatus.scanned);
    expect(scanned.credential, isEmpty);
    final confirmed = await poll();
    expect(confirmed.credential, isNotEmpty);
    expect((await poll()).status, QRStatus.expired);
    final profile = await site.getAccountInfo(credential: confirmed.credential);
    expect(profile.isValid, isTrue);
    expect(profile.name, '测试用户');
    expect(profile.uid, '42');
    expect(profile.credential, isNot(contains('binding')));
    expect(profile.credential, isNot(contains('unrelated')));
    expect(site.accountUid, isNull);
    site.setSiteAttrs(profile.credential);
    expect(site.accountUid, '42');
    site.setSiteAttrs(jsonEncode({'ua': 'retired'}));
    expect(site.accountUid, '42');
    site.clearAccount();
    expect(site.accountUid, isNull);
    expect(offline.requests, hasLength(5));
    for (final req in offline.requests) {
      expect(req.uri.scheme, 'https');
      expect(req.followRedirects, isFalse);
    }
    expect(offline.requests.first.headers.containsKey('Cookie'), isFalse);
    for (final req in offline.requests.skip(1).take(3)) {
      expect(req.uri.host, 'udblgn.huya.com');
      expect(req.headers['Cookie'], 'web_qrlogin_confirm_id=test-binding');
      expect(req.data['sdid'], offline.requests.first.data['sdid']);
    }
    expect(offline.requests.last.uri.host, 'fw.huya.com');
    expect(offline.requests.last.headers['Cookie'], isNot(contains('binding')));
  });

  test('虎牙拒绝缺少本次绑定的二维码与无效回执，取消或过期后不再请求', () async {
    final offline = _Offline([
      _begin(binding: false),
      _begin(key: 'bad&key'),
      _begin(),
      _stage(2),
      _begin(),
      _stage(7),
      _begin(),
      _stage(6)
    ]);
    final site = HuyaSite(loginAdapter: offline);
    addTearDown(site.clearAccount);
    addTearDown(site.cancelQRCode);
    await expectLater(site.getQRCode(), throwsA(anything));
    await expectLater(site.getQRCode(), throwsA(anything));
    for (final status in [QRStatus.failed, QRStatus.failed, QRStatus.expired]) {
      final qr = await site.getQRCode();
      final result = await site.getQRPollResult(qrcodeKey: qr.key);
      expect(result.status, status);
      expect(result.credential, isEmpty);
      expect((await site.getQRPollResult(qrcodeKey: qr.key)).status, QRStatus.expired);
    }
    expect(offline.replies, isEmpty);
  });

  test('虎牙已取消的在途扫码不能覆盖新二维码，重复轮询不会发起并行请求', () async {
    final pending = Completer<ResponseBody>();
    final offline = _Offline([_begin(), pending.future, _begin(key: 'next'), _stage(4)]);
    final site = HuyaSite(loginAdapter: offline);
    addTearDown(site.clearAccount);
    addTearDown(site.cancelQRCode);
    final original = await site.getQRCode();
    final stale = site.getQRPollResult(qrcodeKey: original.key);
    await offline.pendingStarted.future;
    expect((await site.getQRPollResult(qrcodeKey: original.key)).credential, isEmpty);
    expect(offline.requests, hasLength(2));
    final next = await site.getQRCode();
    pending.complete(_stage(3, complete: true));
    expect((await stale).credential, isEmpty);
    expect((await site.getQRPollResult(qrcodeKey: original.key)).status, QRStatus.expired);
    expect((await site.getQRPollResult(qrcodeKey: next.key)).status, QRStatus.unscanned);
    site.cancelQRCode();
    expect((await site.getQRPollResult(qrcodeKey: next.key)).status, QRStatus.expired);
    expect(offline.requests, hasLength(4));
  });

  test('虎牙失效与网络、限流和核验异常分开处理，异常不回显敏感内容', () async {
    final offline = _Offline([
      _reply({}, http: 401),
      _reply({'status': 1401}),
      _reply({}, http: 302),
      _reply({}, http: 429),
      _reply({}, http: 503),
      _reply({'status': 403}),
      ResponseBody.fromString('offline-bad-reply', 200)
    ]);
    final site = HuyaSite(loginAdapter: offline);
    expect(HuyaSite.isLoginCookieReady(_example), isTrue);
    for (final text in ['yyuid=42', 'yyuid=0; udb_biztoken=offline', '$_example\n', '$_example; yyuid=43']) {
      expect(HuyaSite.isLoginCookieReady(text), isFalse);
      expect((await site.getAccountInfo(credential: jsonEncode({'cookie': text}))).isValid, isFalse);
    }
    expect(offline.requests, isEmpty);
    Future<AccountInfo> verify() => site.getAccountInfo(credential: _credential);
    expect((await verify()).isValid, isFalse);
    expect((await verify()).isValid, isFalse);
    for (var i = 0; i < 5; i++) {
      await expectLater(verify(), throwsA(predicate<Object>((error) => !error.toString().contains('offline'))));
    }
    expect(offline.replies, isEmpty);
  });
}
