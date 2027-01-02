import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

/// Android 只托管一个正在播放的直播间。服务不持有第二个播放器。
class AndroidPlayback {
  AndroidPlayback(this.player, this.onPause);

  final Player player;
  final Future<void> Function() onPause;
  static const _channel = MethodChannel('slive/playback');
  static AndroidPlayback? _owner;
  Timer? _stopTimer;
  bool _requested = false;
  bool _closed = false;
  int _revision = 0;

  void attach() {
    _owner?.dispose();
    _owner = this;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'pause') throw MissingPluginException();
      if (!_closed && _requested) {
        await onPause();
      }
      return null;
    });
  }

  // Only manage the media service. Background/foreground transitions must not
  // disable or restore video tracks; the player's selection remains untouched.
  void update({required bool background, required bool allow}) {
    if (_closed) return;
    final state = player.state;
    if (!allow) {
      _service(false);
    } else if (state.playing && !state.completed && _hasAudio(state)) {
      _stopTimer?.cancel();
      _stopTimer = null;
      // Android 12+ 不允许等到 Activity 已停止后再拉起服务。
      if (!background) _service(true);
    } else if (_requested) {
      // 切换直播线路时 media_kit 也会短暂发出停止事件。
      _stopTimer ??= Timer(const Duration(seconds: 3), () => _service(false));
    }
  }

  bool _hasAudio(PlayerState state) =>
      state.track.audio.id != 'no' && state.tracks.audio.any((t) => t.id != 'auto' && t.id != 'no');

  void _service(bool active) {
    _stopTimer?.cancel();
    _stopTimer = null;
    if (_requested == active || _owner != this) return;
    _requested = active;
    unawaited(_send(active, ++_revision));
  }

  Future<void> _send(bool active, int revision) async {
    var accepted = false;
    try {
      accepted = await _channel.invokeMethod<bool>('setActive', active) == true;
    } on Exception catch (error) {
      debugPrint('媒体播放服务不可用：$error');
    }
    if (active && !accepted && revision == _revision) _requested = false;
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _service(false);
    if (_owner == this) {
      _channel.setMethodCallHandler(null);
      _owner = null;
    }
  }
}
