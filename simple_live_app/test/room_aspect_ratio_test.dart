import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Storage extends LocalStorageService {
  final writes = <dynamic, dynamic>{};
  @override
  Future<void> setValue<T>(dynamic key, T value) async => writes[key] = value;
}

class _Room extends LiveRoomController {
  _Room() : super(pSite: Sites.allSites.values.first, pRoomId: '88080');
  int applied = 0;
  @override
  void updateScaleMode() => applied++;
}

void main() {
  late _Room room;
  late _Storage storage;
  late _Settings settings;
  setUp(() {
    Get.testMode = true;
    storage = _Storage();
    Get.put<LocalStorageService>(storage);
    settings = _Settings();
    Get.put<AppSettingsController>(settings);
    room = _Room();
  });
  tearDown(() => Get.reset());

  Future<void> open(WidgetTester tester, {double scale = 1, Size size = const Size(424, 932)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: const Scaffold(body: Text('首页')),
    ));
    Get.to(() => const Scaffold(body: Text('直播间')));
    await tester.pumpAndSettle();
    room.showAspectRatioSheet();
    await tester.pumpAndSettle();
  }

  testWidgets('深色竖屏：宽高标签在填充框内，与数值对齐，关闭不改设置', (tester) async {
    await open(tester);
    final fields = find.byType(TextField);
    for (final (i, label) in ['宽', '高'].indexed) {
      final bounds = tester.getRect(fields.at(i));
      final text = tester.getRect(find.text(label));
      expect(text.top, greaterThan(bounds.top + 4));
      expect(text.bottom, lessThan(bounds.bottom - 4));
      expect(text.center.dy, closeTo(tester.getCenter(find.byType(EditableText).at(i)).dy, 3));
    }
    await tester.enterText(fields.first, '21');
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(storage.writes, isEmpty);
    expect(room.applied, 0);
    expect(find.text('直播间'), findsOneWidget);
  });

  testWidgets('双倍字号窄窗：错误不截断，旋转时保留输入、焦点和下一项顺序', (tester) async {
    await open(tester, scale: 2, size: const Size(224, 620));
    final fields = find.byType(TextField);
    expect(tester.getTopLeft(fields.last).dy, greaterThan(tester.getBottomLeft(fields.first).dy));
    await tester.enterText(fields.first, '21');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    await tester.enterText(fields.last, '0');
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();
    final error = find.text('请输入正整数');
    await tester.ensureVisible(error);
    await tester.pumpAndSettle();
    expect(tester.renderObject<RenderParagraph>(error).didExceedMaxLines, isFalse);
    expect(tester.getBottomLeft(error).dy, lessThanOrEqualTo(400));
    expect(storage.writes, isEmpty);
    tester.view.physicalSize = const Size(660, 320);
    tester.view.viewInsets = const FakeViewPadding(bottom: 154);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText).last).focusNode.hasFocus, isTrue);
    expect(tester.widget<TextField>(fields.first).controller!.text, '21');
    await tester.enterText(fields.last, '9');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(settings.aspectByUser.value, 21 / 9);
    expect(room.applied, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('确认和键盘完成连续触发仅提交一次，不会顺带退出直播间', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).first, '21');
    final submit = tester.widget<TextField>(find.byType(TextField).last).onSubmitted!;
    final button = tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!;
    submit('9');
    button();
    await tester.pumpAndSettle();
    expect(room.applied, 1);
    expect(settings.scaleMode.value, 5);
    expect(storage.writes[LocalStorageService.kPlayerAspectWidth], 21);
    expect(storage.writes[LocalStorageService.kPlayerAspectHeight], 9);
    expect(find.text('直播间'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
