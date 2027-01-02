import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/search/search_controller.dart';
import 'package:simple_live_app/modules/search/search_page.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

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

void main() {
  tearDown(() => Get.reset());

  for (final width in [180.0, 200.0, 280.0]) {
    for (final scale in [1.0, 2.0, 3.5]) {
      testWidgets('search $width dp, ${scale}x: nonempty input, real scaling and usable controls', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 1100);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Get.put<AppSettingsController>(_Settings());
        final search = Get.put<AppSearchController>(_Search()) as _Search;
        await tester.pumpWidget(MaterialApp(
          theme: CouiTheme.build(brightness: Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const Scaffold(body: Text('首页')),
        ));
        Navigator.of(tester.element(find.text('首页'))).push(MaterialPageRoute<void>(builder: (_) => const SearchPage()));
        await tester.pumpAndSettle();
        expect(find.byType(BackButton), findsOneWidget);
        await tester.enterText(find.byType(TextField), '游戏直播');
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'Nonempty search must not overflow');
        expect(tester.getSize(find.byType(TextField)).width, greaterThanOrEqualTo(48));
        final RenderEditable render = tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
        expect(render.textScaler.scale(16), closeTo(16 * scale, .01));
        expect(tester.getSize(find.byType(TextField)).height, greaterThanOrEqualTo(render.preferredLineHeight));
        final appBar = tester.widget<AppBar>(find.byType(AppBar));
        expect(appBar.toolbarHeight ?? kToolbarHeight, greaterThanOrEqualTo(render.preferredLineHeight + 16));
        await tester.tap(find.byTooltip('搜索类型，当前房间'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '主播'));
        await tester.pumpAndSettle();
        expect(search.searchMode.value, 1);
        await tester.enterText(find.byType(TextField), '另一个主播');
        await tester.tap(find.byTooltip('搜索'));
        await tester.pump();
        expect(search.submitted, '另一个主播');
        await tester.tap(find.byTooltip('清空输入'));
        await tester.pump();
        expect(search.searchController.text, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
