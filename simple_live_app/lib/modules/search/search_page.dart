import 'dart:math' as math;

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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final search = controller.searchController;
    // AppBar clamps its title's scaler. Capture the route's actual scaler before
    // entering that subtree, and size the editable line rather than clipping it.
    final media = MediaQuery.of(context);
    final largeType = media.textScaler.scale(14) > 18;
    final inputStyle = (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(fontSize: 16, height: 1.5);
    final line = TextPainter(
      text: TextSpan(text: '国Ag', style: inputStyle),
      textScaler: media.textScaler,
      textDirection: Directionality.of(context),
    )..layout();
    final inputHeight = math.max(48.0, line.height + 16);
    line.dispose();

    void submit() {
      FocusScope.of(context).unfocus();
      controller.doSearch();
    }

    Widget typeSelector(bool compact) => Obx(() {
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
              height: 48,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 10),
                  if (compact)
                    Icon(mode == 0 ? Icons.live_tv_rounded : Icons.person_outline_rounded,
                        size: 18, color: colors.onSurface)
                  else
                    Text(label, style: theme.textTheme.bodyMedium),
                  Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: colors.onSurfaceVariant),
                ],
              ),
            ),
          );
        });

    return LayoutBuilder(builder: (context, constraints) {
      // With a back button, type + clear + submit consume the editable line on
      // narrow windows. Reflow actions instead of shrinking the text/tap targets.
      final stackedActions = constraints.maxWidth < 280;
      final compact = constraints.maxWidth < 400 || largeType;
      final tabs = SiteTabs(controller: controller.tabController);
      return Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          toolbarHeight: inputHeight + 8,
          title: MediaQuery(
            data: media,
            child: Material(
              color: colors.surfaceContainerHigh,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                height: inputHeight,
                child: Row(
                  children: [
                    if (!stackedActions) ...[
                      typeSelector(compact),
                      VerticalDivider(width: compact ? 10 : 16, indent: 12, endIndent: 12),
                    ] else
                      const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: search,
                        style: inputStyle,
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
              ),
            ),
          ),
          actions: stackedActions
              ? null
              : [
                  if (constraints.maxWidth < 320 || largeType)
                    IconButton(onPressed: submit, tooltip: '搜索', icon: const Icon(Icons.search_rounded))
                  else
                    TextButton(onPressed: submit, child: const Text('搜索')),
                ],
          bottom: stackedActions
              ? PreferredSize(
                  preferredSize: Size.fromHeight(48 + tabs.preferredSize.height),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 48,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            typeSelector(true),
                            IconButton(onPressed: submit, tooltip: '搜索', icon: const Icon(Icons.search_rounded)),
                          ],
                        ),
                      ),
                      tabs,
                    ],
                  ),
                )
              : PreferredSize(preferredSize: tabs.preferredSize, child: tabs),
        ),
        body: TabBarView(
          physics: const NeverScrollableScrollPhysics(),
          controller: controller.tabController,
          children: [for (final site in Sites.supportSites) SearchListView(site.id)],
        ),
      );
    });
  }
}
