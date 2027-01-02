import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/history_service.dart';

class _Clock extends Stopwatch {
  @override
  Duration elapsed = Duration.zero;

  @override
  void reset() => elapsed = Duration.zero;
}

// Exercise the real Hive-backed DB methods, with gates only for IO ordering.
class _Database extends DBService {
  Completer<void>? saveGate;
  Completer<void>? deleteGate;
  bool failDelete = false;

  @override
  Future<void> addOrUpdateHistory(History history) async {
    if (saveGate != null) await saveGate!.future;
    await super.addOrUpdateHistory(history);
  }

  @override
  Future<void> delHistory(String id) async {
    if (deleteGate != null) await deleteGate!.future;
    if (failDelete) throw StateError('delete failed');
    await super.delHistory(id);
  }
}

History _history(String room) => History(
      id: 'site_$room',
      roomId: room,
      siteId: 'site',
      userName: room,
      face: '',
      updateTime: DateTime(2026),
    );

void main() {
  late _Database db;
  late _Clock clock;
  late HistoryService service;

  setUpAll(() => Hive.registerAdapter(HistoryAdapter()));
  setUp(() async {
    db = _Database();
    Get.put<DBService>(db);
    db.historyBox = await Hive.openBox<History>('r14-browse-history', bytes: Uint8List(0));
    clock = _Clock();
  });
  tearDown(() async {
    await Hive.close();
    Get.reset();
  });

  for (final clear in [false, true]) {
    for (final periodic in [false, true]) {
      testWidgets('活动历史${clear ? '清空' : '删除'}后${periodic ? '周期保存及' : ''}退出不会复活记录', (tester) async {
        service = HistoryService(stopwatch: clock);
        await db.addOrUpdateHistory(_history('old'));
        service.start(_history('active'));
        await tester.pump();
        if (clear) {
          await service.historyClear();
        } else {
          await service.delHistory('site_active');
        }
        final visibleAfterDelete = service.getHistory('site_active');
        clock.elapsed = const Duration(seconds: 121);
        if (periodic) await tester.pump(const Duration(minutes: 2));
        final afterPeriodic = db.getHistory('site_active');
        service.stop();
        await tester.pump();
        expect(visibleAfterDelete, isNull);
        expect(afterPeriodic, isNull);
        expect(db.getHistory('site_active'), isNull);
        expect(db.getHistories().map((item) => item.id), clear ? isEmpty : ['site_old']);
      });
    }

    testWidgets('${clear ? '清空' : '删除'}后显式重新进入同一房间，从零创建新观看记录', (tester) async {
      service = HistoryService(stopwatch: clock);
      service.start(_history('active'));
      clock.elapsed = const Duration(seconds: 120);
      await tester.pump(const Duration(minutes: 2));
      if (clear) {
        await service.historyClear();
      } else {
        await service.delHistory('site_active');
      }
      // A room-detail refresh within this same visit must not undo deletion.
      service.start(_history('active'));
      clock.elapsed = const Duration(seconds: 129);
      service.stop();
      await tester.pump();
      final afterClose = db.getHistory('site_active');
      service.start(_history('active'));
      clock.elapsed = const Duration(seconds: 7);
      service.stop();
      await tester.pump();
      expect(afterClose, isNull);
      expect(db.getHistory('site_active')!.duration.inSeconds, 7);
    });
  }

  testWidgets('删除活动历史只禁止自动重建，不中断关注观看增量或其他房间历史', (tester) async {
    service = HistoryService(stopwatch: clock);
    final increments = <int>[];
    final subscription = EventBus.instance.listen(Constant.kUpdateFollow, (event) {
      if (event.room == 'site_active') increments.add(event.seconds as int);
    });
    addTearDown(subscription.cancel);
    await db.addOrUpdateHistory(_history('old'));
    service.start(_history('active'));
    await tester.pump();
    await service.delHistory('site_active');
    clock.elapsed = const Duration(seconds: 120);
    await tester.pump(const Duration(minutes: 2));
    clock.elapsed = const Duration(seconds: 125);
    service.stop();
    await tester.pump();
    expect(increments, [120, 5]);
    expect(db.getHistory('site_active'), isNull);
    expect(db.getHistory('site_old'), isNotNull);
  });

  testWidgets('删除其他房间不影响当前观看历史的周期与退出保存', (tester) async {
    service = HistoryService(stopwatch: clock);
    await db.addOrUpdateHistory(_history('old'));
    service.start(_history('active'));
    await tester.pump();
    await service.delHistory('site_old');
    clock.elapsed = const Duration(seconds: 120);
    await tester.pump(const Duration(minutes: 2));
    clock.elapsed = const Duration(seconds: 125);
    service.stop();
    await tester.pump();
    expect(db.getHistory('site_old'), isNull);
    expect(db.getHistory('site_active')!.duration.inSeconds, 125);
  });

  testWidgets('删除失败可重试且当前会话仍可保存，不永久丢失新观看秒数', (tester) async {
    service = HistoryService(stopwatch: clock);
    service.start(_history('active'));
    await tester.pump();
    db.failDelete = true;
    await expectLater(service.delHistory('site_active'), throwsStateError);
    final visibleAfterFailure = service.getHistory('site_active');
    clock.elapsed = const Duration(seconds: 120);
    await tester.pump(const Duration(minutes: 2));
    service.stop();
    await tester.pump();
    expect(visibleAfterFailure, isNotNull);
    expect(db.getHistory('site_active')!.duration.inSeconds, 120);
    db.failDelete = false;
    await service.delHistory('site_active');
    expect(db.getHistory('site_active'), isNull);
  });

  testWidgets('连续两次删除都失败后，不留下过期删除标记阻止后续保存', (tester) async {
    service = HistoryService(stopwatch: clock);
    service.start(_history('active'));
    await tester.pump();
    db.failDelete = true;
    final first = expectLater(service.delHistory('site_active'), throwsStateError);
    final second = expectLater(service.delHistory('site_active'), throwsStateError);
    await Future.wait([first, second]);
    final visibleAfterFailures = service.getHistory('site_active');
    clock.elapsed = const Duration(seconds: 120);
    await tester.pump(const Duration(minutes: 2));
    service.stop();
    await tester.pump();
    expect(visibleAfterFailures, isNotNull);
    expect(db.getHistory('site_active')!.duration.inSeconds, 120);
  });

  for (final clear in [false, true]) {
    testWidgets('首次写入挂起时${clear ? '清空' : '删除'}，等待期间周期与退出保存也不能越过删除', (tester) async {
      service = HistoryService(stopwatch: clock);
      db.saveGate = Completer<void>();
      service.start(_history('active'));
      await tester.pump();
      final remove = clear ? service.historyClear() : service.delHistory('site_active');
      clock.elapsed = const Duration(seconds: 120);
      await tester.pump(const Duration(minutes: 2));
      service.stop();
      db.saveGate!.complete();
      await remove;
      await tester.pump();
      expect(db.getHistory('site_active'), isNull);
    });
  }

  testWidgets('删除IO挂起期间继续观看，完成后不会被排队的周期写入复活', (tester) async {
    service = HistoryService(stopwatch: clock);
    service.start(_history('active'));
    await tester.pump();
    db.deleteGate = Completer<void>();
    final remove = service.delHistory('site_active');
    await tester.pump();
    clock.elapsed = const Duration(seconds: 120);
    await tester.pump(const Duration(minutes: 2));
    db.deleteGate!.complete();
    await remove;
    clock.elapsed = const Duration(seconds: 125);
    service.stop();
    await tester.pump();
    expect(db.getHistory('site_active'), isNull);
  });
}
