import 'package:material_ui/material_ui.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/url_parse.dart';
import 'package:simple_live_app/models/db/follow_user.dart' show FollowUser;
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class FollowInfoController extends BasePageController<FollowUser> {
  final Rxn<FollowUser> followUser = Rxn<FollowUser>();

  // 下拉可选标签：只包含“全部”+用户自定义标签
  final RxList<FollowUserTag> tagOptions = <FollowUserTag>[].obs;
  final Rx<FollowUserTag?> selectedTag = Rx<FollowUserTag?>(null);

  // 平台迁移预留：列出除当前平台外的其余平台
  final RxList<Site> migrationSites = <Site>[].obs;

  // 平台迁移：输入链接
  final TextEditingController migrationUrlController = TextEditingController();

  @override
  void onInit() {
    super.onInit();
    // 读取传入的 FollowUser
    final args = Get.arguments;
    if (args is FollowUser) {
      followUser.value = args;
    } else if (args is Map && args['follow'] is FollowUser) {
      followUser.value = args['follow'] as FollowUser;
    }

    _initTagOptions();
    _initMigrationSites();
  }

  void _initTagOptions() {
    final List<FollowUserTag> options = FollowService.instance.getTagOptionsWithAll();
    tagOptions.assignAll(options);

    // 设置选中项
    final current = followUser.value;
    if (current != null) {
      FollowUserTag? matched;
      for (final e in options) {
        if (e.tag == current.tag) {
          matched = e;
          break;
        }
      }
      selectedTag.value = matched ?? options.first;
    }
  }

  void _initMigrationSites() {
    final current = followUser.value;
    if (current == null) {
      migrationSites.clear();
      return;
    }
    final List<Site> all = Sites.supportSites;
    migrationSites.assignAll(
      all.where((s) => s.id != current.siteId).toList(),
    );
  }

  void changeTag(FollowUserTag newTag) {
    final current = followUser.value;
    if (current == null) return;
    FollowService.instance.setFollowTag(current, newTag);
    selectedTag.value = newTag;
    followUser.refresh();
  }

  Future<void> updateRemark(String newRemark) async {
    final current = followUser.value;
    if (current == null) return;
    current.remark = newRemark;
    await FollowService.instance.addFollow(current);
    followUser.refresh();
  }

  static int? parseWatchDuration(String value) {
    if (!RegExp(r'^\d+$').hasMatch(value)) return null;
    final seconds = int.tryParse(value);
    // Duration 内部以微秒计数，避免转换溢出。
    if (seconds == null || Duration(seconds: seconds).inSeconds != seconds) return null;
    return seconds;
  }

  Future<void> updateWatchDurationSec(int watchDurationSec) async {
    final current = followUser.value;
    if (current == null) return;
    current.watchDurationSec = watchDurationSec;
    History? followHistory = HistoryService.instance.getHistory(current.id);
    if (followHistory != null) {
      followHistory.watchDuration = current.watchDuration;
      await HistoryService.instance.addOrUpdateHistory(followHistory);
    }
    await FollowService.instance.addFollow(current);
    followUser.refresh();
  }

  bool _pasting = false;

  Future<void> pasteFromClipboard() async {
    if (isClosed || _pasting || _migrationPending || pageLoadding.value) return;
    _pasting = true;
    final before = migrationUrlController.text;
    try {
      final content = await Utils.getClipboard();
      if (content == null ||
          isClosed ||
          _migrationPending ||
          pageLoadding.value ||
          migrationUrlController.text != before) {
        return;
      }
      migrationUrlController.value =
          TextEditingValue(text: content, selection: TextSelection.collapsed(offset: content.length));
    } finally {
      _pasting = false;
    }
  }

  bool _migrationPending = false;

  Future<void> parseAndMigrate() async {
    if (_migrationPending || pageLoadding.value) return;
    _migrationPending = true;
    try {
      await _parseAndMigrate(migrationUrlController.text.trim());
    } catch (error) {
      if (!isClosed) handleError(error);
    } finally {
      _migrationPending = false;
    }
  }

  Future<void> _parseAndMigrate(String url) async {
    if (url.isEmpty) {
      SmartDialog.showToast('链接不能为空');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await UrlParse.instance.parse(url);
    if (isClosed) return;
    if (result.isEmpty || result.first == '') {
      SmartDialog.showToast('无法解析此链接');
      return;
    }
    final String newRoomId = result.first as String;
    final Site newSite = result[1] as Site;

    final current = followUser.value;
    if (current == null) return;

    // 防呆
    bool contain = FollowService.instance.getFollowExist("${newSite.id}_$newRoomId");
    if (contain == true) {
      SmartDialog.showToast('目标主播已关注，无需迁移');
      return;
    }

    final confirmed = await Utils.showAlertDialog(
      '从：${Sites.allSites[current.siteId]?.name ?? current.siteId}  房间号：${current.roomId}\n'
      '到：${newSite.name}  房间号：$newRoomId',
      title: '确认迁移',
    );
    if (!confirmed || isClosed) return;

    await _migrateTo(newSite, newRoomId);
    if (isClosed) return;
    migrationUrlController.clear();
    SmartDialog.showToast('迁移成功');
  }

  @override
  Future<void> refreshData() async {
    final current = followUser.value;
    final site = Sites.allSites[current?.siteId];
    if (isClosed || _migrationPending || pageLoadding.value || current == null || site == null) return;
    pageLoadding.value = true;
    try {
      await _migrateTo(site, current.roomId);
      if (!isClosed) SmartDialog.showToast('已刷新用户信息');
    } catch (error) {
      if (!isClosed) handleError(error);
    } finally {
      if (!isClosed) pageLoadding.value = false;
    }
  }

  @override
  void onClose() {
    migrationUrlController.dispose();
    super.onClose();
  }

  Future<void> _migrateTo(Site targetSite, String targetRoomId) async {
    final current = followUser.value;
    if (current == null) return;
    // 获取目标直播间详细信息 用于更新主播名和头像
    LiveRoomDetail detail = await targetSite.liveSite.getRoomDetail(roomId: targetRoomId);
    // Leaving the page while fetching must not begin a destructive migration.
    if (isClosed || !identical(followUser.value, current)) return;
    // 复制并更新关键信息
    final FollowUser newFollow = FollowUser(
        id: '${targetSite.id}_$targetRoomId',
        roomId: targetRoomId,
        siteId: targetSite.id,
        userName: detail.userName,
        face: detail.userAvatar,
        addTime: current.addTime,
        syncDuration: current.syncDuration,
        lastWatchTime: current.lastWatchTime,
        watchDurationSec: current.watchDurationSec,
        tag: current.tag,
        remark: current.remark,
        romanName: current.romanName)
      ..liveStatus.value = current.liveStatus.value;

    // 替换关注
    await FollowService.instance.removeFollowUser(current.id);
    await FollowService.instance.addFollow(newFollow);

    // 更新关注同时 更新历史记录数据
    History? oldHistory = HistoryService.instance.getHistory(current.id);
    // null直接生成
    if (oldHistory != null) {
      await HistoryService.instance.delHistory(oldHistory.id);
    }
    final History newHistory = History(
      id: '${targetSite.id}_$targetRoomId',
      roomId: targetRoomId,
      siteId: targetSite.id,
      userName: detail.userName,
      face: detail.userAvatar,
      watchDuration: newFollow.watchDuration,
      syncDuration: oldHistory?.syncDuration ?? newFollow.syncDuration,
      updateTime: DateTime.now(),
    );
    await HistoryService.instance.addOrUpdateHistory(newHistory);

    // 刷新本地数据并更新UI
    await FollowService.instance.loadData(updateStatus: false);
    if (isClosed) return;
    followUser.value = newFollow;
    _initMigrationSites();
  }
}
