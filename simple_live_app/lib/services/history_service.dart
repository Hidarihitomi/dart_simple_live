import 'dart:async';

import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils/extensions/duration_2_str_utils.dart';
import 'package:simple_live_app/models/db/history.dart';

import 'db_service.dart';

class _HistoryRemoval {
  _HistoryRemoval(this.previous);
  _HistoryRemoval? previous;
  bool failed = false;
}

class HistoryService extends GetxService {
  static HistoryService get instance => Get.find<HistoryService>();
  HistoryService({Stopwatch? stopwatch}) : _stopwatch = stopwatch ?? Stopwatch();

  final Stopwatch _stopwatch;
  int _savedSeconds = 0;
  History? curLiveRoomHistory;

  //两分钟自动保存一次，防止用户直接关闭app，丢失数据
  final _saveInterval = const Duration(minutes: 2);
  Timer? _timer; // 定时器
  Future<void> _pendingSave = Future.value();
  final _pendingHistories = <String, History>{};
  // Session-local removal markers stop timers and pending snapshots from reviving
  // records. Only a new visit or an explicit write opts a room back into history.
  final _removedHistories = <String, _HistoryRemoval>{};

  // 开始计时
  void start(History history) {
    // 刷新当前直播间时复用计时器，避免启动多个周期保存任务。
    if (curLiveRoomHistory?.id == history.id) return;
    if (curLiveRoomHistory != null) stop();
    curLiveRoomHistory = getHistory(history.id)?.copyWith();
    _removedHistories.remove(history.id);
    if (curLiveRoomHistory == null) {
      curLiveRoomHistory = history;
      _queueSave(history);
    }
    _stopwatch.start();
    _timer = Timer.periodic(_saveInterval, (timer) {
      _updateHistory();
    });
  }

  // 新房间首次观看时等详情加载完成后再由 start 创建记录。
  void reset(String roomId) {
    stop();
    final history = getHistory(roomId);
    if (history != null) start(history);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _stopwatch.stop();
    _updateHistory();
    Log.i("本次观看时长：${_stopwatch.elapsed}");
    _stopwatch.reset();
    _savedSeconds = 0;
    curLiveRoomHistory = null;
  }

  void _queueSave(History history) {
    // 快速切回时 Hive 可能还没收到上一轮写入，先保留每个房间最新的快照。
    final snapshot = history.copyWith();
    final id = snapshot.id;
    _pendingHistories[id] = snapshot;
    _pendingSave = _pendingSave.then((_) async {
      try {
        await DBService.instance.addOrUpdateHistory(snapshot);
      } catch (error, stack) {
        // 单次失败不能让后续所有 then 跳过保存。
        Log.e('保存观看历史失败：$error', stack);
      } finally {
        if (identical(_pendingHistories[id], snapshot)) _pendingHistories.remove(id);
      }
    });
  }

  void _updateHistory() {
    final history = curLiveRoomHistory;
    if (history == null) return;
    // 每次只累加尚未保存的整秒。保留秒表的小数部分，避免周期保存时丢失时间。
    final seconds = _stopwatch.elapsed.inSeconds;
    final increment = seconds - _savedSeconds;
    _savedSeconds = seconds;
    final previous = tryParseWatchDuration(history.watchDuration) ?? Duration.zero;
    history.watchDuration = (previous + Duration(seconds: increment)).toHMSString();
    history.syncDuration += increment;
    history.updateTime = DateTime.now();
    if (!_removedHistories.containsKey(history.id)) _queueSave(history);
    if (increment > 0) {
      EventBus.instance.emit(Constant.kUpdateFollow, (room: history.id, seconds: increment));
    }
  }

  // 区分损坏的历史时长与用户手动清零；小时可以超过两位。
  static final _watchDurationPattern = RegExp(r'^(\d+):([0-5]?\d):([0-5]?\d)$');

  static Duration? tryParseWatchDuration(String? value) {
    if (value == null) return null;
    final match = _watchDurationPattern.firstMatch(value.trim());
    if (match == null) return null;
    final hours = int.tryParse(match[1]!);
    if (hours == null) return null;
    final duration = Duration(hours: hours, minutes: int.parse(match[2]!), seconds: int.parse(match[3]!));
    // Duration 内部以微秒计数，溢出时不能用回绕的结果校准关注。
    return duration.inHours == hours ? duration : null;
  }

  // 获取历史记录中存储的累计观看时长
  int getHistoryDurationSec({required String followUserId}) {
    return tryParseWatchDuration(getHistory(followUserId)?.watchDuration)?.inSeconds ?? 0;
  }

  // history crud
  History? getHistory(String id) {
    if (_removedHistories.containsKey(id)) return null;
    if (curLiveRoomHistory?.id == id) return curLiveRoomHistory;
    return _pendingHistories[id]?.copyWith() ?? DBService.instance.getHistory(id);
  }

  Future<void> _queueMutation(Future<void> Function() mutate) {
    final operation = _pendingSave.then((_) => mutate());
    // Callers still receive the failure, but the next autosave must be runnable.
    _pendingSave = operation.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    return operation;
  }

  Future<void> _removeHistories(Set<String> ids, Future<void> Function() remove) {
    final markers = {for (final id in ids) id: _HistoryRemoval(_removedHistories[id])};
    _removedHistories.addAll(markers);
    return _queueMutation(() async {
      try {
        await remove();
        // A successful deletion is a durable suppression boundary; earlier
        // attempts no longer need to be retained for failure rollback.
        for (final marker in markers.values) {
          marker.previous = null;
        }
      } catch (_) {
        for (final entry in markers.entries) {
          final id = entry.key;
          final marker = entry.value;
          marker.failed = true;
          // A later deletion, explicit write or new visit owns its own state.
          if (!identical(_removedHistories[id], marker)) continue;
          var oldMarker = marker.previous;
          // Overlapping failed deletions must not restore each other's stale
          // markers and permanently suppress a still-existing history record.
          while (oldMarker != null && oldMarker.failed) {
            oldMarker = oldMarker.previous;
          }
          if (oldMarker == null) {
            _removedHistories.remove(id);
          } else {
            _removedHistories[id] = oldMarker;
          }
        }
        rethrow;
      }
    });
  }

  Future<void> addOrUpdateHistory(History history) {
    _removedHistories.remove(history.id);
    return _queueMutation(() async => DBService.instance.addOrUpdateHistory(history));
  }

  Future<void> delHistory(String id) {
    return _removeHistories({id}, () async => DBService.instance.delHistory(id));
  }

  List<History> getHistories() {
    return DBService.instance.getHistories();
  }

  Future<void> historyClear() {
    final ids = {
      ...getHistories().map((history) => history.id),
      ..._pendingHistories.keys,
      if (curLiveRoomHistory != null) curLiveRoomHistory!.id,
    };
    return _removeHistories(ids, () async {
      await DBService.instance.historyBox.clear();
    });
  }
}
