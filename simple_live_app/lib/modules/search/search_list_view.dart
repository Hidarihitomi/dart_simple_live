import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_core/simple_live_core.dart';

class SearchListView extends StatelessWidget {
  final String tag;
  const SearchListView(this.tag, {super.key});
  SearchListController get controller => Get.find<SearchListController>(tag: tag);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return KeepAliveWrapper(
      child: Obx(() {
        final anchors = controller.searchMode.value == 1;
        return PageGridView(
          pageController: controller,
          preferredItemWidth: anchors ? 380 : 180,
          showPageLoadding: true,
          itemBuilder: (_, i) {
            final item = controller.list[i];
            if (item is LiveRoomItem) return LiveRoomCard(controller.site, item);
            final anchor = item as LiveAnchorItem;
            final roomId = anchor.roomId.trim();
            final canOpen = roomId.isNotEmpty && roomId != '0' && roomId != 'null';
            return CouiSurface(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                horizontalTitleGap: 8,
                leading: NetImage(anchor.avatar, width: 48, height: 48, borderRadius: 24),
                title: Text(anchor.userName, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Row(
                  children: [
                    Icon(Icons.circle, size: 7, color: anchor.liveStatus ? Colors.green : colors.outline),
                    const SizedBox(width: 6),
                    Flexible(
                        child:
                            Text(anchor.liveStatus ? '直播中' : '未开播', style: TextStyle(color: colors.onSurfaceVariant))),
                  ],
                ),
                trailing: canOpen ? Icon(Icons.chevron_right_rounded, color: colors.outline) : null,
                onTap: canOpen ? () => AppNavigator.toLiveRoomDetail(site: controller.site, roomId: roomId) : null,
              ),
            );
          },
        );
      }),
    );
  }
}
