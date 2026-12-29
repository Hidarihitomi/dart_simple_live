import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/mine/history/history_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

class HistoryPage extends GetView<HistoryController> {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text("观看记录"),
        actions: [
          Obx(() => TextButton.icon(
                onPressed: controller.list.isEmpty ? null : controller.clean,
                icon: const Icon(Icons.delete_outline),
                label: const Text("清空"),
              )),
        ],
      ),
      body: PageGridView(
        preferredItemWidth: 460,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        pageController: controller,
        firstRefresh: true,
        itemBuilder: (_, i) {
          var item = controller.list[i];
          final site = Sites.allSites[item.siteId];
          return Dismissible(
            key: ValueKey(item.id),
            direction: DismissDirection.endToStart,
            background: CouiSurface(
              color: colors.error,
              padding: AppStyle.edgeInsetsA12,
              child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Icon(Icons.delete_outline_rounded, color: colors.onError)),
            ),
            confirmDismiss: (_) => controller.confirmDelete(item),
            onDismissed: (_) => controller.removeItem(item),
            child: CouiSurface(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: NetImage(
                  item.face,
                  width: 48,
                  height: 48,
                  borderRadius: 24,
                ),
                title: Text(item.userName.isEmpty ? item.roomId : item.userName,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: DefaultTextStyle(
                  style: theme.textTheme.bodySmall!.copyWith(color: colors.onSurfaceVariant),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 2,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        if (site == null)
                          const Icon(Icons.link_off_rounded, size: 16)
                        else
                          Image.asset(site.logo, width: 16),
                        AppStyle.hGap4,
                        Flexible(child: Text(site?.name ?? '平台已不可用', overflow: TextOverflow.ellipsis)),
                      ]),
                      Text(Utils.parseTime(item.updateTime)),
                    ],
                  ),
                ),
                onTap: site == null ? null : () => AppNavigator.toLiveRoomDetail(site: site, roomId: item.roomId),
                onLongPress: () async {
                  final history = controller;
                  if (await history.confirmDelete(item)) history.removeItem(item);
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
