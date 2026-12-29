import 'dart:io';

import 'package:floating/floating.dart';
import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/live_room/danmaku/chat_emoticon_span.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/fullscreen_rotation.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';
import 'package:simple_live_app/modules/live_room/room_actions.dart';
import 'package:simple_live_app/modules/settings/auto_exit_settings_page.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/context_menu.dart';
import 'package:simple_live_app/widgets/coui/coui_segmented.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/desktop_refresh_button.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';
import 'package:simple_live_app/widgets/superchat_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

class LiveRoomPage extends GetView<LiveRoomController> {
  const LiveRoomPage({super.key});

  @override
  Widget build(BuildContext context) {
    final page = Obx(
      () {
        if (controller.loadError.value) {
          return _buildLoadError(context);
        }
        if (controller.fullScreenState.value) {
          return FullscreenRotation(
            child: PopScope(
              canPop: false,
              onPopInvokedWithResult: (e, r) {
                controller.exitFull();
              },
              child: Scaffold(
                backgroundColor: Colors.black,
                body: buildMediaPlayer(),
              ),
            ),
          );
        } else {
          return buildPageUI();
        }
      },
    );
    if (!Platform.isAndroid) {
      return page;
    }
    return PiPSwitcher(
      floating: controller.pip,
      childWhenDisabled: page,
      childWhenEnabled: buildMediaPlayer(),
    );
  }

  Widget _buildLoadError(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('直播间', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: AppStyle.edgeInsetsA16,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: CouiSurface(
                radius: 24,
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: colors.primaryContainer,
                      child: Icon(Remix.live_line, size: 28, color: colors.primary),
                    ),
                    const SizedBox(height: 16),
                    Text('直播间加载失败',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                        textAlign: TextAlign.center),
                    AppStyle.vGap8,
                    Text(controller.roomLoadMessage, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
                    AppStyle.vGap8,
                    Text('${controller.site.name} · ${controller.roomId}',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    LayoutBuilder(builder: (context, constraints) {
                      final retry = FilledButton.icon(
                        onPressed: controller.refreshRoom,
                        icon: const Icon(Remix.refresh_line, size: 18),
                        label: const Text('刷新'),
                      );
                      final copy = FilledButton.tonalIcon(
                        onPressed: controller.copyErrorDetail,
                        icon: const Icon(Remix.file_copy_line, size: 18),
                        label: const Text('复制信息'),
                      );
                      if (constraints.maxWidth < 144 + MediaQuery.textScalerOf(context).scale(140)) {
                        return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch, children: [retry, AppStyle.vGap8, copy]);
                      }
                      return Row(children: [Expanded(child: copy), AppStyle.hGap12, Expanded(child: retry)]);
                    }),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildPageUI() {
    return OrientationBuilder(
      builder: (context, orientation) {
        final landscape = orientation == Orientation.landscape;
        return Scaffold(
          appBar: AppBar(
            title: Obx(
              () => Text(controller.detail.value?.title ?? '直播间', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            actions: buildAppbarActions(context),
          ),
          body: SafeArea(
            top: false,
            bottom: false,
            child: Column(
              children: [
                Expanded(
                  child: LiveRoomLayout(
                    landscape: landscape,
                    player: buildMediaPlayer(),
                    profile: buildUserProfile(context),
                    messages: buildMessageArea(),
                  ),
                ),
                buildBottomActions(context, landscape: landscape),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget buildMediaPlayer() {
    var boxFit = BoxFit.contain;
    double? aspectRatio;
    if (AppSettingsController.instance.scaleMode.value == 0) {
      boxFit = BoxFit.contain;
    } else if (AppSettingsController.instance.scaleMode.value == 1) {
      boxFit = BoxFit.fill;
    } else if (AppSettingsController.instance.scaleMode.value == 2) {
      boxFit = BoxFit.cover;
    } else if (AppSettingsController.instance.scaleMode.value == 3) {
      boxFit = BoxFit.contain;
      aspectRatio = 16 / 9;
    } else if (AppSettingsController.instance.scaleMode.value == 4) {
      boxFit = BoxFit.contain;
      aspectRatio = 4 / 3;
    } else if (AppSettingsController.instance.scaleMode.value == 5) {
      boxFit = BoxFit.contain;
      double aspectByUser = AppSettingsController.instance.aspectByUser.value;
      aspectRatio = aspectByUser;
    }
    return Stack(
      children: [
        Video(
          key: controller.globalPlayerKey,
          controller: controller.videoController,
          pauseUponEnteringBackgroundMode: AppSettingsController.instance.playerAutoPause.value,
          resumeUponEnteringForegroundMode: AppSettingsController.instance.playerAutoPause.value,
          controls: (state) {
            return playerControls(state, controller);
          },
          aspectRatio: aspectRatio,
          fit: boxFit,
          // 自己实现
          wakelock: false,
        ),
        Obx(() {
          if (controller.detail.value == null) return const SizedBox.shrink();
          final message = controller.liveStatus.value ? controller.errorMsg.value : '未开播';
          if (message.isEmpty) return const SizedBox.shrink();
          return IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, color: Colors.white, shadows: [Shadow(blurRadius: 5)]),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget buildUserProfile(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return CouiSurface(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Obx(() {
        final room = controller.detail.value;
        final popularity = DecoratedBox(
          decoration: ShapeDecoration(color: colors.surfaceContainerHigh, shape: const StadiumBorder()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Remix.fire_fill, size: 16, color: Colors.deepOrangeAccent),
                AppStyle.hGap4,
                Text(Utils.onlineToString(controller.online.value), style: theme.textTheme.labelMedium),
              ],
            ),
          ),
        );
        return LayoutBuilder(builder: (context, constraints) {
          // 窄侧栏下将人气移至平台行，给主播名保留整行宽度。
          final compact = constraints.maxWidth < 256;
          return Row(
            children: [
              ClipOval(child: NetImage(room?.userAvatar ?? '', width: 44, height: 44)),
              AppStyle.hGap12,
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      room?.userName ?? '',
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      children: [
                        Image.asset(controller.site.logo, width: 16, height: 16),
                        AppStyle.hGap4,
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                controller.site.name,
                                maxLines: 1,
                                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ),
                          ),
                        ),
                        if (compact) ...[
                          AppStyle.hGap4,
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: FittedBox(fit: BoxFit.scaleDown, child: popularity),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (!compact) ...[
                AppStyle.hGap8,
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: constraints.maxWidth * .46),
                  child: FittedBox(fit: BoxFit.scaleDown, child: popularity),
                ),
              ],
            ],
          );
        });
      }),
    );
  }

  Widget buildBottomActions(BuildContext context, {bool landscape = false}) {
    final colors = Theme.of(context).colorScheme;
    final browser = Platform.isWindows || Platform.isLinux;
    Widget action(IconData icon, String label, VoidCallback onPressed, {bool primary = false}) {
      return FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: primary ? colors.primary : colors.surfaceContainerHigh,
          foregroundColor: primary ? colors.onPrimary : colors.onSurface,
          minimumSize: const Size(0, 44),
          padding: AppStyle.edgeInsetsH8,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          shape: const StadiumBorder(),
        ),
        onPressed: onPressed,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [Icon(icon, size: 18), AppStyle.hGap4, Text(label)],
          ),
        ),
      );
    }

    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Obx(() => controller.followed.value
                      ? action(Remix.heart_fill, '取消关注', controller.removeFollowUser)
                      : action(Remix.heart_line, '关注', controller.followUser, primary: true)),
                ),
                AppStyle.hGap8,
                Expanded(flex: 4, child: action(Remix.refresh_line, '刷新', controller.refreshRoom)),
                AppStyle.hGap8,
                Expanded(flex: 4, child: action(Remix.share_line, '分享', controller.share)),
                if (landscape) ...[
                  AppStyle.hGap8,
                  Expanded(
                    flex: 5,
                    child: browser
                        ? action(Remix.chrome_fill, '浏览器打开', controller.visitWebLive)
                        : action(Remix.file_copy_line, '复制链接', controller.copyUrl),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget buildMessageArea() {
    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          Padding(
            padding: AppStyle.edgeInsetsH12,
            child: CouiSegmented(
              tabs: [
                const FittedBox(fit: BoxFit.scaleDown, child: Text('聊天', maxLines: 1)),
                Obx(() => FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(controller.superChats.isEmpty ? 'SC' : 'SC (${controller.superChats.length})'))),
                const FittedBox(fit: BoxFit.scaleDown, child: Text('关注', maxLines: 1)),
                const FittedBox(fit: BoxFit.scaleDown, child: Text('设置', maxLines: 1)),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                Obx(
                  () => Stack(
                    children: [
                      ListView.separated(
                        controller: controller.scrollController,
                        separatorBuilder: (_, i) => Obx(
                          () => SizedBox(
                            // *2与原来的EdgeInsets.symmetric(vertical: )做兼容
                            height: AppSettingsController.instance.chatTextGap.value * 2,
                          ),
                        ),
                        padding: AppStyle.edgeInsetsA12,
                        itemCount: controller.messages.length,
                        itemBuilder: (context, i) {
                          var item = controller.messages[i];
                          return buildMessageItem(item, context);
                        },
                      ),
                      Visibility(
                        visible: controller.disableAutoScroll.value,
                        child: Positioned(
                          right: 12,
                          bottom: 12,
                          child: FilledButton.icon(
                            onPressed: () {
                              controller.disableAutoScroll.value = false;
                              controller.chatScrollToBottom();
                            },
                            icon: const Icon(Icons.expand_more),
                            label: const Text("最新"),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                buildSuperChats(),
                buildFollowList(),
                buildSettings(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildMessageItem(LiveMessage message, BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final settings = AppSettingsController.instance;
    return Obx(() {
      // 正文与行内表情共用字号，避免调节聊天字号后表情与文字大小脱节。
      final style = TextStyle(fontSize: settings.chatTextSize.value, color: colors.onSurface);
      if (message.userName == 'LiveSysMessage') {
        return SelectableText(message.message, style: style.copyWith(color: colors.onSurfaceVariant));
      }
      final bubble = settings.chatBubbleStyle.value;
      final content = SelectableText.rich(
        TextSpan(
          text: '${message.userName}：',
          style: style.copyWith(color: colors.onSurfaceVariant),
          children: buildChatMessageSpans(
            context,
            message,
            style,
            emoticonsEnabled: settings.danmuEmoticonEnable.value,
          ),
        ),
        contextMenuBuilder: (context, state) => _contextMenuBuilder(context, state, message),
      );
      if (!bubble) return content;
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(5),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(16),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: content,
          ),
        ),
      );
    });
  }

  Widget _contextMenuBuilder(BuildContext context, EditableTextState state, LiveMessage message) {
    final value = state.textEditingValue;
    // 纯表情、空白或列表更新后已越界的选区不能用于复制和屏蔽。
    if (value.selection.end > value.text.length || !shouldShowContextMenu(value.text, value.selection)) {
      return const SizedBox.shrink();
    }
    return customContextMenuBuilder(context, state, {
      if (message.userName.trim().isNotEmpty) '屏蔽用户': (_) => controller.addCurBlockAccount(message.userName),
      '屏蔽关键词': (s) => controller.addCurBlockWord(stripEmoticonPlaceholder(s)),
    });
  }

  Widget buildSuperChats() {
    return KeepAliveWrapper(
      child: Obx(
        () => controller.superChats.isEmpty
            ? Center(
                child: Text('暂无醒目留言',
                    style: Get.textTheme.bodyMedium?.copyWith(color: Get.theme.colorScheme.onSurfaceVariant)))
            : ListView.separated(
                padding: AppStyle.edgeInsetsA12,
                itemCount: controller.superChats.length,
                separatorBuilder: (_, i) => AppStyle.vGap12,
                itemBuilder: (_, i) => SuperChatCard(controller.superChats[i]),
              ),
      ),
    );
  }

  Widget buildSettings() {
    return ListView(
      padding: AppStyle.edgeInsetsA12,
      children: [
        Obx(() => controller.autoExitEnable.value
            ? Padding(
                padding: AppStyle.edgeInsetsB12,
                child:
                    AutoExitCountdown(seconds: controller.countdown.value, minutes: controller.autoExitMinutes.value),
              )
            : const SizedBox.shrink()),
        const SettingsHeading('聊天区', first: true),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Obx(
                () => SettingsNumber(
                  title: "文字大小",
                  value: AppSettingsController.instance.chatTextSize.value.toInt(),
                  min: 8,
                  max: 36,
                  onChanged: (e) {
                    AppSettingsController.instance.setChatTextSize(e.toDouble());
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "上下间隔",
                  value: AppSettingsController.instance.chatTextGap.value.toInt(),
                  min: 0,
                  max: 12,
                  onChanged: (e) {
                    AppSettingsController.instance.setChatTextGap(e.toDouble());
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "气泡样式",
                  value: AppSettingsController.instance.chatBubbleStyle.value,
                  onChanged: (e) {
                    AppSettingsController.instance.setChatBubbleStyle(e);
                  },
                ),
              ),
            ],
          ),
        ),
        const SettingsHeading('更多设置'),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SettingsAction(
                title: "关键词屏蔽",
                onTap: controller.showFollowBlockShield,
              ),
              AppStyle.divider,
              SettingsAction(
                title: "用户屏蔽",
                onTap: () => controller.showFollowBlockShield(blockWords: false),
              ),
              AppStyle.divider,
              SettingsAction(
                title: "弹幕设置",
                onTap: controller.showDanmuSettingsSheet,
              ),
              AppStyle.divider,
              SettingsAction(
                title: "定时关闭",
                onTap: controller.showAutoExitSheet,
              ),
              AppStyle.divider,
              SettingsAction(
                title: "画面尺寸",
                onTap: controller.showPlayerSettingsSheet,
              ),
              AppStyle.divider,
              SettingsAction(
                title: "自定义画面尺寸",
                onTap: controller.showAspectRatioSheet,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget buildFollowList() {
    return Obx(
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
    );
  }

  List<Widget> buildAppbarActions(BuildContext context) {
    return [
      IconButton(
        onPressed: () => showMore(context),
        tooltip: '更多操作',
        icon: const Icon(Icons.more_horiz),
      ),
    ];
  }

  void showMore(BuildContext context) => RoomActions.show(context, controller);
}

/// 手机分屏和桌面小窗可能横向放置，却放不下播放器与侧栏。
/// 用扣除顶栏和底部操作区后的实际尺寸布局，优先保留视频和聊天切换。
class LiveRoomLayout extends StatefulWidget {
  const LiveRoomLayout({
    super.key,
    required this.landscape,
    required this.player,
    required this.profile,
    required this.messages,
  });

  final bool landscape;
  final Widget player;
  final Widget profile;
  final Widget messages;

  @override
  State<LiveRoomLayout> createState() => _LiveRoomLayoutState();
}

class _LiveRoomLayoutState extends State<LiveRoomLayout> {
  // 横竖屏切换时聊天区会在 Row 和 Column 间移动，保留当前分段、滚动位置和选区。
  final _messagesKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final height = constraints.maxHeight;
      final sideBySide = widget.landscape && width >= 520;
      // 分段条需要 40，叠放时播放器操作区至少需要 48。
      final messages = KeyedSubtree(key: _messagesKey, child: widget.messages);
      if (height < (sideBySide ? 40 : 88)) {
        // 分屏或键盘可能暂时挤掉聊天区；保留状态，避免恢复时重建分段控制器。
        return Column(
          children: [
            Expanded(child: SizedBox.expand(child: widget.player)),
            Visibility(visible: false, maintainState: true, child: SizedBox(height: 88, child: messages)),
          ],
        );
      }
      if (sideBySide) {
        return Row(
          children: [
            Expanded(child: widget.player),
            SizedBox(
              width: (width * .4).clamp(252.0, 360.0).toDouble(),
              child: Column(
                children: [
                  if (height >= 180) widget.profile,
                  Expanded(child: messages),
                ],
              ),
            ),
          ],
        );
      }
      final videoHeight = (width * 9 / 16).clamp(0.0, height * .55).clamp(0.0, height - 40).toDouble();
      return Column(
        children: [
          SizedBox(width: width, height: videoHeight, child: widget.player),
          if (height - videoHeight >= 180) widget.profile,
          Expanded(child: messages),
        ],
      );
    });
  }
}
