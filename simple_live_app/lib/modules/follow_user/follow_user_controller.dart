// ignore_for_file: invalid_use_of_protected_member

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';

class FollowUserController extends BasePageController<FollowUser> {
  StreamSubscription<dynamic>? onUpdatedIndexedStream;
  StreamSubscription<dynamic>? onUpdatedListStream;

  /// 0:全部 1:直播中 2:未直播
  var filterMode = FollowUserTag(id: "0", tag: "全部", userId: []).obs;
  RxList<FollowUserTag> tagList = [
    FollowUserTag(id: "0", tag: "全部", userId: []),
    FollowUserTag(id: "1", tag: "直播中", userId: []),
    FollowUserTag(id: "2", tag: "未开播", userId: []),
  ].obs;

  // 用户自定义标签
  RxList<FollowUserTag> userTagList = <FollowUserTag>[].obs;

  // 用户自定义显示顺序 - default：watchDuration
  Rx<SortMethod> sortMethod = SortMethod.watchDuration.obs;

  // 排序方式
  var sortMap = {
    SortMethod.watchDuration: "观看时长",
    SortMethod.siteId: "直播平台",
    SortMethod.recently: "最近添加",
    SortMethod.userNameASC: "用户名A-Z",
    SortMethod.userNameDESC: "用户名Z-A",
    SortMethod.tag: "自定义标签",
  };

  // 关注列表样式
  var followStyleMap = {true: "紧凑模式", false: "卡片模式"};

  @override
  void onInit() {
    onUpdatedIndexedStream = EventBus.instance.listen(
      EventBus.kBottomNavigationBarClicked,
      (index) {
        if (index == 1) {
          scrollToTopOrRefresh();
        }
      },
    );
    onUpdatedListStream = FollowService.instance.updatedListStream.listen(
      (event) {
        updateTagList();
        filterData();
      },
    );

    sortMethod = AppSettingsController.instance.followSortMethod;
    super.onInit();
  }

  @override
  Future refreshData() async {
    if (isClosed || loadding) return;
    // Service refresh starts before BasePageController's request guard.
    loadding = true;
    pageLoadding.value = list.isEmpty;
    try {
      await FollowService.instance.loadData();
      if (isClosed) return;
      updateTagList();
      await super.refreshData();
    } catch (error) {
      if (!isClosed) handleError(error, showPageError: list.isEmpty);
    } finally {
      if (!isClosed) {
        loadding = false;
        pageLoadding.value = false;
      }
    }
  }

  @override
  Future<PageData<FollowUser>> getData(int page, int pageSize) async {
    return PageData(_filteredUsers());
  }

  List<FollowUser> _filteredUsers() {
    final service = FollowService.instance;
    service.filterDataByTag(filterMode.value, hideOffline: AppSettingsController.instance.hideOfflineFollow.value);
    return service.curTagFollowList.toList();
  }

  void updateTagList() {
    userTagList.assignAll(FollowService.instance.followTagList);
    final selected = filterMode.value;
    tagList.assignAll([...tagList.take(3), ...userTagList]);
    // Reordering changes the tag id. Renaming preserves its id.
    filterMode.value = tagList.firstWhereOrNull((item) => item.id == selected.id) ??
        tagList.firstWhereOrNull((item) => item.tag == selected.tag) ??
        tagList.first;
  }

  // 数据清洗：不关心中间 data_flow，最终由filterData决定显示数据
  void filterData() {
    list.assignAll(_filteredUsers());
    pageEmpty.value = list.isEmpty;
  }

  // 用户自定义关注样式
  Future<void> showFollowStyleDialog() async {
    var res = await Utils.showMapOptionDialog(
      title: "关注样式切换",
      followStyleMap,
      AppSettingsController.instance.followStyleNotGrid.value,
    );
    if (res != null) {
      AppSettingsController.instance.setFollowStyleNotGrid(res);
    }
  }

  // 用户自定义顺序dialog
  Future<void> showSortDialog() async {
    var res = await Utils.showMapOptionDialog(sortMap, sortMethod.value, title: "排序方式");
    if (res != null) {
      sortMethod.value = res;
      AppSettingsController.instance.setFollowSortMethod(sortMethod.value);
      FollowService.instance.liveListSort();
      filterData();
    }
  }

  void setFilterMode(FollowUserTag tag) {
    filterMode.value = tag;
    filterData();
  }

  void removeFollow(FollowUser follow) async {
    var result = await Utils.showAlertDialog("确定要取消关注${follow.userName}吗?", title: "取消关注");
    if (!result) {
      return;
    }
    // 取消关注同时删除标签内的 userId
    if (follow.tag != "全部") {
      var tag = tagList.firstWhereOrNull((tag) => tag.tag == follow.tag);
      if (tag != null) {
        tag.userId.remove(follow.id);
        updateTag(tag);
      }
    }
    await FollowService.instance.removeFollowUser(follow.id);
    filterData();
  }

  Future<void> updateFollow(FollowUser follow) async {
    await FollowService.instance.addFollow(follow);
  }

  void setFollowTag(FollowUser follow, FollowUserTag targetTag) {
    FollowService.instance.setFollowTag(follow, targetTag);
    filterData();
  }

  Future<void> updateTag(FollowUserTag followUserTag) async {
    await FollowService.instance.updateFollowUserTag(followUserTag);
  }

  Future<void> showBottomMenu(FollowUser item) async {
    final setTag = await Utils.showBottomSheet<bool>(
      title: item.userName,
      wrapContent: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Remix.price_tag_3_line),
            title: const Text('设置标签'),
            onTap: () => Get.back(result: true),
          ),
          ListTile(
            leading: const Icon(Remix.information_line),
            title: const Text('查看详情'),
            onTap: () => Get.back(result: false),
          ),
        ],
      ),
    );
    if (setTag == null || isClosed) return;
    if (setTag) {
      setFollowTagDialog(item);
    } else {
      AppNavigator.toFollowInfo(item);
    }
  }

  Future<void> setFollowTagDialog(FollowUser follow) async {
    final options = [tagList.first, ...tagList.skip(3)];
    final initial = options.firstWhereOrNull((tag) => tag.tag == follow.tag) ?? options.first;
    final selected = initial.obs;
    final initialKey = GlobalKey();
    final choices = Obx(() => RadioGroup<FollowUserTag>(
          groupValue: selected.value,
          onChanged: (value) {
            if (value != null) selected.value = value;
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final tag in options)
                RadioListTile<FollowUserTag>(
                  key: tag == initial ? initialKey : null,
                  title: Text(tag.tag),
                  value: tag,
                  selected: tag == selected.value,
                  controlAffinity: ListTileControlAffinity.trailing,
                ),
            ],
          ),
        ));
    final actions = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(children: [
        Expanded(child: TextButton(onPressed: () => Get.back(), child: const Text('取消'))),
        const SizedBox(width: 8),
        Expanded(child: FilledButton(onPressed: () => Get.back(result: selected.value), child: const Text('确定'))),
      ]),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = initialKey.currentContext;
      if (context != null) Scrollable.ensureVisible(context, alignment: .5);
    });
    final result = await showCouiBottomSheet<FollowUserTag>(
      Get.context!,
      title: '设置标签',
      footer: actions,
      child: SingleChildScrollView(child: choices),
    );
    if (result != null && !isClosed && result.tag != follow.tag) setFollowTag(follow, result);
  }

  @override
  void onClose() {
    onUpdatedIndexedStream?.cancel();
    onUpdatedListStream?.cancel();
    super.onClose();
  }
}
