import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/qr_status.dart';
import 'package:simple_live_core/src/model/account_info.dart';
import 'package:simple_live_core/src/model/account_qr_code.dart';
import 'package:simple_live_core/src/platforms/huya/common/huya_request_params.dart';

class _Scan {
  final String session = DateTime.now().millisecondsSinceEpoch.toString();
  final CancelToken cancel = CancelToken();
  String key = '';
  String binding = '';
  Timer? expiry;
  bool polling = false;
  QRStatus status = QRStatus.unscanned;
}

/// A dedicated client keeps login responses out of the general request logger.
class HuyaLogin {
  HuyaLogin(HttpClientAdapter? adapter) {
    if (adapter != null) _http.httpClientAdapter = adapter;
  }

  static const _origin = 'https://udblgn.huya.com';
  static const _home = 'https://www.huya.com/';
  static const _binding = 'web_qrlogin_confirm_id';
  static const _timeout = Duration(seconds: 15);
  final _http = Dio(
    BaseOptions(
      followRedirects: false,
      validateStatus: (_) => true,
      responseType: ResponseType.plain,
      connectTimeout: _timeout,
      receiveTimeout: _timeout,
      sendTimeout: _timeout,
      headers: {'User-Agent': HuyaRequestParams.kUserAgent},
    ),
  );
  _Scan? _current;

  void cancel() {
    final scan = _current;
    _current = null;
    if (scan == null) return;
    scan.expiry?.cancel();
    scan.binding = '';
    scan.cancel.cancel();
  }

  static const _allowed = {
    'yyuid',
    'udb_passdata',
    'udb_biztoken',
    'udb_n',
    'udb_uid',
    'huya_ua',
    'guid',
    '__yamid_tt1',
    '__yamid_new',
    'LBS',
  };
  static final _safeValue = RegExp(
    r'^[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]+$',
  );

  static String? userId(Object? input) => _fields(input)?['yyuid'];

  static String? roomCookie(Object? input) {
    final fields = _fields(input);
    return fields == null ? null : _header(fields);
  }

  static Map<String, String>? _fields(Object? input) {
    if (input is! String || input.length > 16384 || input.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      return null;
    }
    final result = <String, String>{};
    for (final pair in input.split(';')) {
      final split = pair.indexOf('=');
      if (split <= 0) continue;
      final name = pair.substring(0, split).trim();
      if (!_allowed.contains(name)) continue;
      final value = pair.substring(split + 1).trim();
      if (value.isEmpty) continue;
      if (value.length > 2048 || !_safeValue.hasMatch(value)) return null;
      if (result.containsKey(name) && result[name] != value) return null;
      result[name] = value;
    }
    final uid = result['yyuid'] ?? '';
    if (!RegExp(r'^[0-9]{1,20}$').hasMatch(uid) ||
        BigInt.parse(uid) <= BigInt.zero ||
        BigInt.parse(uid).bitLength > 64) {
      return null;
    }
    if (!result.containsKey('udb_passdata') && !result.containsKey('udb_biztoken')) {
      return null;
    }
    return _header(result).length <= 4096 ? result : null;
  }

  static String _header(Map<String, String> fields) =>
      fields.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');

  static Map<String, String> _responseFields(Headers headers) {
    final fields = <String, String>{};
    for (final header in headers['set-cookie'] ?? const <String>[]) {
      final pair = header.split(';').first;
      final split = pair.indexOf('=');
      if (split <= 0) continue;
      final name = pair.substring(0, split).trim();
      if (_allowed.contains(name) || name == _binding) {
        fields[name] = pair.substring(split + 1);
      }
    }
    return fields;
  }

  static Map<String, dynamic> _read(Response<String> reply) {
    if (reply.statusCode == 429) {
      throw CoreError('虎牙请求过于频繁，请稍后重试', statusCode: 429);
    }
    if (reply.statusCode != 200) throw CoreError('暂时无法连接虎牙，请稍后重试');
    try {
      final doc = jsonDecode(reply.data ?? '');
      if (doc is Map<String, dynamic>) return doc;
    } on FormatException {
      // The raw response may contain personal information.
    }
    throw CoreError('无法识别虎牙返回的登录信息');
  }

  Future<(Map<String, dynamic>, Headers)> _request(
    _Scan scan, {
    required bool poll,
  }) async {
    final operation = poll ? 'tryQrLogin' : 'getQrId';
    try {
      final reply = await _http.post<String>(
        '$_origin/qrLgn/$operation',
        cancelToken: scan.cancel,
        options: Options(
          headers: {
            'Origin': _origin,
            'Referer': '$_origin/',
            if (poll) 'Cookie': '$_binding=${scan.binding}',
          },
        ),
        data: {
          'appId': '5002',
          'version': '2.2',
          'context': 'WB---',
          'lcid': '2052',
          'byPass': '3',
          'uri': poll ? '70003' : '70001',
          'sdid': scan.session,
          'requestId': DateTime.now().millisecondsSinceEpoch.toString(),
          'data': poll
              ? {
                  'qrId': scan.key,
                  'remember': '0',
                  'behavior': '',
                  'page': _home,
                }
              : <String, String>{},
        },
      );
      final doc = _read(reply);
      final code = int.tryParse(doc['returnCode'].toString());
      if (code?.abs() == 429) {
        throw CoreError('虎牙请求过于频繁，请稍后重试', statusCode: 429);
      }
      final data = doc['data'];
      if (code != 0 || data is! Map<String, dynamic>) {
        throw CoreError('虎牙扫码登录暂不可用，请重试');
      }
      return (data, reply.headers);
    } on DioException {
      throw CoreError(scan.cancel.isCancelled ? '已取消登录' : '虎牙扫码服务暂不可用，请重试');
    }
  }

  Future<QRCode> begin() async {
    cancel();
    final scan = _current = _Scan();
    try {
      final (data, headers) = await _request(scan, poll: false);
      if (_current != scan) throw CoreError('已取消登录');
      final key = data['qrId'];
      final binding = _responseFields(headers)[_binding] ?? '';
      if (key is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(key) ||
          binding.length > 128 ||
          !_safeValue.hasMatch(binding)) {
        throw CoreError('无效的虎牙登录二维码');
      }
      scan.key = key;
      scan.binding = binding;
      scan.expiry = Timer(const Duration(minutes: 5), cancel);
      return QRCode(
        key: key,
        url: 'https://aq.huya.com/r/confirm.html?k=$key&id',
      );
    } catch (_) {
      if (_current == scan) cancel();
      rethrow;
    }
  }

  Future<QRPollResult> poll(String key) async {
    final scan = _current;
    if (scan == null || key.isEmpty || key != scan.key) {
      return QRPollResult(status: QRStatus.expired);
    }
    if (scan.polling) return QRPollResult(status: scan.status);
    scan.polling = true;
    try {
      final (data, headers) = await _request(scan, poll: true);
      if (_current != scan) return QRPollResult(status: QRStatus.expired);
      final stage = data['stage'];
      if (stage == 0 || stage == 4 || stage == 1) {
        scan.status = stage == 1 ? QRStatus.scanned : QRStatus.unscanned;
        return QRPollResult(status: scan.status);
      }
      cancel();
      if (stage == 5 || stage == 6) {
        return QRPollResult(status: QRStatus.expired);
      }
      if (stage == 7) {
        return QRPollResult(status: QRStatus.failed, message: '已取消登录');
      }
      if (stage == 2 || stage == 3) {
        // Only the phone-confirmed response is eligible for account verification.
        final fields = _fields(_header(_responseFields(headers)));
        if (fields != null) {
          return QRPollResult(
            status: QRStatus.scanned,
            credential: jsonEncode({'cookie': _header(fields)}),
          );
        }
      }
      return QRPollResult(status: QRStatus.failed, message: '虎牙账号未确认，请重新扫码');
    } on CoreError {
      if (_current != scan) return QRPollResult(status: QRStatus.expired);
      rethrow;
    } finally {
      scan.polling = false;
    }
  }

  static String _displayName(Map<String, String> fields) {
    var name = fields['udb_n'] ?? '';
    try {
      name = Uri.decodeComponent(name);
      name = utf8.decode(base64.decode(name));
    } on FormatException {
      // The display name can also be plain percent-encoded UTF-8.
    } on ArgumentError {
      name = '';
    }
    name = name.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
    return name.isEmpty ? '虎牙用户 ${fields['yyuid']}' : String.fromCharCodes(name.runes.take(64));
  }

  Future<AccountInfo> verify(String credential) async {
    Object? source;
    try {
      source = jsonDecode(credential);
    } on FormatException {
      return AccountInfo();
    }
    final fields = _fields(source is Map ? source['cookie'] : null);
    if (fields == null) return AccountInfo();
    final cookie = _header(fields);
    try {
      final reply = await _http.get<String>(
        'https://fw.huya.com/dispatch',
        options: Options(headers: {'Referer': _home, 'Cookie': cookie}),
        queryParameters: {
          'do': 'subscribeList',
          'from': 'huya.web',
          'uid': fields['yyuid'],
        },
      );
      if (reply.statusCode == 401) return AccountInfo();
      final status = _read(reply)['status'];
      if (status == 401 || status == 1401) return AccountInfo();
      if (status == 429) throw CoreError('虎牙请求过于频繁，请稍后重试', statusCode: 429);
      if (status != 0 && status != 200 && status != 1000) {
        throw CoreError('暂时无法核验虎牙账号');
      }
      return AccountInfo(
        isValid: true,
        uid: fields['yyuid'],
        name: _displayName(fields),
        credential: jsonEncode({'cookie': cookie}),
      );
    } on DioException {
      throw CoreError('暂时无法核验虎牙账号，请稍后重试');
    }
  }
}
