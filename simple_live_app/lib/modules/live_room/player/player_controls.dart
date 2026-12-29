import 'dart:io';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_option_list.dart';
import 'package:simple_live_app/modules/live_room/room_actions.dart';
import 'package:simple_live_app/modules/settings/appstyle_settings/appstyle_setting_contorller.dart';
import 'package:simple_live_app/modules/settings/danmu_settings_page.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/desktop_refresh_button.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:window_manager/window_manager.dart';

Widget playerControls(
  VideoState videoState,
  LiveRoomController controller,
) {
  return Obx(() {
    if (controller.fullScreenState.value) {
      return buildFullControls(
        videoState,
        controller,
      );
    }
    return buildControls(
      videoState.context.orientation == Orientation.portrait,
      videoState,
      controller,
    );
  });
}

Widget buildDragToMoveArea({required Widget child}) {
  return (!Platform.isAndroid && !Platform.isIOS)
      ? DragToMoveArea(
          child: child,
        )
      : child;
}

Widget buildFullControls(
  VideoState videoState,
  LiveRoomController controller,
) {
  var padding = MediaQuery.of(videoState.context).padding;
  return buildDragToMoveArea(
    child: Stack(
      children: [
        Container(),
        buildDanmuView(videoState, controller),

        Center(
          child: // 中间
              StreamBuilder(
            stream: videoState.widget.controller.player.stream.buffering,
            initialData: videoState.widget.controller.player.state.buffering,
            builder: (_, s) => Visibility(
              visible: s.data ?? false,
              child: const Center(
                child: _BufferingIndicator(),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: PlayerGestureArea(
            controller: controller,
            onLongPress: () {
              if (controller.lockControlsState.value) {
                return;
              }
              showFollowUser(controller);
            },
            child: MouseRegion(
              onHover: (PointerHoverEvent event) {
                controller.onHover(event, videoState.context);
              },
              child: Container(
                width: double.infinity,
                height: double.infinity,
                color: Colors.transparent,
              ),
            ),
          ),
        ),

        _playerBar(controller, top: true, insets: padding, child: _topActions(controller)),
        _playerBar(controller, insets: padding, child: _bottomActions(controller, fullScreen: true)),
        // 右侧锁定
        Obx(
          () => AnimatedPositioned(
            top: 0,
            bottom: 0,
            right: controller.showControlsState.value ? padding.right + 12 : -(64 + padding.right),
            duration: const Duration(milliseconds: 200),
            child: buildLockButton(controller),
          ),
        ),
        // 左侧锁定
        Obx(
          () => AnimatedPositioned(
            top: 0,
            bottom: 0,
            left: controller.showControlsState.value ? padding.left + 12 : -(64 + padding.left),
            duration: const Duration(milliseconds: 200),
            child: buildLockButton(controller),
          ),
        ),
        _gestureTip(controller),
      ],
    ),
  );
}

class PlayerGestureArea extends StatelessWidget {
  const PlayerGestureArea({super.key, required this.controller, required this.child, this.onLongPress});

  final PlayerController controller;
  final Widget child;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        onTap: controller.onTap,
        onDoubleTapDown: controller.onDoubleTap,
        onLongPress: onLongPress,
        onVerticalDragStart: (details) => controller.onVerticalDragStart(details, constraints.biggest),
        onVerticalDragUpdate: controller.onVerticalDragUpdate,
        onVerticalDragEnd: controller.onVerticalDragEnd,
        onVerticalDragCancel: controller.cancelVerticalDrag,
        child: child,
      ),
    );
  }
}

class _BufferingIndicator extends StatelessWidget {
  const _BufferingIndicator();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
      child: Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
        ),
      ),
    );
  }
}

Widget _gestureTip(LiveRoomController controller) {
  return Obx(() {
    if (!controller.showGestureTip.value) return const SizedBox.shrink();
    return IgnorePointer(
      child: Center(
        child: DecoratedBox(
          decoration: const ShapeDecoration(color: Colors.black87, shape: StadiumBorder()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text(
              controller.gestureTipText.value,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  });
}

Widget buildLockButton(LiveRoomController controller) {
  final locked = controller.lockControlsState.value;
  return Center(
    child: IconButton(
      tooltip: locked ? '解锁' : '锁定',
      style: IconButton.styleFrom(
        backgroundColor: locked ? Colors.white : Colors.black54,
        foregroundColor: locked ? Colors.black : Colors.white,
        minimumSize: const Size.square(44),
        shape: const CircleBorder(),
      ),
      onPressed: controller.setLockState,
      icon: Icon(locked ? Icons.lock_outline_rounded : Icons.lock_open_outlined, size: 20),
    ),
  );
}

// 视频上的文字和按钮永远用亮色。渐变从播放器边缘过渡，避免浅色画面吞掉图标。
Widget _playerBar(
  LiveRoomController controller, {
  required Widget child,
  bool top = false,
  EdgeInsets insets = EdgeInsets.zero,
}) {
  return Positioned(
    top: top ? 0 : null,
    bottom: top ? null : 0,
    left: 0,
    right: 0,
    child: Obx(() {
      final visible = controller.showControlsState.value &&
          (!controller.fullScreenState.value || !controller.lockControlsState.value);
      return ClipRect(
        child: IgnorePointer(
          ignoring: !visible,
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            offset: visible ? Offset.zero : Offset(0, top ? -1 : 1),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                  end: top ? Alignment.bottomCenter : Alignment.topCenter,
                  colors: const [Colors.black87, Colors.black54, Colors.transparent],
                  stops: const [0, .55, 1],
                ),
              ),
              padding: EdgeInsets.fromLTRB(
                  insets.left + 4, top ? insets.top : 12, insets.right + 4, top ? 12 : insets.bottom),
              child: Material(
                type: MaterialType.transparency,
                child: IconButtonTheme(
                  data: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: Colors.white, iconSize: 23)),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      );
    }),
  );
}

void _leavePlayer(LiveRoomController controller) {
  if (controller.smallWindowState.value) {
    controller.exitSmallWindow();
  } else {
    controller.exitFull();
  }
}

Widget _topActions(LiveRoomController controller) {
  return LayoutBuilder(
    builder: (context, constraints) => Row(
      children: [
        IconButton(
          tooltip: '返回',
          onPressed: () => _leavePlayer(controller),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        Expanded(
          child: Obx(() {
            final detail = controller.detail.value;
            return Text(
              detail == null ? '直播间' : '${detail.title} · ${detail.userName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500, fontSize: 16),
            );
          }),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: (constraints.maxWidth - 100).clamp(0.0, double.infinity).toDouble()),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            child: Row(
              children: [
                IconButton(
                    tooltip: '截图', onPressed: controller.saveScreenshot, icon: const Icon(Icons.camera_alt_outlined)),
                IconButton(
                    tooltip: '醒目留言',
                    onPressed: () => controller.showSuperChatSheet(),
                    icon: const Icon(RemixIcons.discuss_line)),
                IconButton(
                    tooltip: '关注列表',
                    onPressed: () => showFollowUser(controller),
                    icon: const Icon(Remix.play_list_2_line)),
                if (Platform.isAndroid)
                  IconButton(
                      tooltip: '小窗播放',
                      onPressed: controller.enablePIP,
                      icon: const Icon(Icons.picture_in_picture_alt_outlined)),
                IconButton(
                    tooltip: '画面尺寸',
                    onPressed: () => showPlayerSettings(controller),
                    icon: const Icon(Icons.aspect_ratio_rounded)),
                IconButton(
                    tooltip: '更多操作',
                    onPressed: () => RoomActions.show(context, controller),
                    icon: const Icon(Icons.more_horiz)),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _sourceButton(String label, VoidCallback onPressed) {
  return TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 32),
      padding: AppStyle.edgeInsetsH12,
      shape: const StadiumBorder(),
      foregroundColor: Colors.white,
      backgroundColor: Colors.white.withAlpha(38),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
    ),
    onPressed: onPressed,
    child: Text(label, maxLines: 1),
  );
}

// 窄屏和桌面小窗可横向滚动工具，保留固定的全屏/退出按钮。
Widget _bottomActions(LiveRoomController controller, {bool fullScreen = false, bool portrait = false}) {
  final desktop = !Platform.isAndroid && !Platform.isIOS;
  return Obx(() {
    final danmaku = controller.showDanmakuState.value;
    final smallWindow = controller.smallWindowState.value;
    final quality = controller.currentQualityInfo.value;
    final line = controller.currentLineInfo.value;
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        IconButton(
                            tooltip: '刷新', onPressed: controller.refreshRoom, icon: const Icon(Remix.refresh_line)),
                        IconButton(
                          tooltip: danmaku ? '关闭弹幕' : '开启弹幕',
                          onPressed: () => controller.showDanmakuState.value = !controller.showDanmakuState.value,
                          icon: ImageIcon(AssetImage(
                              danmaku ? 'assets/icons/icon_danmaku_close.png' : 'assets/icons/icon_danmaku_open.png')),
                        ),
                        IconButton(
                          tooltip: '弹幕设置',
                          onPressed:
                              fullScreen ? () => showDanmakuSettings(controller) : controller.showDanmuSettingsSheet,
                          icon: const ImageIcon(AssetImage('assets/icons/icon_danmaku_setting.png')),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        if (desktop)
                          Builder(
                              builder: (context) => IconButton(
                                    tooltip: '音量',
                                    onPressed: () => controller.showVolumeSlider(context),
                                    icon: const Icon(Icons.volume_down),
                                  )),
                        if (!portrait) ...[
                          _sourceButton(quality.isEmpty ? '清晰度' : quality,
                              fullScreen ? () => showQualitesInfo(controller) : controller.showQualitySheet),
                          AppStyle.hGap8,
                          _sourceButton(line.isEmpty ? '线路' : line,
                              fullScreen ? () => showLinesInfo(controller) : controller.showPlayUrlsSheet),
                        ],
                        if (!fullScreen && desktop)
                          IconButton(
                              tooltip: '小窗播放',
                              onPressed: controller.enterSmallWindow,
                              icon: const Icon(Icons.picture_in_picture_alt_outlined)),
                        if (fullScreen && smallWindow)
                          IconButton(
                              tooltip: '全屏',
                              onPressed: controller.enterFullScreen,
                              icon: const Icon(Remix.fullscreen_line)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: fullScreen ? (smallWindow ? '退出小窗' : '退出全屏') : '全屏',
          onPressed: fullScreen ? () => _leavePlayer(controller) : controller.enterFullScreen,
          icon: Icon(fullScreen ? Remix.fullscreen_exit_fill : Remix.fullscreen_line),
        ),
      ],
    );
  });
}

Widget buildControls(
  bool isPortrait,
  VideoState videoState,
  LiveRoomController controller,
) {
  return Stack(
    children: [
      Container(),
      buildDanmuView(videoState, controller),
      // 中间
      Center(
        child: StreamBuilder(
          stream: videoState.widget.controller.player.stream.buffering,
          initialData: videoState.widget.controller.player.state.buffering,
          builder: (_, s) => Visibility(
            visible: s.data ?? false,
            child: const Center(
              child: _BufferingIndicator(),
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: PlayerGestureArea(
          controller: controller,
          child: MouseRegion(
            onEnter: controller.onEnter,
            child: Container(
              width: double.infinity,
              height: double.infinity,
              color: Colors.transparent,
            ),
          ),
        ),
      ),
      _playerBar(controller, child: _bottomActions(controller, portrait: isPortrait)),
      _gestureTip(controller),
    ],
  );
}

Widget buildDanmuView(VideoState videoState, LiveRoomController controller) {
  var padding = MediaQuery.of(videoState.context).padding;
  // completed: resizeDanmakuFontSize if clamped is true
  // danmakuFontResize is temp
  var reSize = AppSettingsController.instance.danmakuFontClamped.value
      ? AppSettingsController.instance.danmakuFontResize
      : AppSettingsController.instance.danmuSize.value;
  controller.danmakuView ??= DanmakuScreen(
    createdController: controller.initDanmakuController,
    option: DanmakuOption(
      fontSize: reSize,
      area: AppSettingsController.instance.danmuArea.value,
      duration: AppSettingsController.instance.danmuSpeed.value,
      opacity: AppSettingsController.instance.danmuOpacity.value,
      strokeWidth: AppSettingsController.instance.danmuStrokeWidth.value,
      fontWeight: AppSettingsController.instance.danmuFontWeight.value,
      fontFamily: AppStyleSettingController.instance.curFontName.value,
    ),
  );
  return Positioned.fill(
    top: padding.top,
    bottom: padding.bottom,
    child: Obx(
      () => Offstage(
        offstage: !controller.showDanmakuState.value,
        child: Padding(
          padding: controller.fullScreenState.value
              ? EdgeInsets.only(
                  top: AppSettingsController.instance.danmuTopMargin.value,
                  bottom: AppSettingsController.instance.danmuBottomMargin.value,
                )
              : EdgeInsets.zero,
          child: controller.danmakuView!,
        ),
      ),
    ),
  );
}

void showLinesInfo(LiveRoomController controller) {
  if (controller.usePortraitControls) {
    controller.showPlayUrlsSheet();
    return;
  }
  final version = controller.menuVersion;
  final formats = controller.playUrls.map((url) => url.contains('.flv') ? 'FLV' : 'HLS').toList();
  Utils.showRightDialog(
    title: "线路",
    useSystem: true,
    child: PlayerOptionList(
      useCheckmark: true,
      labels: List.generate(formats.length, (i) => '线路${i + 1}'),
      selected: controller.currentLineIndex,
      format: (i) => formats[i],
      onSelected: (i) {
        Utils.hideRightDialog();
        if (version == controller.menuVersion) controller.changePlayLine(i);
      },
    ),
  );
}

void showQualitesInfo(LiveRoomController controller) {
  if (controller.usePortraitControls) {
    controller.showQualitySheet();
    return;
  }
  final version = controller.menuVersion;
  Utils.showRightDialog(
    title: '清晰度',
    useSystem: true,
    child: PlayerOptionList(
      useCheckmark: true,
      labels: controller.qualities.map((quality) => quality.quality).toList(),
      selected: controller.currentQuality,
      onSelected: (i) {
        Utils.hideRightDialog();
        if (version == controller.menuVersion) controller.getPlayUrl(qualityIndex: i);
      },
    ),
  );
}

void showDanmakuSettings(LiveRoomController controller) {
  if (controller.usePortraitControls) {
    controller.showDanmuSettingsSheet();
    return;
  }
  Utils.showRightDialog(
    title: "弹幕设置",
    width: 400,
    useSystem: true,
    child: ListView(
      padding: AppStyle.edgeInsetsA12,
      children: [
        DanmuSettingsView(
          danmakuController: controller.danmakuController,
          onTapDanmuShield: () async {
            await SmartDialog.dismiss(status: SmartStatus.custom);
            if (!controller.isClosed) controller.showFollowBlockShield();
          },
        ),
      ],
    ),
  );
}

void showPlayerSettings(LiveRoomController controller) {
  if (controller.usePortraitControls) {
    controller.showPlayerSettingsSheet();
    return;
  }
  final settings = AppSettingsController.instance;
  Utils.showRightDialog(
    title: '画面尺寸',
    width: 320,
    useSystem: true,
    child: Obx(() => PlayerOptionList.scale(
          width: settings.aspectWidth.value,
          height: settings.aspectHeight.value,
          selected: settings.scaleMode.value,
          onSelected: (value) {
            settings.setScaleMode(value);
            controller.updateScaleMode();
          },
        )),
  );
}

void showFollowUser(LiveRoomController controller) {
  if (controller.usePortraitControls) {
    controller.showFollowUserSheet();
    return;
  }

  Utils.showRightDialog(
    title: "关注列表",
    width: 400,
    useSystem: true,
    child: Obx(
      () => Stack(
        children: [
          RefreshIndicator(
            onRefresh: FollowService.instance.loadData,
            child: ListView.builder(
              itemCount: FollowService.instance.liveList.length,
              itemBuilder: (_, i) {
                var item = FollowService.instance.liveList[i];
                return Obx(
                  () => FollowUserItem(
                    item: item,
                    playing: controller.rxSite.value.id == item.siteId && controller.rxRoomId.value == item.roomId,
                    onTap: () {
                      Utils.hideRightDialog();
                      controller.resetRoom(
                        Sites.allSites[item.siteId]!,
                        item.roomId,
                      );
                    },
                  ),
                );
              },
            ),
          ),
          if (Platform.isLinux || Platform.isWindows || Platform.isMacOS)
            Positioned(
              right: 12,
              bottom: 12,
              child: Obx(
                () => DesktopRefreshButton(
                  refreshing: FollowService.instance.updating.value,
                  onPressed: FollowService.instance.loadData,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
