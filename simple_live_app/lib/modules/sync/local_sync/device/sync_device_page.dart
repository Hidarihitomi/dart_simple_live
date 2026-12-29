import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/sync/local_sync/device/sync_device_controller.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class SyncDevicePage extends GetView<SyncDeviceController> {
  const SyncDevicePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("设备同步"),
      ),
      body: SettingsListView(
        children: [
          SettingsCard(
            child: SettingsAction(
              leading: buildIcon(),
              title: controller.info.name,
              subtitle:
                  '${controller.info.type.toUpperCase()}  ·  v${controller.info.version}\n${controller.info.address}',
            ),
          ),
          const SettingsHeading("同步到此设备"),
          SettingsCard(
            child: Column(
              children: [
                SettingsAction(
                  leading: const Icon(Remix.heart_line),
                  title: "同步关注列表",
                  onTap: () {
                    controller.syncFollowAndTag();
                  },
                ),
                AppStyle.divider,
                SettingsAction(
                  leading: const Icon(Icons.history),
                  title: "同步观看记录",
                  onTap: () {
                    controller.syncHistory();
                  },
                ),
                AppStyle.divider,
                SettingsAction(
                  leading: const Icon(Remix.shield_keyhole_line),
                  title: "同步弹幕屏蔽词",
                  onTap: () {
                    controller.syncBlockedWord();
                  },
                ),
                AppStyle.divider,
                SettingsAction(
                  leading: const Icon(Remix.account_circle_line),
                  title: "同步哔哩哔哩账号",
                  onTap: () {
                    controller.syncAccount(siteId: Constant.kBiliBili);
                  },
                ),
                AppStyle.divider,
                SettingsAction(
                  leading: const Icon(Remix.account_circle_line),
                  title: "同步斗鱼账号",
                  onTap: () {
                    controller.syncAccount(siteId: Constant.kDouyu);
                  },
                ),
                AppStyle.divider,
                SettingsAction(
                  leading: const Icon(Remix.tiktok_line),
                  title: "同步抖音账号",
                  onTap: () {
                    controller.syncAccount(siteId: Constant.kDouyin);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildIcon() {
    var icon = controller.info.type.toLowerCase();

    if (icon == "android") {
      return const Icon(Remix.android_line);
    } else if (icon == "ios") {
      return const Icon(Remix.apple_line);
    } else if (icon == "tv") {
      return const Icon(Remix.tv_2_line);
    } else if (icon == "windows") {
      return const Icon(Remix.microsoft_fill);
    } else if (icon == "macos") {
      return const Icon(Remix.mac_line);
    } else if (icon == "linux") {
      return const Icon(Remix.ubuntu_line);
    } else {
      return const Icon(Remix.device_line);
    }
  }
}
