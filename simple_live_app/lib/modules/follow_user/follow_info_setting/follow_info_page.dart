import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/follow_user/follow_info_setting/follow_info_controller.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';

class FollowInfoPage extends GetView<FollowInfoController> {
  const FollowInfoPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("关注信息设置"),
        actions: [
          Obx(
            () => controller.pageLoadding.value
                ? const IconButton(
                    onPressed: null,
                    icon: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                      ),
                    ),
                  )
                : IconButton(
                    onPressed: () {
                      controller.refreshData();
                    },
                    icon: const Icon(Icons.refresh),
                  ),
          ),
        ],
      ),
      body: SettingsListView(
        children: [
          // 顶部：头像+平台+房间号
          SettingsCard(
            child: Padding(
              padding: AppStyle.edgeInsetsA16,
              child: Obx(() {
                final user = controller.followUser.value;
                if (user == null) return const Text('暂无关注信息');
                final site = Sites.allSites[user.siteId];
                return Row(
                  children: [
                    NetImage(user.face, width: 56, height: 56, borderRadius: 28),
                    AppStyle.hGap12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.remark?.isNotEmpty == true ? '${user.userName} (${user.remark!})' : user.userName,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          AppStyle.vGap4,
                          Row(
                            children: [
                              if (site != null) ...[Image.asset(site.logo, width: 18), AppStyle.hGap8],
                              Flexible(
                                child: Text(
                                  '${site?.name ?? user.siteId}  房间号：${user.roomId}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }),
            ),
          ),
          AppStyle.vGap12,
          SettingsCard(
            child: Column(
              children: [
                Obx(() {
                  final items = controller.tagOptions;
                  final selected = controller.selectedTag.value;
                  final Map<String, String> valueMap = {
                    for (final t in items) t.tag: t.tag,
                  };
                  return SettingsMenu<String>(
                    title: '标签设置',
                    value: selected?.tag ?? '全部',
                    valueMap: valueMap,
                    onChanged: (value) {
                      final target = items.firstWhere(
                        (e) => e.tag == value,
                        orElse: () => items.first,
                      );
                      controller.changeTag(target);
                    },
                  );
                }),
                AppStyle.divider,
                Obx(
                  () => SettingsAction(
                    title: '修改备注',
                    value: controller.followUser.value?.remark ?? '',
                    onTap: () async {
                      var res = await Utils.showEditTextDialog(
                        controller.followUser.value?.remark ?? '',
                        title: '修改备注',
                      );
                      if (res != null && res.trim() != controller.followUser.value?.remark) {
                        await controller.updateRemark(res.trim());
                      }
                    },
                  ),
                ),
                AppStyle.divider,
                Obx(
                  () => SettingsAction(
                    title: '修改观看时长',
                    value: '${controller.followUser.value?.watchDurationSec} 秒',
                    onTap: () async {
                      final res = await Utils.showEditTextDialog(
                        '${controller.followUser.value?.watchDurationSec}',
                        title: '修改观看时长',
                        hintText: '请输入非负整数（秒）',
                        validate: (value) => FollowInfoController.parseWatchDuration(value) != null,
                      );
                      final seconds = FollowInfoController.parseWatchDuration(res ?? '');
                      if (seconds != null) await controller.updateWatchDurationSec(seconds);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SettingsHeading('平台迁移'),
          SettingsCard(
            child: Padding(
              padding: AppStyle.edgeInsetsA16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: controller.migrationUrlController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      hintText: '新平台的直播间链接',
                      suffixIcon: IconButton(
                        tooltip: '粘贴',
                        onPressed: controller.pasteFromClipboard,
                        icon: const Icon(Remix.clipboard_line),
                      ),
                    ),
                    onSubmitted: (_) => controller.parseAndMigrate(),
                  ),
                  AppStyle.vGap12,
                  FilledButton.icon(
                    onPressed: controller.parseAndMigrate,
                    icon: const Icon(Remix.arrow_right_line),
                    label: const Text('迁移'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
