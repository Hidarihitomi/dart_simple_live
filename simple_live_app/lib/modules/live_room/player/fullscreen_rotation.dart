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

  @override
  State<FullscreenRotation> createState() => _FullscreenRotationState();
}

class _FullscreenRotationState extends State<FullscreenRotation> {
  // 画中画切换动画可能让两个全屏组件短暂共存。
  static int _active = 0;
  late final bool _android = defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (_android && ++_active == 1) unawaited(_setSensor(true));
  }

  @override
  void dispose() {
    if (_android && --_active == 0) unawaited(_setSensor(false));
    super.dispose();
  }

  Future<void> _setSensor(bool enabled) async {
    try {
      if (enabled) {
        await AutoOrientation.landscapeAutoMode(forceSensor: true);
      } else {
        await AutoOrientation.setScreenOrientationUser();
      }
    } on PlatformException catch (error) {
      // 窗口已销毁时不再请求方向，避免迟到的请求影响下一页。
      debugPrint('全屏方向切换未完成 ${error.code}');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
