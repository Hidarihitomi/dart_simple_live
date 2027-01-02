import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/follow_user/follow_app_setting/follow_app_settings_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_info_setting/follow_info_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_info_setting/follow_info_page.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _Settings extends AppSettingsController {
  @override
  void setFollowSortMethod(SortMethod e) => followSortMethod.value = e;

  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Service extends FollowService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}

  @override
  bool getFollowExist(String id) => false;

  @override
  Future<void> addFollowUserTag(String tag) async {
    followTagList.add(FollowUserTag(id: 'a1', tag: tag, userId: []));
  }

  @override
  Future<void> addFollow(FollowUser follow) async {}
}

FollowUser _user(String site, String room) => FollowUser(
    id: site + room,
    roomId: room,
    siteId: site,
    userName: '长昵称' * 10,
    tag: '音乐',
    remark: '原备注',
    face: '',
    addTime: DateTime(2026));

Future<void> _show(WidgetTester tester, Size size, {Widget home = const Scaffold()}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(GetMaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!),
      home: home));
  await tester.pumpAndSettle();
  Get.testMode = true;
  Get.put<AppSettingsController>(_Settings());
  Get.put<FollowService>(_Service());
}

void main() {
  tearDown(() => Get.reset());

  testWidgets('自定义标签切换排序后，全部和直播中也按新顺序显示', (tester) async {
    await _show(tester, const Size(420, 800));
    final controller = FollowUserController();
    final older = _user('huya', '1')
      ..addTime = DateTime(2025)
      ..watchDurationSec = 100
      ..liveStatus.value = 2;
    final newer = _user('huya', '2')..liveStatus.value = 2;
    FollowService.instance.followList.assignAll([older, newer]);
    FollowService.instance.liveListSort();
    controller.setFilterMode(FollowUserTag(id: 'a1', tag: '音乐', userId: [older.id, newer.id]));
    expect(controller.list.first, same(older));
    final dialog = controller.showSortDialog();
    await tester.pumpAndSettle();
    await tester.tap(find.text('最近添加'));
    await tester.pumpAndSettle();
    await dialog;
    expect(controller.list.first, same(newer));
    for (final tag in controller.tagList.take(2)) {
      controller.setFilterMode(tag);
      expect(controller.list.map((user) => user.roomId), ['2', '1'], reason: tag.tag);
    }
  });

  testWidgets('矮横屏从关注长按菜单进入标签选择，保留预选并允许取消', (tester) async {
    await _show(tester, const Size(480, 160));
    final controller = FollowUserController();
    final music = FollowUserTag(id: 'a1', tag: '音乐', userId: []);
    for (var i = 0; i < 20; i++) {
      controller.tagList.add(FollowUserTag(id: 'test$i', tag: '长标签' * 10, userId: []));
    }
    controller.tagList.add(music);
    controller.showBottomMenu(_user('huya', '123'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('设置标签'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<RadioGroup<FollowUserTag>>(find.byType(RadioGroup<FollowUserTag>)).groupValue, same(music));
    expect(find.text('音乐').hitTestable(), findsOneWidget);
    for (final label in ['取消', '确定']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
      final rect = tester.getRect(find.text(label));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(160));
    }
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(CouiBottomSheet), findsNothing);
    controller.showSortDialog();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('自定义标签'));
    await tester.pumpAndSettle();
    expect(find.text('自定义标签').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('标签管理在极矮横屏滚动，键盘弹出拒绝空白、系统标签和重名', (tester) async {
    await _show(tester, const Size(480, 110));
    final controller = Get.put(FollowAppSettingsController());
    FollowService.instance.followTagList.add(FollowUserTag(id: 'a0', tag: '音乐', userId: []));
    controller.updateTagList();
    controller.showTagsManager();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('添加标签'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(280, 460);
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    for (final name in ['   ', ' 全部 ', '直播中', '未开播', ' 音乐 ']) {
      await tester.enterText(find.byType(TextField), name);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    }
    await tester.enterText(find.byType(TextField), ' 绘画 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(controller.userTagList.map((tag) => tag.tag), ['音乐', '绘画']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('迁移后关注详情的平台与房间号同时更新，可以清空旧备注', (tester) async {
    await _show(tester, const Size(280, 640));
    final controller = Get.put(FollowInfoController());
    controller.followUser.value = _user('huya', '1');
    Get.to(() => const FollowInfoPage());
    await tester.pumpAndSettle();
    expect(find.textContaining('虎牙直播'), findsOneWidget);
    controller.followUser.value = _user('douyu', '2');
    await tester.pumpAndSettle();
    expect(find.textContaining('斗鱼直播'), findsOneWidget);
    expect(find.textContaining('虎牙直播'), findsNothing);
    await tester.tap(find.text('修改备注'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(controller.followUser.value!.remark, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('超长房间号在小横屏确认迁移时可滚动查看和安全取消', (tester) async {
    await _show(tester, const Size(440, 200));
    final controller = Get.put(FollowInfoController());
    controller.followUser.value = _user('huya', '1234567890' * 5);
    controller.migrationUrlController.text = 'https://www.douyu.com/123456789';
    final result = controller.parseAndMigrate();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await result;
    expect(controller.followUser.value!.siteId, 'huya');
    expect(controller.migrationUrlController.text, isNotEmpty);
    expect(tester.takeException(), isNull);
  });
}
