import 'dart:math' as math;

import 'package:easy_refresh/easy_refresh.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/keep_alive_wrapper.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/status/app_empty_widget.dart';
import 'package:simple_live_app/widgets/status/app_error_widget.dart';
import 'package:sticky_headers/sticky_headers.dart';

class CategoryListView extends StatelessWidget {
  final String tag;
  const CategoryListView(this.tag, {super.key});
  CategoryListController get controller => Get.find<CategoryListController>(tag: tag);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return KeepAliveWrapper(
      child: Obx(
        () => Stack(
          children: [
            EasyRefresh(
              refreshOnStart: true,
              controller: controller.easyRefreshController,
              onRefresh: controller.refreshData,
              header: MaterialHeader(processedDuration: const Duration(milliseconds: 400)),
              child: ListView.builder(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
                itemCount: controller.list.length,
                controller: controller.scrollController,
                itemBuilder: (_, i) {
                  final item = controller.list[i];
                  return StickyHeader(
                    header: Container(
                      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                      color: theme.scaffoldBackgroundColor,
                      alignment: AlignmentDirectional.centerStart,
                      child: Semantics(
                        header: true,
                        child: Text(
                          item.name,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    content: CouiSurface(child: Obx(() => _buildGrid(context, item))),
                  );
                },
              ),
            ),
            if (controller.pageError.value)
              AppErrorWidget(errorMsg: controller.errorMsg.value, onRefresh: controller.refreshData)
            else if (controller.pageEmpty.value)
              AppEmptyWidget(onRefresh: controller.refreshData),
          ],
        ),
      ),
    );
  }

  Widget _buildGrid(BuildContext context, AppLiveCategory item) {
    final colors = Theme.of(context).colorScheme;
    final showAll = item.showAll.value;
    final categories = showAll ? item.children : item.take15;
    final labelSize = MediaQuery.textScalerOf(context).scale(12);
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth - AppStyle.edgeInsetsA8.horizontal;
      // Keep room for four characters, including the expand action, in split screen.
      final columns = math.max(1, math.min((width / 94).ceil(), (width / (labelSize * 4 + 12)).floor()));
      return GridView.builder(
        shrinkWrap: true,
        primary: false,
        padding: AppStyle.edgeInsetsA8,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: 64 + labelSize * 1.5,
        ),
        itemCount: categories.length + (showAll ? 0 : 1),
        itemBuilder: (_, i) {
          final category = i < categories.length ? categories[i] : null;
          return InkWell(
            borderRadius: AppStyle.radius12,
            onTap: () {
              if (category == null) {
                item.showAll.value = true;
              } else {
                AppNavigator.toCategoryDetail(site: controller.site, category: category);
              }
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (category == null)
                  Container(
                    height: 42,
                    width: 42,
                    decoration: BoxDecoration(color: colors.surfaceContainerHigh, borderRadius: AppStyle.radius12),
                    child: Icon(Icons.more_horiz_rounded, color: colors.primary),
                  )
                else
                  NetImage(category.pic ?? '', width: 42, height: 42, borderRadius: 12),
                AppStyle.vGap4,
                Text(
                  category?.name ?? '显示全部',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: category == null ? colors.primary : colors.onSurface),
                ),
              ],
            ),
          );
        },
      );
    });
  }
}
