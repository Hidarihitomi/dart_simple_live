import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/follow_user/follow_info_setting/follow_info_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Follows extends FollowService {
  Completer<void>? pendingLoad;
  int loads = 0;
  int filters = 0;
  final writes = <String>[];

  @override
  // ignore: must_call_super
  Future<void> onInit() async {}

  @override
  Future<void> loadData({bool updateStatus = true, int? cycle}) async {
    loads++;
    if (pendingLoad != null) await pendingLoad!.future;
  }

  @override
  void filterDataByTag(FollowUserTag tag, {bool hideOffline = false}) {
    filters++;
    super.filterDataByTag(tag, hideOffline: hideOffline);
  }

  @override
  Future<void> removeFollowUser(String id) async => writes.add('remove:$id');

  @override
  Future<void> addFollow(FollowUser follow) async => writes.add('add:${follow.id}');
}

class _Histories extends HistoryService {
  final writes = <String>[];
  @override
  History? getHistory(String id) => null;
  @override
  Future<void> addOrUpdateHistory(History history) async => writes.add(history.id);
}

class _Feed extends FollowUserController {
  final failures = <Object>[];
  @override
  void handleError(Object exception, {bool showPageError = false}) {
    failures.add(exception);
    if (showPageError) {
      pageError.value = true;
      errorMsg.value = exception.toString();
    }
  }
}

class _Info extends FollowInfoController {
  final failures = <Object>[];
  @override
  void handleError(Object exception, {bool showPageError = false}) => failures.add(exception);
}

class _Site extends LiveSite {
  final pending = Completer<LiveRoomDetail>();
  int calls = 0;
  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) {
    calls++;
    return pending.future;
  }
}

FollowUser _user() =>
    FollowUser(id: 'huya_42', roomId: '42', siteId: 'huya', userName: '原主播', face: '', addTime: DateTime(2026));

LiveRoomDetail _detail() => LiveRoomDetail(
    roomId: '42', title: '', cover: '', userName: '新主播', userAvatar: '', online: 1, status: true, url: '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Follows service;
  late _Histories histories;
  late Site original;
  late _Site api;

  setUp(() {
    Get.testMode = true;
    Get.put<AppSettingsController>(_Settings());
    service = Get.put<FollowService>(_Follows()) as _Follows;
    histories = Get.put<HistoryService>(_Histories()) as _Histories;
    original = Sites.allSites['huya']!;
    api = _Site();
    Sites.allSites['huya'] =
        Site(id: original.id, name: original.name, logo: original.logo, iconData: original.iconData, liveSite: api);
  });
  tearDown(() async {
    Sites.allSites['huya'] = original;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    Get.reset();
  });

  test('关注刷新在等待期间重复点击只启动一次请求', () async {
    service.pendingLoad = Completer<void>();
    final controller = _Feed();
    final first = controller.refreshData();
    final second = controller.refreshData();
    final count = service.loads;
    service.pendingLoad!.complete();
    await Future.wait([first, second]);
    expect(count, 1);
    expect(service.filters, 1);
    controller.onDelete();
  });

  test('关注刷新失败进入可重试错误状态，不外抛异步异常', () async {
    service.pendingLoad = Completer<void>();
    final controller = _Feed();
    final refresh = controller.refreshData();
    final result = expectLater(refresh, completes);
    service.pendingLoad!.completeError(StateError('offline'));
    await result;
    expect(controller.failures, hasLength(1));
    expect(controller.pageError.value, isTrue);
    expect(controller.loadding, isFalse);
    service.pendingLoad = null;
    service.followList.add(_user());
    await controller.refreshData();
    expect(controller.pageError.value, isFalse);
    expect(controller.list.single.id, 'huya_42');
    controller.onDelete();
  });

  test('关注刷新失败保留已有列表，后续刷新仍可执行', () async {
    service.followList.add(_user());
    final controller = _Feed();
    await controller.refreshData();
    service.pendingLoad = Completer<void>();
    final refresh = controller.refreshData();
    final result = expectLater(refresh, completes);
    service.pendingLoad!.completeError(StateError('offline'));
    await result;
    expect(controller.list.single.id, 'huya_42');
    expect(controller.pageError.value, isFalse);
    expect(controller.failures, hasLength(1));
    controller.onDelete();
  });

  test('离开关注页后晚到的刷新不修改标签或过滤状态', () async {
    service.pendingLoad = Completer<void>();
    final controller = _Feed();
    final refresh = controller.refreshData();
    controller.onDelete();
    service.followTagList.add(FollowUserTag(id: 'music', tag: '音乐', userId: []));
    service.pendingLoad!.complete();
    await refresh;
    expect(controller.userTagList, isEmpty);
    expect(service.filters, 0);
  });

  test('离开关注页后刷新失败也不外抛或显示提示', () async {
    service.pendingLoad = Completer<void>();
    final controller = _Feed();
    final refresh = controller.refreshData();
    final result = expectLater(refresh, completes);
    controller.onDelete();
    service.pendingLoad!.completeError(StateError('offline'));
    await result;
    expect(controller.failures, isEmpty);
  });

  test('关注详情剪贴板晚到不得覆盖用户刚编辑的迁移链接', () async {
    final clipboard = Completer<Object?>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) => call.method == 'Clipboard.getData' ? clipboard.future : Future.value());
    final controller = _Info();
    controller.migrationUrlController.text = '旧输入';
    final paste = controller.pasteFromClipboard();
    controller.migrationUrlController.text = '手动编辑的新链接';
    clipboard.complete({'text': '剪贴板的旧链接'});
    await paste;
    expect(controller.migrationUrlController.text, '手动编辑的新链接');
    controller.onDelete();
  });

  test('关注详情快速连续粘贴只读取一次，成功后光标位于末尾', () async {
    final clipboard = Completer<Object?>();
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) {
      if (call.method != 'Clipboard.getData') return Future.value();
      calls++;
      return clipboard.future;
    });
    final controller = _Info();
    final first = controller.pasteFromClipboard();
    final second = controller.pasteFromClipboard();
    clipboard.complete({'text': 'https://www.huya.com/42'});
    await Future.wait([first, second]);
    expect(calls, 1);
    expect(controller.migrationUrlController.selection.baseOffset, controller.migrationUrlController.text.length);
    controller.onDelete();
  });

  test('详情刷新网络晚到时页面已退出，不再删除或重写关注与历史', () async {
    final controller = _Info()..followUser.value = _user();
    final refresh = controller.refreshData();
    expect(api.calls, 1);
    controller.onDelete();
    api.pending.complete(_detail());
    await refresh;
    expect(service.writes, isEmpty);
    expect(histories.writes, isEmpty);
    expect(controller.followUser.value!.userName, '原主播');
    expect(controller.failures, isEmpty);
  });

  test('详情刷新退出后网络失败不显示失效页面提示', () async {
    final controller = _Info()..followUser.value = _user();
    final refresh = controller.refreshData();
    controller.onDelete();
    api.pending.completeError(StateError('timeout'));
    await refresh;
    expect(controller.failures, isEmpty);
    expect(service.writes, isEmpty);
  });

  test('详情刷新快速双击只发起一次网络请求', () async {
    final controller = _Info()..followUser.value = _user();
    final first = controller.refreshData();
    final second = controller.refreshData();
    api.pending.completeError(StateError('timeout'));
    await Future.wait([first, second]);
    expect(api.calls, 1);
    expect(controller.failures, hasLength(1));
    expect(controller.pageLoadding.value, isFalse);
    controller.onDelete();
  });
}
