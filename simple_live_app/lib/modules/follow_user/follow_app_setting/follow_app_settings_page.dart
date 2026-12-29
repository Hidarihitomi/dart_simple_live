import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/modules/follow_user/follow_app_setting/follow_app_settings_controller.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/coui/coui_duration_picker.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_menu_check.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class FollowSettingsPage extends GetView<FollowAppSettingsController> {
  const FollowSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("关注设置"),
      ),
      body: SettingsListView(
        children: [
          const SettingsHeading('标签管理', first: true),
          SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SettingsAction(
                  title: "标签管理",
                  onTap: controller.showTagsManager,
                ),
              ],
            ),
          ),
          const SettingsHeading('关注清理功能'),
          SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SettingsMenuCheck<FollowUser>(
                  title: '选择要清理的用户',
                  subtitle: '默认筛选观看时长低于 30 分钟、观看记录排名末尾的 15 位用户',
                  confirmText: '清理',
                  itemToString: (user) => user.userName, // 告诉组件如何显示用户名

                  itemsProvider: () async {
                    return controller.buildAutoCleanPool();
                  },
                  onConfirm: (List<FollowUser> selectedUsers) {
                    controller.cleanFollow(selectedUsers);
                  },
                )
              ],
            ),
          ),
          const SettingsHeading('其他设置'),
          SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Obx(
                  () => SettingsSwitch(
                    value: controller.appC.hideOfflineFollow.value,
                    title: "隐藏离线关注",
                    onChanged: (e) {
                      controller.setFollowSetting(e);
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    value: controller.appC.hideRemoveFollowButton.value,
                    title: "隐藏快速取关按钮",
                    onChanged: (e) {
                      controller.setRemoveFollowButton(e);
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsSwitch(
                    value: controller.appC.followSnapshotEnable.value,
                    title: "直播状态快照",
                    subtitle: "恢复短时间内直播状态，降低风控风险",
                    onChanged: (e) {
                      controller.appC.setFollowSnapshotEnable(e);
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsNumber(
                    value: controller.appC.dormancyThreshold.value,
                    title: "休眠阈值",
                    subtitle: "超过设定天数未观看的主播将被标记为休眠",
                    min: 0,
                    max: 42,
                    step: 1,
                    unit: "天",
                    displayValue: controller.appC.dormancyThreshold.value == 0
                        ? "关闭"
                        : "${controller.appC.dormancyThreshold.value}天",
                    onChanged: (e) {
                      controller.appC.setDormancyThreshold(e);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SettingsHeading('自动更新设置'),
          SettingsCard(
            child: Column(
              children: [
                Obx(
                  () => SettingsSwitch(
                    value: controller.appC.autoUpdateFollowEnable.value,
                    title: "自动更新关注直播状态",
                    onChanged: (e) {
                      controller.appC.setAutoUpdateFollowEnable(e);
                      FollowService.instance.initTimer();
                    },
                  ),
                ),
                Obx(
                  () => Visibility(
                    visible: controller.appC.autoUpdateFollowEnable.value,
                    child: AppStyle.divider,
                  ),
                ),
                Obx(
                  () => Visibility(
                    visible: controller.appC.autoUpdateFollowEnable.value,
                    child: SettingsAction(
                      title: "自动更新间隔",
                      value: durationLabel(controller.appC.autoUpdateFollowDuration.value),
                      onTap: () async {
                        final value = await pickDuration(
                            title: '自动更新间隔', minutes: controller.appC.autoUpdateFollowDuration.value, refresh: true);
                        if (!context.mounted || value == null) return;
                        controller.appC.setAutoUpdateFollowDuration(value);
                        FollowService.instance.initTimer();
                      },
                    ),
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsNumber(
                    value: controller.appC.updateFollowThreadCount.value,
                    title: "更新线程数",
                    subtitle: "提高线程数可加快加载。请求过于频繁时可能无法获取直播状态。",
                    min: 1,
                    max: 12,
                    onChanged: (e) {
                      controller.appC.setUpdateFollowThreadCount(e);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SettingsHeading('关注导入导出'),
          fileImportAndExportBuild(),
          const SettingsHeading('数据校准'),
          SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SettingsAction(
                  title: "数据校准",
                  subtitle: '关注或标签数据错乱时可进行校准，请勿重复操作',
                  onTap: controller.followDataCheck,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget fileImportAndExportBuild() {
    return SettingsCard(
      child: Column(
        children: [
          SettingsAction(
            leading: const Icon(Remix.save_2_line),
            title: "导出文件",
            onTap: () => FollowService.instance.exportFile(),
          ),
          AppStyle.divider,
          SettingsAction(
            leading: const Icon(Remix.folder_open_line),
            title: "导入文件",
            onTap: () => FollowService.instance.inputFile(),
          ),
          AppStyle.divider,
          SettingsAction(
            leading: const Icon(Remix.text),
            title: "导出文本",
            onTap: () => FollowService.instance.exportText(),
          ),
          AppStyle.divider,
          SettingsAction(
            leading: const Icon(Remix.file_text_line),
            title: "导入文本",
            onTap: () => FollowService.instance.inputText(),
          ),
        ],
      ),
    );
  }
}
