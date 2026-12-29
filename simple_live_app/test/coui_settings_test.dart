import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';
import 'package:simple_live_app/widgets/settings/settings_menu_check.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

Widget _page(List<Widget> rows, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: CouiTheme.build(brightness: brightness),
    home: Scaffold(
      body: SettingsListView(
        children: [
          const SettingsHeading('播放设置', first: true),
          SettingsCard(child: Column(children: rows)),
        ],
      ),
    ),
  );
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Long settings fit a narrow window and the switch row toggles once in $brightness', (tester) async {
      await tester.binding.setSurfaceSize(const Size(280, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final changes = <bool>[];
      await tester.pumpWidget(_page([
        SettingsAction(
          leading: const Icon(Icons.history),
          title: '观看记录',
          value: '一条非常长的直播备注，用于检查右侧文字不会挤出屏幕',
          onTap: () {},
        ),
        SettingsSwitch(
          value: false,
          title: '硬件解码',
          subtitle: '播放失败可尝试关闭此选项',
          onChanged: changes.add,
        ),
        const SettingsNumber(title: '弹幕随窗口大小放大比率', value: 5, max: 15),
      ], brightness: brightness));
      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(find.byIcon(Icons.add_rounded)).dy,
          greaterThan(tester.getBottomLeft(find.text('弹幕随窗口大小放大比率')).dy));
      await tester.tap(find.text('硬件解码'));
      await tester.pumpAndSettle();
      expect(changes, [true]);
    });
  }

  testWidgets('The number control clamps at the limit and the sheet commits only on confirmation', (tester) async {
    final changes = <int>[];
    await tester.pumpWidget(_page([
      SettingsNumber(title: '显示区域', value: 95, min: 10, max: 100, unit: '%', step: 10, onChanged: changes.add),
    ]));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(changes, [100]);
    expect(find.byType(Slider), findsNothing);
    await tester.tap(find.text('显示区域'));
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byType(Slider)).onChanged!(50);
    await tester.pumpAndSettle();
    expect(find.text('50%'), findsOneWidget);
    expect(changes, [100]);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(changes, [100, 50]);
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('Single choice returns the selected key and closes its sheet', (tester) async {
    final changes = <int>[];
    await tester.pumpWidget(_page([
      SettingsMenu<int>(title: '清晰度', value: 1, valueMap: const {1: '中等', 2: '最高'}, onChanged: changes.add),
    ]));
    await tester.tap(find.text('清晰度'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('最高'));
    await tester.pumpAndSettle();
    expect(changes, [2]);
    expect(find.text('最高'), findsNothing);
  });

  testWidgets('Multiple choice waits for confirmation and keeps the original selection intact', (tester) async {
    final changes = <List<String>>[];
    final initial = ['主播一'];
    await tester.pumpWidget(_page([
      SettingsMenuCheck<String>(
        title: '选择主播',
        items: const ['主播一', '主播二'],
        initialSelection: initial,
        itemToString: (name) => name,
        confirmText: '清理',
        onConfirm: changes.add,
      ),
    ]));
    await tester.tap(find.text('选择主播'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('主播二'));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    await tester.tap(find.text('清理 (2)'));
    await tester.pumpAndSettle();
    expect(changes.single, ['主播一', '主播二']);
    expect(initial, ['主播一']);
  });
}
