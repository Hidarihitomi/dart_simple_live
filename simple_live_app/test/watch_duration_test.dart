import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/follow_user/follow_info_setting/follow_info_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/follow_sync_resource.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class _Reader extends Fake implements BinaryReader {
  _Reader(this.values);
  final List<Object?> values;
  int index = 0;

  @override
  int readByte() => values[index++] as int;

  @override
  dynamic read([int? typeId]) => values[index++];
}

class _Writer extends Fake implements BinaryWriter {
  final values = <Object?>[];

  @override
  void writeByte(int byte) => values.add(byte);

  @override
  void write<T>(T value, {bool withTypeId = true}) => values.add(value);
}

class _Storage extends LocalStorageService {
  @override
  T getValue<T>(dynamic key, T defaultValue) => defaultValue;
}

class _HistoryDb extends DBService {
  final histories = <String, History>{};
  int saves = 0;
  bool failFirstSave = false;

  @override
  History? getHistory(String id) => histories[id];

  @override
  Future<void> addOrUpdateHistory(History history) async {
    saves++;
    if (failFirstSave && saves == 1) throw StateError('模拟首次保存失败');
    histories[history.id] = history;
  }
}

class _Stopwatch extends Stopwatch {
  @override
  Duration elapsed = Duration.zero;

  @override
  void reset() => elapsed = Duration.zero;
}

History _history(String id) => History(
      id: id,
      roomId: id,
      siteId: 'site',
      userName: 'name',
      face: '',
      updateTime: DateTime(2026),
    );

void main() {
  final oldData = {
    'id': 'site_1',
    'roomId': '1',
    'siteId': 'site',
    'userName': 'name',
    'face': '',
    'addTime': DateTime(2026).toIso8601String(),
    'watchDuration': '100:02:03',
  };

  test('旧关注备份从时分秒恢复，手工清零后不被旧字段覆盖', () {
    final user = FollowUser.fromJson(oldData);
    expect(user.watchDurationSec, 360123);
    expect(FollowUser.fromJson({...oldData, 'watchDurationSec': 0}).watchDurationSec, 0);
    expect(FollowUser.fromJson({...oldData, 'watchDuration': ''}).watchDurationSec, 0);
    expect(FollowUser.fromJson({...oldData, 'watchDuration': 'invalid'}).watchDurationSec, 0);
    user.watchDurationSec = 30;
    expect(user.toJson()['watchDuration'], '00:00:30');
    expect(user.toMap()['watchDurationSec'], 30);
  });

  test('Hive 读取仅有字段 6 的旧记录，再写入可兼容新旧版本的时长', () {
    final adapter = FollowUserAdapter();
    final user = adapter.read(_Reader([
      7,
      0,
      'site_1',
      1,
      '1',
      2,
      'site',
      3,
      'name',
      4,
      '',
      5,
      DateTime(2026),
      6,
      '04:00:01',
    ]));
    expect(user.watchDurationSec, 14401);
    user.watchDurationSec = 65;
    final writer = _Writer();
    adapter.write(writer, user);
    final fields = {for (int i = 1; i < writer.values.length; i += 2) writer.values[i]: writer.values[i + 1]};
    expect(fields[6], '00:01:05');
    expect(fields[11], 65);
    expect(adapter.read(_Reader(writer.values)).watchDurationSec, 65);
  });

  test('WebDAV 合并旧备份与本地增量一次，回读后两种时长一致', () {
    Get.put<LocalStorageService>(_Storage());
    addTearDown(() => Get.reset());
    final resource = FollowSyncResource();
    final remote = FollowBundle(follows: [FollowUser.fromJson(oldData)]);
    final local = FollowBundle(follows: [FollowUser.fromJson(oldData)..syncDuration = 60]);
    final merged = resource.merge(local, remote);
    final archive = Archive();
    resource.saveRemote(archive, merged);
    final copy = resource.loadRemote(archive)!;
    expect(copy.follows.single.syncDuration, 0);
    expect(copy.follows.single.watchDuration, '100:03:03');
    expect(resource.merge(merged, copy).follows.single.watchDurationSec, 360183);
  });

  test('手工时长支持清零且拒绝非整数及溢出值', () {
    expect(FollowInfoController.parseWatchDuration('0'), 0);
    expect(FollowInfoController.parseWatchDuration('3600'), 3600);
    for (final field in ['', '-1', '0xF', '1.0', '9223372036854775807', '9' * 36]) {
      expect(FollowInfoController.parseWatchDuration(field), isNull);
    }
  });

  testWidgets('周期保存和刷新同一直播间只累计新增秒数，退出时补足尾数', (tester) async {
    final db = Get.put<DBService>(_HistoryDb()) as _HistoryDb;
    addTearDown(() => Get.reset());
    final stopwatch = _Stopwatch();
    final service = HistoryService(stopwatch: stopwatch);
    final history = _history('1')
      ..watchDuration = '01:00:00'
      ..syncDuration = 7;
    service.start(history);
    stopwatch.elapsed = const Duration(seconds: 120, milliseconds: 800);
    await tester.pump(const Duration(minutes: 2));
    expect(history.syncDuration, 127);
    service.start(_history('1'));
    stopwatch.elapsed = const Duration(seconds: 240, milliseconds: 900);
    await tester.pump(const Duration(minutes: 2));
    expect(history.syncDuration, 247);
    stopwatch.elapsed = const Duration(seconds: 241);
    service.stop();
    expect(history.syncDuration, 248);
    expect(history.duration.inSeconds, 3841);
    await tester.pump(const Duration(minutes: 2));
    expect(db.saves, 4);
  });

  testWidgets('切换到新直播间并等待加载时不会继续改写上一条历史', (tester) async {
    Get.put<DBService>(_HistoryDb());
    addTearDown(() => Get.reset());
    final stopwatch = _Stopwatch();
    final service = HistoryService(stopwatch: stopwatch);
    final first = _history('1');
    final second = _history('2');
    service.start(first);
    stopwatch.elapsed = const Duration(seconds: 13);
    service.reset(second.id);
    await tester.pump(const Duration(minutes: 3));
    expect(service.curLiveRoomHistory, isNull);
    service.start(second);
    stopwatch.elapsed = const Duration(seconds: 6);
    service.stop();
    expect(first.duration.inSeconds, 13);
    expect(second.duration.inSeconds, 6);
  });

  testWidgets('首次写入失败不阻断当前房间退出保存和后续房间保存', (tester) async {
    final db = _HistoryDb()..failFirstSave = true;
    Get.put<DBService>(db);
    addTearDown(() => Get.reset());
    final stopwatch = _Stopwatch();
    final service = HistoryService(stopwatch: stopwatch);
    service.start(_history('1'));
    await tester.pump();
    expect(db.histories, isEmpty);
    stopwatch.elapsed = const Duration(seconds: 13);
    service.start(_history('2'));
    stopwatch.elapsed = const Duration(seconds: 6);
    service.stop();
    await tester.pump();
    expect(db.saves, 4);
    expect(db.histories['1']!.duration.inSeconds, 13);
    expect(db.histories['2']!.duration.inSeconds, 6);
  });

  testWidgets('写入尚未开始就切回首个房间，仍接续上次退出时长', (tester) async {
    final db = _HistoryDb();
    Get.put<DBService>(db);
    addTearDown(() => Get.reset());
    final stopwatch = _Stopwatch();
    final service = HistoryService(stopwatch: stopwatch);
    service.start(_history('1'));
    stopwatch.elapsed = const Duration(seconds: 13);
    service.start(_history('2'));
    stopwatch.elapsed = const Duration(seconds: 6);
    service.reset('1');
    stopwatch.elapsed = const Duration(seconds: 4);
    service.stop();
    await tester.pump();
    expect(db.histories['1']!.duration.inSeconds, 17);
    expect(db.histories['1']!.syncDuration, 17);
    expect(db.histories['2']!.duration.inSeconds, 6);
  });
}
