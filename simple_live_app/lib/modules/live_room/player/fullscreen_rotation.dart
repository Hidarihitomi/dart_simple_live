import 'dart:async';

import 'package:auto_orientation_v2/auto_orientation_v2.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Android 全屏播放时始终横屏，即使系统锁定方向也可感应左右翻转。
/// 切换到画中画、加载失败页或离开房间时，全屏组件会随之卸载。
class FullscreenRotation extends StatefulWidget {
  const FullscreenRotation({super.key, required this.child});

  final Widget child;

  // Android 从最近任务重建 Activity 时，旧 Dart 实例可能没有机会 dispose。
  static Future<void> restoreUserOrientation() async {
    if (defaultTargetPlatform == TargetPlatform.android && _FullscreenRotationState._active == 0) {
      await _FullscreenRotationState._setSensor(false);
    }
  }

  @override
  State<FullscreenRotation> createState() => _FullscreenRotationState();
}

class _FullscreenRotationState extends State<FullscreenRotation> with WidgetsBindingObserver {
  // 画中画切换动画可能让两个全屏组件短暂共存。
  static int _active = 0;
  late final bool _android = defaultTargetPlatform == TargetPlatform.android;

  bool _held = false;

  void _hold(bool value) {
    if (!_android || value == _held) return;
    _held = value;
    if (value ? ++_active == 1 : --_active == 0) {
      unawaited(_setSensor(value));
      unawaited(_setFullscreenUi(value));
    }
  }

  // 方向和系统栏只跟随当前可见的全屏组件，切到后台并不意味着退出全屏。
  static Future<void> _setFullscreenUi(bool enabled) async {
    try {
      if (enabled) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    } on MissingPluginException {
      debugPrint('系统栏通道尚未绑定');
    } on PlatformException catch (error) {
      debugPrint('全屏系统栏切换未完成 ${error.code}');
    }
  }

  @override
  void initState() {
    super.initState();
    if (!_android) return;
    WidgetsBinding.instance.addObserver(this);
    _hold(WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      // 后台 Flutter 会停止绘帧，不能等待全屏组件 dispose 才解锁方向。
      _hold(false);
    } else if (state == AppLifecycleState.resumed && !_held) {
      // 恢复首帧会移除已退出的全屏组件，避免它抢先重新申请横屏。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _hold(true);
      });
    }
  }

  @override
  void dispose() {
    if (_android) WidgetsBinding.instance.removeObserver(this);
    _hold(false);
    super.dispose();
  }

  static Future<void> _setSensor(bool enabled) async {
    try {
      if (enabled) {
        await AutoOrientation.landscapeAutoMode(forceSensor: true);
      } else {
        await AutoOrientation.setScreenOrientationUser();
      }
    } on MissingPluginException {
      debugPrint('方向插件尚未绑定');
    } on PlatformException catch (error) {
      // 窗口已销毁时不再请求方向，避免迟到的请求影响下一页。
      debugPrint('全屏方向切换未完成 ${error.code}');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
