import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';

enum PlaybackFailure {
  denied('平台拒绝播放，请检查账号权限'),
  limited('请求过于频繁，请稍后再试'),
  expired('播放地址已过期，请刷新直播间'),
  other('播放失败，请刷新或切换线路');

  const PlaybackFailure(this.message);
  final String message;
  bool get restricted => this == denied || this == limited;

  // mpv 的错误文本也可能包含完整地址，只认明确的 HTTP 状态或错误短语。
  static final _status = RegExp(
    r'(?:^|\bhttp(?:/\d(?:\.\d)?)?(?: error)?|\bserver returned|\bstatus(?: code)?)[\s:_-]*(401|403|410|429)\b',
    caseSensitive: false,
  );

  static PlaybackFailure classify(Object error) {
    if (error is PlaybackFailure) return error;
    if (error is String) {
      switch (error.trim().toLowerCase()) {
        case 'unauthorized':
        case 'forbidden':
        case 'access denied':
          return denied;
        case 'too many requests':
          return limited;
        case 'url expired':
          return expired;
      }
    }
    final code = switch (error) {
      CoreError() => error.statusCode,
      DioException() => error.response?.statusCode,
      String() => int.tryParse(_status.firstMatch(error.trim())?.group(1) ?? ''),
      _ => null,
    };
    return switch (code) {
      401 || 403 => denied,
      429 => limited,
      410 => expired,
      _ => other,
    };
  }
}

/// 每次用户操作单独计数。自动换线、重开都沿用本次预算。
class PlaybackRecovery {
  bool blocked = false;
  bool reopened = false;
  int _attempts = 1;
  int _sameLine = 0;
  Duration? _lastPosition;
  Duration _played = Duration.zero;

  // 只累计实际前进的播放时间，暂停、缓冲、时间戳跳变不增加重试次数。
  void recordPosition(Duration position) {
    if (_attempts == 1 || blocked) return;
    final last = _lastPosition;
    _lastPosition = position;
    if (last == null) return;
    final delta = position - last;
    if (delta.isNegative || delta > const Duration(seconds: 5)) {
      _played = Duration.zero;
      return;
    }
    _played += delta;
    if (_played >= const Duration(seconds: 30)) {
      _attempts = 1;
      _sameLine = 0;
      reopened = false;
    }
  }

  void _startAttempt() {
    _attempts++;
    _lastPosition = null;
    _played = Duration.zero;
  }

  bool tryReopen() {
    if (blocked || reopened || _attempts >= 4) return false;
    reopened = true;
    _startAttempt();
    return true;
  }

  // 排队不扣次数：等待期间可能收到更明确的 410，改为刷新地址。
  Duration? retryDelay(int line, int count) {
    if (blocked || line < 0 || line >= count || _attempts >= 4) return null;
    if (_sameLine >= 2 && count == 1) return null;
    return Duration(milliseconds: 450 << (_attempts - 1));
  }

  ({int line, Duration delay})? retry(int line, int count) {
    final delay = retryDelay(line, count);
    if (delay == null) return null;
    final switchLine = _sameLine >= 2;
    _startAttempt();
    _sameLine++;
    return (line: switchLine ? (line + 1) % count : line, delay: delay);
  }

  // 显式传空映射，避免底层播放器复用同地址旧请求头。
  static Map<String, String> mediaHeaders(Map<String, String>? source) {
    const allowed = {'user-agent', 'referer', 'origin', 'accept', 'accept-language', 'accept-encoding', 'client-id'};
    return {
      for (final entry in (source ?? <String, String>{}).entries)
        if (allowed.contains(entry.key.toLowerCase()) && !entry.value.contains(RegExp(r'[\r\n]')))
          entry.key: entry.value,
    };
  }

  // 平台菜单顺序可能改变，线路地址本身也可能已经过期。
  static Object qualityId(LivePlayQuality quality) => switch (quality.data) {
        int qn => qn,
        DouyuPlayData data => data.rate,
        {'bitRate': final int rate} => rate,
        _ => (quality.quality, quality.sort),
      };
}
