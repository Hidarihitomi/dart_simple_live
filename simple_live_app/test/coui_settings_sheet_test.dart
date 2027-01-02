import 'dart:async';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_settings_page.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';
import 'package:simple_live_app/widgets/settings/settings_menu_check.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

Future<void> _show(WidgetTester tester, Widget child, {Size size = const Size(266, 640)}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: CouiTheme.build(brightness: Brightness.dark),
    builder: (context, page) =>
        MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)), child: page!),
    home: Scaffold(body: ListView(children: [child])),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('短菜单收起到实际高度，关闭不改变单选项', (tester) async {
    final changes = <int>[];
    await _show(
        tester, SettingsMenu<int>(title: '默认线路', value: 0, valueMap: const {0: '一号', 1: '二号'}, onChanged: changes.add));
    await tester.tap(find.text('默认线路'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(CouiBottomSheet)).height, lessThan(300));
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
  });

  testWidgets('键盘与超矮窗口下，面板约束不超过可用高度且无布局异常', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(520, 240);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      home: const Scaffold(body: SizedBox.shrink()),
    ));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const CouiBottomSheet(
        title: '短窗口',
        heightFactor: 1,
        child: SizedBox(height: 700),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(CouiBottomSheet)).height, lessThanOrEqualTo(240));
    expect(tester.takeException(), isNull);

    tester.view.viewInsets = const FakeViewPadding(bottom: 150);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('长多选列表滚动后旋转至超矮屏，保留选择且可确认', (tester) async {
    final changes = <List<int>>[];
    await _show(
        tester,
        SettingsMenuCheck<int>(
            title: '选择主播',
            items: List.generate(30, (i) => i),
            initialSelection: const [1],
            itemToString: (i) => '直播间 $i',
            onConfirm: changes.add));
    await tester.tap(find.text('选择主播'));
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byType(CouiBottomSheet), matching: find.byType(ListView));
    final scrollable = find.descendant(of: list, matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(find.text('直播间 29'), 200, scrollable: scrollable);
    await tester.pumpAndSettle();
    await tester.tap(find.text('直播间 29'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    tester.view.physicalSize = const Size(480, 110);
    await tester.pumpAndSettle();
    expect(find.text('确定 (2)').hitTestable(), findsOneWidget);
    await tester.tap(find.text('确定 (2)'));
    await tester.pumpAndSettle();
    expect(changes.single, [1, 29]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('百分比拖动保留整数精度，半格四舍五入，确认按钮避开键盘', (tester) async {
    final changes = <int>[];
    await _show(tester,
        SettingsNumber(title: '显示区域', value: 20, step: 10, min: 10, max: 100, unit: '%', onChanged: changes.add));
    await tester.tap(find.text('显示区域'));
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.divisions, 90);
    slider.onChanged!(57.5);
    await tester.pumpAndSettle();
    expect(find.text('58%'), findsOneWidget);
    tester.view.physicalSize = const Size(520, 240);
    tester.view.viewInsets = const FakeViewPadding(bottom: 144);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('确定')).dy, lessThan(96));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(changes, [58]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('弹幕字重用文字预览和朗读，取消时不提交', (tester) async {
    final settings = Get.put<AppSettingsController>(_Settings());
    addTearDown(() => Get.reset());
    settings.danmuFontWeight.value = 3;
    await _show(tester, const DanmuSettingsView());
    await tester.ensureVisible(find.text('字体粗细'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('字体粗细'));
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.semanticFormatterCallback!(3), '正常');
    slider.onChanged!(7.6);
    await tester.pumpAndSettle();
    expect(find.text('极粗'), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(settings.danmuFontWeight.value, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('异步多选加载失败只收起加载层，保留已有弹窗和原选择', (tester) async {
    final provider = Completer<List<int>>();
    final changes = <List<int>>[];
    await tester.pumpWidget(MaterialApp(builder: FlutterSmartDialog.init(), home: const Scaffold()));
    await tester.pumpAndSettle();
    SmartDialog.show(
        tag: 'settings-sheet',
        builder: (_) => Material(
            child: SettingsMenuCheck<int>(
                title: '加载列表',
                itemToString: (i) => i.toString(),
                itemsProvider: () => provider.future,
                onConfirm: changes.add)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加载列表'));
    await tester.pump(const Duration(milliseconds: 350));
    provider.completeError(StateError('offline'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(changes, isEmpty);
    expect(SmartDialog.checkExist(dialogTypes: {SmartAllDialogType.loading}), isFalse);
    expect(SmartDialog.checkExist(tag: 'settings-sheet'), isTrue);
    expect(find.text('加载列表'), findsOneWidget);
    SmartDialog.dismiss(tag: 'settings-sheet');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}
