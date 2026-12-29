import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/qr_status.dart';
import 'package:simple_live_core/src/model/account_info.dart';
import 'package:simple_live_core/src/model/account_qr_code.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_utils.dart';

class DouyuCredential {
  DouyuCredential._(this.fields, this.did, this._ltp0);

  final Map<String, String> fields;
  final String? did;
  final String? _ltp0;
  String get uid => (fields['acf_uid'] ?? fields['m_uid'])!;
  String get cookie => _header(fields);
  String get encoded => jsonEncode({
        'cookie': cookie,
        if (did != null) 'dy_did': did,
        if (_ltp0 != null) 'LTP0': _ltp0,
      });

  static const _allowed = {
    'dy_did',
    'dy_accounts_main',
    'ltp0',
    'm_did',
    'm_uid',
    'm_nickname',
    'm_ct',
    'm_ltkid',
    'm_biz',
    'm_stk',
  };
  static final _value = RegExp(r'^[\x21-\x3a\x3c-\x7e]{1,2048}$');
  static String? _optional(Object? value) => value is String && _value.hasMatch(value) ? value : null;
  static String _header(Map<String, String> fields) =>
      fields.entries.map((pair) => '${pair.key}=${pair.value}').join('; ');

  static DouyuCredential? parse(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic>) {
        return fromCookie(data['cookie'], did: data['dy_did'], ltp0: data['LTP0'] ?? data['ltp0']);
      }
    } on FormatException {
      // 本地账号格式不完整时不发起请求。
    }
    return null;
  }

  static DouyuCredential? fromCookie(Object? raw, {Object? did, Object? ltp0}) {
    if (raw is! String || raw.length > 16384 || raw.contains(RegExp(r'[\x00-\x1f\x7f]'))) return null;
    final fields = <String, String>{};
    for (final pair in raw.split(';')) {
      final index = pair.indexOf('=');
      if (index <= 0) continue;
      final key = pair.substring(0, index).trim();
      if (!_allowed.contains(key) && !RegExp(r'^acf_[A-Za-z0-9_]+$').hasMatch(key)) continue;
      final value = pair.substring(index + 1).trim();
      if (value.isEmpty) continue;
      if (!_value.hasMatch(value) || (fields.containsKey(key) && fields[key] != value)) return null;
      fields[key] = value;
    }
    final classic = fields.containsKey('acf_uid') && fields.containsKey('acf_auth');
    if (!classic && !fields.containsKey('acf_jwt_token')) return null;
    final uid = fields['acf_uid'] ?? fields['m_uid'] ?? '';
    if (!RegExp(r'^[0-9]{1,20}$').hasMatch(uid) ||
        BigInt.parse(uid) <= BigInt.zero ||
        BigInt.parse(uid).bitLength > 64 ||
        (fields.containsKey('m_uid') && fields['m_uid'] != uid) ||
        _header(fields).length > 4096) {
      return null;
    }
    return DouyuCredential._(fields, _optional(did) ?? fields['dy_did'], _optional(ltp0));
  }

  static DouyuCredential? confirmed(Headers poll, Headers confirmation) {
    final fields = <String, String>{};
    for (final headers in [poll, confirmation]) {
      for (final raw in headers['set-cookie'] ?? const <String>[]) {
        final pair = raw.split(';').first;
        final index = pair.indexOf('=');
        if (index <= 0) continue;
        fields[pair.substring(0, index).trim()] = pair.substring(index + 1).trim();
      }
    }
    return fromCookie(_header(fields), ltp0: fields['LTP0'] ?? fields['ltp0']);
  }

  String? decoded(String key) {
    final value = fields[key];
    if (value == null) return null;
    try {
      return Uri.decodeComponent(value);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}

class _Scan {
  final token = CancelToken();
  String? key;
  int expiresAt = 0;
  bool polling = false;
  bool get expired => expiresAt != 0 && DateTime.now().millisecondsSinceEpoch >= expiresAt;
}

/// 核验和扫码均使用独立请求，只有平台服务确认保存后才更新播放站点。
class DouyuLogin {
  DouyuLogin(HttpClientAdapter? adapter) {
    if (adapter != null) _http.httpClientAdapter = adapter;
  }

  static const _home = 'https://www.douyu.com';
  static const _passport = 'https://passport.douyu.com';
  static const _timeout = Duration(seconds: 15);
  final _http = Dio(BaseOptions(
    followRedirects: false,
    validateStatus: (_) => true,
    responseType: ResponseType.plain,
    connectTimeout: _timeout,
    sendTimeout: _timeout,
    receiveTimeout: _timeout,
    headers: {'User-Agent': DouyuUtils.requestHeader()['user-agent']},
  ));
  _Scan? _scan;

  static Map<String, dynamic>? _document(Response<String> response) {
    try {
      final json = jsonDecode(response.data ?? '');
      if (json is Map<String, dynamic>) return json;
    } on FormatException {
      // 登录响应可能包含账号信息，不能把原文带入异常。
    }
    return null;
  }

  Future<AccountInfo> verify(String raw) async {
    final account = DouyuCredential.parse(raw);
    if (account == null) return AccountInfo();
    final fields = account.fields;
    final mobile =
        fields.containsKey('acf_jwt_token') && (fields.containsKey('m_uid') || !fields.containsKey('acf_auth'));
    try {
      return await _verify(account, follow: mobile);
    } on DioException {
      throw CoreError('暂时无法连接斗鱼，请稍后重试');
    }
  }

  Future<AccountInfo> _verify(DouyuCredential account, {required bool follow}) async {
    final response = await _http.get<String>(
      follow ? '$_home/wgapi/livenc/liveweb/follow/list' : '$_home/member/cp/getUserInfo',
      queryParameters: follow ? {'page': 1, 'limit': 1} : null,
      options: Options(headers: {'Referer': '$_home/', 'Cookie': account.cookie}),
    );
    final status = response.statusCode ?? 0;
    if (status == 401) return AccountInfo();
    if (status >= 300 && status < 400) {
      final location = response.headers['location']?.first;
      final uri = location == null ? null : Uri.tryParse(location);
      if (uri != null) {
        final target = response.requestOptions.uri.resolveUri(uri);
        if (target.scheme == 'https' &&
            target.userInfo.isEmpty &&
            target.port == 443 &&
            const {'www.douyu.com', 'passport.douyu.com'}.contains(target.host) &&
            const {'/member/login', '/member/login/'}.contains(target.path)) {
          return AccountInfo();
        }
      }
    }
    final doc = status == 200 ? _document(response) : null;
    // 会员中心接口不可用时才回退，只请求一条记录，不读取或保存关注内容。
    if (!follow && (status == 404 || (status == 200 && doc == null))) {
      return _verify(account, follow: true);
    }
    if (doc == null) throw CoreError('暂时无法核验斗鱼账号', statusCode: status == 200 ? 0 : status);
    final code = int.tryParse((doc['error'] ?? doc['code']).toString());
    if (const {-1, 1001, 401}.contains(code)) return AccountInfo();
    if (code != 0) throw CoreError('暂时无法核验斗鱼账号');
    final data = doc['data'] ?? doc;
    if (data is! Map<String, dynamic>) throw CoreError('无法识别斗鱼账号信息');
    final uid = data['uid'] ?? data['userId'];
    if (uid != null) {
      if (!RegExp(r'^[0-9]{1,20}$').hasMatch(uid.toString())) throw CoreError('无法识别斗鱼账号信息');
      if (uid.toString() != account.uid) return AccountInfo();
    }
    final names = ['nickname', 'uname', 'username', 'nickName'].map((key) => data[key]).whereType<String>();
    // 仅有成功码的空响应不能证明已登录，也不能据此清除之前保存的账号。
    if (uid == null && (follow ? data['list'] is! List : names.every((name) => name.trim().isEmpty))) {
      throw CoreError('斗鱼账号信息不完整');
    }
    final name = [
      ...names,
      for (final key in ['acf_nickname', 'm_nickname', 'acf_username']) account.decoded(key),
      '斗鱼用户 ${account.uid}',
    ].whereType<String>().map((value) => value.trim()).firstWhere((value) => value.isNotEmpty);
    final avatar = account.decoded('acf_avatar');
    return AccountInfo(
      uid: account.uid,
      name: name,
      avatar: avatar != null && avatar.startsWith('https://') ? '${avatar}middle.jpg' : null,
      credential: account.encoded,
      isValid: true,
    );
  }

  void cancel() {
    final current = _scan;
    _scan = null;
    current?.token.cancel();
  }

  Future<Response<String>> _request(_Scan scan, String url,
      {Map<String, String>? form, Map<String, String>? query}) async {
    try {
      final response = await _http.request<String>(
        url,
        cancelToken: scan.token,
        data: form,
        queryParameters: query,
        options: Options(
          method: form == null ? 'GET' : 'POST',
          contentType: form == null ? null : Headers.formUrlEncodedContentType,
          headers: {
            if (form != null) 'Origin': _passport,
            'Referer': DouyuUtils.douyuLoginReferer,
            'X-Requested-With': 'XMLHttpRequest',
          },
        ),
      );
      if (scan.expired && _scan == scan) cancel();
      if (_scan != scan || response.statusCode != 200) throw CoreError('暂时无法确认斗鱼登录');
      return response;
    } on DioException {
      throw CoreError('暂时无法连接斗鱼，请稍后重试');
    }
  }

  Future<QRCode> begin() async {
    cancel();
    final scan = _scan = _Scan();
    try {
      final doc = _document(
          await _request(scan, '$_passport/scan/generateCode', form: {'client_id': '1', 'isMultiAccount': '0'}));
      final data = doc?['data'];
      final key = data is Map ? data['code'] : null;
      if (_scan != scan ||
          doc?['error'].toString() != '0' ||
          key is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(key) ||
          data['url'] != 'https://m.douyu.com/topic/scan-login-middle-page?scan_code=$key') {
        throw CoreError('无法获取斗鱼登录二维码');
      }
      scan.key = key;
      scan.expiresAt = DateTime.now().millisecondsSinceEpoch + 300000;
      return QRCode(key: key, url: data['url'], expireAt: scan.expiresAt ~/ 1000);
    } catch (_) {
      if (_scan == scan) cancel();
      rethrow;
    }
  }

  // 只允许本次扫码对应的官方确认地址，所有扫码请求都禁用重定向和已登录账号的 Cookie。
  String _confirmation(Object? raw) {
    if (raw is String &&
        raw.length <= 4096 &&
        raw.startsWith('$_home/api/passport/login?') &&
        !raw.contains(RegExp(r'[\s\x00-\x1f\x7f\\#]'))) {
      final uri = Uri.tryParse(raw);
      if (uri != null && uri.query.isNotEmpty && !uri.queryParameters.containsKey('callback')) {
        return '$raw&callback=appClient_json_callback';
      }
    }
    throw CoreError('斗鱼登录确认地址无效');
  }

  Future<QRPollResult> poll(String key) async {
    final scan = _scan;
    if (scan == null || scan.key != key) return QRPollResult(status: QRStatus.expired);
    if (scan.expired) {
      cancel();
      return QRPollResult(status: QRStatus.expired);
    }
    if (scan.polling) return QRPollResult(status: QRStatus.unscanned);
    scan.polling = true;
    try {
      final reply = await _request(scan, '$_passport/japi/scan/auth', query: {
        'code': key,
        'time': DateTime.now().millisecondsSinceEpoch.toString(),
      });
      final doc = _document(reply);
      switch (doc?['error'].toString()) {
        case '-2':
          return QRPollResult(status: QRStatus.unscanned);
        case '1':
          return QRPollResult(status: QRStatus.scanned);
        case '-1':
          if (_scan == scan) cancel();
          return QRPollResult(status: QRStatus.expired);
        case '0':
          final data = doc?['data'];
          final callback = await _request(scan, _confirmation(data is Map ? data['url'] : null));
          if (_scan != scan) return QRPollResult(status: QRStatus.expired);
          cancel();
          final account = DouyuCredential.confirmed(reply.headers, callback.headers);
          if (account == null) return QRPollResult(status: QRStatus.failed);
          return QRPollResult(status: QRStatus.scanned, credential: account.encoded);
        default:
          throw CoreError('斗鱼暂时无法确认登录');
      }
    } catch (_) {
      if (_scan != scan) return QRPollResult(status: QRStatus.expired);
      cancel();
      return QRPollResult(status: QRStatus.failed);
    } finally {
      scan.polling = false;
    }
  }
}
