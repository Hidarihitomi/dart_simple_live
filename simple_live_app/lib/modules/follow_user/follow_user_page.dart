import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/filter_button.dart';
import 'package:simple_live_app/widgets/follow_user_card.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

class FollowUserPage extends GetView<FollowUserController> {
  const FollowUserPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('关注'),
        actions: [
          Obx(
            () => FollowService.instance.updating.value
                ? const SizedBox.square(
                    dimension: 48,
                    child:
                        Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
                  )
                : IconButton(
                    tooltip: '刷新关注', onPressed: controller.refreshData, icon: const Icon(Icons.refresh_rounded)),
          ),
          PopupMenuButton<int>(
            tooltip: '更多操作',
            icon: const Icon(Icons.more_horiz_rounded),
            itemBuilder: (context) {
              return const [
                PopupMenuItem(
                  value: 0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Remix.trophy_line),
                      AppStyle.hGap12,
                      Flexible(child: Text("赛事订阅")),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 1,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Remix.blender_line),
                      AppStyle.hGap12,
                      Flexible(child: Text("模式切换")),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 2,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Remix.sort_asc),
                      AppStyle.hGap12,
                      Flexible(child: Text("按序排列")),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 4,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Remix.heart_line),
                      AppStyle.hGap12,
                      Flexible(child: Text("关注设置")),
                    ],
                  ),
                ),
              ];
            },
            onSelected: (value) {
              if (value == 4) {
                Get.toNamed(RoutePath.kSettingsFollow);
              } else if (value == 0) {
                SmartDialog.showToast("此功能暂未开放！敬请期待！");
              } else if (value == 1) {
                controller.showFollowStyleDialog();
              } else if (value == 2) {
                controller.showSortDialog();
              }
            },
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Obx(
            () => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final option in controller.tagList)
                    FilterButton(
                      text: option.tag,
                      selected: controller.filterMode.value.id == option.id,
                      onTap: () => controller.setFilterMode(option),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: KeepAliveWrapper(
              child: Obx(() {
                final settings = AppSettingsController.instance;
                final hideRemove = settings.hideRemoveFollowButton.value;
                final compact = settings.followStyleNotGrid.value;
                return PageGridView(
                  pageController: controller,
                  preferredItemWidth: compact ? 380 : 180,
                  firstRefresh: true,
                  showPCRefreshButton: false,
                  mainAxisSpacing: compact ? 8 : 12,
                  itemBuilder: (_, i) {
                    final item = controller.list[i];
                    final remove = hideRemove ? null : () => controller.removeFollow(item);
                    void showMenu() => controller.showBottomMenu(item);
                    if (!compact) return FollowUserCard(item, onFollowRemove: remove, onLongPress: showMenu);
                    return CouiSurface(
                      child: FollowUserItem(
                        item: item,
                        onRemove: remove,
                        onTap: () =>
                            AppNavigator.toLiveRoomDetail(site: Sites.allSites[item.siteId]!, roomId: item.roomId),
                        onLongPress: showMenu,
                      ),
                    );
                  },
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}
