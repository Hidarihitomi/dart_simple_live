import 'dart:math' as math;

import 'package:easy_refresh/easy_refresh.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/widgets/status/app_empty_widget.dart';
import 'package:simple_live_app/widgets/status/app_error_widget.dart';
import 'package:simple_live_app/widgets/status/app_loadding_widget.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:get/get.dart';

class PageGridView extends StatelessWidget {
  final BasePageController pageController;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsets? padding;
  final bool firstRefresh;
  final bool autoLoadMore;
  final Function()? onLoginSuccess;
  final bool showPageLoadding;
  final double crossAxisSpacing, mainAxisSpacing;
  final int? crossAxisCount;
  final double preferredItemWidth;
  final bool showPCRefreshButton;
  const PageGridView({
    required this.itemBuilder,
    required this.pageController,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 16),
    this.firstRefresh = false,
    this.autoLoadMore = false,
    this.showPageLoadding = false,
    this.onLoginSuccess,
    this.crossAxisSpacing = 12,
    this.mainAxisSpacing = 12,
    this.showPCRefreshButton = true,
    this.crossAxisCount,
    this.preferredItemWidth = 180,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    final desktop = switch (defaultTargetPlatform) {
      TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => true,
      _ => false,
    };
    final edges = (padding ?? EdgeInsets.zero) + insets.copyWith(top: 0);
    // The rail and split-screen windows can shrink the grid independently of MediaQuery.
    return LayoutBuilder(builder: (context, constraints) {
      final availableWidth = constraints.maxWidth - edges.horizontal + crossAxisSpacing;
      final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);
      final itemWidth = preferredItemWidth * (1 + (textScale - 1) * .5);
      final columns = crossAxisCount ?? math.max(1, (availableWidth / (itemWidth + crossAxisSpacing)).round());
      return Obx(
        () => Stack(
          children: [
            EasyRefresh(
              header: MaterialHeader(
                processedDuration: const Duration(milliseconds: 400),
              ),
              footer: autoLoadMore
                  ? BuilderFooter(
                      triggerOffset: 32,
                      processedDuration: Duration.zero,
                      safeArea: false,
                      infiniteOffset: null,
                      clamping: true,
                      frictionFactor: kMaterialFrictionFactor,
                      builder: (context, state) {
                        // The grid already shows a spinner during the request.
                        if (state.mode != IndicatorMode.drag && state.mode != IndicatorMode.armed) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: EdgeInsets.only(bottom: insets.bottom + 8),
                          child: SizedBox(
                            width: 72,
                            child: LinearProgressIndicator(
                              minHeight: 2,
                              value: (state.offset / state.actualTriggerOffset).clamp(0.0, 1.0),
                            ),
                          ),
                        );
                      },
                    )
                  : const MaterialFooter(processedDuration: Duration(milliseconds: 400)),
              scrollController: pageController.scrollController,
              controller: pageController.easyRefreshController,
              refreshOnStart: firstRefresh,
              onLoad: pageController.canLoadMore.value ? pageController.loadData : null,
              onRefresh: pageController.refreshData,
              child: autoLoadMore
                  ? _AutoLoadGrid(
                      controller: pageController,
                      edges: edges,
                      columns: columns,
                      mainAxisSpacing: mainAxisSpacing,
                      crossAxisSpacing: crossAxisSpacing,
                      itemBuilder: itemBuilder,
                      itemCount: pageController.list.length,
                      canLoadMore: pageController.canLoadMore.value)
                  : MasonryGridView.count(
                      controller: pageController.scrollController,
                      padding: desktop &&
                              (pageController.canLoadMore.value ||
                                  (showPCRefreshButton && pageController.list.isNotEmpty))
                          ? edges.copyWith(bottom: edges.bottom + 56)
                          : edges,
                      itemCount: pageController.list.length,
                      itemBuilder: itemBuilder,
                      crossAxisCount: columns,
                      crossAxisSpacing: crossAxisSpacing,
                      mainAxisSpacing: mainAxisSpacing,
                    ),
            ),
            Positioned(
              bottom: insets.bottom + 12,
              left: 0,
              right: 0,
              child: Visibility(
                visible: desktop &&
                    !autoLoadMore &&
                    pageController.canLoadMore.value &&
                    !pageController.pageLoadding.value &&
                    !pageController.pageEmpty.value,
                child: Center(
                  child: FilledButton.tonal(
                    onPressed: pageController.loadData,
                    child: const Text("加载更多"),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: insets.bottom + 12,
              right: insets.right + 12,
              child: Visibility(
                visible: desktop &&
                    pageController.list.isNotEmpty &&
                    !pageController.pageLoadding.value &&
                    showPCRefreshButton,
                child: Center(
                  child: IconButton(
                    style: IconButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.surface,
                    ),
                    onPressed: () {
                      pageController.refreshData();
                    },
                    tooltip: '刷新',
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ),
              ),
            ),
            if (pageController.pageEmpty.value) AppEmptyWidget(onRefresh: pageController.refreshData),
            if (showPageLoadding && pageController.pageLoadding.value) const AppLoaddingWidget(),
            if (pageController.pageError.value)
              AppErrorWidget(errorMsg: pageController.errorMsg.value, onRefresh: pageController.refreshData),
          ],
        ),
      );
    });
  }
}

class _AutoLoadGrid extends StatelessWidget {
  const _AutoLoadGrid(
      {required this.controller,
      required this.edges,
      required this.columns,
      required this.mainAxisSpacing,
      required this.crossAxisSpacing,
      required this.itemBuilder,
      required this.itemCount,
      required this.canLoadMore});

  final BasePageController controller;
  final EdgeInsets edges;
  final int columns, itemCount;
  final double mainAxisSpacing, crossAxisSpacing;
  final IndexedWidgetBuilder itemBuilder;
  final bool canLoadMore;

  void _prefetch(ScrollMetrics metrics) {
    if (metrics.axis != Axis.vertical || metrics.extentAfter > 220 || metrics.pixels < metrics.minScrollExtent) return;
    if (controller.canLoadMore.value && controller.nextPageState.value == NextPageState.idle && !controller.loadding) {
      controller.loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    // When both the old and new contents fit, Flutter sends no metrics change.
    if (canLoadMore && itemCount > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || controller.isClosed || controller.scrollController.positions.length != 1) return;
        final position = controller.scrollController.position;
        if (position.hasContentDimensions && position.maxScrollExtent <= 64) _prefetch(position);
      });
    }
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (event) {
        if (event.depth == 0 && (event.scrollDelta ?? 0) > 0) _prefetch(event.metrics);
        return false;
      },
      child: CustomScrollView(
        controller: controller.scrollController,
        slivers: [
          SliverPadding(
            padding: canLoadMore ? edges.copyWith(bottom: 8) : edges,
            sliver: SliverMasonryGrid.count(
                crossAxisCount: columns,
                childCount: itemCount,
                itemBuilder: itemBuilder,
                crossAxisSpacing: crossAxisSpacing,
                mainAxisSpacing: mainAxisSpacing),
          ),
          if (canLoadMore)
            SliverToBoxAdapter(
                child: Padding(
              padding: edges.copyWith(top: 0),
              child: Center(child: Obx(() {
                final state = controller.nextPageState.value;
                if (state == NextPageState.loading) {
                  return const SizedBox(
                      height: 48,
                      child: Center(
                          child: SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.5, semanticsLabel: '正在加载更多直播'))));
                }
                return TextButton.icon(
                  onPressed: controller.loadData,
                  icon: Icon(state == NextPageState.failed ? Icons.refresh_rounded : Icons.expand_more_rounded),
                  label: Text(switch (state) {
                    NextPageState.failed => '加载失败，点击重试',
                    NextPageState.noNewItems => '继续加载',
                    _ => '加载更多',
                  }),
                );
              })),
            )),
        ],
      ),
    );
  }
}
