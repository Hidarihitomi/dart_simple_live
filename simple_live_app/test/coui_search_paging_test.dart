import 'dart:async';

import 'package:easy_refresh/easy_refresh.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';
import 'package:simple_live_app/modules/category/category_list_view.dart';
import 'package:simple_live_app/modules/category/detail/category_detail_controller.dart';
import 'package:simple_live_app/modules/home/home_list_controller.dart';
import 'package:simple_live_app/modules/search/search_controller.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/modules/search/search_page.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/page_grid_view.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {
    siteSort.assignAll(['huya', 'douyu', 'bilibili', 'douyin']);
  }
}

LiveRoomItem _room(int page) => LiveRoomItem(roomId: '$page', title: '直播间 $page', userName: '主播', cover: '');

class _Site extends LiveSite {
  final calls = <String>[];
  final pending = Completer<LiveSearchRoomResult>();
  Site wrap([String id = 'huya']) {
    final site = Sites.allSites[id]!;
    return Site(id: id, name: site.name, iconData: site.iconData, logo: site.logo, liveSite: this);
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(String keyword, {int page = 1}) async {
    calls.add('$keyword/$page');
    if (keyword == '旧') return pending.future;
    if (keyword == '重复') {
      return LiveSearchRoomResult(hasMore: true, items: [_room(1), _room(page == 1 ? 1 : 2)]);
    }
    if (keyword == '空') return LiveSearchRoomResult(hasMore: true, items: []);
    return LiveSearchRoomResult(hasMore: page < 2, items: [_room(page)]);
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(String keyword, {int page = 1}) async {
    calls.add('主播/$page');
    return LiveSearchAnchorResult(hasMore: false, items: [
      LiveAnchorItem(roomId: '1', avatar: '', userName: '主播名称', liveStatus: true),
    ]);
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    calls.add('推荐/$page');
    return LiveCategoryResult(hasMore: false, items: [_room(page)]);
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(LiveSubCategory category, {int page = 1}) async {
    calls.add('分类/$page');
    return LiveCategoryResult(hasMore: false, items: [_room(page)]);
  }

  @override
  Future<List<LiveCategory>> getCategories() async => [
        LiveCategory(
            id: 'a',
            name: '热门分区',
            children: List.generate(20, (i) => LiveSubCategory(id: '$i', parentId: 'a', name: '分区$i'))),
      ];
}

void _screen(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 640);
  addTearDown(tester.view.reset);
}

Widget _largeText(BuildContext context, Widget? child) =>
    MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)), child: child!);

AppSearchController _setupSearch(Map<String, _Site> apis) {
  Get.put<AppSettingsController>(_Settings());
  for (final site in Sites.supportSites) {
    final api = apis[site.id] = _Site();
    Get.put(SearchListController(api.wrap(site.id)), tag: site.id);
  }
  return Get.put(AppSearchController());
}

void main() {
  tearDown(() => Get.reset());
  test('搜索末页返回项目时停止加载，刷新后从第一页重启', () async {
    final api = _Site();
    final search = SearchListController(api.wrap())..keyword = '风景';
    await search.refreshData();
    expect(search.canLoadMore.value, isTrue);
    await search.loadData();
    await search.loadData();
    expect(api.calls, ['风景/1', '风景/2']);
    expect(search.list, hasLength(2));
    expect(search.canLoadMore.value, isFalse);
    await search.refreshData();
    expect(api.calls.last, '风景/1');
    expect(search.canLoadMore.value, isTrue);
  });

  test('旧搜索晚到不能重新开启主播末页', () async {
    final api = _Site();
    final search = SearchListController(api.wrap())..keyword = '旧';
    final old = search.refreshData();
    search.searchMode.value = 1;
    search.keyword = '新';
    await search.refreshData();
    api.pending.complete(LiveSearchRoomResult(hasMore: true, items: [_room(1)]));
    await old;
    await search.loadData();
    expect(search.list.single, isA<LiveAnchorItem>());
    expect(search.canLoadMore.value, isFalse);
    expect(api.calls, ['旧/1', '主播/1']);
  });

  test('同页和跨页重复房间只出现一次，刷新后重新收录', () async {
    final api = _Site();
    final search = SearchListController(api.wrap())..keyword = '重复';
    await search.refreshData();
    expect(search.list, hasLength(1));
    await search.loadData();
    expect(search.list.map((item) => item.roomId), ['1', '2']);
    await search.loadData();
    expect(search.canLoadMore.value, isFalse);
    expect(search.list, hasLength(2));
    await search.refreshData();
    expect(search.list.single.roomId, '1');
    search.clear();
    search.keyword = '新';
    await search.refreshData();
    expect(search.list.single.roomId, '1');
  });

  test('空列表禁用加载更多，主动刷新仍然可以重试', () async {
    final api = _Site();
    final search = SearchListController(api.wrap())..keyword = '空';
    await search.refreshData();
    await search.loadData();
    expect(search.canLoadMore.value, isFalse);
    expect(search.pageEmpty.value, isTrue);
    expect(api.calls, ['空/1']);
    await search.refreshData();
    expect(api.calls, ['空/1', '空/1']);
  });

  test('已过期的请求不会抢先占用新结果的房间号', () async {
    final api = _Site();
    final search = SearchListController(api.wrap())..keyword = '旧';
    final old = search.refreshData();
    search.clear();
    search.keyword = '新';
    await search.refreshData();
    api.pending.complete(LiveSearchRoomResult(hasMore: false, items: [_room(2)]));
    await old;
    await search.loadData();
    expect(search.list.map((item) => item.roomId), ['1', '2']);
  });

  test('推荐和分类均尊重平台末页标记', () async {
    final api = _Site();
    final home = HomeListController(api.wrap());
    final detail =
        CategoryDetailController(site: api.wrap(), subCategory: LiveSubCategory(id: 'a', parentId: 'b', name: '音乐'));
    for (final controller in [home, detail]) {
      await controller.refreshData();
      await controller.loadData();
      expect(controller.list, hasLength(1));
    }
    expect(api.calls, ['推荐/1', '分类/1']);
  });

  testWidgets('直接切换到第四个平台时不会搜索中途经过的平台', (tester) async {
    final apis = <String, _Site>{};
    final search = _setupSearch(apis);
    search.searchController.text = '音乐';
    search.doSearch();
    search.tabController.animateTo(3, duration: const Duration(milliseconds: 300), curve: Curves.linear);
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(apis.values.map((a) => a.calls.length), [1, 0, 0, 1]);
    search.tabController.animateTo(0);
    await tester.pumpAndSettle();
    expect(apis.values.map((a) => a.calls.length), [1, 0, 0, 1]);
  });

  testWidgets('切换平台动画中提交新关键词只发给选中的平台', (tester) async {
    final apis = <String, _Site>{};
    final search = _setupSearch(apis);
    search.tabController.animateTo(2);
    search.searchController.text = '音乐';
    search.doSearch();
    await tester.pumpAndSettle();
    expect(apis.values.map((a) => a.calls.length), [0, 0, 1, 0]);
  });

  testWidgets('末页关闭上拉加载，刷新后重新启用', (tester) async {
    final search = SearchListController(_Site().wrap())..keyword = '音乐';
    await search.refreshData();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PageGridView(pageController: search, itemBuilder: (_, i) => Text('第$i项')))));
    EasyRefresh view() => tester.widget<EasyRefresh>(find.byType(EasyRefresh));
    expect(view().onLoad, isNotNull);
    await search.loadData();
    await tester.pump();
    expect(view().onLoad, isNull);
    await search.refreshData();
    await tester.pump();
    expect(view().onLoad, isNotNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('用键盘删空输入时，取消旧搜索并清空所有平台', (tester) async {
    _screen(tester);
    final apis = <String, _Site>{};
    final search = _setupSearch(apis);
    await tester.pumpWidget(MaterialApp(home: const SearchPage()));
    await tester.enterText(find.byType(TextField), '旧');
    search.doSearch();
    await tester.pump();
    await tester.enterText(find.byType(TextField), '');
    apis['huya']!.pending.complete(LiveSearchRoomResult(hasMore: true, items: [_room(1)]));
    await tester.pumpAndSettle();
    for (final id in apis.keys) {
      final list = Get.find<SearchListController>(tag: id);
      expect(list.keyword, isEmpty);
      expect(list.list, isEmpty);
      expect(list.pageLoadding.value, isFalse);
    }
    expect(find.text('直播间 1'), findsNothing);
  });

  testWidgets('双倍字号下显示全部入口完整可见，点按可展开', (tester) async {
    _screen(tester);
    Get.put(CategoryListController(_Site().wrap()), tag: 'huya');
    await tester.pumpWidget(MaterialApp(
        theme: CouiTheme.build(brightness: Brightness.light),
        builder: _largeText,
        home: const Scaffold(body: CategoryListView('huya'))));
    await tester.pumpAndSettle();
    final more = find.text('显示全部');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    expect(tester.renderObject<RenderParagraph>(more).didExceedMaxLines, isFalse);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('分区19'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('过期请求失败不覆盖新搜索的成功状态', () async {
    final api = _Site();
    final search = SearchListController(api.wrap())..keyword = '旧';
    final old = search.refreshData();
    search.keyword = '新';
    await search.refreshData();
    api.pending.completeError(Exception('旧请求出错'));
    await old;
    expect(search.pageError.value, isFalse);
    expect(search.errorMsg.value, isEmpty);
    expect(search.list.single.roomId, '1');
    expect(search.canLoadMore.value, isTrue);
  });

  testWidgets('窄屏双倍字号下主播状态保持单行，无效房间号不能跳转', (tester) async {
    _screen(tester);
    tester.view.physicalSize = const Size(240, 1024);
    _setupSearch({});
    final search = Get.find<SearchListController>(tag: 'huya');
    search.searchMode.value = 1;
    for (final id in ['77', '0', ' null ', ' ']) {
      search.list.add(LiveAnchorItem(roomId: id, avatar: '', userName: '主播$id', liveStatus: false));
    }
    await tester.pumpWidget(MaterialApp(
        builder: _largeText, theme: CouiTheme.build(brightness: Brightness.dark), home: const SearchPage()));
    await tester.pumpAndSettle();
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile));
    expect(tiles.map((tile) => tile.onTap != null), [true, false, false, false]);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    final status = tester.renderObject<RenderParagraph>(find.text('未开播').first);
    expect(status.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 3)), hasLength(1));
    expect(status.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('双倍字号的搜索页完整显示平台短名称', (tester) async {
    _screen(tester);
    _setupSearch({});
    await tester.pumpWidget(MaterialApp(
        builder: _largeText, theme: CouiTheme.build(brightness: Brightness.dark), home: const SearchPage()));
    await tester.pumpAndSettle();
    for (final name in ['斗鱼', '虎牙', 'B站', '抖音']) {
      final text = find.text(name);
      expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse, reason: name);
    }
    expect(tester.takeException(), isNull);
  });
}
