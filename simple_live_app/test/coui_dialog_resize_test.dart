import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPicker;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/modules/follow_user/follow_text_dialog.dart';
import 'package:simple_live_app/widgets/coui/coui_dialog.dart';
import 'package:simple_live_app/widgets/coui/coui_duration_picker.dart';
import 'package:simple_live_app/widgets/coui/coui_edit_dialog.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

Future<void> _open(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  addTearDown(() => Get.reset());
  await tester.pumpWidget(GetMaterialApp(
    theme: CouiTheme.build(brightness: Brightness.dark),
    home: const Scaffold(),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('编辑框系统返回后，迟到的键盘完成事件不会关闭下层页面', (tester) async {
    await _open(tester, const Size(360, 720));
    Navigator.of(tester.element(find.byType(Scaffold))).push(
      MaterialPageRoute<Object?>(builder: (_) => const Scaffold(body: Text('详情页'))),
    );
    await tester.pumpAndSettle();
    final result = showCouiDialog<Map<String, String>>(const CouiEditDialog(
      items: [TextEditItem(key: 'name')],
      title: '编辑',
      confirm: '',
      cancel: '',
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '草稿');
    await tester.binding.handlePopRoute();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(find.text('详情页'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏键盘弹出改变滚动布局时，关注导入框保持焦点和输入连接', (tester) async {
    await _open(tester, const Size(640, 300));
    String? imported;
    final result = showCouiDialog<bool>(FollowTextDialog.importText(onImport: (value) async => imported = value));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.enterText(field, '[');
    expect(tester.testTextInput.isVisible, isTrue);
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText('[]');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('导入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(imported, '[]');
    expect(await result, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缩小窗口再恢复时，时长滚轮仍显示新选中的时分', (tester) async {
    await _open(tester, const Size(360, 720));
    final result = pickDuration(title: '倒计时时长', minutes: 15);
    await tester.pumpAndSettle();
    await tester.tap(find.text('90分钟'));
    await tester.pumpAndSettle();
    final wheels = find.byType(CupertinoPicker);
    for (final size in [const Size(640, 180), const Size(360, 720)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.widget<CupertinoPicker>(wheels.first).scrollController!.selectedItem, 1);
      expect(tester.widget<CupertinoPicker>(wheels.last).scrollController!.selectedItem, 30);
    }
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(await result, 90);
    expect(tester.takeException(), isNull);
  });
}
