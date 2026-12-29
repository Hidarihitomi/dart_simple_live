import 'package:material_ui/material_ui.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:fractional_indexing_dart/fractional_indexing_dart.dart';
import 'package:get/get.dart' hide Condition;
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/extensions/duration_2_str_utils.dart';
import 'package:simple_live_app/app/utils/dynamic_filter.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/history_service.dart';

class FollowAppSettingsController extends BaseController {
  final appC = Get.find<AppSettingsController>();

  // 用户自定义标签
  RxList<FollowUserTag> userTagList = <FollowUserTag>[].obs;

  // 用户自定义条件
  Rx<int> takeLast = 15.obs;
  Rx<int> minutes = 30.obs;

  @override
  void onInit() {
    updateTagList();
    super.onInit();
  }

  // 修改用户自定义关注设置
  void setFollowSetting(bool hideOfflineFollow) {
    appC.setHideOfflineFollow(hideOfflineFollow);
    EventBus.instance.emit(Constant.kUpdateFollow, 0);
  }

  // 修改隐藏快速取关按钮
  void setRemoveFollowButton(bool hideFollowCardRemoveButton) {
    appC.setHideRemoveFollowButton(hideFollowCardRemoveButton);
  }

  // 标签管理
  void updateTagList() {
    userTagList.assignAll(FollowService.instance.followTagList);
    // 修改tag 通知 follo_user_controller 数据更新
    EventBus.instance.emit(Constant.kUpdateFollow, 0);
  }

  Future removeTag(FollowUserTag tag) async {
    await FollowService.instance.removeFollowUserTag(tag);
    updateTagList();
    Log.i('删除tag${tag.tag}');
  }

  Future<void> addTag(String tag) async {
    await FollowService.instance.addFollowUserTag(tag);
    updateTagList();
  }

  Future<void> updateTag(FollowUserTag followUserTag) async {
    await FollowService.instance.updateFollowUserTag(followUserTag);
  }

  Future<void> updateTagName(FollowUserTag followUserTag, String newTagName) async {
    // 未操作
    if (followUserTag.tag == newTagName) {
      return;
    }
    // 避免重名
    if (userTagList.any((item) => item.tag == newTagName)) {
      SmartDialog.showToast("标签名重复，修改失败");
      return;
    }
    await FollowService.instance.updateTagName(followUserTag, newTagName);
    SmartDialog.showToast("标签名修改成功");
    updateTagList();
  }

  void updateTagOrder(int oldIndex, int newIndex) {
    // onReorderItem already reports the destination after removal.
    if (newIndex == oldIndex) return;
    final item = userTagList.removeAt(oldIndex);
    String newTagKey = FractionalIndexing.generateKeyBetween(newIndex > 0 ? userTagList[newIndex - 1].id : null,
        newIndex < userTagList.length ? userTagList[newIndex].id : null);
    final newTag = FollowUserTag(id: newTagKey, tag: item.tag, userId: item.userId);
    FollowService.instance.updateFollowTagOrder(item, newTag);
    updateTagList();
  }

  Future<void> followDataCheck() async {
    await FollowService.instance.followUserAllDataCheck();
    SmartDialog.showToast("数据校准完成");
  }

  void showTagsManager() {
    Utils.showBottomSheet(
      title: '标签管理',
      child: Obx(() => ReorderableListView.builder(
            header: ListTile(
              title: const Text('添加标签'),
              leading: const Icon(Icons.add_rounded),
              onTap: () => editTagDialog('添加标签'),
            ),
            padding: const EdgeInsets.only(bottom: 12),
            buildDefaultDragHandles: false,
            itemCount: userTagList.length,
            itemBuilder: (context, index) {
              final item = userTagList[index];
              void edit() => editTagDialog('修改标签', followUserTag: item);
              return ListTile(
                key: ValueKey(item.id),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                horizontalTitleGap: 8,
                title: Text(item.tag),
                onTap: edit,
                onLongPress: edit,
                leading: IconButton(
                  tooltip: '删除标签',
                  icon: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
                  onPressed: () => removeTag(item),
                ),
                trailing: ReorderableDragStartListener(
                  index: index,
                  child: const SizedBox.square(
                      dimension: 48, child: Icon(Icons.drag_handle_rounded, semanticLabel: '拖动排序')),
                ),
              );
            },
            onReorderItem: updateTagOrder,
          )),
    );
  }

  Future<void> editTagDialog(String title, {FollowUserTag? followUserTag}) async {
    final result = await Utils.showEditTextDialog(
      followUserTag?.tag ?? '',
      title: title,
      hintText: '标签名称',
      validate: (value) {
        final name = value.trim();
        return name.isNotEmpty &&
            !const {'全部', '直播中', '未开播'}.contains(name) &&
            !userTagList.any((tag) => tag != followUserTag && tag.tag == name);
      },
    );
    if (result == null || isClosed) return;
    if (followUserTag == null) {
      await addTag(result.trim());
    } else {
      await updateTagName(followUserTag, result.trim());
    }
  }

  // 关注清理功能
  Future<void> cleanFollow(List<FollowUser> cleanPool) async {
    if (cleanPool.isEmpty) {
      SmartDialog.showToast("没有需要清理的用户");
      return;
    }
    SmartDialog.showLoading(msg: "清理中");
    for (var follow in cleanPool) {
      // 取消关注同时删除标签内的 userId
      if (follow.tag != "全部") {
        var tag = userTagList.firstWhere((tag) => tag.tag == follow.tag);
        tag.userId.remove(follow.id);
        await updateTag(tag);
      }
      await FollowService.instance.removeFollowUser(follow.id);
    }
    SmartDialog.dismiss();
    EventBus.instance.emit(Constant.kUpdateFollow, 0);
    SmartDialog.showToast("清理完成");
  }

  List<FollowUser> buildAutoCleanPool() {
    var followList = FollowService.instance.followList;
    var histories = HistoryService.instance.getHistories();
    if (histories.isEmpty || followList.isEmpty) return [];
    // 筛选出历史记录里已关注的
    final followedIds = followList.map((follow) => follow.id).toSet(); // set性能略优
    final followedHistories = histories.where((history) => followedIds.contains(history.id)).toList();
    if (followedHistories.isEmpty) return [];

    List<Condition> conditions = [
      // Condition('siteId', FilterOperator.equals, Constant.kBiliBili),
      Condition(
        'watchDuration',
        FilterOperator.lessThan,
        Duration(minutes: minutes.value),
        comparableValueProvider: (watchDuration) {
          if (watchDuration is String) {
            return watchDuration.toDuration();
          }
          return null;
        },
      ),
    ];
    // 根据动态条件筛选出需要清理的 关注id
    final df = dynamicFilter(followedHistories, conditions, takeLast: takeLast.value);
    final uidsToClean = df.map((history) => history.id).toSet();

    final autoCleanPool = followList.where((follow) => uidsToClean.contains(follow.id)).toList();
    return autoCleanPool;
  }
}
