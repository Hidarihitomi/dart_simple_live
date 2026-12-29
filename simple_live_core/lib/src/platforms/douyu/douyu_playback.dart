import 'package:html_unescape/html_unescape.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/model/live_play_quality.dart';

/// 仅保留斗鱼实际返回、允许选择的画质和线路。播放器不需要账号字段。
class DouyuPlayData {
  final int rate;
  final List<String> cdns;
  final String? roomId;
  final int? generation;

  DouyuPlayData(this.rate, this.cdns, {this.roomId, this.generation});
}

bool douyuFlag(Object? value) {
  final text = value?.toString().trim().toLowerCase();
  return text != null && text.isNotEmpty && text != '0' && text != 'false';
}

bool douyuLocked(Map row) => const [
      'is_password',
      'ban_display',
      'need_login',
      'ticket_required',
      'is_paid',
      'drm',
      'drm_type',
      'is_drm',
      'encrypted',
      'is_encrypted',
      'need_sign',
      'diamondFan',
    ].any((key) => douyuFlag(row[key]));

class DouyuPlayback {
  DouyuPlayback(this.body, this.roomId) {
    if (douyuLocked(body)) throw CoreError('当前账号无权播放此内容');
    if (body['room_id'] != null && body['room_id'].toString() != roomId) throw CoreError('斗鱼房间信息不匹配');
    final rows = body['multirates'];
    if (rows != null && (rows is! List || rows.length > 32)) throw CoreError('斗鱼画质信息异常');
    rates = rows == null ? [] : (rows as List).whereType<Map>().toList();
    final actual = _rate(body);
    if (actual == null) throw CoreError('斗鱼未返回实际画质');
    rate = actual;
    for (final row in rates.where(douyuLocked)) {
      final id = _rate(row);
      if (id == null || id == rate) throw CoreError('当前画质不可用');
      _locked.add(id);
    }
  }

  final Map body;
  final String roomId;
  late final List<Map> rates;
  late final int rate;
  final _locked = <int>{};

  static int? _rate(Map row) {
    final value = int.tryParse(row['rate'].toString(), radix: 10);
    return value != null && value >= 0 && value <= 0xffffffff ? value : null;
  }

  List<LivePlayQuality> menu(int generation) {
    final cdns = alternatives;
    LivePlayQuality quality(int id, String name) => LivePlayQuality(
          quality: name,
          data: DouyuPlayData(id, cdns, roomId: roomId, generation: generation),
        );
    final result = <LivePlayQuality>[];
    final seen = {..._locked};
    final start = rates.indexWhere((row) => _rate(row) == rate);
    if (start < 0) result.add(quality(rate, '默认'));
    for (final row in rates.skip(start < 0 ? 0 : start)) {
      final id = _rate(row);
      if (id == null || (id == 0 && rate != 0) || !seen.add(id)) continue;
      final name = row['name'] is String ? (row['name'] as String).trim() : '';
      final valid = name.isNotEmpty && name.length <= 24 && !name.contains(RegExp(r'[/&?=\x00-\x1f]'));
      result.add(quality(id, valid ? name : '清晰度 $id'));
    }
    return result;
  }

  List<String> get alternatives {
    final rows = body['cdnsWithName'];
    if (rows is! List || rows.length > 32) return [];
    final blocked = {body['rtmp_cdn'], for (final row in rows.whereType<Map>().where(douyuLocked)) row['cdn']};
    final names = <String>{};
    for (final item in rows.whereType<Map>()) {
      final name = item['cdn'];
      if (name is String && !blocked.contains(name) && RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(name)) {
        names.add(name);
      }
    }
    return [...names.where((name) => !name.startsWith('scdn')), ...names.where((name) => name.startsWith('scdn'))]
        .take(3)
        .toList();
  }

  String? address(int selected) {
    final base = body['rtmp_url'];
    final path = body['rtmp_live'];
    if (base == null && path == null) throw CoreError('斗鱼未授权播放地址');
    if (rate != selected) return null;
    if (base is! String ||
        path is! String ||
        base.contains(RegExp(r'[?#@]')) ||
        path.startsWith('/') ||
        path.contains('://')) {
      return null;
    }
    // 仅规范协议和 HTML 分隔符，不改动平台返回的有效期及授权参数。
    final raw = '${base.replaceFirst(RegExp(r'/+$'), '')}/${HtmlUnescape().convert(path)}';
    if (raw.contains(RegExp(r'[\s\x00-\x1f\\#]'))) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !const {'https', 'http'}.contains(uri.scheme) ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        !RegExp(r'^(?:[a-z0-9-]+\.)+douyucdn2?\.cn$').hasMatch(uri.host) ||
        !uri.path.toLowerCase().endsWith('.flv')) {
      return null;
    }
    final Map<String, List<String>> query;
    try {
      query = uri.queryParametersAll;
    } on FormatException {
      return null;
    }
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final key in ['deadline', 'expire', 'expires', 'expire_time']) {
      for (final value in query[key] ?? const <String>[]) {
        final expiry = int.tryParse(value);
        if (expiry == null) return null;
        if (key == 'expire' && expiry >= 0 && expiry <= 86400) continue;
        if (expiry <= now) return null;
      }
    }
    return 'https://${raw.substring(raw.indexOf('://') + 3)}';
  }
}
