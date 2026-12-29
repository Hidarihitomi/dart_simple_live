import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/widgets/coui/coui_duration_picker.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class AutoExitSettingsPage extends GetView<AppSettingsController> {
  const AutoExitSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('定时关闭设置')),
      body: SettingsListView(children: [
        SettingsCard(
            child: Obx(() => AutoExitControls(
                  enabled: controller.autoExitEnable.value,
                  minutes: controller.autoExitDuration.value,
                  onChanged: controller.setAutoExitEnable,
                  onDuration: controller.setAutoExitDuration,
                ))),
      ]),
    );
  }
}

class AutoExitControls extends StatelessWidget {
  const AutoExitControls(
      {super.key,
      required this.enabled,
      required this.minutes,
      required this.onChanged,
      required this.onDuration,
      this.room = false});
  final bool enabled;
  final int minutes;
  final ValueChanged<bool> onChanged;
  final ValueChanged<int> onDuration;
  final bool room;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SettingsSwitch(
          title: '启用定时关闭', subtitle: room ? '仅对本次观看生效' : '每次进入直播间时开始倒计时', value: enabled, onChanged: onChanged),
      if (enabled) ...[
        AppStyle.divider,
        SettingsAction(
            title: '倒计时时长',
            value: durationLabel(minutes),
            onTap: () async {
              final value = await pickDuration(title: '倒计时时长', minutes: minutes);
              if (value != null && context.mounted) onDuration(value);
            }),
      ],
    ]);
  }
}

String countdownLabel(int seconds) {
  final time = Duration(seconds: seconds.clamp(0, 86400));
  String two(int v) => v.toString().padLeft(2, '0');
  return [if (time.inHours > 0) two(time.inHours), two(time.inMinutes % 60), two(time.inSeconds % 60)].join(':');
}

class AutoExitCountdown extends StatelessWidget {
  const AutoExitCountdown({super.key, required this.seconds, required this.minutes});
  final int seconds;
  final int minutes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return CouiSurface(
      color: colors.primaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(children: [
        SizedBox.square(
            dimension: 42,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(
                  child: CircularProgressIndicator(
                      value: minutes > 0 ? (seconds / (minutes * 60)).clamp(0.0, 1.0) : 0.0,
                      strokeCap: StrokeCap.round,
                      strokeWidth: 3,
                      color: colors.primary,
                      backgroundColor: colors.primary.withAlpha(42))),
              Icon(Icons.timer_outlined, color: colors.primary, size: 22),
            ])),
        AppStyle.hGap16,
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('距离自动关闭', style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(countdownLabel(seconds),
                  style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                      fontFeatures: const [FontFeature.tabularFigures()]))),
        ])),
      ]),
    );
  }
}
