import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class SyncPage extends StatelessWidget {
  const SyncPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("数据同步"),
        actions: [
          Visibility(
            visible: GetPlatform.isAndroid || GetPlatform.isIOS,
            child: TextButton.icon(
              onPressed: () async {
                var result = await Get.toNamed(RoutePath.kSyncScan);
                if (result == null || result.isEmpty) {
                  return;
                }
                if (result.length == 5) {
                  Get.toNamed(RoutePath.kRemoteSyncRoom, arguments: result);
                } else {
                  Get.toNamed(RoutePath.kLocalSync, arguments: result);
                }
              },
              icon: const Icon(Remix.qr_scan_line),
              label: const Text("扫一扫"),
            ),
          ),
        ],
      ),
      body: SettingsListView(
        children: [
          const SettingsHeading('远程同步', first: true),
          SettingsCard(
            child: SettingsAction(
              title: 'WebDAV',
              leading: const Icon(Icons.cloud_upload_outlined),
              subtitle: '通过 WebDAV 备份、恢复或同步数据',
              onTap: () => Get.toNamed(RoutePath.kRemoteSyncWebDav),
            ),
          ),
          const SettingsHeading('局域网同步'),
          SettingsCard(
            child: SettingsAction(
              title: '局域网同步',
              leading: const Icon(Remix.device_line),
              subtitle: '与同一局域网中的设备同步数据',
              onTap: () => Get.toNamed(RoutePath.kLocalSync),
            ),
          ),
        ],
      ),
    );
  }
}
