import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_snapshot.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/sync_service.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}

  @override
  Future<void> setFollowSnapshot(FollowSnapshot followSnapshot) async {}
}

class _Follows extends FollowService {
  Completer<void>? statusGate;

  @override
  Future<void> updateLiveInformation(FollowUser item) async {
    await statusGate?.future;
    await super.updateLiveInformation(item);
  }

  @override
  void initTimer() {}
}

FollowUser _follow(String id) =>
    FollowUser(id: id, roomId: id, siteId: 'site', userName: id, face: '', addTime: DateTime(2026), tag: '全部');
History _history(String id) =>
    History(id: id, roomId: id, siteId: 'site', userName: id, face: '', updateTime: DateTime(2026));
FollowUserTag _tag(String id) => FollowUserTag(id: id, tag: id, userId: []);

void main() {
  late DBService db;
  late FollowService follows;
  late RemoteSyncRoomController remote;
  late shelf.Handler http;
  setUpAll(() {
    Hive.registerAdapter(FollowUserAdapter());
    Hive.registerAdapter(FollowUserTagAdapter());
    Hive.registerAdapter(HistoryAdapter());
  });
  setUp(() async {
    Get.testMode = true;
    db = Get.put(DBService());
    db.followBox = await Hive.openBox<FollowUser>('sync-follows', bytes: Uint8List(0));
    db.tagBox = await Hive.openBox<FollowUserTag>('sync-tags', bytes: Uint8List(0));
    db.historyBox = await Hive.openBox<History>('sync-history', bytes: Uint8List(0));
    await db.followBox.put('A', _follow('A'));
    await db.tagBox.put('A', _tag('A'));
    await db.historyBox.put('A', _history('A'));
    Get.put<AppSettingsController>(_Settings());
    follows = Get.put<FollowService>(_Follows());
    http = SyncService().createHandler();
    remote = RemoteSyncRoomController('test');
  });
  tearDown(() async {
    remote.onClose();
    Get.reset();
    await Hive.close();
  });

  Future<Map<String, dynamic>> receiveHttp(String type, bool overlay, Object payload) async {
    final response = await http(shelf.Request(
        'POST', Uri.parse('http://localhost/sync/$type?overlay=${overlay ? 1 : 0}'),
        body: jsonEncode(payload)));
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(GetMaterialApp(builder: FlutterSmartDialog.init(), home: const Scaffold()));
  }

  for (final transport in ['http', 'remote']) {
    for (final type in ['follow', 'history', if (transport == 'http') 'tag']) {
      for (final overlay in [false, true]) {
        for (final malformed in [false, true]) {
          testWidgets(
              '$transport $type overlay=$overlay rejects ${malformed ? 'non-list' : 'valid B then invalid C'} without any write',
              (tester) async {
            await mount(tester);
            final Box<dynamic> box = switch (type) {
              'follow' => db.followBox,
              'tag' => db.tagBox,
              _ => db.historyBox,
            };
            final before = jsonEncode(box.values.map((item) => item.toJson()).toList());
            final valid = switch (type) {
              'follow' => _follow('B').toJson(),
              'tag' => _tag('B').toJson(),
              _ => _history('B').toJson(),
            };
            final payload = malformed
                ? {'not': 'a list'}
                : [
                    valid,
                    {'id': 'C'}
                  ];
            await tester.runAsync(() async {
              if (transport == 'http') {
                expect((await receiveHttp(type, overlay, payload))['status'], false);
              } else if (type == 'follow') {
                await remote.onReceiveFavorite(overlay, jsonEncode(payload));
              } else {
                await remote.onReceiveHistory(overlay, jsonEncode(payload));
              }
            });
            expect(jsonEncode(box.values.map((item) => item.toJson()).toList()), before);
            await tester.pump(const Duration(seconds: 5));
            SmartDialog.dismiss(status: SmartStatus.allToast);
            await tester.pump(const Duration(seconds: 1));
            await tester.pumpAndSettle();
          });
        }
      }
    }
    testWidgets('$transport successful follow sync immediately replaces in-memory lists', (tester) async {
      await mount(tester);
      // Simulate an in-flight status request retaining the old object.
      final stale = follows.followList.single;
      final gate = Completer<void>();
      (follows as _Follows).statusGate = gate;
      follows.startUpdateStatus();
      expect(follows.updating.value, true);
      await tester.runAsync(() async {
        if (transport == 'http') {
          expect((await receiveHttp('follow', true, [_follow('B').toJson()]))['status'], true);
        } else {
          await remote.onReceiveFavorite(true, jsonEncode([_follow('B').toJson()]));
        }
        await Future<void>.delayed(Duration.zero);
      });
      expect(follows.followList.map((f) => f.id), ['B']);
      stale.userName = 'stale completion';
      stale.liveStatus.value = 2;
      await tester.runAsync(() async {
        gate.complete();
        for (var i = 0; i < 20 && follows.updating.value; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      });
      expect(follows.updating.value, false);
      expect(follows.followList.map((f) => f.id), ['B']);
      expect(db.followBox.keys, ['B']);
      await tester.pump(const Duration(seconds: 5));
      SmartDialog.dismiss(status: SmartStatus.allToast);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });
  }
  testWidgets('HTTP tag sync reloads tags even with an empty follow list', (tester) async {
    await mount(tester);
    await db.followBox.clear();
    await tester.runAsync(() async {
      expect((await receiveHttp('tag', true, [_tag('B').toJson()]))['status'], true);
      await Future<void>.delayed(Duration.zero);
    });
    expect(follows.followTagList.map((tag) => tag.id), ['B']);
    expect(follows.followList, isEmpty);
    expect(follows.dormantFollowList, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    SmartDialog.dismiss(status: SmartStatus.allToast);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });
}
