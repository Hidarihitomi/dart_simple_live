import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/danmaku/chat_emoticon_span.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/room_block_input.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/superchat_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Storage extends LocalStorageService {
  @override
  Future<void> setValue<T>(dynamic key, T value) async {}
}

class _Controller extends LiveRoomController {
  _Controller() : super(pSite: Sites.allSites.values.first, pRoomId: '1');
  int applied = 0;
  String? blocked;
  @override
  void updateScaleMode() => applied++;
  @override
  void addCurBlockAccount(String accName) => blocked = accName;
}

class _Room extends LiveRoomPage {
  const _Room(this.controller);
  @override
  final LiveRoomController controller;
}

Widget _host(Widget child, {double width = 240}) => MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      home: Scaffold(
          body: Center(
              child: MediaQuery(
                  data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
                  child: SizedBox(width: width, child: SingleChildScrollView(child: child))))),
    );
LiveMessage _message() => LiveMessage(
    type: LiveMessageType.chat,
    userName: '甲',
    message: 'hello [doge] world',
    color: LiveMessageColor.white,
    emoticons: const [LiveMessageEmoticon(name: '[doge]', url: 'https://example.com/doge.png', width: 32, height: 32)]);
void main() {
  testWidgets('主播屏蔽词校验正则并保留错误输入，用户名按原文提交', (tester) async {
    final words = <String>[];
    final names = <String>[];
    Future<void> show(bool keyword) =>
        tester.pumpWidget(_host(RoomBlockInput(blockWords: keyword, onAddWord: words.add, onAddAccount: names.add)));
    await show(true);
    final field = find.byType(TextField);
    await tester.enterText(field, '/[/');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(words, isEmpty);
    expect(find.text('正则表达式格式不正确'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, '/[/');
    await tester.enterText(field, '/广告[0-9]+/');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加关键词'));
    await tester.pumpAndSettle();
    expect(words, ['/广告[0-9]+/']);
    expect(find.text('正则表达式格式不正确'), findsNothing);
    await show(false);
    await tester.enterText(field, '/[/');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(names, ['/[/']);
    expect(tester.takeException(), isNull);
  });
  testWidgets('画面比例错误不覆盖原设置，横屏输入后旋转并用键盘提交', (tester) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 300);
    addTearDown(tester.view.reset);
    Get.put<LocalStorageService>(_Storage());
    final settings = Get.put<AppSettingsController>(_Settings());
    final room = _Controller();
    await tester
        .pumpWidget(GetMaterialApp(theme: CouiTheme.build(brightness: Brightness.light), home: const Scaffold()));
    room.showAspectRatioSheet();
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, '');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(room.applied, 0);
    expect(find.text('请输入正整数'), findsOneWidget);
    await tester.enterText(fields.first, '21');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText).last).focusNode.hasFocus, isTrue);
    expect(tester.getBottomLeft(fields.last).dy, lessThanOrEqualTo(140));
    await tester.enterText(fields.last, '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(room.applied, 0);
    tester.view.physicalSize = const Size(280, 550);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('21'), findsOneWidget);
    await tester.enterText(fields.last, '9');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(room.applied, 1);
    expect(settings.scaleMode.value, 5);
    expect(settings.aspectByUser.value, 21 / 9);
    expect(fields, findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('大字号下图片加载失败的行内表情与正文同高', (tester) async {
    const style = TextStyle(fontSize: 18, height: 1.2);
    await tester.pumpWidget(_host(Builder(
        builder: (context) => Column(children: [
              const Text('doge', style: style),
              SelectableText.rich(TextSpan(style: style, children: buildChatMessageSpans(context, _message(), style)))
            ]))));
    await tester.pumpAndSettle();
    final fallback = tester.getRect(find.text('[doge]'));
    final normal = tester.getRect(find.text('doge'));
    expect(fallback.height, closeTo(normal.height, 1.5));
  });
  testWidgets('窄侧栏长昵称大金额和倒计时不会挤掉彼此', (tester) async {
    final now = DateTime.now();
    final msg = LiveSuperChatMessage(
        userName: '特别长的昵称' * 8,
        face: '',
        message: '长留言' * 20,
        price: 99999,
        startTime: now,
        endTime: now.add(const Duration(hours: 2)),
        backgroundColor: '#FDE8DA',
        backgroundBottomColor: '#111111');
    await tester.pumpWidget(_host(SuperChatCard(msg), width: 184));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('￥99999')).height, lessThan(30));
    expect(tester.getSize(find.text(msg.userName)).width, greaterThan(60));
    expect(find.textContaining(' 秒'), findsOneWidget);
  });
  for (final bubble in [false, true]) {
    testWidgets('混排消息长按正文屏蔽发言者，气泡模式 $bubble', (tester) async {
      Get.testMode = true;
      addTearDown(() => Get.reset());
      final settings = Get.put<AppSettingsController>(_Settings());
      settings.chatBubbleStyle.value = bubble;
      settings.danmuEmoticonEnable.value = true;
      final room = _Controller();
      await tester.pumpWidget(
          _host(Builder(builder: (context) => _Room(room).buildMessageItem(_message(), context)), width: 340));
      await tester.pumpAndSettle();
      await tester.longPressAt(tester.getTopLeft(find.byType(SelectableText)) + const Offset(72, 10));
      await tester.pumpAndSettle();
      expect(find.text('屏蔽用户'), findsOneWidget);
      await tester.tap(find.text('屏蔽用户'));
      await tester.pumpAndSettle();
      expect(room.blocked, '甲');
      expect(tester.takeException(), isNull);
    });
  }
}
