import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/widgets/coui/coui_navigation.dart';
import 'package:simple_live_app/widgets/coui/coui_side_panel.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

void main() {
  testWidgets('导航遵循自定义排序，重复点击当前页也触发回调，旋转后保留选择', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final items = Constant.allHomePages.values.toList().reversed.toList();
    var index = 0;
    final history = <int>[];
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: StatefulBuilder(builder: (context, setState) {
        final rail = MediaQuery.orientationOf(context) == Orientation.landscape;
        final nav = CouiNavigation(
          items: items,
          selectedIndex: index,
          vertical: rail,
          onSelected: (value) {
            setState(() => index = value);
            history.add(items[index].index);
          },
        );
        return Scaffold(
          body: Row(children: [if (rail) nav, Expanded(child: Text('当前 ${items[index].title}'))]),
          bottomNavigationBar: rail ? null : nav,
        );
      }),
    ));
    expect(find.text('当前 我的'), findsOneWidget);
    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    expect(history, [0, 0]);
    tester.view.physicalSize = const Size(640, 280);
    await tester.pumpAndSettle();
    expect(find.text('当前 首页'), findsOneWidget);
    await tester.tap(find.text('关注'));
    await tester.pumpAndSettle();
    expect(history, [0, 0, 1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('低矮横屏侧栏保留所有目的地和选中状态', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 200);
    addTearDown(tester.view.reset);
    var selected = 3;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Row(children: [
      CouiNavigation(
        vertical: true,
        items: Constant.allHomePages.values.toList(),
        selectedIndex: selected,
        onSelected: (index) => selected = index,
      )
    ]))));
    expect(find.byType(InkWell).hitTestable(), findsNWidgets(4));
    expect(find.byTooltip('我的'), findsOneWidget);
    await tester.tap(find.byTooltip('关注'));
    expect(selected, 1);
    expect(tester.takeException(), isNull);
  });

  test('动态色和自选色在深浅模式下均保留中性页面和卡片层次', () {
    for (final brightness in Brightness.values) {
      final palette = ColorScheme.fromSeed(seedColor: Colors.amber, brightness: brightness);
      final dynamic = CouiTheme.build(brightness: brightness, dynamicColors: palette);
      final manual = CouiTheme.build(brightness: brightness, seed: Colors.teal);
      final overlay = dynamic.appBarTheme.systemOverlayStyle!;
      expect(overlay.systemNavigationBarColor, Colors.transparent);
      expect(overlay.systemNavigationBarDividerColor, Colors.transparent);
      expect(overlay.systemNavigationBarContrastEnforced, isFalse);
      expect(dynamic.colorScheme.primary, palette.primary);
      expect(manual.colorScheme.primary, isNot(palette.primary));
      expect(manual.scaffoldBackgroundColor, dynamic.scaffoldBackgroundColor);
      expect(dynamic.scaffoldBackgroundColor, isNot(dynamic.cardColor));
      expect(dynamic.brightness, brightness);
      expect(manual.appBarTheme.backgroundColor, manual.scaffoldBackgroundColor);
    }
  });

  testWidgets('直播侧栏保留屏幕尺寸，右侧安全区只扣除一次', (tester) async {
    var closed = false;
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      home: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600), padding: EdgeInsets.only(right: 32)),
        child: Align(
          alignment: Alignment.topRight,
          child: CouiSidePanel(
            title: '选择线路',
            width: 280,
            onClose: () => closed = true,
            child: const SizedBox.expand(key: ValueKey('options')),
          ),
        ),
      ),
    ));
    final options = find.byKey(const ValueKey('options'));
    expect(tester.getSize(options).width, 280);
    expect(MediaQuery.sizeOf(tester.element(options)).width, 800);
    expect(MediaQuery.paddingOf(tester.element(options)).right, 0);
    await tester.tap(find.byType(BackButton));
    expect(closed, isTrue);
  });
}
