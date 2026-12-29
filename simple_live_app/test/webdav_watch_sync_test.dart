import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/utils/extensions/duration_2_str_utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_block.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/common/sync_mode.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/executor/sync_executor.dart';
import 'package:simple_live_app/requests/webdav_client.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class _Server extends Fake implements DAVClient {
  Uint8List? archive;
  bool acceptUpload = true;
  int uploads = 0;
  int? readError;
  void Function()? duringUpload;

  @override
  Future<List<int>> recovery() async {
    if (readError != null || archive == null) {
      final request = RequestOptions(path: '/backup.zip');
      throw DioException(
          requestOptions: request, response: Response(requestOptions: request, statusCode: readError ?? 404));
    }
    return archive!;
  }

  @override
  Future<bool> backup(Uint8List data) async {
    uploads++;
    duringUpload?.call();
    if (acceptUpload) archive = data;
    return acceptUpload;
  }
}

class _FollowService extends FollowService {
  @override
  Future<void> addFollow(FollowUser follow) async => DBService.instance.addFollow(follow);
}

class _Storage extends LocalStorageService {
  @override
  T getValue<T>(dynamic key, T defaultValue) => defaultValue;
}

void main() {
  late _Server server;
  late DBService db;
  final executor = SyncExecutor.instance;
  const id = 'site_1';
  const follows = 'SimpleLive_follows.json';
  const histories = 'SimpleLive_histories.json';

  void configure({bool follow = true, bool history = true}) {
    executor.buildExecutorAttr(server,
        isSyncFollows: follow,
        isSyncHistories: history,
        isSyncBlockWord: false,
        isSyncAccount: false,
        isSyncSetting: false);
  }

  setUpAll(() {
    Hive.registerAdapter(FollowUserAdapter());
    Hive.registerAdapter(HistoryAdapter());
    Hive.registerAdapter(FollowUserTagAdapter());
    Hive.registerAdapter(FollowUserBlockAdapter());
  });
  setUp(() async {
    server = _Server();
    db = Get.put(DBService());
    Get.put<LocalStorageService>(_Storage());
    db.followBox = await Hive.openBox<FollowUser>('follows', bytes: Uint8List(0));
    db.tagBox = await Hive.openBox<FollowUserTag>('tags', bytes: Uint8List(0));
    db.historyBox = await Hive.openBox<History>('histories', bytes: Uint8List(0));
    db.followUserBlockBox = await Hive.openBox<FollowUserBlock>('blocks', bytes: Uint8List(0));
    await db.addFollow(FollowUser(
        id: id,
        roomId: '1',
        siteId: 'site',
        userName: 'name',
        face: '',
        addTime: DateTime(2026, 2),
        watchDurationSec: 100,
        syncDuration: 25)
      ..liveStatus.value = 2);
    await db.addOrUpdateHistory(History(
        id: id,
        roomId: '1',
        siteId: 'site',
        userName: 'name',
        face: '',
        updateTime: DateTime(2026, 2),
        watchDuration: '0:01:40',
        syncDuration: 25));
    configure();
  });
  tearDown(() async {
    await Hive.close();
    Get.reset();
  });

  void local(int total, int pending) {
    final follow = db.followBox.get(id)!;
    final history = db.getHistory(id)!;
    expect([follow.watchDurationSec, follow.syncDuration], [total, pending]);
    expect([history.duration.inSeconds, history.syncDuration], [total, pending]);
  }

  void remote(int total) {
    final archive = ZipDecoder().decodeBytes(server.archive!);
    for (final file in [follows, histories]) {
      final row = jsonDecode(utf8.decode(archive.findFile(file)!.content))['data'].single;
      expect(row['syncDuration'], 0);
      expect((row['watchDuration'] as String).toDuration().inSeconds, total);
      if (file == follows) expect(row['watchDurationSec'], total);
    }
  }

  void update(int total, int pending) {
    db.followBox.get(id)!
      ..watchDurationSec = total
      ..syncDuration = pending;
    db.getHistory(id)!
      ..watchDuration = Duration(seconds: total).toHMSString()
      ..syncDuration = pending;
  }

  for (final mode in [SyncMode.uploadAll, SyncMode.bidirectional]) {
    test('首次 $mode 不重复计算增量，多次双向同步仅追加新时长', () async {
      await executor.sync(mode);
      remote(100);
      local(100, 0);
      await executor.sync(SyncMode.bidirectional);
      local(100, 0);
      update(111, 11);
      await executor.sync(SyncMode.bidirectional);
      await executor.sync(SyncMode.bidirectional);
      remote(111);
      local(111, 0);
      expect(db.followBox.get(id)!.liveStatus.value, 2);
    });
  }

  test('全量和双向上传失败均保留本地时长、增量和旧备份，重试只合并一次', () async {
    server.acceptUpload = false;
    await expectLater(executor.sync(SyncMode.uploadAll), throwsStateError);
    local(100, 25);
    server.acceptUpload = true;
    await executor.sync(SyncMode.uploadAll);
    update(80, 10);
    server.acceptUpload = false;
    await expectLater(executor.sync(SyncMode.bidirectional), throwsStateError);
    local(80, 10);
    remote(100);
    server.acceptUpload = true;
    await executor.sync(SyncMode.bidirectional);
    await executor.sync(SyncMode.bidirectional);
    local(110, 0);
    remote(110);
  });

  test('上传过程中新增的秒数保留到下一次同步', () async {
    await executor.sync(SyncMode.uploadAll);
    update(110, 10);
    server.duringUpload = () => update(118, 18);
    await executor.sync(SyncMode.bidirectional);
    remote(110);
    local(118, 8);
    server.duringUpload = null;
    await executor.sync(SyncMode.bidirectional);
    remote(118);
    local(118, 0);
  });

  test('读失败时不尝试覆盖远端或清本地，空备份恢复不报成功', () async {
    await expectLater(executor.sync(SyncMode.recoveryAll), throwsA(isA<DioException>()));
    server.readError = 503;
    await expectLater(executor.sync(SyncMode.bidirectional), throwsA(isA<DioException>()));
    expect(server.uploads, 0);
    local(100, 25);
  });

  test('仅选择关注时不清除未选中的历史增量', () async {
    configure(history: false);
    await executor.sync(SyncMode.uploadAll);
    expect(db.followBox.get(id)!.syncDuration, 0);
    expect(db.getHistory(id)!.syncDuration, 25);
    expect(ZipDecoder().decodeBytes(server.archive!).findFile(histories), isNull);
  });

  test('仅同步关注后再播放，两个待同步的时长各自累计，不覆盖未选择的云端历史', () async {
    await executor.sync(SyncMode.uploadAll);
    update(125, 25);
    configure(history: false);
    await executor.sync(SyncMode.bidirectional);
    final previous = ZipDecoder().decodeBytes(server.archive!).findFile(histories)!;
    expect(jsonDecode(utf8.decode(previous.content))['data'].single['watchDuration'], '0:01:40');
    final service = _FollowService()..followList.add(db.followBox.get(id)!);
    await service.updateFollowHistory(id, 5);
    db.getHistory(id)!
      ..watchDuration = '0:02:10'
      ..syncDuration += 5;
    expect(db.followBox.get(id)!.syncDuration, 5);
    expect(db.getHistory(id)!.syncDuration, 30);
    configure();
    await executor.sync(SyncMode.bidirectional);
    remote(130);
    local(130, 0);
  });

  test('双向同步期间新打开的房间和新关注不会在提交时丢失', () async {
    await executor.sync(SyncMode.uploadAll);
    server.duringUpload = () {
      db.historyBox.put('new', db.getHistory(id)!.copyWith(id: 'new', roomId: '2'));
      db.followBox.put('new', FollowUser.fromJson({...db.followBox.get(id)!.toJson(), 'id': 'new', 'roomId': '2'}));
    };
    await executor.sync(SyncMode.bidirectional);
    expect(db.followBox.get('new')!.roomId, '2');
    expect(db.getHistory('new')!.roomId, '2');
  });

  test('首次双向同步保留早年添加的单边关注', () async {
    db.followBox.get(id)!.addTime = DateTime(2022);
    await executor.sync(SyncMode.uploadAll);
    await db.followBox.clear();
    await executor.sync(SyncMode.bidirectional);
    expect(db.followBox.get(id)!.addTime, DateTime(2022));
  });

  test('恢复旧版归档时忽略其他设备待同步的时长，不重复相加', () async {
    final archive = Archive();
    void add(String file, List data) {
      final bytes = utf8.encode(jsonEncode({'data': data}));
      archive.addFile(ArchiveFile(file, bytes.length, bytes));
    }

    add(follows, [db.followBox.get(id)!.toJson()]);
    add('SimpleLive_Tags.json', []);
    add(histories, [db.getHistory(id)!.toJson()]);
    server.archive = Uint8List.fromList(ZipEncoder().encode(archive));
    update(9, 9);
    await executor.sync(SyncMode.recoveryAll);
    expect(server.uploads, 0);
    local(100, 0);
    await executor.sync(SyncMode.bidirectional);
    remote(100);
  });
}
