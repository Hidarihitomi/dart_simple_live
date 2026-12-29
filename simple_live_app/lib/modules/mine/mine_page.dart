import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/signalr_service.dart';
import 'package:simple_live_app/widgets/coui/coui_dialog.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:url_launcher/url_launcher_string.dart';

class MinePage extends StatelessWidget {
  const MinePage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: SettingsListView(
        children: [
          SettingsCard(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              leading: Image.asset('assets/images/logo.png', width: 56, height: 56),
              title: Text('Slive', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
              subtitle: const Text('我就默默看你表演'),
              trailing: Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurface.withValues(alpha: .30)),
              onTap: () => _about(context),
            ),
          ),
          const SizedBox(height: 16),
          _group([
            _route(Remix.history_line, '观看记录', RoutePath.kHistory),
            _route(Remix.account_circle_line, '直播账号', RoutePath.kSettingsAccount),
            _route(Icons.devices_rounded, '数据同步', RoutePath.kSync),
            _route(Remix.link, '链接解析', RoutePath.kTools),
          ]),
          const SettingsHeading('设置'),
          _group([
            _route(Remix.moon_line, '外观设置', RoutePath.kAppstyleSetting),
            _route(Remix.home_2_line, '主页设置', RoutePath.kSettingsIndexed),
            _route(Remix.play_circle_line, '直播设置', RoutePath.kSettingsPlay),
            _route(Remix.text, '弹幕设置', RoutePath.kSettingsDanmu),
            _route(Remix.timer_2_line, '定时关闭', RoutePath.kSettingsAutoExit),
            _route(Remix.apps_line, '其他设置', RoutePath.kSettingsOther),
            _route(Remix.safe_2_fill, '安全设置', RoutePath.kSettingsSafe),
            if (kDebugMode)
              SettingsAction(
                leading: const Icon(Remix.apps_line),
                title: '测试',
                onTap: () async {
                  final signalRService = SignalRService();
                  await signalRService.connect();
                  final room = await signalRService.createRoom();
                  Log.logPrint(room);
                },
              ),
          ]),
          const SettingsHeading('关于'),
          _group([
            const SettingsAction(
              leading: Icon(Remix.error_warning_line),
              title: '免责声明',
              onTap: Utils.showStatement,
            ),
            SettingsAction(
              leading: const Icon(Remix.github_line),
              title: '开源主页',
              onTap: () => launchUrlString(
                'https://github.com/slotsun/dart_simple_live',
                mode: LaunchMode.externalApplication,
              ),
            ),
            SettingsAction(
              leading: const Icon(Remix.upload_2_line),
              title: '检查更新',
              value: 'Ver ${Utils.packageInfo.version}',
              onTap: () => Utils.checkUpdate(showMsg: true),
            ),
          ]),
        ],
      ),
    );
  }

  Future<void> _about(BuildContext context) async {
    final version = Utils.packageInfo.version;
    final license = await showCouiDialog<bool>(CouiDialog(
      title: Column(children: [
        Image.asset('assets/images/logo.png', width: 64, height: 64),
        const SizedBox(height: 8),
        const Text('Slive'),
      ]),
      cancel: '开源许可',
      onCancel: () => Get.back(result: true),
      confirm: '关闭',
      onConfirm: () => Get.back(result: false),
      child: Text('我就默默看你表演\n版本 $version', textAlign: TextAlign.center),
    ));
    if (license == true && context.mounted) {
      showLicensePage(
          context: context,
          applicationName: 'Slive',
          applicationVersion: version,
          applicationIcon: Image.asset('assets/images/logo.png', width: 48, height: 48));
    }
  }

  SettingsAction _route(IconData icon, String title, String route) => SettingsAction(
        leading: Icon(icon),
        title: title,
        onTap: () => Get.toNamed(route),
      );

  Widget _group(List<Widget> rows) => SettingsCard(
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(indent: 56, endIndent: 16, height: .5),
              rows[i],
            ],
          ],
        ),
      );
}
