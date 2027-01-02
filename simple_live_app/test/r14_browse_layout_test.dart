import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/category/category_list_controller.dart';
import 'package:simple_live_app/modules/category/category_list_view.dart';
import 'package:simple_live_app/modules/mine/history/history_controller.dart';
import 'package:simple_live_app/modules/mine/history/history_page.dart';
import 'package:simple_live_app/modules/mine/parse/parse_controller.dart';
import 'package:simple_live_app/modules/mine/parse/parse_page.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _HistoryService extends HistoryService {
  @override
  List<History> getHistories() => [
        History(
            id: 'retired_42',
            roomId: '1234567890' * 5,
            siteId: 'retired',
            userName: '很长的主播名' * 10,
            face: '',
            watchDuration: '1234:56:12',
            updateTime: DateTime(2026)),
      ];
}

class _Categories extends CategoryListController {
  _Categories() : super(Sites.allSites['huya']!);
  @override
  Future refreshData() async {
    list.assignAll([
      AppLiveCategory(
          id: 'root',
          name: '热门分区' * 10,
          children: List.generate(23, (i) => LiveSubCategory(id: '$i', parentId: 'root', name: '很长的分区$i'))),
    ]);
  }
}

Future<void> _show(WidgetTester tester, Widget page, Size size, double scale) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(GetMaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: page));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => Get.reset());
  for (final sample in [(const Size(240, 720), 2.4), (const Size(320, 800), 3.0)]) {
    final (size, scale) = sample;
    testWidgets('解析页 ${size.width}/$scale 大字输入、清空与错误状态不溢出', (tester) async {
      final controller = Get.put(ParseController());
      await _show(tester, const ParsePage(), size, scale);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField), 'https://www.huya.com/42');
      await tester.pump();
      await tester.tap(find.byTooltip('清空链接'));
      await tester.pumpAndSettle();
      expect(controller.input.text, isEmpty);
      expect(tester.takeException(), isNull);
      controller.error.value = '无法识别链接，请重新输入完整的直播间链接。' * 3;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('观看历史 ${size.width}/$scale 旧平台与长昵称不溢出且不可误开', (tester) async {
      Get.put<HistoryService>(_HistoryService());
      Get.put(HistoryController());
      await _show(tester, const HistoryPage(), size, scale);
      expect(tester.takeException(), isNull);
      expect(find.text('平台已不可用'), findsOneWidget);
      expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNull);
    });

    testWidgets('分类 ${size.width}/$scale 可展开全部分类且无布局异常', (tester) async {
      final controller = Get.put<CategoryListController>(_Categories(), tag: 'huya');
      await _show(tester, const Scaffold(body: CategoryListView('huya')), size, scale);
      expect(tester.takeException(), isNull);
      controller.scrollController.jumpTo(controller.scrollController.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('显示全部').hitTestable(), findsOneWidget);
      await tester.tap(find.text('显示全部'));
      await tester.pumpAndSettle();
      expect(controller.list.single.showAll.value, isTrue);
      expect(find.text('显示全部'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
