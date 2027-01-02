import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';
import 'package:simple_live_app/modules/follow_user/follow_user_controller.dart';
import 'package:simple_live_app/modules/home/home_list_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/modules/indexed/indexed_page.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/coui/coui_navigation.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {
    homeSort.assignAll(Constant.allHomePages.keys);
    siteSort.assignAll(Sites.allSites.keys);
    followStyleNotGrid.value = true;
  }
}

class _Rooms extends HomeListController {
  _Rooms(super.site);
  @override
  Future<PageData<LiveRoomItem>> getData(int page, int pageSize) async => PageData(List.generate(
      16, (i) => LiveRoomItem(roomId: '$i', title: '直播间 $i', cover: '', userName: '主播 $i', online: 3270 + i * 871)));
}

class _Categories extends CategoryListController {
  _Categories(super.site);
  @override
  Future<PageData<AppLiveCategory>> getData(int page, int pageSize) async => PageData(List.generate(
      6,
      (i) => AppLiveCategory(
          id: '$i',
          name: '分区 $i',
          children: List.generate(8, (j) => LiveSubCategory(id: '$j', parentId: '$i', name: '分类 $i-$j')))));
}

class _Follows extends FollowService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {
    followList.assignAll(List.generate(
        18,
        (i) => FollowUser(
              id: 'huya_$i',
              roomId: '$i',
              siteId: 'huya',
              userName: '关注主播 $i',
              face: '',
              addTime: DateTime(2026),
            )..liveStatus.value = i.isEven ? 2 : 1));
  }

  @override
  Future<void> loadData({bool updateStatus = true, int? cycle}) async {}
}

Future<void> openNavigation(WidgetTester tester,
    {Size size = const Size(360, 720),
    Brightness brightness = Brightness.light,
    double bottom = 24,
    double textScale = 1,
    String? font}) async {
  Get.testMode = true;
  addTearDown(() => Get.reset());
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = FakeViewPadding(top: 24, bottom: bottom);
  tester.view.viewPadding = tester.view.padding;
  addTearDown(tester.view.reset);
  Utils.packageInfo =
      PackageInfo(appName: 'Slive', packageName: 'com.slotsun.slive', version: '1.8.15', buildNumber: '10815');
  Get.put<AppSettingsController>(_Settings());
  Get.put<FollowService>(_Follows());
  for (final site in Sites.supportSites) {
    Get.put<HomeListController>(_Rooms(site), tag: site.id);
    Get.put<CategoryListController>(_Categories(site), tag: site.id);
  }
  Get.put(IndexedController());
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: CouiTheme.build(brightness: brightness, fontFamily: font),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: const IndexedPage(),
  ));
  // Fail fast on a broken layout/animation rather than emit ten minutes of
  // repeated render errors from the default fake-clock settle timeout.
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 5),
  );
}

Finder _nav(String label) => find.descendant(of: find.byType(CouiNavigation), matching: find.text(label));
Finder _vertical() => find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);

void main() {
  const lastLabels = ['直播间 15', '关注主播 17', '分类 5-7', '检查更新'];
  for (final destination in Constant.allHomePages.values) {
    testWidgets('${destination.title} 胶囊后方可以滚动，末项避开胶囊和系统手势区', (tester) async {
      await openNavigation(tester, brightness: destination.index.isEven ? Brightness.dark : Brightness.light);
      if (destination.index != 0) {
        await tester.tap(_nav(destination.title));
        await tester.pumpAndSettle();
      }
      final list = _vertical().first;
      expect(tester.getBottomLeft(list).dy, 720);
      final nav = tester.getRect(find.byType(CouiNavigation));
      expect(nav.height, 62 + 6 + 24);
      final scroll = tester.state<ScrollableState>(list).position;
      await tester.dragFrom(const Offset(8, 680), const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(scroll.pixels, greaterThan(0));
      await tester.scrollUntilVisible(find.text(lastLabels[destination.index]), 250, scrollable: list);
      await tester.pumpAndSettle();
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      final last = find.text(lastLabels[destination.index]);
      expect(last.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(nav.top));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final bottom in [0.0, 48.0]) {
    testWidgets('3.5倍字号和底部安全区 $bottom 下增高导航不遮挡末项', (tester) async {
      await openNavigation(tester, textScale: 3.5, bottom: bottom);
      await tester.tap(_nav('我的'));
      await tester.pumpAndSettle();
      final list = _vertical().first;
      await tester.scrollUntilVisible(find.text('检查更新'), 250, scrollable: list);
      await tester.pumpAndSettle();
      final scroll = tester.state<ScrollableState>(list).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      final nav = tester.getRect(find.byType(CouiNavigation));
      final last = find.text('检查更新');
      expect(nav.height, greaterThan(62 + 6 + (bottom < 10 ? 10 : bottom)));
      expect(last.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(nav.top));
      expect(MediaQuery.textScalerOf(tester.element(last)).scale(16), 56);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('再次点击首页和关注可滚动至顶部', (tester) async {
    await openNavigation(tester);
    for (final label in ['首页', '关注']) {
      if (label == '关注') {
        await tester.tap(_nav(label));
        await tester.pumpAndSettle();
      }
      final position = tester.state<ScrollableState>(_vertical()).position;
      position.jumpTo(190);
      await tester.pumpAndSettle();
      final controller = label == '首页'
          ? Get.find<HomeListController>(tag: Sites.supportSites.first.id).scrollController
          : Get.find<FollowUserController>().scrollController;
      expect(controller.hasClients, isTrue);
      await tester.tap(_nav(label));
      await tester.pumpAndSettle();
      expect(position.pixels, 0);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('旋转到横屏和返回时保留列表位置，避开两侧挖孔且不叠加底栏间距', (tester) async {
    await openNavigation(tester);
    await tester.tap(_nav('我的'));
    await tester.pumpAndSettle();
    final position = tester.state<ScrollableState>(_vertical()).position;
    position.jumpTo(164);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(720, 340);
    tester.view.padding = const FakeViewPadding(left: 38, right: 40, bottom: 18);
    tester.view.viewPadding = tester.view.padding;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_nav('首页')).dx, greaterThan(38));
    expect(tester.getTopRight(_vertical().last).dx, lessThanOrEqualTo(680));
    expect(MediaQuery.paddingOf(tester.element(_vertical().last)).bottom, 18);
    expect(tester.state<ScrollableState>(_vertical().last).position.pixels, 164);
    tester.view.physicalSize = const Size(360, 720);
    tester.view.padding = const FakeViewPadding(bottom: 12);
    tester.view.viewPadding = tester.view.padding;
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(_vertical()).position.pixels, 164);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
