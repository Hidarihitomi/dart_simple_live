import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';
import 'package:simple_live_app/modules/category/category_list_view.dart';
import 'package:simple_live_app/modules/home/site_tabs.dart';
import 'package:simple_live_app/modules/search/search_controller.dart';
import 'package:simple_live_app/modules/search/search_page.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/follow_user_card.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_core/simple_live_core.dart';

// The widget tests do not initialize storage or contact a streaming site.
class _Settings extends AppSettingsController {
  @override
  // Production initialization requires the persisted settings database.
  // ignore: must_call_super
  Future<void> onInit() async {
    siteSort.assignAll(['huya', 'douyu', 'bilibili', 'douyin']);
  }
}

class _Categories extends CategoryListController {
  _Categories() : super(Sites.allSites['huya']!);

  @override
  Future<PageData<AppLiveCategory>> getData(int page, int pageSize) async => PageData([
        AppLiveCategory(
          id: 'a',
          name: '热门分区',
          children: List.generate(20, (i) => LiveSubCategory(id: '$i', name: '分区$i', parentId: 'a')),
        ),
      ]);
}

class _Search extends AppSearchController {
  String? submitted;

  @override
  void doSearch() {
    submitted = searchController.text;
  }
}

void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 680);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  tearDown(() => Get.reset());

  testWidgets('平台切换遵循自定义排序，转为横屏时保留当前平台', (tester) async {
    _phone(tester);
    Get.put<AppSettingsController>(_Settings());
    final tabs = TabController(length: Sites.supportSites.length, vsync: tester);
    addTearDown(tabs.dispose);
    bool opened = false;
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: SitePage(
        controller: tabs,
        title: '热门直播',
        pageBuilder: (id) => Center(child: Text(id)),
        onSearch: () => opened = true,
      ),
    ));
    expect(find.text('huya'), findsOneWidget);
    await tester.tap(find.text('斗鱼'));
    await tester.pumpAndSettle();
    expect(tabs.index, 1);
    expect(find.text('douyu'), findsOneWidget);
    tester.view.physicalSize = const Size(680, 320);
    await tester.pumpAndSettle();
    expect(find.text('douyu'), findsOneWidget);
    await tester.tap(find.text('搜索'));
    expect(opened, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏分类页可从前 15 项展开全部分区', (tester) async {
    _phone(tester);
    Get.put<CategoryListController>(_Categories(), tag: 'huya');
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: const Scaffold(body: CategoryListView('huya')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('分区14'), findsOneWidget);
    expect(find.text('分区15'), findsNothing);
    await tester.tap(find.text('显示全部'));
    await tester.pumpAndSettle();
    expect(find.text('分区19'), findsOneWidget);
    expect(find.text('显示全部'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏暗色搜索栏支持键盘提交和清空', (tester) async {
    _phone(tester);
    Get.put<AppSettingsController>(_Settings());
    final search = _Search();
    Get.put<AppSearchController>(search);
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      home: const SearchPage(),
    ));
    await tester.enterText(find.byType(TextField), '直播间名称');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(search.submitted, '直播间名称');
    await tester.tap(find.byTooltip('清空输入'));
    await tester.pump();
    expect(search.searchController.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('关注卡片按父容器宽度分列，长标签和直播状态更新不会溢出', (tester) async {
    final user = FollowUser(
      id: 'huya_1',
      roomId: '1',
      siteId: 'huya',
      userName: '很长的名字' * 12,
      tag: '很长的标签' * 12,
      face: '',
      addTime: DateTime(2025),
    );
    user.liveStatus.value = 1;
    final data = BasePageController<FollowUser>()..list.assignAll([user, user]);
    var removed = false;
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      home: Scaffold(
        body: SizedBox(
          width: 320,
          child: Column(children: [
            FollowUserItem(item: user, onRemove: () => removed = true),
            Expanded(
              child: PageGridView(
                pageController: data,
                itemBuilder: (_, i) => FollowUserCard(data.list[i], onFollowRemove: () => removed = true),
              ),
            ),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final cards = find.byType(FollowUserCard);
    expect(cards, findsNWidgets(2));
    expect(tester.getTopLeft(cards.first).dy, tester.getTopLeft(cards.last).dy);
    expect(find.text('未开播'), findsNWidgets(3));
    user.online.value = 32;
    user.liveStatus.value = 2;
    await tester.pump();
    expect(find.text('32'), findsNWidgets(2));
    expect(find.text('直播中'), findsOneWidget);
    await tester.tap(find.byTooltip('取消关注').last);
    await tester.pumpAndSettle();
    expect(removed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
