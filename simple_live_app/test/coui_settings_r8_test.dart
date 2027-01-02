import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_page.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}

  @override
  void addShieldList(String e) => shieldList.add(e);
}

void main() {
  tearDown(() => Get.reset());

  testWidgets('窄屏大字下按 UTF-8 字节限制屏蔽词，超长保留输入，修正至 255 字节可提交', (tester) async {
    Get.testMode = true;
    Get.put(LocalStorageService());
    final settings = Get.put<AppSettingsController>(_Settings());
    final controller = Get.put(DanmuShieldController());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(200, 600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
        child: child!,
      ),
      home: const DanmuShieldPage(),
    ));
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    final input = find.byType(TextField);
    final limit = '字' * 85;
    await tester.enterText(input, '${limit}a');
    await tester.tap(find.byTooltip('添加'));
    await tester.pumpAndSettle();
    expect(settings.shieldList, isEmpty);
    expect(controller.textEditingController.text, '${limit}a');
    final error = find.text('最多 255 字节');
    expect(tester.renderObject<RenderParagraph>(error).didExceedMaxLines, isFalse);
    expect(tester.getBottomLeft(error).dy, lessThanOrEqualTo(380));
    await tester.enterText(input, ' $limit ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(settings.shieldList, {limit});
    expect(controller.textEditingController.text, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
