import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/home/site_tabs.dart';
import 'package:simple_live_app/modules/search/search_controller.dart';
import 'package:simple_live_app/modules/search/search_list_view.dart';

class SearchPage extends GetView<AppSearchController> {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final search = controller.searchController;
    final largeType = MediaQuery.textScalerOf(context).scale(14) > 18;
    void submit() {
      FocusScope.of(context).unfocus();
      controller.doSearch();
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Material(
          color: colors.surfaceContainerHigh,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(builder: (context, constraints) {
            // A pushed route also needs room for the back arrow. Reserve space
            // for the clear button without collapsing the editable text.
            final compact = constraints.maxWidth < 220 || largeType;
            return SizedBox(
              height: largeType ? 48 : 40,
              child: Row(
                children: [
                  Obx(() {
                    final mode = controller.searchMode.value;
                    final label = mode == 0 ? '房间' : '主播';
                    return PopupMenuButton<int>(
                      tooltip: '搜索类型，当前$label',
                      position: PopupMenuPosition.under,
                      onSelected: (value) {
                        if (mode == value) return;
                        controller.searchMode.value = value;
                        controller.doSearch();
                      },
                      itemBuilder: (_) => [
                        CheckedPopupMenuItem(value: 0, checked: mode == 0, child: const Text('房间')),
                        CheckedPopupMenuItem(value: 1, checked: mode == 1, child: const Text('主播')),
                      ],
                      child: SizedBox(
                        height: double.infinity,
                        child: Row(
                          children: [
                            const SizedBox(width: 10),
                            if (compact)
                              Icon(mode == 0 ? Icons.live_tv_rounded : Icons.person_outline_rounded,
                                  size: 18, color: colors.onSurface)
                            else
                              Text(label, style: Theme.of(context).textTheme.bodyMedium),
                            Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: colors.onSurfaceVariant),
                          ],
                        ),
                      ),
                    );
                  }),
                  VerticalDivider(width: compact ? 10 : 16, indent: 12, endIndent: 12),
                  Expanded(
                    child: TextField(
                      controller: search,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        hintText: '输入关键词',
                        isCollapsed: true,
                        filled: false,
                        border: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        enabledBorder: InputBorder.none,
                      ),
                      onChanged: (value) {
                        if (value.trim().isEmpty) controller.doSearch();
                      },
                      onSubmitted: (_) => submit(),
                    ),
                  ),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: search,
                    builder: (_, value, child) => value.text.isEmpty
                        ? const SizedBox(width: 12)
                        : IconButton(
                            onPressed: controller.clearSearch,
                            tooltip: '清空输入',
                            icon: Icon(Icons.cancel_rounded, size: 18, color: colors.onSurfaceVariant),
                          ),
                  ),
                ],
              ),
            );
          }),
        ),
        actions: [
          if (MediaQuery.sizeOf(context).width < 320 || largeType)
            IconButton(onPressed: submit, tooltip: '搜索', icon: const Icon(Icons.search_rounded))
          else
            TextButton(onPressed: submit, child: const Text('搜索')),
        ],
        bottom: SiteTabs(controller: controller.tabController),
      ),
      body: TabBarView(
        physics: const NeverScrollableScrollPhysics(),
        controller: controller.tabController,
        children: [for (final site in Sites.supportSites) SearchListView(site.id)],
      ),
    );
  }
}
