import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPicker;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/player/player_info_panel.dart';
import 'package:simple_live_app/modules/live_room/player/fullscreen_rotation.dart';
import 'package:flutter/services.dart';
import 'package:simple_live_app/modules/live_room/room_actions.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/modules/settings/auto_exit_settings_page.dart';
import 'package:simple_live_app/widgets/coui/coui_duration_picker.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/coui/coui_toast.dart';
import 'package:simple_live_app/widgets/status/app_loadding_widget.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Storage extends LocalStorageService {
  final values = <dynamic, dynamic>{};
  @override
  Future<void> setValue<T>(dynamic key, T value) async {
    values[key] = value;
  }
}

class _Room extends LiveRoomController {
  _Room() : super(pSite: Sites.allSites[Constant.kHuya]!, pRoomId: '1');
  int refreshed = 0;
  int requested = 0;
  @override
  void refreshRoom() => refreshed++;
  @override
  void showQualitySheet() => requested++;
}

class _Page extends LiveRoomPage {
  const _Page(this.controller);
  @override
  final _Room controller;
}

Widget _app(Widget home, {Brightness brightness = Brightness.light, double scale = 1}) => GetMaterialApp(
      theme: CouiTheme.build(brightness: brightness),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: home,
    );
Widget _actionHome(_Room room) => Scaffold(
    body: Builder(
        builder: (context) =>
            Center(child: TextButton(onPressed: () => _Page(room).showMore(context), child: const Text('打开')))));
void _size(WidgetTester tester, double w, double h) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(w, h);
}

Future<void> _tap(WidgetTester tester, String text) async {
  final button = find.text(text).last;
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

const _sample = PlayerState(
    width: 1920,
    height: 1080,
    audioBitrate: 128000,
    videoBitrate: 4510000,
    volume: 65,
    track: Track(
        video: VideoTrack('1', null, null, codec: 'h264', fps: 60), audio: AudioTrack('2', null, null, codec: 'aac')),
    videoParams: VideoParams(pixelformat: 'yuv420p', colormatrix: 'bt.709'),
    audioParams: AudioParams(format: 's16', sampleRate: 48000, channels: 'stereo'));

void main() {
  testWidgets('重设置定时关闭后，旧弹窗的延迟操作不会改写新倒计时', (tester) async {
    await tester.pumpWidget(_app(const Scaffold()));
    final room = _Room();
    addTearDown(() => room.autoExitTimer?.cancel());
    room.autoExitEnable.value = true;
    room.autoExitMinutes.value = 1;
    room.setAutoExit();
    room.countdown.value = 1;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    room.autoExitMinutes.value = 5;
    room.setAutoExit();
    final replacement = room.autoExitTimer;
    await tester.tap(find.text('延迟'));
    await tester.pumpAndSettle();
    expect(room.delayAutoExit.value, isFalse);
    expect(room.autoExitTimer, same(replacement));
    expect(replacement!.isActive, isTrue);
    room.autoExitEnable.value = false;
    room.setAutoExit();
    await tester.pump(const Duration(seconds: 11));
    expect(replacement.isActive, isFalse);
  });

  late AppSettingsController settings;
  late _Storage storage;
  setUp(() {
    Get.testMode = true;
    storage = _Storage();
    Get.put<LocalStorageService>(storage);
    settings = Get.put<AppSettingsController>(_Settings());
  });
  tearDown(() => Get.reset());

  for (final brightness in Brightness.values) {
    testWidgets('更多操作同步画质、线路与定时，换向不丢失状态 $brightness', (tester) async {
      addTearDown(tester.view.reset);
      _size(tester, 390, 844);
      final room = _Room();
      room.currentQualityInfo.value = '蓝光 8M';
      room.currentLineInfo.value = '线路2';
      settings.scaleMode.value = 3;
      await tester.pumpWidget(_app(_actionHome(room), brightness: brightness));
      await _tap(tester, '打开');
      expect(find.text('蓝光 8M'), findsOneWidget);
      expect(find.text('线路2'), findsOneWidget);
      expect(find.text('16:9'), findsOneWidget);
      expect(find.text('小窗播放'), findsOneWidget);
      await _tap(tester, '刷新');
      expect(room.refreshed, 1);
      room.currentQualityInfo.value = '原画';
      room.autoExitEnable.value = true;
      room.countdown.value = 3599;
      _size(tester, 800, 340);
      await tester.pumpAndSettle();
      expect(find.text('原画'), findsOneWidget);
      expect(find.text('59:59'), findsOneWidget);
      expect(tester.getCenter(find.text('播放信息')).dx, greaterThan(tester.getCenter(find.text('画面尺寸')).dx));
      await _tap(tester, '切换清晰度');
      expect(room.requested, 1);
      expect(find.byType(RoomActions), findsNothing);
    });
  }
  testWidgets('横屏打开定时、弹窗和返回都保持全屏感应，退出后恢复', (tester) async {
    addTearDown(tester.view.reset);
    _size(tester, 780, 350);
    const channel = MethodChannel('auto_orientation');
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final room = _Room();
    room.fullScreenState.value = true;
    room.autoExitEnable.value = true;
    await tester.pumpWidget(_app(FullscreenRotation(child: _actionHome(room))));
    await _tap(tester, '打开');
    await _tap(tester, '定时关闭');
    await _tap(tester, '倒计时时长');
    await _tap(tester, '取消');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls.single.method, 'setLandscapeAuto');
    expect(calls.single.arguments, {'forceSensor': true});
    await tester.pumpWidget(const SizedBox());
    expect(calls.last.method, 'setScreenOrientationUser');
  });
  testWidgets('大字窄屏可设最长时长，超过范围的存储值不会令滚轮越界', (tester) async {
    addTearDown(tester.view.reset);
    _size(tester, 264, 360);
    await tester.pumpWidget(_app(const Scaffold(), scale: 1.5));
    final result = pickDuration(title: '倒计时时长', minutes: 1500);
    await tester.pumpAndSettle();
    await _tap(tester, '确定');
    expect(await result, 1439);
  });
  testWidgets('分屏和大字下菜单可滚动，长画质名不挤掉其他操作', (tester) async {
    addTearDown(tester.view.reset);
    _size(tester, 252, 305);
    final room = _Room();
    room.currentQualityInfo.value = '超长清晰度名称' * 10;
    await tester.pumpWidget(_app(_actionHome(room), scale: 1.45));
    await _tap(tester, '打开');
    await tester.ensureVisible(find.text('播放信息'));
    await tester.pumpAndSettle();
    expect(find.text('播放信息').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });
  testWidgets('全局定时只在确认后写入，取消和系统返回保留原值', (tester) async {
    addTearDown(tester.view.reset);
    _size(tester, 390, 844);
    await tester.pumpWidget(_app(const AutoExitSettingsPage()));
    await _tap(tester, '启用定时关闭');
    await _tap(tester, '倒计时时长');
    await _tap(tester, '90分钟');
    expect(settings.autoExitDuration.value, 60);
    await _tap(tester, '取消');
    expect(settings.autoExitDuration.value, 60);
    await _tap(tester, '倒计时时长');
    await _tap(tester, '15分钟');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(settings.autoExitDuration.value, 60);
    await _tap(tester, '倒计时时长');
    await _tap(tester, '90分钟');
    await _tap(tester, '确定');
    expect(settings.autoExitDuration.value, 90);
    expect(storage.values[LocalStorageService.kAutoExitDuration], 90);
    expect(find.text('1小时30分钟'), findsOneWidget);
    expect(settings.roomAutoExitDuration.value, 60);
  });
  testWidgets('直播间定时调整保留全局设置，关闭后不再计时', (tester) async {
    addTearDown(tester.view.reset);
    _size(tester, 390, 844);
    final room = _Room();
    addTearDown(() => room.autoExitTimer?.cancel());
    await tester.pumpWidget(_app(_actionHome(room)));
    await _tap(tester, '打开');
    await _tap(tester, '定时关闭');
    await _tap(tester, '启用定时关闭');
    expect(find.byType(AutoExitCountdown), findsOneWidget);
    await _tap(tester, '倒计时时长');
    await _tap(tester, '30分钟');
    await _tap(tester, '确定');
    expect(settings.roomAutoExitDuration.value, 30);
    expect(storage.values[LocalStorageService.kRoomAutoExitDuration], 30);
    expect(settings.autoExitDuration.value, 60);
    expect(room.countdown.value, 1800);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('29:59'), findsOneWidget);
    await _tap(tester, '启用定时关闭');
    expect(room.autoExitTimer!.isActive, isFalse);
    expect(find.byType(AutoExitCountdown), findsNothing);
  });
  testWidgets('关注更新间隔不可为零，滚轮可以设定任意分钟，旋转后保留', (tester) async {
    addTearDown(tester.view.reset);
    _size(tester, 330, 700);
    await tester.pumpWidget(_app(const Scaffold()));
    final result = pickDuration(title: '自动更新间隔', minutes: 0, refresh: true);
    await tester.pumpAndSettle();
    expect(find.text('请至少选择 1 分钟'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '确定')).onPressed, isNull);
    await _tap(tester, '10分钟');
    final wheels = find.byType(CupertinoPicker);
    tester.widget<CupertinoPicker>(wheels.first).scrollController!.jumpToItem(2);
    tester.widget<CupertinoPicker>(wheels.last).scrollController!.jumpToItem(47);
    await tester.pumpAndSettle();
    _size(tester, 720, 320);
    await tester.pumpAndSettle();
    expect(tester.widget<CupertinoPicker>(wheels.last).scrollController!.selectedItem, 47);
    await _tap(tester, '确定');
    expect(await result, 167);
  });
  testWidgets('播放信息按轨道分别复制，码率和 OSD 开关可用', (tester) async {
    final copied = <String>[];
    int toggles = 0;
    await tester.pumpWidget(_app(
        Scaffold(body: PlayerInfoPanel(state: _sample, osd: false, toggleOsd: () => toggles++, onCopy: copied.add))));
    await _tap(tester, '1920 × 1080');
    await _tap(tester, '显示播放统计');
    expect(toggles, 1);
    await _tap(tester, '视频轨道');
    expect(find.text('4.51 Mbps'), findsOneWidget);
    await _tap(tester, '音频轨道');
    expect(copied.first, 'Resolution\n1920x1080');
    expect(copied[1], contains('h264'));
    expect(copied[1], isNot(contains('aac')));
    expect(copied[2], contains('aac'));
    expect(find.text('128 kbps'), findsOneWidget);
  });
  testWidgets('播放数据未就绪时显示占位，窄屏不显示 null', (tester) async {
    addTearDown(tester.view.reset);
    _size(tester, 248, 360);
    await tester.pumpWidget(_app(
        Scaffold(body: PlayerInfoPanel(state: const PlayerState(), osd: true, toggleOsd: () {}, onCopy: (_) {})),
        scale: 1.5));
    await tester.pumpAndSettle();
    expect(find.text('暂未获取'), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('操作提示和加载状态通过应用统一入口显示', (tester) async {
    addTearDown(tester.view.reset);
    _size(tester, 310, 450);
    await tester.pumpWidget(MaterialApp(
        theme: CouiTheme.build(brightness: Brightness.dark),
        builder: FlutterSmartDialog.init(
            toastBuilder: CouiToast.new, loadingBuilder: (msg) => AppLoaddingWidget(message: msg)),
        home: const Scaffold()));
    SmartDialog.showToast('已复制到剪贴板');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('已复制到剪贴板'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    SmartDialog.showLoading(msg: '正在保存截图');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('正在保存截图'), findsOneWidget);
    SmartDialog.dismiss(status: SmartStatus.loading);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
