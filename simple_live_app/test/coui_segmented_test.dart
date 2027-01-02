import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/widgets/coui/coui_segmented.dart';

void main() {
  testWidgets('four constrained flex labels have bounded widths', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DefaultTabController(
          length: 4,
          child: SizedBox(
            width: 288,
            child: CouiSegmented(
              tabs: List.generate(4, (i) => Row(children: [Flexible(child: Text('平台 $i'))])),
            ),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('all four narrow room segments remain reachable at text scale $scale', (tester) async {
      final controller = TabController(length: 4, vsync: tester);
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 164,
              child: CouiSegmented(
                controller: controller,
                tabs: [
                  for (final label in ['聊天', 'SC', '关注', '设置'])
                    FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
                ],
              ),
            ),
          ),
        ),
      ));
      final bounds = tester.getRect(find.byType(CouiSegmented));
      for (final label in ['聊天', 'SC', '关注', '设置']) {
        final finder = find.text(label);
        final rect = tester.getRect(finder);
        expect(bounds.contains(rect.topLeft), isTrue, reason: label);
        expect(bounds.contains(rect.bottomRight), isTrue, reason: label);
        expect(tester.renderObject<RenderParagraph>(finder).didExceedMaxLines, isFalse);
        expect(finder.hitTestable(), findsOneWidget);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }
      expect(controller.index, 3);
      // External controller changes (including TabBarView swipes) still drive
      // the same TabBar rather than a second local selected-index state.
      controller.animateTo(0);
      await tester.pumpAndSettle();
      final tabBar = tester.widget<TabBar>(find.byType(TabBar));
      expect(tabBar.controller, same(controller));
      expect(tabBar.isScrollable, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
