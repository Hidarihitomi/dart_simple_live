import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/player/player_option_list.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/superchat_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

Widget _panel(Widget contents, {Brightness brightness = Brightness.light}) => MaterialApp(
      theme: CouiTheme.build(brightness: brightness),
      home: Scaffold(body: Center(child: SizedBox(width: 252, height: 210, child: contents))),
    );

void main() {
  testWidgets('窄横屏保留视频和聊天，宽横屏并排，竖屏恢复 16:9', (tester) async {
    const player = Key('player');
    const messages = Key('messages');
    Future<void> resize(Size size, {required bool landscape}) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox.fromSize(
            size: size,
            child: LiveRoomLayout(
              landscape: landscape,
              player: const SizedBox.expand(key: player),
              profile: const SizedBox(height: 80),
              messages: const SizedBox.expand(key: messages),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
    }

    await resize(const Size(320, 160), landscape: true);
    expect(tester.getSize(find.byKey(player)).width, 320);
    expect(tester.getSize(find.byKey(messages)).height, greaterThan(40));
    await resize(const Size(680, 220), landscape: true);
    expect(tester.getTopLeft(find.byKey(messages)).dx, tester.getTopRight(find.byKey(player)).dx);
    await resize(const Size(320, 540), landscape: false);
    expect(tester.getSize(find.byKey(player)), const Size(320, 180));
  });

  testWidgets('横屏侧栏的线路格式和选中标记可见，当前线路也能重新选择', (tester) async {
    final choices = <int>[];
    await tester.pumpWidget(_panel(
        PlayerOptionList(
          labels: const ['线路1', '线路2'],
          selected: 1,
          useCheckmark: true,
          format: (i) => i == 0 ? 'FLV' : 'HLS',
          onSelected: choices.add,
        ),
        brightness: Brightness.dark));
    expect(find.text('FLV'), findsOneWidget);
    expect(find.text('HLS'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.tap(find.text('线路2'));
    await tester.tap(find.text('线路1'));
    expect(choices, [1, 0]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('矮屏画面尺寸面板可滚动至自定义选项，保持原有模式编号', (tester) async {
    final choices = <int>[];
    await tester.pumpWidget(_panel(PlayerOptionList.scale(
      width: 21,
      height: 9,
      selected: 0,
      onSelected: choices.add,
    )));
    final custom = find.text('自定义（21:9）');
    await tester.ensureVisible(custom);
    await tester.pumpAndSettle();
    await tester.tap(custom);
    expect(choices, [5]);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('醒目留言标题和正文根据平台底色独立选择文字颜色 $brightness', (tester) async {
      final dark = brightness == Brightness.dark;
      final now = DateTime.now();
      final message = LiveSuperChatMessage(
        userName: '很长的用户名不应挤掉价格和剩余时间',
        face: '',
        message: '醒目留言',
        price: 100,
        startTime: now,
        endTime: now.add(const Duration(seconds: 45)),
        backgroundColor: dark ? '#FFFFFF' : '#101010',
        backgroundBottomColor: dark ? '#101010' : '#FFFFFF',
      );
      await tester.pumpWidget(_panel(SingleChildScrollView(child: SuperChatCard(message)), brightness: brightness));
      final name = tester.widget<Text>(find.text(message.userName));
      final body = tester.widget<SelectableText>(find.byType(SelectableText));
      expect(name.style?.color, dark ? Colors.black : Colors.white);
      expect(body.style?.color, dark ? Colors.white : Colors.black);
      expect(find.text('￥100'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
