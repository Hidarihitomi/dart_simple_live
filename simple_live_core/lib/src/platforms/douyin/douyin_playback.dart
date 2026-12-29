import 'dart:convert';

import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/model/live_play_quality.dart';

/// 仅使用房间响应明确给出的档位和线路。旧版直链按平台档位键匹配。
class DouyinPlayback {
  static const _tiers = {
    'origin': ('ORIGIN', '原画', 5),
    'uhd': ('FULL_HD1', '蓝光', 4),
    'hd': ('HD1', '超清', 3),
    'sd': ('SD2', '高清', 2),
    'ld': ('SD1', '标清', 1),
  };

  static bool _flag(Object? value) => value != null && value != false && value != 0 && value != '0';

  static bool _restricted(Object? source) {
    if (source is! Map) return false;
    final paid = source['paid_live_data'];
    if (source['verify_center_decision_conf'] != null || (paid is Map && _flag(paid['paid_type']))) return true;
    return const [
      'mosaic_status', 'is_paid', 'login_required', 'is_secret', 'need_sign', 'drm',
      'is_drm', 'drm_type', 'encrypted', 'is_encrypted', 'enableEncryption', 'disable',
    ].any((key) => _flag(source[key]));
  }

  static void check(Object? source) {
    if (_restricted(source)) throw CoreError('当前抖音直播间需要平台验证或授权');
  }

  static Map _map(Object? source) => source is Map ? source : const {};
  static Map _pull(Map root) => _map(_map(root['live_core_sdk_data'])['pull_data']);

  static Map stream(Map room, Map info) {
    check(info);
    check(room);
    final options = [_map(room['stream_url']), _map(info['web_stream_url'])];
    for (final source in options) {
      check(source);
      check(source['live_core_sdk_data']);
      final pull = _pull(source);
      check(pull);
      check(pull['options']);
      if (pull['stream_data'] != null) return source;
    }
    return options.firstWhere((item) => item['flv_pull_url'] is Map || item['hls_pull_url_map'] is Map,
        orElse: () => const {});
  }

  static String? _address(Object? raw, {required bool hls}) {
    if (raw is! String || raw.length > 8192 || raw.contains(RegExp(r'[\s\x00-\x1f\x7f\\]'))) return null;
    final url = raw.startsWith('http://') ? raw.replaceFirst('http://', 'https://') : raw;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.port != 443 || uri.userInfo.isNotEmpty || uri.hasFragment ||
        !(uri.host.endsWith('.douyincdn.com') || uri.host.endsWith('.douyinliving.com')) ||
        !uri.path.toLowerCase().endsWith(hls ? '.m3u8' : '.flv')) {
      return null;
    }
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final key in ['expire', 'expires', 'expire_time', 'deadline', 'wsTime', 'txTime']) {
      for (final value in uri.queryParametersAll[key] ?? const <String>[]) {
        final timestamp = int.tryParse(value, radix: key.endsWith('Time') ? 16 : 10);
        if (timestamp == null || timestamp <= 0) return null;
        // 抖音同时下发 wsTime 和 keeptime 时，前者接近当前时间，后者是十六进制的有效秒数。
        var expiry = timestamp;
        if (key == 'wsTime' && uri.queryParameters.containsKey('keeptime')) {
          final lifetime = int.tryParse(uri.queryParameters['keeptime']!, radix: 16);
          if (lifetime == null || lifetime <= 0) return null;
          expiry += lifetime;
        }
        if (expiry <= now) return null;
      }
    }
    return url;
  }

  static List<LivePlayQuality> qualities(Map root, {required bool hlsFirst}) {
    check(root);
    check(root['live_core_sdk_data']);
    final pull = _pull(root);
    check(pull);
    final options = _map(pull['options']);
    check(options);
    final raw = pull['stream_data'];
    final direct = raw == null;
    final Map streams;
    if (direct) {
      streams = const {};
      check(root['flv_pull_url']);
      check(root['hls_pull_url_map']);
    } else {
      try {
        final config = _map(raw is String ? jsonDecode(raw) : raw);
        check(config);
        streams = _map(config['data']);
        check(streams);
      } on FormatException {
        throw CoreError('抖音播放信息格式异常');
      }
    }
    final definitions = options['qualities'] ?? (direct ? [for (final id in _tiers.keys) {'sdk_key': id}] : null);
    if (definitions is! List) return [];
    final seen = <String>{};
    final qualities = <LivePlayQuality>[];
    for (final definition in definitions.whereType<Map>()) {
      final id = definition['sdk_key'];
      if (id is! String || id.isEmpty || id == 'ao' || !seen.add(id) || _restricted(definition)) continue;
      final tier = _tiers[id];
      final flv = <String>{};
      final hls = <String>{};
      void add(Object? raw, {required bool isHls}) {
        final url = _address(raw, hls: isHls);
        if (url != null) (isHls ? hls : flv).add(url);
      }

      if (direct) {
        if (tier == null) continue;
        add(_map(root['flv_pull_url'])[tier.$1], isHls: false);
        add(_map(root['hls_pull_url_map'])[tier.$1], isHls: true);
      } else {
        final group = _map(streams[id]);
        if (_restricted(group)) continue;
        for (final source in ['main', 'backup']) {
          final line = _map(group[source]);
          if (_restricted(line)) continue;
          add(line['flv'], isHls: false);
          for (final field in ['hls', 'm3u8', 'hls_url', 'm3u8_url']) {
            add(line[field], isHls: true);
          }
        }
      }
      if (flv.isEmpty && hls.isEmpty) continue;
      final label = definition['name'];
      qualities.add(LivePlayQuality(
        quality: label is String && label.trim().isNotEmpty ? label.trim() : tier?.$2 ?? id,
        sort: int.tryParse(definition['level'].toString()) ?? tier?.$3 ?? 0,
        data: hlsFirst ? [...hls, ...flv] : [...flv, ...hls],
      ));
    }
    qualities.sort((a, b) => b.sort.compareTo(a.sort));
    return qualities;
  }
}
