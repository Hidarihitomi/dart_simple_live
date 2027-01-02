import 'dart:async';
import 'dart:io';
import 'package:auto_orientation_v2/auto_orientation_v2.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:floating/floating.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:flutter_image_gallery_saver/flutter_image_gallery_saver.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:path_provider/path_provider.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/services/window_service.dart';
import 'package:volume_controller/volume_controller.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/custom_throttle.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/danmaku/danmaku_emoticon.dart';
import 'package:simple_live_app/modules/live_room/player/playback_recovery.dart';
import 'package:simple_live_app/modules/live_room/player/player_info_panel.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

mixin PlayerMixin {
  GlobalKey<VideoState> globalPlayerKey = GlobalKey<VideoState>();
  GlobalKey globalDanmuKey = GlobalKey();

  /// 播放器实例
  late final player = Player(
    configuration: PlayerConfiguration(
      title: "Slive Player",
      logLevel: AppSettingsController.instance.logEnable.value ? MPVLogLevel.debug : MPVLogLevel.error,
    ),
  );

  /// 初始化播放器并设置 ao 参数
  Future<void> initializePlayer() async {
    var pp = player.platform as NativePlayer;
    // 设置音频输出驱动
    if (AppSettingsController.instance.customPlayerOutput.value) {
      await pp.setProperty(
        'ao',
        AppSettingsController.instance.audioOutputDriver.value,
      );
    } else if (Platform.isLinux) {
      await pp.setProperty('ao', 'alsa');
    }
    // media_kit 仓库更新导致的问题，临时解决办法
    if (Platform.isAndroid) {
      // 通过错误参数强制media_kit不seek, 解决了加载-pause-seek 在直播流上的开屏问题
      await pp.setProperty('force-seekable', 'yes');
    }
    // 低内存管理
    //
    // 根据：https://mpv.io/manual/stable/#cache
    // --cache=<yes|no|auto>// --cache-secs=<seconds>
    // --demuxer-seekable-cache=<yes|no|auto>
    // --demuxer-max-back-bytes=<bytesize>
    // --demuxer-donate-buffer==<yes|no>
    //
    // 内存换空间, 同时通过调整参数禁用mpv回放缓存（直播暂时不需要）
    // hls流/令牌流/.. 根据mdk-sdk作者回复, rtsp 在 ffmpeg存在内存泄露, 这意味着我们只能等待修复
    // temporary fix of android platform
    if (!Platform.isAndroid) {
      await pp.setProperty("cache", "no");
      await pp.setProperty("cache-secs", "0");
      await pp.setProperty('demuxer-seekable-cache', 'no');
      await pp.setProperty('demuxer-donate-buffer', 'no');
      await pp.setProperty("demuxer-max-back-bytes", "0");
    }
    // 在所有平台上正确启用双重缓存,覆写mpv设置
    if (AppSettingsController.instance.videoDoubleBuffering.value) {
      final directory = await getTemporaryDirectory();
      await pp.setProperty("cache", "yes");
      await pp.setProperty("cache-secs", "3");
      await pp.setProperty('demuxer-seekable-cache', 'yes');
      await pp.setProperty('demuxer-donate-buffer', 'yes');
      await pp.setProperty("demuxer-cache-dir", directory.path);
    }
    // bili/douyin流存在时间戳跳变问题
    // 真机建议-空间换内存-暂时不需要
    //  windows:
    //  icc-cache-dir = "~~/cache/icc";
    //  gpu-shader-cache-dir = "~~/cache/shader"
    //  watch-later-dir = "~~/cache/watch_later"
    // NVIDIA RTX VSR 支持 (Windows 平台)
    if (Platform.isWindows && AppSettingsController.instance.enableRtxVsr.value) {
      await pp.setProperty('hwdec', 'd3d11va');
      await pp.setProperty('vf', 'd3d11vpp=scale=2:scaling-mode=nvidia');
    }
  }

  /// 视频控制器
  late final videoController = VideoController(
    player,
    configuration: AppSettingsController.instance.customPlayerOutput.value
        ? VideoControllerConfiguration(
            vo: AppSettingsController.instance.videoOutputDriver.value,
            hwdec: AppSettingsController.instance.videoHardwareDecoder.value,
          )
        : AppSettingsController.instance.playerCompatMode.value
            ? const VideoControllerConfiguration(
                vo: 'mediacodec_embed',
                hwdec: 'mediacodec',
              )
            : VideoControllerConfiguration(
                enableHardwareAcceleration: AppSettingsController.instance.hardwareDecode.value,
                androidAttachSurfaceAfterVideoParameters: false,
              ),
  );
}
mixin PlayerStateMixin on PlayerMixin {
  ///音量控制条计时器
  Timer? hidevolumeTimer;

  /// 是否进入桌面端小窗
  RxBool smallWindowState = false.obs;

  /// 是否显示弹幕
  RxBool showDanmakuState = false.obs;

  /// 是否显示控制器
  RxBool showControlsState = false.obs;

  /// 是否显示设置窗口
  RxBool showSettingState = false.obs;

  /// 是否显示弹幕设置窗口
  RxBool showDanmakuSettingState = false.obs;

  /// 是否处于锁定控制器状态
  RxBool lockControlsState = false.obs;

  /// 是否处于全屏状态
  RxBool fullScreenState = false.obs;

  /// 是否处于窗口最大化状态
  RxBool windowMaxState = false.obs;

  /// 显示手势Tip
  RxBool showGestureTip = false.obs;

  /// 手势Tip文本
  RxString gestureTipText = "".obs;

  /// 显示提示底部Tip
  RxBool showBottomTip = false.obs;

  /// 是否显示OSD统计信息
  RxBool showOSDStats = false.obs;

  /// 提示底部Tip文本
  RxString bottomTipText = "".obs;

  /// 自动隐藏控制器计时器
  Timer? hideControlsTimer;

  /// 自动隐藏提示计时器
  Timer? hideSeekTipTimer;

  /// 是否为竖屏直播间
  var isVertical = false.obs;

  Widget? danmakuView;

  var showQualites = false.obs;
  var showLines = false.obs;

  /// 隐藏控制器
  void hideControls() {
    showControlsState.value = false;
    hideControlsTimer?.cancel();
  }

  void setLockState() {
    lockControlsState.value = !lockControlsState.value;
    if (lockControlsState.value) {
      showControlsState.value = false;
    } else {
      showControlsState.value = true;
    }
  }

  /// 显示控制器
  void showControls() {
    showControlsState.value = true;
    resetHideControlsTimer();
  }

  /// 开始隐藏控制器计时
  /// - 当点击控制器上时功能时需要重新计时
  void resetHideControlsTimer() {
    hideControlsTimer?.cancel();

    hideControlsTimer = Timer(
      const Duration(
        seconds: 5,
      ),
      hideControls,
    );
  }

  void updateScaleMode() {
    final notifier = globalPlayerKey.currentState?.videoViewParametersNotifier;
    if (notifier == null) return;
    final settings = AppSettingsController.instance;
    final mode = settings.scaleMode.value;
    final current = notifier.value;
    // media_kit 的 update/copyWith 会保留旧比例；显式置空才能继续跟随视频源。
    notifier.value = VideoViewParameters(
      width: current.width,
      height: current.height,
      fit: switch (mode) {
        1 => BoxFit.fill,
        2 => BoxFit.cover,
        _ => BoxFit.contain,
      },
      aspectRatio: switch (mode) {
        3 => 16 / 9,
        4 => 4 / 3,
        5 => settings.aspectByUser.value,
        _ => null,
      },
      fill: current.fill,
      alignment: current.alignment,
      filterQuality: current.filterQuality,
      controls: current.controls,
      subtitleViewConfiguration: current.subtitleViewConfiguration,
    );
  }
}
mixin PlayerDanmakuMixin on PlayerStateMixin {
  /// 弹幕控制器
  DanmakuController? danmakuController;

  void initDanmakuController(DanmakuController e) {
    danmakuController = e;
  }

  void updateDanmuOption(DanmakuOption? option) {
    if (option == null) return;
    danmakuController?.updateOption(option);
  }

  void disposeDanmakuController() {
    danmakuController?.clear();
  }

  void addDanmaku(List<DanmakuContentItem> items) {
    if (!showDanmakuState.value) {
      return;
    }
    for (var item in items) {
      danmakuController?.addDanmaku(item);
      _applyDanmakuEmoticon(item);
    }
  }

  /// 表情包弹幕的渲染接管。
  ///
  /// 弹幕库只认纯文本，这里用它公开的 [DanmakuController] 接口做后置替换：
  /// 先让库按占位符文本入轨，等图片取回后再把该条的位图换成「文本 + 表情」的
  /// 行内混排版本，并把该 [DanmakuItem] 的宽高改写成位图尺寸。
  ///
  /// 已知限制：库的滚动轨道是等高网格、排轨只看入轨时的文本宽高，改写尺寸后
  /// 不会重排。行内小表情与占位符文本尺寸接近、看不出来；大表情
  /// （[LiveMessageEmoticon.large]）比占位符文本宽高都大，会与同轨 / 相邻轨的
  /// 弹幕重叠——这是接受了的取舍，真要让位得改 canvas_danmaku 的排轨。
  ///
  /// 取图失败 / 弹幕已过期时直接放弃替换 —— 库渲染的占位符文本就是兜底表现，
  /// 不会出现空白弹幕。
  void _applyDanmakuEmoticon(DanmakuContentItem item) {
    if (!AppSettingsController.instance.danmuEmoticonEnable.value) {
      return;
    }
    final extra = item.extra;
    if (!DanmakuEmoticonRenderer.canRender(extra)) {
      return;
    }
    final controller = danmakuController;
    if (controller == null) {
      return;
    }
    unawaited(DanmakuEmoticonRenderer.apply(
      controller: controller,
      content: item,
      emoticons: extra as List<LiveMessageEmoticon>,
    ));
  }
}
mixin PlayerSystemMixin on PlayerMixin, PlayerStateMixin, PlayerDanmakuMixin {
  final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
  final VolumeController volumeController = VolumeController.instance;
  final pip = Floating();
  final pipActive = false.obs;
  // 从用户请求到实际退出共用一个标记，超时后旧回调不能影响下一次请求。
  Object? _pipSession;
  Timer? _pipEntryTimeout;
  Timer? _pipProbeTimer;
  bool _pipDisposed = false;
  bool _restoreDanmaku = false;

  bool get pipActiveOrPending => _pipSession != null;

  void onPipTransitionChanged() {}

  void _disposePip() {
    _pipDisposed = true;
    _finishPip();
  }

  void _finishPip() {
    if (_pipSession == null) return;
    _pipSession = null;
    _pipEntryTimeout?.cancel();
    _pipEntryTimeout = null;
    _pipProbeTimer?.cancel();
    _pipProbeTimer = null;
    if (pipActive.value) {
      pipActive.value = false;
      if (!_pipDisposed) {
        if (_restoreDanmaku) showDanmakuState.value = true;
        danmakuController?.resume();
      }
    }
    if (!_pipDisposed) onPipTransitionChanged();
  }

  /// 初始化一些系统状态
  void initSystem() async {
    if (Platform.isAndroid || Platform.isIOS) {
      volumeController.showSystemUI = false;
    }

    // 屏幕常亮
    //WakelockPlus.enable();

    // 开始隐藏计时
    resetHideControlsTimer();
  }

  /// 释放一些系统状态
  Future resetSystem() async {
    _disposePip();
    await SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
      overlays: SystemUiOverlay.values,
    );

    if (Platform.isIOS) await setPortraitOrientation();
    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      // 亮度重置,桌面平台可能会报错,暂时不处理桌面平台的亮度
      try {
        await ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
      } catch (e) {
        Log.logPrint(e);
      }
    }

    await WakelockPlus.disable();
  }

  bool _autoFullscreenConsumed = false;

  void resetRoomFullscreen() => _autoFullscreenConsumed = fullScreenState.value;

  // 只阻止恢复视频轨时重新触发自动全屏，不改变用户选择的布局或锁控状态。
  void suppressAutoFullscreenOnResume() {
    if (defaultTargetPlatform == TargetPlatform.android) _autoFullscreenConsumed = true;
  }

  /// 进入全屏
  void enterFullScreen() async {
    _autoFullscreenConsumed = true;
    fullScreenState.value = true;
    // Android 的方向和系统栏由可见的 FullscreenRotation 统一管理。
    if (Platform.isAndroid) return;
    if (Platform.isIOS) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      if (!isVertical.value) setLandscapeOrientation();
    } else {
      // todo: animation isn't smooth...
      // fix: pip->full->normal bug
      // 不再考虑从什么状态切换，逻辑混乱，而是确定窗口状态直接设置属性
      // 记忆进入全屏前的状态
      windowMaxState.value = await windowManager.isMaximized();
      // 读取窗口大小
      smallWindowState.value = false; // no pip
      WindowService.instance.isPIP = smallWindowState.value;
      await windowManager.setFullScreen(true); // in full
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden); // no title
      await WindowService.instance.danmakuFontClamped();
      await windowManager.setAlwaysOnTop(false);
    }
    //danmakuController?.clear();
  }

  /// 退出全屏
  void exitFull() async {
    // todo: 还应该关闭所有的dialog
    SmartDialog.dismiss();
    if (Platform.isIOS) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge, overlays: SystemUiOverlay.values);
      setPortraitOrientation();
    } else if (!Platform.isAndroid) {
      // 退回原来的大小
      if (windowMaxState.value) await windowManager.maximize();
      if (_lastWindowSize != null) {
        await windowManager.setSize(_lastWindowSize!);
      }
      if (_lastWindowPosition != null) {
        await windowManager.setPosition(_lastWindowPosition!);
      }
      Log.d('last_window_size:${_lastWindowSize?.width}__${_lastWindowSize?.height}');
      Log.d('last_window_position:${_lastWindowPosition?.dx}__${_lastWindowPosition?.dy}');
      windowManager.setFullScreen(false);
      windowManager.setTitleBarStyle(TitleBarStyle.normal);
      await WindowService.instance.danmakuFontClamped();
    }
    lockControlsState.value = false;
    fullScreenState.value = false;
  }

  Size? _lastWindowSize;
  Offset? _lastWindowPosition;

  ///小窗模式()
  void enterSmallWindow() async {
    if (!(Platform.isAndroid || Platform.isIOS)) {
      fullScreenState.value = true;
      smallWindowState.value = true;
      WindowService.instance.isPIP = smallWindowState.value;
      // 进入小窗会自动恢复默认弹幕大小
      // 读取窗口大小
      _lastWindowSize = await windowManager.getSize();
      _lastWindowPosition = await windowManager.getPosition();
      Log.d('last_window_size:${_lastWindowSize?.width}__${_lastWindowSize?.height}');
      Log.d('last_window_position:${_lastWindowPosition?.dx}__${_lastWindowPosition?.dy}');
      windowManager.setTitleBarStyle(TitleBarStyle.hidden);
      // 获取视频窗口大小
      var width = player.state.width ?? 16;
      var height = player.state.height ?? 9;
      var px = AppSettingsController.instance.windowPipX.value;
      var py = AppSettingsController.instance.windowPipY.value;
      var pWidth = AppSettingsController.instance.windowPipWidth.value;
      var pHeight = AppSettingsController.instance.windowPipHeight.value;
      // 横屏还是竖屏
      if (height < width) {
        windowManager.setSize(Size(pWidth, pHeight));
        windowManager.setPosition(Offset(px, py));
      } else {
        windowManager.setSize(Size(pHeight, pWidth));
        windowManager.setPosition(Offset(px, py));
      }

      windowManager.setAlwaysOnTop(true);
    }
  }

  ///退出小窗模式()
  void exitSmallWindow() {
    if (!(Platform.isAndroid || Platform.isIOS)) {
      lockControlsState.value = false;
      fullScreenState.value = false;
      smallWindowState.value = false;
      WindowService.instance.isPIP = smallWindowState.value;
      windowManager.setTitleBarStyle(TitleBarStyle.normal);
      windowManager.setSize(_lastWindowSize!);
      windowManager.setPosition(_lastWindowPosition!);
      windowManager.setAlwaysOnTop(false);
      //windowManager.setAlignment(Alignment.center);
    }
  }

  /// 设置横屏
  Future setLandscapeOrientation() async {
    if (await beforeIOS16()) {
      AutoOrientation.landscapeAutoMode();
    } else {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  }

  /// 设置竖屏
  Future setPortraitOrientation() async {
    if (await beforeIOS16()) {
      AutoOrientation.portraitAutoMode();
    } else {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
  }

  /// 是否是IOS16以下
  Future<bool> beforeIOS16() async {
    if (Platform.isIOS) {
      var info = await deviceInfo.iosInfo;
      var version = info.systemVersion;
      var versionInt = int.tryParse(version.split('.').first) ?? 0;
      return versionInt < 16;
    } else {
      return false;
    }
  }

  Future saveScreenshot() async {
    final imageSaver = ImageGallerySaver();
    try {
      SmartDialog.showLoading(msg: "正在保存截图");
      //检查相册权限,仅iOS需要
      var permission = await Utils.checkPhotoPermission();
      if (!permission) {
        SmartDialog.showToast("没有相册权限");
        SmartDialog.dismiss(status: SmartStatus.loading);
        return;
      }

      var imageData = await player.screenshot();
      if (imageData == null) {
        SmartDialog.showToast("截图失败,数据为空");
        SmartDialog.dismiss(status: SmartStatus.loading);
        return;
      }

      if (Platform.isIOS || Platform.isAndroid) {
        await imageSaver.saveImage(
          imageData,
        );
        SmartDialog.showToast("已保存截图至相册");
      } else {
        //选择保存文件夹
        var path = await FilePicker.saveFile(
          allowedExtensions: ["jpg"],
          type: FileType.image,
          fileName: "${DateTime.now().millisecondsSinceEpoch}.jpg",
          bytes: imageData,
        );
        if (path == null) {
          SmartDialog.showToast("取消保存");
          SmartDialog.dismiss(status: SmartStatus.loading);
          return;
        }
        SmartDialog.showToast("已保存截图至$path");
      }
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast("截图失败");
    } finally {
      SmartDialog.dismiss(status: SmartStatus.loading);
    }
  }

  Future<void> enablePIP() async {
    if (defaultTargetPlatform != TargetPlatform.android || _pipDisposed || pipActiveOrPending) return;
    final session = Object();
    _pipSession = session;
    // 即使平台调用一直未返回，也不能无限期豁免后台暂停。
    _pipEntryTimeout = Timer(const Duration(seconds: 3), _finishPip);
    try {
      final available = await pip.isPipAvailable;
      if (_pipSession != session) return;
      if (!available) {
        _finishPip();
        SmartDialog.showToast('设备不支持小窗播放');
        return;
      }
      final state = player.state;
      final vertical = (state.height ?? 0) > (state.width ?? 0);
      final status = await pip.enable(ImmediatePiP(
        aspectRatio: vertical ? const Rational.vertical() : const Rational.landscape(),
      ));
      if (_pipSession != session) return;
      if (status != PiPStatus.enabled) {
        _finishPip();
        SmartDialog.showToast('未能开启小窗播放');
        return;
      }
    } on Exception catch (error) {
      if (_pipSession != session) return;
      _finishPip();
      Log.logPrint(error);
      SmartDialog.showToast('未能开启小窗播放');
      return;
    }
    // 系统受理并不代表已进入；过渡期保留全屏和后台播放意图。
    onPipTransitionChanged();
    unawaited(_probePip(session));
  }

  Future<void> _probePip(Object session) async {
    if (_pipSession != session) return;
    final PiPStatus status;
    try {
      status = await pip.pipStatus;
    } on Exception catch (error) {
      if (_pipSession != session) return;
      _finishPip();
      Log.logPrint(error);
      return;
    }
    if (_pipSession != session) return;
    if (status == PiPStatus.enabled && !pipActive.value) {
      _pipEntryTimeout?.cancel();
      _pipEntryTimeout = null;
      pipActive.value = true;
      _restoreDanmaku = AppSettingsController.instance.pipHideDanmu.value && showDanmakuState.value;
      if (_restoreDanmaku) showDanmakuState.value = false;
      danmakuController?.clear();
      hideControls();
      onPipTransitionChanged();
    } else if (status != PiPStatus.enabled && pipActive.value) {
      _finishPip();
      return;
    }
    // 上次调用结束后才安排下一次，避免慢通道积压；普通播放不启动任何探测。
    if (_pipSession != session) return;
    final interval = pipActive.value ? const Duration(seconds: 1) : const Duration(milliseconds: 150);
    _pipProbeTimer = Timer(interval, () => _probePip(session));
  }
}
mixin PlayerGestureControlMixin on PlayerStateMixin, PlayerMixin, PlayerSystemMixin {
  /// 单击显示/隐藏控制器
  void onTap() {
    if (showControlsState.value) {
      hideControls();
    } else {
      showControls();
    }
  }

  //桌面端操控
  void onEnter(PointerEnterEvent event) {
    if (!showControlsState.value) {
      showControls();
    }
  }

  void onExit(PointerExitEvent event) {
    if (showControlsState.value) {
      hideControls();
    }
  }

  void onHover(PointerHoverEvent event, BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final targetPosition = screenHeight * 0.25; // 计算屏幕顶部25%的位置
    if (event.position.dy <= targetPosition || event.position.dy >= targetPosition * 3) {
      if (!showControlsState.value) {
        showControls();
      }
    }
  }

  /// 双击全屏/退出全屏
  void onDoubleTap(TapDownDetails details) {
    if (fullScreenState.value && lockControlsState.value) {
      return;
    }
    if (fullScreenState.value) {
      exitFull();
    } else {
      enterFullScreen();
    }
  }

  bool verticalDragging = false;
  bool leftVerticalDrag = false;
  var _currentVolume = 0.0;
  var _currentBrightness = 1.0;
  var verStartPosition = 0.0;
  double _dragRange = 1;

  DelayedThrottle? throttle;
  final _finishingVolumeGestures = <DelayedThrottle>{};

  /// 竖向手势开始
  void onVerticalDragStart(DragStartDetails details, Size playerSize) async {
    if (lockControlsState.value && fullScreenState.value) return;
    if (AppSettingsController.instance.verticalDragLock.value || playerSize.isEmpty) return;
    // 横屏聊天侧栏和竖屏标题栏都不属于视频的手势区域。
    final position = details.localPosition;
    if (position.dy < playerSize.height * .25 || position.dy > playerSize.height * .75) return;
    verStartPosition = position.dy;
    leftVerticalDrag = position.dx < playerSize.width / 2;
    _dragRange = playerSize.height / 2;
    lastVolume = -1;
    final gesture = throttle = DelayedThrottle(200);
    verticalDragging = true;
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final initial =
          leftVerticalDrag ? await ScreenBrightnessPlatform.instance.application : await volumeController.getVolume();
      if (throttle != gesture) return;
      if (leftVerticalDrag) {
        _currentBrightness = initial;
      } else {
        _currentVolume = initial;
      }
      gestureTipText.value = '${leftVerticalDrag ? "亮度" : "音量"} ${(initial * 100).round()}%';
      showGestureTip.value = true;
    } catch (e) {
      if (throttle == gesture) cancelVerticalDrag();
      Log.logPrint(e);
    }
  }

  void onVerticalDragUpdate(DragUpdateDetails e) {
    if (!verticalDragging || !showGestureTip.value) return;
    if ((lockControlsState.value && fullScreenState.value) || AppSettingsController.instance.verticalDragLock.value) {
      cancelVerticalDrag();
      return;
    }
    if (leftVerticalDrag) {
      setGestureBrightness(e.localPosition.dy);
    } else {
      setGestureVolume(e.localPosition.dy);
    }
  }

  int lastVolume = -1;

  double _gestureValue(double initial, double dy) => (initial + (verStartPosition - dy) / _dragRange).clamp(0.0, 1.0);

  void setGestureVolume(double dy) {
    final volume = _convertVolume((_gestureValue(_currentVolume, dy) * 100).round());
    if (volume == lastVolume) return;
    lastVolume = volume;
    gestureTipText.value = '音量 $volume%';
    throttle?.invoke(() => _realSetVolume(volume));
  }

  // 0 to 100, 5 step each
  int _convertVolume(int volume) {
    return (volume / 5).round() * 5;
  }

  Future<void> _realSetVolume(int volume) async {
    try {
      await volumeController.setVolume(volume / 100);
    } catch (error, stack) {
      Log.e('设置音量失败：$error', stack);
    }
  }

  void setGestureBrightness(double dy) {
    final seek = _gestureValue(_currentBrightness, dy);
    ScreenBrightnessPlatform.instance.setApplicationScreenBrightness(seek);
    gestureTipText.value = '亮度 ${(seek * 100).round()}%';
  }

  Future<void> onVerticalDragEnd(DragEndDetails details) async {
    final gesture = throttle;
    _resetVerticalDrag();
    if (gesture == null) return;
    _finishingVolumeGestures.add(gesture);
    try {
      await gesture.flush();
    } catch (e) {
      Log.logPrint(e);
    } finally {
      _finishingVolumeGestures.remove(gesture);
    }
  }

  void cancelVerticalDrag() {
    throttle?.dispose();
    for (final gesture in _finishingVolumeGestures) {
      gesture.dispose();
    }
    _finishingVolumeGestures.clear();
    _resetVerticalDrag();
  }

  void _resetVerticalDrag() {
    throttle = null;
    verticalDragging = false;
    leftVerticalDrag = false;
    showGestureTip.value = false;
  }
}

class PlayerController extends BaseController
    with PlayerMixin, PlayerStateMixin, PlayerDanmakuMixin, PlayerSystemMixin, PlayerGestureControlMixin {
  @override
  void onInit() {
    initSystem();
    initStream();
    //设置音量
    player.setVolume(AppSettingsController.instance.playerVolume.value);
    super.onInit();
  }

  StreamSubscription<String>? _errorSubscription;
  StreamSubscription? _completedSubscription;
  StreamSubscription? _widthSubscription;
  StreamSubscription? _heightSubscription;
  StreamSubscription? _logSubscription;
  StreamSubscription? _playingSubscription;
  StreamSubscription? _escSubscription;

  void initStream() {
    _errorSubscription = player.stream.error.listen((event) {
      Log.d("播放器报告错误");
      // 跳过无音频输出的错误
      // Could not open/initialize audio device -> no sound.
      if (event.contains('no sound.')) {
        return;
      }
      mediaError(event);
    });

    _playingSubscription = player.stream.playing.listen((event) async {
      if (event) {
        await WakelockPlus.enable();
        Log.d("Playing");
      } else {
        await WakelockPlus.disable();
        Log.d("Paused");
      }
    });

    _completedSubscription = player.stream.completed.listen((event) {
      if (event) {
        mediaEnd();
      }
    });
    _logSubscription = player.stream.log.listen((event) {
      // media_kit 只转发 ffmpeg 的 tcp 错误，HTTP 状态可能仅出现在日志流中。
      if (event.prefix == 'ffmpeg' &&
          !event.text.startsWith('tcp:') &&
          PlaybackFailure.classify(event.text) != PlaybackFailure.other) {
        mediaError(event.text);
      }
    });
    _widthSubscription = player.stream.width.listen((width) {
      if (width == null || width <= 0 || isClosed) return;
      final height = player.state.height;
      if (height != null) isVertical.value = height > width;
      onFirstVideoSize();
    });
    _heightSubscription = player.stream.height.listen((event) {
      Log.d('height:$event  W:${(player.state.width)}  H:${(player.state.height)}');
      isVertical.value = (player.state.height ?? 9) > (player.state.width ?? 16);
    });
    _escSubscription = EventBus.instance.listen(EventBus.kEscapePressed, (event) {
      exitFull();
    });
  }

  // 自动全屏只响应新房间首个有效画面，不响应重连、前后台切换或清晰度变化。
  void onFirstVideoSize() {
    if (_autoFullscreenConsumed || isClosed) return;
    _autoFullscreenConsumed = true;
    if (pipActiveOrPending || fullScreenState.value) return;
    if (defaultTargetPlatform == TargetPlatform.android &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    if (AppSettingsController.instance.autoFullScreen.value) enterFullScreen();
  }

  void disposeStream() {
    _errorSubscription?.cancel();
    _completedSubscription?.cancel();
    _widthSubscription?.cancel();
    _heightSubscription?.cancel();
    _logSubscription?.cancel();
    _disposePip();
    _playingSubscription?.cancel();
    _escSubscription?.cancel();
  }

  void mediaEnd() {
    WakelockPlus.disable();
  }

  void mediaError(String error) {
    // 弱网调整：用户自责
    // WakelockPlus.disable();
  }

  Future<void> toggleOSDStats() async {
    showOSDStats.value = !showOSDStats.value;
    if (player.platform is NativePlayer) {
      await (player.platform as NativePlayer).command([
        'script-binding',
        'stats/display-page-1-toggle',
      ]);
    }
  }

  void showDebugInfo() {
    Utils.showBottomSheet(
      title: '播放信息',
      child: Obx(() => PlayerInfoPanel(
            state: player.state,
            osd: showOSDStats.value,
            toggleOsd: toggleOSDStats,
            onCopy: Utils.copyToClipboard,
          )),
    );
  }

  Future<void> _runCleanup(String name, Future<void> Function() cleanup) async {
    try {
      await cleanup();
    } catch (error, stack) {
      Log.e('$name失败：$error', stack);
    }
  }

  @override
  void onClose() {
    Log.w("播放器关闭");
    if (smallWindowState.value) {
      exitSmallWindow();
    }
    cancelVerticalDrag();
    hideControlsTimer?.cancel();
    disposeStream();
    disposeDanmakuController();
    // 系统通道可能延迟或失败，不能阻塞播放器释放和父类清理。
    unawaited(_runCleanup('恢复系统设置', resetSystem));
    // todo: https://github.com/media-kit/media-kit/issues/1443
    // only in debug mode
    unawaited(_runCleanup('释放播放器', () => player.dispose()));
    super.onClose();
  }
}
