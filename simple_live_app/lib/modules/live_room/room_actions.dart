import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_option_list.dart';
import 'package:simple_live_app/modules/settings/auto_exit_settings_page.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';

class RoomActions extends StatelessWidget {
  const RoomActions(this.room, {super.key});
  final LiveRoomController room;

  static void show(BuildContext context, LiveRoomController room) {
    showCouiBottomSheet<void>(
      context,
      title: '更多操作',
      wrapContent: true,
      heightFactor: .85,
      maxWidth: 720,
      child: RoomActions(room),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final settings = AppSettingsController.instance;
    VoidCallback run(VoidCallback action, {bool close = true}) => () {
          if (ModalRoute.of(context)?.isCurrent != true || room.isClosed) return;
          if (close) Navigator.pop(context);
          action();
        };

    Widget shortcut(IconData icon, String title, VoidCallback action, {bool close = true}) => InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: run(action, close: close),
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircleAvatar(
                    radius: 24,
                    backgroundColor: colors.primaryContainer,
                    foregroundColor: colors.primary,
                    child: Icon(icon, size: 23)),
                const SizedBox(height: 6),
                Text(title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurface, fontSize: 13)),
              ])),
        );
    final shortcuts = [
      shortcut(Icons.refresh_rounded, '刷新', room.refreshRoom, close: false),
      shortcut(Icons.camera_alt_outlined, '截图', room.saveScreenshot, close: false),
      if (theme.platform == TargetPlatform.android)
        shortcut(Icons.picture_in_picture_alt_outlined, '小窗播放', room.enablePIP),
      shortcut(Icons.share_outlined, '分享直播间', room.share),
    ];
    Widget option(IconData icon, String title, VoidCallback action, {String? value}) => SettingsAction(
          leading: Icon(icon, color: colors.onSurfaceVariant, size: 22),
          title: title,
          value: value,
          onTap: run(action),
        );
    Widget group(List<Widget> children) => CouiSurface(
        color: colors.surfaceContainer,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) const Divider(height: .5, indent: 56, endIndent: 16),
            child,
          ],
        ]));
    final playback = group([
      Obx(() =>
          option(Icons.play_circle_outline, '切换清晰度', room.showQualitySheet, value: room.currentQualityInfo.value)),
      Obx(() => option(Icons.switch_video_outlined, '切换线路', room.showPlayUrlsSheet, value: room.currentLineInfo.value)),
      Obx(() {
        final labels = scaleLabels(settings.aspectWidth.value, settings.aspectHeight.value);
        final index = settings.scaleMode.value;
        return option(Icons.aspect_ratio_rounded, '画面尺寸', room.showPlayerSettingsSheet,
            value: index < 0 ? null : labels.elementAtOrNull(index));
      }),
      Obx(() => option(Icons.timer_outlined, '定时关闭', room.showAutoExitSheet,
          value: room.autoExitEnable.value ? countdownLabel(room.countdown.value) : '未开启')),
    ]);
    final tools = group([
      option(Icons.link_rounded, '复制链接', room.copyUrl),
      option(Icons.open_in_new_rounded, 'APP 中打开', room.openNaviteAPP),
      option(Icons.info_outline_rounded, '播放信息', room.showDebugInfo),
    ]);
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: LayoutBuilder(builder: (context, bounds) {
          final scale = MediaQuery.textScalerOf(context).scale(13);
          final columns = bounds.maxWidth >= shortcuts.length * (scale * 5 + 4) ? shortcuts.length : 2;
          final wide = bounds.maxWidth >= 560 && scale < 16;
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(
                alignment: WrapAlignment.center,
                children: [for (final item in shortcuts) SizedBox(width: bounds.maxWidth / columns, child: item)]),
            const SizedBox(height: 12),
            if (wide)
              Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Expanded(child: playback), const SizedBox(width: 12), Expanded(child: tools)])
            else ...[playback, const SizedBox(height: 12), tools],
          ]);
        }));
  }
}
