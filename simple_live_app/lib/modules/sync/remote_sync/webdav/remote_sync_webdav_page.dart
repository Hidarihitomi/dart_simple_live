import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class RemoteSyncWebDAVPage extends GetView<RemoteSyncWebDAVController> {
  const RemoteSyncWebDAVPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("WebDAV 同步"),
        actions: [
          Obx(() => controller.notLogin.value
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: '同步选项',
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: showSetting,
                ))
        ],
      ),
      body: SettingsListView(
        children: [
          SettingsCard(
            child: Obx(
              () => Column(
                children: controller.notLogin.value
                    ? [
                        SettingsAction(
                          title: "点击登录",
                          leading: const Icon(Icons.login),
                          subtitle: "登录后可以同步您的所有数据",
                          onTap: () {
                            Get.toNamed(RoutePath.kRemoteSyncWebDavConfig);
                          },
                        ),
                      ]
                    : [
                        SettingsAction(
                          title: "已登录",
                          leading: const Icon(Icons.cloud_circle_outlined),
                          subtitle: controller.user.value,
                          trailing: const Icon(Icons.logout),
                          onTap: () {
                            controller.onLogout();
                          },
                        ),
                        AppStyle.divider,
                        Obx(
                          () => SettingsAction(
                            title: "云端备份目录",
                            leading: const Icon(Icons.drive_folder_upload),
                            subtitle: controller.webDavBackupDirectory.value,
                            onTap: _showEditBackupDirectory,
                          ),
                        ),
                        AppStyle.divider,
                        SettingsAction(
                          title: "上传到云端",
                          subtitle: "上次上传：${controller.lastUploadTime}",
                          leading: const Icon(Icons.cloud_upload_outlined),
                          onTap: () {
                            controller.doWebDAVUpload();
                          },
                        ),
                        AppStyle.divider,
                        SettingsAction(
                          title: "恢复到本地",
                          subtitle: "上次恢复：${controller.lastRecoverTime}",
                          leading: const Icon(Icons.cloud_download_outlined),
                          onTap: () {
                            controller.doWebDAVRecovery();
                          },
                          onLongPress: showSetting,
                        ),
                        AppStyle.divider,
                        SettingsAction(
                          title: "双向同步数据",
                          subtitle: "上次同步：${controller.lastRecoverTime}",
                          leading: const Icon(Icons.cloud_sync_outlined),
                          onTap: () {
                            controller.doWebDAVBidirectional();
                          },
                          onLongPress: showSetting,
                        ),
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void showSetting() {
    Utils.showBottomSheet(
      title: '同步选项',
      wrapContent: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Remix.heart_line),
              title: const Text("同步关注列表"),
              value: controller.isSyncFollows.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncFollows(),
            ),
          ),
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Icons.history),
              title: const Text("同步播放历史记录"),
              value: controller.isSyncHistories.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncHistories(),
            ),
          ),
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Remix.shield_keyhole_line),
              title: const Text("同步屏蔽字"),
              value: controller.isSyncBlockWord.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncBlockWord(),
            ),
          ),
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Remix.account_circle_line),
              title: const Text("同步用户平台账号"),
              value: controller.isSyncAccount.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncAccount(),
            ),
          ),
          AppStyle.divider,
          Obx(
            () => CheckboxListTile(
              secondary: const Icon(Remix.user_settings_line),
              title: const Text("同步用户设置"),
              value: controller.isSyncSetting.value,
              controlAffinity: ListTileControlAffinity.trailing,
              onChanged: (value) => controller.changeIsSyncSetting(),
            ),
          ),
          //todo: 启动应用时自动同步数据
        ],
      ),
    );
  }

  void _showEditBackupDirectory() async {
    var directory = await Utils.showEditTextDialog(
      controller.webDavBackupDirectory.value,
      title: "修改远程备份文件夹",
    );
    if (directory == null || directory.isEmpty) {
      return;
    }
    controller.setWebDavBackupDirectory(newDirectory: directory);
  }
}
