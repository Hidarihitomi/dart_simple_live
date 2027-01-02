import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/modules/live_room/live_room_controller.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/player/player_controls.dart';
import 'package:simple_live_app/modules/live_room/player/player_follow_tile.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/coui/coui_side_panel.dart';
import 'package:simple_live_app/widgets/net_image.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _PortraitRoom extends LiveRoomController {
  _PortraitRoom() : super(pSite: Sites.allSites['douyu']!, pRoomId: '1');
  @override
  void resetRoom(Site site, String roomId) {
    rxSite.value = site;
    rxRoomId.value = roomId;
  }
}

class _Room extends Fake implements LiveRoomController {
  final current = '1'.obs;
  @override
  Site get site => Sites.allSites['douyu']!;
  @override
  String get roomId => current.value;
  @override
  bool get usePortraitControls => false;
  @override
  void resetRoom(Site site, String roomId) => current.value = roomId;
}

class _Service extends FollowService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
  int refreshes = 0;
  @override
  Future<void> loadData({bool updateStatus = true, int? cycle}) async {
    refreshes++;
  }
}

FollowUser _user(String room, String tag, {String site = 'douyu'}) => FollowUser(
    id: '${site}_$room',
    roomId: room,
    siteId: site,
    userName: '长昵称' * 12,
    face: '',
    addTime: DateTime(2026),
    tag: tag,
    watchDurationSec: 5574960)
  ..liveStatus.value = 2;

class _Page extends LiveRoomPage {
  const _Page(this.controller);
  @override
  final LiveRoomController controller;
}

Future<_PortraitRoom> _openFollowTab(WidgetTester tester, _Service service) async {
  await tester.pumpWidget(const GetMaterialApp(home: Scaffold(body: Text('上一页'))));
  await tester.pumpAndSettle();
  Get.put<AppSettingsController>(_Settings());
  Get.put<FollowService>(service);
  final room = _PortraitRoom();
  Get.to(() => Scaffold(body: SizedBox(width: 252, child: _Page(room).buildMessageArea())));
  await tester.pumpAndSettle();
  await tester.tap(find.text('关注'));
  await tester.pumpAndSettle();
  return room;
}

void main() {
  tearDown(() => Get.reset());

  testWidgets('直播间内嵌关注栏短列表可刷新，跨平台同号房只切换播放选中，不退出直播间', (tester) async {
    final service = _Service();
    final first = _user('1', '音乐')..remark = '电台';
    final other = _user('1', '游戏', site: 'huya')
      ..remark = '联赛'
      ..watchDurationSec = 5400;
    final third = _user('2', '聊天');
    service.liveList.assignAll([first, other, third]);
    final room = await _openFollowTab(tester, service);
    final selected = find.byWidgetPredicate((widget) => widget is PlayerFollowTile && widget.playing);
    expect(tester.widget<PlayerFollowTile>(selected).item, same(first));
    expect(find.text('电台'), findsOneWidget);
    expect(find.text('联赛'), findsOneWidget);
    expect(find.textContaining('1548.6h'), findsNWidgets(2));
    expect(find.textContaining('1.5h'), findsOneWidget);
    expect(find.text('观看中'), findsOneWidget);
    expect(find.text('直播中'), findsNWidgets(2));
    await tester.drag(find.byType(RefreshIndicator), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(service.refreshes, 1);
    await tester.tap(find.text('联赛'));
    await tester.pumpAndSettle();
    expect(room.site.id, 'huya');
    expect(room.roomId, '1');
    expect(find.text('上一页'), findsNothing);
    expect(find.text('关注'), findsOneWidget);
    expect(find.text('观看中'), findsOneWidget);
    expect(find.text('直播中'), findsNWidgets(2));
    expect(tester.widget<PlayerFollowTile>(selected).item, same(other));
    await tester.tap(find.text(third.userName));
    await tester.pumpAndSettle();
    expect(room.site.id, 'douyu');
    expect(room.roomId, '2');
    expect(tester.widget<PlayerFollowTile>(selected).item, same(third));
    service.liveList.clear();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(RefreshIndicator), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(service.refreshes, 2);
    expect(find.text('暂无关注的主播开播'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('直播间内嵌关注栏忽略失效平台，空列表可刷新并恢复有效房间', (tester) async {
    final service = _Service();
    service.liveList.add(_user('9', '已停用', site: 'obsolete'));
    await _openFollowTab(tester, service);
    expect(tester.takeException(), isNull);
    expect(find.text('暂无关注的主播开播'), findsOneWidget);
    await tester.drag(find.byType(RefreshIndicator), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(service.refreshes, 1);
    service.updating.value = true;
    await tester.pump();
    expect(find.text('正在更新直播状态'), findsOneWidget);
    service.updating.value = false;
    service.liveList.add(_user('2', '音乐'));
    await tester.pumpAndSettle();
    expect(find.text('暂无关注的主播开播'), findsNothing);
    expect(find.textContaining('已停用'), findsNothing);
    expect(find.textContaining('音乐'), findsOneWidget);
    expect(find.text('直播中'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏关注抽屉按可用宽度重排，保留挖孔、切房和短列表刷新', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(920, 410);
    tester.view.padding = const FakeViewPadding(right: 44);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        builder: FlutterSmartDialog.init(), navigatorObservers: [FlutterSmartDialog.observer], home: const Scaffold()));
    await tester.pumpAndSettle();
    final room = _Room();
    final service = _Service();
    Get.put<FollowService>(service);
    service.liveList.assignAll([_user('1', ' 全部 '), _user('2', '音乐'), _user('3', '')..siteId = 'obsolete']);
    showFollowUser(room);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(CouiSidePanel)).width, closeTo(920 * .36, 1));
    expect(tester.getRect(find.byType(PlayerFollowTile).first).right, lessThan(920 - 44));
    expect(tester.getSize(find.byType(NetImage).first).width, 34);
    expect(find.text('观看中'), findsOneWidget);
    expect(find.text('直播中'), findsOneWidget);
    expect(find.textContaining('全部'), findsNothing);
    expect(find.textContaining('音乐'), findsOneWidget);
    expect(find.textContaining('1548.6h'), findsNWidgets(2));
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(service.refreshes, 1);
    final saved = service.liveList.toList();
    service.liveList.clear();
    service.updating.value = true;
    await tester.pump();
    expect(find.text('正在更新直播状态'), findsOneWidget);
    service.updating.value = false;
    await tester.pumpAndSettle();
    expect(find.text('暂无关注的主播开播'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(service.refreshes, 2);
    service.liveList.assignAll(saved);
    await tester.pumpAndSettle();
    expect(find.text('暂无关注的主播开播'), findsNothing);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(540, 280);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ListView)).width, 240);
    await tester.scrollUntilVisible(find.text('直播中'), 96);
    await tester.pumpAndSettle();
    await tester.tap(find.text('直播中'));
    await tester.pumpAndSettle();
    expect(room.roomId, '2');
    expect(find.byType(CouiSidePanel), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('竖屏关注弹层过滤失效站点，空状态和短列表可刷新，选房后只关闭弹层', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold(body: Text('直播间'))));
    await tester.pumpAndSettle();
    Get.put<AppSettingsController>(_Settings());
    final service = _Service();
    Get.put<FollowService>(service);
    final room = _PortraitRoom();
    service.liveList.add(_user('3', '过期')..siteId = 'obsolete');
    showFollowUser(room);
    await tester.pumpAndSettle();
    expect(find.text('暂无关注的主播开播'), findsOneWidget);
    expect(find.byType(CouiSidePanel), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(service.refreshes, 1);
    service.liveList.add(_user('2', '音乐'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerFollowTile), findsOneWidget);
    expect(find.textContaining('过期'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(service.refreshes, 2);
    await tester.tap(find.text('直播中'));
    await tester.pumpAndSettle();
    expect(room.roomId, '2');
    expect(find.text('关注列表'), findsNothing);
    expect(find.text('直播间'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
