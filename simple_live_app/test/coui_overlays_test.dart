import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_page.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _SyncOptions extends RemoteSyncWebDAVController {
  @override
  Future<void> doWebDAVInit() async {}
}

Future<void> setup(WidgetTester tester, {Brightness brightness = Brightness.dark}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(640, 300);
  addTearDown(tester.view.reset);
  Get.testMode = true;
  addTearDown(() => Get.reset());
  await tester.pumpWidget(GetMaterialApp(theme: CouiTheme.build(brightness: brightness), home: const Scaffold()));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('WebDAV 横屏可滚动到最后一项，切换后可关闭', (tester) async {
    await setup(tester);
    final options = Get.put<RemoteSyncWebDAVController>(_SyncOptions());
    const RemoteSyncWebDAVPage().showSetting();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final last = find.text('同步用户设置');
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(options.isSyncSetting.value, isFalse);
    expect(options.isSyncAccount.value, isTrue);
    await tester.tap(find.byType(IconButton).last);
    await tester.pumpAndSettle();
    expect(find.text('同步选项'), findsNothing);
  });

  testWidgets('同步二维码在矮屏上完整可见，旋转后保留房间号', (tester) async {
    await setup(tester, brightness: Brightness.light);
    RemoteSyncRoomController('49386').showQRInfo();
    await tester.pumpAndSettle();
    for (final size in [const Size(640, 300), const Size(280, 580)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final qr = tester.getRect(find.byType(QrImageView));
      expect(qr.bottom, lessThanOrEqualTo(size.height));
      expect(qr.width, greaterThanOrEqualTo(140));
      expect(qr.height, qr.width);
      expect(find.text('49386').hitTestable(), findsOneWidget);
    }
  });

  testWidgets('弹层输入时避开键盘，旋转和键盘收起不丢失输入', (tester) async {
    await setup(tester);
    Utils.showBottomSheet(title: '自定义缩放比例', child: ListView(children: const [TextField(), Text('应用')]));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '21');
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getBottomLeft(find.byType(TextField)).dy, lessThanOrEqualTo(140));
    tester.view.physicalSize = const Size(300, 640);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('21'), findsOneWidget);
  });

  testWidgets('编辑框在横屏软键盘上方可输入、校验并确认', (tester) async {
    await setup(tester);
    final result = Utils.showEditTextDialog('1', title: '修改观看时长', validate: (text) => int.tryParse(text) != null);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final panel = tester.getRect(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first);
    expect(panel.height, greaterThan(80));
    expect(panel.top, greaterThanOrEqualTo(10));
    expect(panel.bottom, lessThanOrEqualTo(140));
    await tester.ensureVisible(find.byType(TextFormField));
    await tester.pumpAndSettle();
    final field = tester.getRect(find.byType(TextFormField));
    expect(field.height, greaterThan(0));
    expect(field.top, greaterThanOrEqualTo(panel.top));
    expect(field.bottom, lessThanOrEqualTo(panel.bottom));
    expect(find.byType(TextFormField).hitTestable(), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'abc');
    await tester.pumpAndSettle();
    expect(find.text('内容格式不正确'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '123');
    await tester.ensureVisible(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('确定').hitTestable(), findsOneWidget);
    final confirm = tester.getRect(find.text('确定'));
    expect(confirm.top, greaterThanOrEqualTo(panel.top));
    expect(confirm.bottom, lessThanOrEqualTo(140));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(await result, '123');
    expect(tester.takeException(), isNull);
  });

  testWidgets('多项输入支持键盘切换并按字段返回结果，退出动画后再释放控制器', (tester) async {
    await setup(tester);
    final result = Utils.showEditTextsDialog(
        const [TextEditItem(key: 'name', label: '名称'), TextEditItem(key: 'note', label: '备注', obscureText: true)],
        title: '编辑');
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, '测试名称');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText).last).obscureText, isTrue);
    await tester.enterText(fields.last, '示例');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(await result, {'name': '测试名称', 'note': '示例'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('超窄编辑弹窗中自定义操作换行，取消后外部输入控制器仍可用', (tester) async {
    await setup(tester);
    tester.view.physicalSize = const Size(260, 490);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final result = Utils.showEditTextDialog('', title: '编辑备注', textController: controller, actions: [
      TextButton(onPressed: () => controller.text = '已填写', child: const Text('填入示例')),
      TextButton(onPressed: controller.clear, child: const Text('清空')),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('填入示例'));
    await tester.pumpAndSettle();
    expect(find.text('已填写'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
    controller.clear();
    expect(controller.text, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
