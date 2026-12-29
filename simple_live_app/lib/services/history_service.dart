import 'dart:async';

import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils/extensions/duration_2_str_utils.dart';
import 'package:simple_live_app/models/db/history.dart';

import 'db_service.dart';

class HistoryService extends GetxService {
  static HistoryService get instance => Get.find<HistoryService>();
  HistoryService({Stopwatch? stopwatch}) : _stopwatch = stopwatch ?? Stopwatch();

  final Stopwatch _stopwatch;
  int _savedSeconds = 0;
  History? curLiveRoomHistory;

  //两分钟自动保存一次，防止用户直接关闭app，丢失数据
  final _saveInterval = const Duration(minutes: 2);
  Timer? _timer; // 定时器

  // 开始计时
  void start(History history) {
    // 刷新当前直播间时复用计时器，避免启动多个周期保存任务。
    if (curLiveRoomHistory?.id == history.id) return;
    if (curLiveRoomHistory != null) stop();
    curLiveRoomHistory = DBService.instance.getHistory(history.id);
    if (curLiveRoomHistory == null) {
      curLiveRoomHistory = history;
      DBService.instance.addOrUpdateHistory(history);
    }
    _stopwatch.start();
    _timer = Timer.periodic(_saveInterval, (timer) {
      _updateHistory();
    });
  }

  // 新房间首次观看时等详情加载完成后再由 start 创建记录。
  void reset(String roomId) {
    stop();
    final history = DBService.instance.getHistory(roomId);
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

  void _updateHistory() {
    final history = curLiveRoomHistory;
    if (history == null) return;
    // 每次只累加尚未保存的整秒。保留秒表的小数部分，避免周期保存时丢失时间。
    final seconds = _stopwatch.elapsed.inSeconds;
    final increment = seconds - _savedSeconds;
    _savedSeconds = seconds;
    history.watchDuration = (history.duration + Duration(seconds: increment)).toHMSString();
    history.syncDuration += increment;
    history.updateTime = DateTime.now();
    DBService.instance.addOrUpdateHistory(history);
    if (increment > 0) {
      EventBus.instance.emit(Constant.kUpdateFollow, (room: history.id, seconds: increment));
    }
  }

  // 获取历史记录中存储的累计观看时长
  int getHistoryDurationSec({required String followUserId}) {
    var historyWatchDurationSec = 0;
    History? history = DBService.instance.getHistory(followUserId);
    historyWatchDurationSec = history?.watchDuration?.toDuration().inSeconds ?? 0;
    return historyWatchDurationSec;
  }

  // history crud
  History? getHistory(String id) {
    return DBService.instance.getHistory(id);
  }

  Future<void> addOrUpdateHistory(History history) async {
    await DBService.instance.addOrUpdateHistory(history);
  }

  Future<void> delHistory(String id) async {
    await DBService.instance.delHistory(id);
  }

  List<History> getHistories() {
    return DBService.instance.getHistories();
  }

  Future<void> historyClear() async {
    await DBService.instance.historyBox.clear();
  }
}
