import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/follow_user/follow_app_setting/follow_app_settings_controller.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/history_service.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Follows extends FollowService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Clock extends Stopwatch {
  @override
  Duration elapsed = Duration.zero;

  @override
  void reset() => elapsed = Duration.zero;
}

History _history(String room, String? duration) => History(
      id: 'site_$room',
      roomId: room,
      siteId: 'site',
      userName: room,
      face: '',
      updateTime: DateTime(2026),
      watchDuration: duration,
    );

FollowUser _follow(String room) => FollowUser(
      id: 'site_$room',
      roomId: room,
      siteId: 'site',
      userName: room,
      face: '',
      addTime: DateTime(2026),
      tag: '音乐',
      watchDurationSec: 87,
    );

void main() {
  late DBService db;
  setUpAll(() {
    Hive.registerAdapter(HistoryAdapter());
    Hive.registerAdapter(FollowUserAdapter());
    Hive.registerAdapter(FollowUserTagAdapter());
  });
  setUp(() async {
    db = Get.put(DBService());
    db.historyBox = await Hive.openBox<History>('local-history', bytes: Uint8List(0));
    db.followBox = await Hive.openBox<FollowUser>('local-follows', bytes: Uint8List(0));
    db.tagBox = await Hive.openBox<FollowUserTag>('local-tags', bytes: Uint8List(0));
  });
  tearDown(() async {
    await Hive.close();
    Get.reset();
  });

  test('清理候选只含有效且低于阈值的最早观看记录，缺失和损坏不能算成零时长', () async {
    Get.put<AppSettingsController>(_Settings());
    final follows = Get.put<FollowService>(_Follows());
    Get.put(HistoryService());
    final settings = FollowAppSettingsController();
    final records = <String, String?>{
      'missing': null,
      'invalid': 'bad:01:02',
      'old': '00:29:59',
      'exact': '00:30:00',
      'zero': '00:00:00',
      'recent': '00:02:03',
    };
    for (final entry in records.entries) {
      follows.followList.add(_follow(entry.key));
      await db.addOrUpdateHistory(
          _history(entry.key, entry.value)..updateTime = DateTime(2026, 1, follows.followList.length));
    }
    settings.takeLast.value = 2;
    expect(settings.buildAutoCleanPool().map((user) => user.roomId), unorderedEquals(['old', 'zero']));
    await db.addOrUpdateHistory(_history('invalid', 'broken'));
    settings.takeLast.value = 15;
    expect(settings.buildAutoCleanPool().map((user) => user.roomId), unorderedEquals(['old', 'zero', 'recent']));
    expect(db.getHistory('site_missing')!.watchDuration, isNull);
  });

  test('读取异常历史时长不抛错、不回写，也不影响正常的长时记录', () async {
    final service = HistoryService();
    await db.addOrUpdateHistory(_history('valid', '100:02:03'));
    for (final value in [null, '', 'broken', 'bad:01:02', '-1:01:02', '0:60:00', '0:00:60', '9999999999:00:00']) {
      await db.addOrUpdateHistory(_history('bad', value));
      expect(service.getHistoryDurationSec(followUserId: 'site_bad'), 0, reason: '$value');
      expect(db.getHistory('site_bad')!.watchDuration, value);
    }
    expect(service.getHistoryDurationSec(followUserId: 'site_valid'), 360123);
  });

  testWidgets('旧时长损坏仍可切房并保存两间房各自的新增秒数', (tester) async {
    final clock = _Clock();
    final service = HistoryService(stopwatch: clock);
    await db.addOrUpdateHistory(_history('bad', 'broken')..syncDuration = 2);
    await db.addOrUpdateHistory(_history('valid', '100:02:03'));
    service.reset('site_bad');
    clock.elapsed = const Duration(seconds: 4);
    service.reset('site_valid');
    clock.elapsed = const Duration(seconds: 7);
    service.stop();
    await tester.pump();
    expect(db.getHistory('site_bad')!.duration.inSeconds, 4);
    expect(db.getHistory('site_bad')!.syncDuration, 6);
    expect(db.getHistory('site_valid')!.duration.inSeconds, 360130);
    expect(db.getHistory('site_valid')!.syncDuration, 7);
  });

  test('校准关注只采信有效历史，保留坏值对应的关注秒数且仍重建标签', () async {
    final records = {'a': 'broken', 'b': '100:02:03', 'c': '0:00:00', 'd': 'bad:01:02', 'e': null};
    for (final entry in records.entries) {
      await db.addFollow(_follow(entry.key));
      await db.addOrUpdateHistory(_history(entry.key, entry.value));
    }
    await FollowService().followUserAllDataCheck();
    expect({for (final f in db.getFollowList()) f.roomId: f.watchDurationSec},
        {'a': 87, 'b': 360123, 'c': 0, 'd': 87, 'e': 87});
    expect(db.tagBox.values.single.userId, unorderedEquals(records.keys.map((key) => 'site_$key')));
    expect(db.getHistory('site_a')!.watchDuration, 'broken');
  });

  test('导入末行解析失败时不覆盖原关注，也不留下前面新增的关注', () async {
    await db.addFollow(_follow('a'));
    final content = jsonEncode([
      {..._follow('a').toJson(), 'watchDurationSec': 0},
      _follow('b').toJson(),
      {..._follow('c').toJson(), 'addTime': 'invalid'},
    ]);
    await expectLater(FollowService().inputJson(content), throwsFormatException);
    expect({for (final f in db.getFollowList()) f.roomId: f.watchDurationSec}, {'a': 87});
  });

  test('关注有备注但旧拼音为空时仍能累计时长，改备注后重新生成检索拼音', () async {
    Get.put<AppSettingsController>(_Settings());
    final service = FollowService();
    final user = _follow('a')
      ..remark = '你好'
      ..romanName = null;
    service.followList.add(user);
    await service.updateFollowHistory(user.id, 5);
    expect(db.followBox.get(user.id)!.watchDurationSec, 92);
    expect(db.followBox.get(user.id)!.romanName, 'nh');
    user.remark = '早安';
    await service.addFollow(user);
    expect(db.followBox.get(user.id)!.romanName, 'za');
  });

  test('正常导入后无需重启即可读取和重新导出关注及标签', () async {
    Get.put<AppSettingsController>(_Settings());
    final service = FollowService();
    await db.addFollow(_follow('a'));
    service.followList.assignAll(db.getFollowList());
    await service.inputJson(jsonEncode([_follow('b').toJson()]));
    expect(db.followBox.length, 2);
    expect(service.followTagList.single.userId, unorderedEquals(['site_a', 'site_b']));
    expect(
        (jsonDecode(service.generateJson()) as List).map((item) => item['id']), unorderedEquals(['site_a', 'site_b']));
  });
}
