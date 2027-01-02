import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/models/sync_client_info_model.dart';
import 'package:simple_live_app/modules/sync/local_sync/device/sync_device_controller.dart';
import 'package:simple_live_app/modules/sync/local_sync/device/sync_device_page.dart';
import 'package:simple_live_app/modules/sync/local_sync/scan_qr/sync_scan_qr_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_config_page.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/remote_sync_webdav_page.dart';
import 'package:simple_live_app/services/signalr_service.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _Room extends RemoteSyncRoomController {
  _Room(super.roomId);
  @override
  Future<void> connect() async {}
}

class _Dav extends RemoteSyncWebDAVController {
  @override
  Future<void> doWebDAVInit() async {}
}

Future<void> _show(WidgetTester tester, Widget page, {Size size = const Size(240, 640)}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(GetMaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3), disableAnimations: true),
          child: child!),
      home: page));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());
  testWidgets('同步房间兼容缺少创建者标记的设备，横竖屏保持状态和操作', (tester) async {
    final room = Get.put<RemoteSyncRoomController>(_Room('12345'));
    room.signalR.state = SignalRConnectionState.connected;
    room.roomUsers.add(RoomUser.fromJson(
        {'connectionId': '1', 'shortId': 'test', 'platform': 'android', 'version': '1.8.15', 'app': 'Simple Live'}));
    await _show(tester, const RemoteSyncRoomPage());
    expect(tester.takeException(), isNull);
    expect(find.text('已连接'), findsOneWidget);
    expect(find.byTooltip('复制房间号'), findsOneWidget);
    expect(find.text('创建者'), findsNothing);
    tester.view.physicalSize = const Size(640, 260);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('test'), 100, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
  });
  testWidgets('房间正在创建时禁止复制和展示占位二维码', (tester) async {
    final room = Get.put<RemoteSyncRoomController>(_Room(''));
    await _show(tester, const RemoteSyncRoomPage());
    expect(find.text('连接中'), findsOneWidget);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.qr_code)).onPressed, isNull);
    room.currentRoomId.value = '12345';
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.qr_code)).onPressed, isNotNull);
  });
  testWidgets('窄屏 WebDAV 密码保留输入宽度，横屏键盘下切换可见性不丢文字', (tester) async {
    Get.put<RemoteSyncWebDAVController>(_Dav());
    await _show(tester, const RemoteSyncWebDAVConfigPage());
    final password = find.byType(TextField).last;
    await tester.enterText(password, 'example');
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(EditableText).last).width, greaterThanOrEqualTo(80));
    tester.view.physicalSize = const Size(640, 300);
    tester.view.viewInsets = const FakeViewPadding(bottom: 150);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('显示密码'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('显示密码'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(password).controller!.text, 'example');
    expect(tester.widget<TextField>(password).obscureText, isFalse);
    expect(tester.takeException(), isNull);
  });
  testWidgets('WebDAV 同步选项与恢复操作分离，窄屏仍可单独点击', (tester) async {
    Get.put<RemoteSyncWebDAVController>(_Dav());
    await _show(tester, const RemoteSyncWebDAVPage());
    expect(find.byTooltip('同步选项').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('同步选项'));
    await tester.pumpAndSettle();
    expect(find.text('同步关注列表'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('横屏扫描框避开屏幕切口和系统手势区', (tester) async {
    tester.view.padding = const FakeViewPadding(left: 68, bottom: 24);
    await _show(tester, const Scaffold(body: ScanRectangle()), size: const Size(640, 240));
    final frame = tester.getRect(find.byType(AlignTransition));
    expect(frame.center.dx, 354);
    expect(frame.center.dy, closeTo(108, .01));
  });
  testWidgets('长设备名称与地址在大字窄屏下可滚动到最后一项', (tester) async {
    final client = SyncClinet(
        id: '1', name: '客厅电视设备' * 4, address: '2001:0db8:85a3:0000:0000:8a2e:0370:7334', port: 23234, type: 'tv');
    Get.put(SyncDeviceController(
        client: client,
        info: SyncClientInfoModel(
            name: client.name, address: client.address, type: client.type, port: client.port, version: '1.8.15')));
    await _show(tester, const SyncDevicePage());
    expect(find.text(client.name), findsOneWidget);
    await tester.scrollUntilVisible(find.text('同步抖音账号'), 100, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('同步抖音账号').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
