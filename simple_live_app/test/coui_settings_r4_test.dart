import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_page.dart';
import 'package:simple_live_app/modules/settings/other/other_settings_controller.dart';
import 'package:simple_live_app/modules/settings/other/other_settings_page.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Other extends OtherSettingsController {
  int clears = 0;
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  void cleanLog() => clears++;
}

Future<void> _pump(WidgetTester tester, Widget page) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(200, 600);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: CouiTheme.build(brightness: Brightness.dark),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
      child: child!,
    ),
    home: page,
  ));
}

void main() {
  setUp(() {
    Get.testMode = true;
    Get.put(LocalStorageService());
    Get.put<AppSettingsController>(_Settings());
  });
  tearDown(() => Get.reset());

  testWidgets('分屏双倍字体下日志标题与清空操作均可见，点击只触发一次', (tester) async {
    final other = _Other();
    Get.put<OtherSettingsController>(other);
    await _pump(tester, const OtherSettingsPage());
    await tester.scrollUntilVisible(find.byIcon(Icons.clear_all), 350, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('日志列表')).width, greaterThan(0));
    await tester.tap(find.byTooltip('清空日志'));
    expect(other.clears, 1);
  });

  testWidgets('窄窗双倍字体且键盘展开时完整显示正则错误', (tester) async {
    Get.put(DanmuShieldController());
    await _pump(tester, const DanmuShieldPage());
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.enterText(find.byType(TextField), '/[/');
    await tester.tap(find.byTooltip('添加'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final error = find.text('正则表达式格式不正确');
    expect(tester.renderObject<RenderParagraph>(error).didExceedMaxLines, isFalse);
    expect(tester.getBottomLeft(error).dy, lessThanOrEqualTo(380));
  });
}
