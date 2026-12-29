import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/modules/follow_user/follow_app_setting/follow_app_settings_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/home/site_tabs.dart';
import 'package:simple_live_app/modules/search/search_controller.dart';
import 'package:simple_live_app/modules/search/search_page.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/follow_user_card.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {
    siteSort.assignAll(['huya', 'douyu', 'bilibili', 'douyin']);
  }
}

class _Search extends AppSearchController {
  String? submitted;
  @override
  void doSearch() => submitted = searchController.text;
}

class _Follows extends FollowService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}

  @override
  void updateFollowTagOrder(FollowUserTag oldTag, FollowUserTag newTag) {
    followTagList.remove(oldTag);
    followTagList.add(newTag);
    followTagList.sort((a, b) => a.id.compareTo(b.id));
  }
}

FollowUser _user() => FollowUser(
      id: 'huya_1',
      roomId: '1',
      siteId: 'huya',
      userName: '长名称' * 12,
      face: '',
      tag: '游戏',
      addTime: DateTime(2025),
    );

void _screen(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _largeText(BuildContext context, Widget? child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
      child: child!,
    );

void main() {
  tearDown(() => Get.reset());

  testWidgets('280 宽带返回按钮和双倍字体的搜索页可以选主播、提交、清空', (tester) async {
    _screen(tester, const Size(280, 640));
    Get.put<AppSettingsController>(_Settings());
    final search = _Search();
    Get.put<AppSearchController>(search);
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      builder: _largeText,
      home: const Scaffold(body: Text('首页')),
    ));
    Navigator.of(tester.element(find.text('首页'))).push(MaterialPageRoute<void>(builder: (_) => const SearchPage()));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.enterText(find.byType(TextField), '游戏直播');
    await tester.pump();
    expect(tester.getSize(find.byType(TextField)).width, greaterThanOrEqualTo(60));
    await tester.tap(find.byTooltip('搜索类型，当前房间'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '主播'));
    await tester.pumpAndSettle();
    expect(search.searchMode.value, 1);
    expect(search.submitted, '游戏直播');
    await tester.enterText(find.byType(TextField), '另一个主播');
    await tester.tap(find.byTooltip('搜索'));
    expect(search.submitted, '另一个主播');
    await tester.tap(find.byTooltip('清空输入'));
    await tester.pump();
    expect(search.searchController.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('小横屏给侧栏让位后仍可切换平台和打开搜索', (tester) async {
    _screen(tester, const Size(320, 260));
    Get.put<AppSettingsController>(_Settings());
    final tabs = TabController(length: 4, vsync: tester);
    addTearDown(tabs.dispose);
    bool opened = false;
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: Row(children: [
        const SizedBox(width: 74),
        Expanded(
            child: SitePage(
          controller: tabs,
          title: '热门直播',
          pageBuilder: (site) => Center(child: Text(site)),
          onSearch: () => opened = true,
        )),
      ]),
    ));
    await tester.tap(find.byType(Image).at(1));
    await tester.pumpAndSettle();
    expect(find.text('douyu'), findsOneWidget);
    await tester.tap(find.byTooltip('搜索'));
    expect(opened, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('放大字体后关注网格减少列数，紧凑行的状态不再挤占主播名', (tester) async {
    _screen(tester, const Size(320, 900));
    final user = _user()..online.value = 123456789;
    user.liveStatus.value = 2;
    final data = BasePageController<FollowUser>()..list.assignAll([user, user]);
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      builder: _largeText,
      home: Scaffold(
          body: Column(children: [
        SizedBox(width: 220, child: FollowUserItem(item: user, onRemove: () {})),
        Expanded(
            child: PageGridView(
          pageController: data,
          itemBuilder: (_, i) => FollowUserCard(data.list[i]),
        )),
      ])),
    ));
    await tester.pumpAndSettle();
    final cards = find.byType(FollowUserCard);
    expect(cards, findsNWidgets(2));
    expect(tester.getTopLeft(cards.first).dy, lessThan(tester.getTopLeft(cards.last).dy));
    expect(tester.getTopLeft(find.text('直播中')).dy, greaterThan(tester.getTopLeft(find.text(user.userName).first).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('从全部打开标签设置会选中主播原来的标签', (tester) async {
    final controller = FollowUserController();
    final tag = FollowUserTag(id: 'a0', tag: '游戏', userId: ['huya_1']);
    controller.tagList.add(tag);
    await tester.pumpWidget(GetMaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: const Scaffold(),
    ));
    controller.setFollowTagDialog(_user());
    await tester.pumpAndSettle();
    final group = tester.widget<RadioGroup<FollowUserTag>>(find.byType(RadioGroup<FollowUserTag>));
    expect(group.groupValue, same(tag));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换关注筛选会清掉空页面，刷新仍遵守隐藏离线设置', (_) async {
    final settings = Get.put<AppSettingsController>(_Settings());
    final service = Get.put<FollowService>(_Follows());
    final user = _user()..liveStatus.value = 1;
    service.followList.add(user);
    service.notLiveList.add(user);
    final controller = FollowUserController();
    controller.setFilterMode(controller.tagList[1]);
    expect(controller.pageEmpty.value, isTrue);
    controller.setFilterMode(controller.tagList[0]);
    expect(controller.pageEmpty.value, isFalse);
    settings.hideOfflineFollow.value = true;
    expect((await controller.getData(1, 24)).items, isEmpty);
    controller.setFilterMode(controller.tagList[2]);
    expect(controller.list.single, same(user));
  });

  testWidgets('标签向下移动到末尾后保留筛选，删除所选标签后恢复全部', (_) async {
    Get.put<AppSettingsController>(_Settings());
    final service = Get.put<FollowService>(_Follows());
    service.followTagList.assignAll([
      FollowUserTag(id: 'a0', tag: '游戏', userId: []),
      FollowUserTag(id: 'a1', tag: '音乐', userId: []),
      FollowUserTag(id: 'a2', tag: '绘画', userId: []),
    ]);
    final feed = FollowUserController()..updateTagList();
    feed.filterMode.value = feed.tagList[3];
    final manager = FollowAppSettingsController()..updateTagList();
    manager.updateTagOrder(0, 2);
    expect(manager.userTagList.map((tag) => tag.tag), ['音乐', '绘画', '游戏']);
    feed.updateTagList();
    expect(feed.filterMode.value, same(feed.tagList.last));
    service.followTagList.removeLast();
    feed.updateTagList();
    expect(feed.filterMode.value.tag, '全部');
  });
}
