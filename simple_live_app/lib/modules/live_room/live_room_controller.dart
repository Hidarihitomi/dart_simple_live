import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart' show DioException, DioExceptionType;
import 'package:flutter/rendering.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:share_plus/share_plus.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/sandbox.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_block.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/live_room/danmaku/danmaku_emoticon.dart';
import 'package:simple_live_app/modules/live_room/player/android_playback.dart';
import 'package:simple_live_app/modules/live_room/player/playback_recovery.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';
import 'package:simple_live_app/modules/live_room/player/player_follow_list.dart';
import 'package:simple_live_app/modules/live_room/player/player_option_list.dart';
import 'package:simple_live_app/modules/live_room/player/room_aspect_ratio_input.dart';
import 'package:simple_live_app/modules/live_room/room_block_input.dart';
import 'package:simple_live_app/modules/settings/auto_exit_settings_page.dart';
import 'package:simple_live_app/modules/settings/danmu_settings_page.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_block_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_app/rust/api/danmaku_mask.dart';
import 'package:simple_live_app/widgets/superchat_card.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

enum _PlaybackStep { idle, selecting, recovering, opening }

class LiveRoomController extends PlayerController with WidgetsBindingObserver {
  StreamSubscription<dynamic>? subscription;
  final Site pSite;
  final String pRoomId;
  late LiveDanmaku liveDanmaku;
  late DanmakuMask rustDanmakuMask;

  // 等待去重的队列与手动上翻时的最大聊天记录数一致，按到达顺序淘汰。
  final danmakuBuffer = ListQueue<LiveMessage>();
  static const _maxChatBacklog = _chatLimit * 3;
  Timer? danmakuTimer;
  bool _isProcessingBuffer = false;

  LiveRoomController({
    required this.pSite,
    required this.pRoomId,
  }) {
    rxSite = pSite.obs;
    rxRoomId = pRoomId.obs;
    liveDanmaku = site.liveSite.getDanmaku();
    // 抖音应该默认是竖屏的
    if (site.id == "douyin") {
      isVertical.value = true;
    }
  }

  late Rx<Site> rxSite;

  Site get site => rxSite.value;
  late Rx<String> rxRoomId;

  String get roomId => rxRoomId.value;

  Rx<LiveRoomDetail?> detail = Rx<LiveRoomDetail?>(null);
  var online = 0.obs;
  var followed = false.obs;
  var liveStatus = false.obs;
  RxList<LiveSuperChatMessage> superChats = RxList<LiveSuperChatMessage>();

  /// 滚动控制
  double? _chatOffset;
  late final ScrollController scrollController = ScrollController(
    keepScrollOffset: false,
    onDetach: (position) {
      if (disableAutoScroll.value && position.hasPixels) _chatOffset = position.pixels;
    },
    onAttach: (position) {
      final offset = _chatOffset;
      _chatOffset = null;
      if (!disableAutoScroll.value || offset == null) {
        _scheduleScroll();
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isClosed || !disableAutoScroll.value || !scrollController.positions.contains(position)) return;
        if (position.hasContentDimensions) {
          position.jumpTo(offset.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble());
        }
      });
    },
  );

  /// 聊天信息
  RxList<LiveMessage> messages = RxList<LiveMessage>();

  /// 当前直播间屏蔽项
  Rx<FollowUserBlock?> followUserBlock = Rx<FollowUserBlock?>(null);

  /// 清晰度数据
  RxList<LivePlayQuality> qualities = RxList<LivePlayQuality>();

  /// 当前清晰度
  var currentQuality = -1;
  var currentQualityInfo = "".obs;

  /// 线路数据
  RxList<String> playUrls = RxList<String>();

  Map<String, String>? playHeaders;

  /// 当前线路
  var currentLineIndex = -1;
  var currentLineInfo = "".obs;

  int _roomRequest = 0;
  int _playRequest = 0;
  int _menuVersion = 0;
  int get menuVersion => _menuVersion;
  _PlaybackStep _step = _PlaybackStep.idle;
  PlaybackFailure? _openFailure;
  StreamSubscription<Duration>? _positionSubscription;
  Timer? _retry;
  Completer<void>? _retryWaiter;
  Completer<void>? _foregroundWaiter;
  Duration? _probePosition;
  Duration _probeProgress = Duration.zero;
  bool _probingBackground = false;
  PlaybackRecovery _recovery = PlaybackRecovery();
  Worker? _accountWorker;
  Account? _activeAccount;

  /// 退出倒计时
  var countdown = 60.obs;

  Timer? autoExitTimer;
  Timer? _autoExitGraceTimer;

  /// 设置的自动关闭时间（分钟）
  var autoExitMinutes = 60.obs;

  ///是否延迟自动关闭
  var delayAutoExit = false.obs;

  /// 是否启用自动关闭
  var autoExitEnable = false.obs;

  /// 是否禁用自动滚动聊天栏
  /// - 当用户向上滚动聊天栏时，不再自动滚动
  var disableAutoScroll = false.obs;

  /// 是否处于后台
  var isBackground = false;

  /// 直播间加载失败
  var loadError = false.obs;
  Object? error;
  StackTrace? _roomErrorStack;

  // 只展示可用于排查的错误原因，避免把请求地址和响应正文放进剪贴板。
  String get roomLoadMessage {
    final cause = error;
    if (cause is DioException) {
      final code = cause.response?.statusCode;
      if (code == 429) return '请求过于频繁，请稍后再试';
      if (code != null) return CoreError('', statusCode: code).toString();
      if (cause.type == DioExceptionType.connectionTimeout ||
          cause.type == DioExceptionType.sendTimeout ||
          cause.type == DioExceptionType.receiveTimeout) {
        return '连接超时，请检查网络后刷新';
      }
      return '无法连接直播平台，请检查网络后刷新';
    }
    if (cause is TimeoutException) return '连接超时，请检查网络后刷新';
    if (cause is SocketException) return '无法连接直播平台，请检查网络后刷新';
    if (cause is FormatException) return '直播间信息格式异常，请稍后刷新';
    if (cause is CoreError) {
      final message = cause.toString().trim();
      if (message.isNotEmpty && !RegExp(r'https?://|cookie|token|[\r\n]', caseSensitive: false).hasMatch(message)) {
        return message;
      }
    }
    return '暂时无法读取直播间信息，请稍后刷新';
  }

  int _count = 0;

  static const _chatLimit = 150;
  bool _scrollScheduled = false;

  @override
  void onInit() {
    WidgetsBinding.instance.addObserver(this);
    if (FollowService.instance.followList.isEmpty) {
      FollowService.instance.loadData();
    }
    initAutoExit();
    showDanmakuState.value = AppSettingsController.instance.danmuEnable.value;
    followed.value = FollowService.instance.getFollowExist("${site.id}_$roomId");
    // 解冻：更新 lastWatchTime 并从休眠列表移除
    FollowService.instance.resumeUser("${site.id}_$roomId");
    loadData();

    scrollController.addListener(scrollListener);
    subscription = EventBus.instance.listen(Constant.kUpdateDanmaku, (data) {
      if (danmakuController?.option.fontSize != data as double) {
        updateDanmuOption(danmakuController?.option.copyWith(fontSize: data));
      }
    });
    _initDanmakuMask();
    super.onInit();
    _positionSubscription = player.stream.position.listen(onPlaybackPosition);
    if (Platform.isAndroid) {
      _androidPlayback = AndroidPlayback(player, pauseFromNotification)..attach();
      _tracksSubscription = player.stream.tracks.listen((_) => _syncPlayback());
      _playingListener = player.stream.playing.listen((_) => _syncPlayback());
      _autoPauseWorker = ever(AppSettingsController.instance.playerAutoPause, (_) => _syncPlayback());
      _syncPlayback();
    }
  }

  AndroidPlayback? _androidPlayback;
  StreamSubscription<Tracks>? _tracksSubscription;
  StreamSubscription<bool>? _playingListener;
  Worker? _autoPauseWorker;
  final notificationPaused = false.obs;

  void _syncPlayback() {
    _androidPlayback?.update(
      background: isBackground,
      allow: !AppSettingsController.instance.playerAutoPause.value && !notificationPaused.value,
    );
  }

  @override
  void onPipTransitionChanged() {
    if (isClosed) return;
    if (!_pauseInBackground) _releaseForegroundWaiter();
    _syncPlayback();
  }

  Future<void> pauseFromNotification() async {
    if (isClosed || notificationPaused.value) return;
    notificationPaused.value = true;
    final request = ++_playRequest;
    _cancelRetry();
    _step = _PlaybackStep.idle;
    try {
      await player.pause();
    } catch (error) {
      // A late failure belongs to this action, not to a newer source or pause.
      if (!isClosed && request == _playRequest) notificationPaused.value = false;
      Log.logPrint(error);
    }
    if (!isClosed && request == _playRequest) _syncPlayback();
  }

  Future<void> resumeFromNotificationPause() async {
    if (isClosed || !notificationPaused.value) return;
    final request = ++_playRequest;
    notificationPaused.value = false;
    if (player.state.completed || player.state.playlist.medias.isEmpty) {
      await getPlayQualities();
      return;
    }
    try {
      await player.play();
    } catch (error) {
      if (!isClosed && request == _playRequest) notificationPaused.value = true;
      Log.logPrint(error);
    }
    if (!isClosed && request == _playRequest) _syncPlayback();
  }

  void _initDanmakuMask() async {
    rustDanmakuMask = DanmakuMask(
      baseWindowMs: AppSettingsController.instance.danmuWindowMs.value * 1000,
      bucketCount: AppSettingsController.instance.danmuWindowMs.value,
      useNormalization: AppSettingsController.instance.danmuTextNormalization.value,
      useFrequencyControl: AppSettingsController.instance.danmuFrequencyControl.value,
      maxFrequency: AppSettingsController.instance.danmuMaxFrequency.value,
    );
    danmakuTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (timer) {
        _processDanmakuBuffer();
        // sc同步计时调用 先刷后删
        _count = (_count + 1) % 2;
        if (_count == 0) {
          superChats.refresh();
          removeSuperChats();
        }
      },
    );
  }

  // 缓存降低跨线程消息开销 估算弹幕延迟在800ms左右
  void _processDanmakuBuffer() async {
    if (_isProcessingBuffer) return;
    if (danmakuBuffer.isEmpty) return;

    _isProcessingBuffer = true;
    try {
      final request = _roomRequest;
      final batch = List<LiveMessage>.from(danmakuBuffer);
      danmakuBuffer.clear();

      final batchMessages = batch.map((e) => e.message).toList();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final allowedResults = await rustDanmakuMask.allowListBatch(texts: batchMessages, nowMs: BigInt.from(nowMs));

      if (isClosed || request != _roomRequest) return;

      final filteredBatch = <LiveMessage>[];
      for (int i = 0; i < batch.length; i++) {
        if (allowedResults[i] == 1) {
          filteredBatch.add(batch[i]);
        }
      }

      if (filteredBatch.isEmpty) return;

      _appendMessages(filteredBatch);
      if (!liveStatus.value || isBackground) {
        return;
      }

      addDanmaku(filteredBatch
          .map((msg) => DanmakuContentItem(
                msg.message,
                color: Color.fromARGB(
                  255,
                  msg.color.r,
                  msg.color.g,
                  msg.color.b,
                ),
                // 表情包（目前仅 B 站下发）：交给渲染层把 [占位符] 换成图片
                extra: msg.emoticons,
              ))
          .toList());
    } finally {
      _isProcessingBuffer = false;
    }
  }

  void scrollListener() {
    if (scrollController.positions.length == 1 &&
        scrollController.position.userScrollDirection == ScrollDirection.forward) {
      disableAutoScroll.value = true;
    }
  }

  /// 初始化自动关闭倒计时
  void initAutoExit() {
    if (AppSettingsController.instance.autoExitEnable.value) {
      autoExitEnable.value = true;
      autoExitMinutes.value = AppSettingsController.instance.autoExitDuration.value;
      setAutoExit();
    } else {
      autoExitMinutes.value = AppSettingsController.instance.roomAutoExitDuration.value;
    }
  }

  void setAutoExit() {
    autoExitTimer?.cancel();
    _autoExitGraceTimer?.cancel();
    _autoExitGraceTimer = null;
    if (isClosed || !autoExitEnable.value) return;
    countdown.value = autoExitMinutes.value * 60;
    autoExitTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      countdown.value -= 1;
      if (countdown.value <= 0) {
        timer.cancel();
        bool current() => !isClosed && autoExitEnable.value && identical(autoExitTimer, timer);
        Future<void> closeIfCurrent() async {
          if (!current()) return;
          await WakelockPlus.disable();
          if (current()) exit(0);
        }

        final grace = Timer(const Duration(seconds: 10), closeIfCurrent);
        _autoExitGraceTimer = grace;
        final delay = await Utils.showAlertDialog("定时关闭已到时,是否延迟关闭?",
            title: "延迟关闭", confirm: "延迟", cancel: "关闭", selectable: true);
        if (!current() || !grace.isActive) return;
        grace.cancel();
        _autoExitGraceTimer = null;
        delayAutoExit.value = delay;
        if (delay) {
          showAutoExitSheet();
          setAutoExit();
        } else {
          await closeIfCurrent();
        }
      }
    });
  }

  // 弹窗逻辑

  void refreshRoom() {
    _roomRequest++;
    superChats.clear();
    liveDanmaku.stop();
    liveDanmaku = site.liveSite.getDanmaku();
    danmakuBuffer.clear();

    loadData();
  }

  // 手动上翻时保留三倍聊天记录。恢复自动滚动后立即收回额外缓存。
  void _trimChat() {
    final limit = disableAutoScroll.value ? _maxChatBacklog : _chatLimit;
    if (messages.length > limit) messages.removeRange(0, messages.length - limit);
  }

  void _appendMessages(Iterable<LiveMessage> items) {
    messages.addAll(items);
    _trimChat();
    _scheduleScroll();
  }

  void _scheduleScroll() {
    if (_scrollScheduled || disableAutoScroll.value) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (!isClosed) chatScrollToBottom();
    });
  }

  void chatScrollToBottom() {
    if (disableAutoScroll.value || isClosed) return;
    if (messages.length > _chatLimit) {
      _trimChat();
      _scheduleScroll();
      return;
    }
    if (scrollController.positions.length != 1) return;
    final position = scrollController.position;
    if (position.hasContentDimensions && position.pixels != position.maxScrollExtent) {
      position.jumpTo(position.maxScrollExtent);
    }
  }

  /// 连接关闭后仍可能有回调排队，只处理本次请求绑定的消息。
  void initDanmau() {
    final request = _roomRequest;
    bool current() => !isClosed && request == _roomRequest;
    liveDanmaku.onMessage = (message) {
      if (current()) onWSMessage(message);
    };
    liveDanmaku.onClose = (message) {
      if (current()) onWSClose(message);
    };
    liveDanmaku.onReady = () {
      if (current()) onWSReady();
    };
  }

  /// 接收到WebSocket信息
  void onWSMessage(LiveMessage msg) async {
    if (msg.type == LiveMessageType.chat) {
      // 关键词屏蔽检查
      for (var keyword in AppSettingsController.instance.shieldList) {
        if (keyword.trim().isEmpty) continue;
        Pattern? pattern;
        if (Utils.isRegexFormat(keyword)) {
          String removedSlash = Utils.removeRegexFormat(keyword);
          try {
            pattern = RegExp(removedSlash);
          } catch (e) {
            // should avoid this during add keyword
            Log.d("关键词：$keyword 正则格式错误");
          }
        } else {
          pattern = keyword;
        }
        if (pattern != null && msg.message.contains(pattern)) {
          Log.d("关键词：$keyword\n已屏蔽消息内容：${msg.message}");
          return;
        }
      }

      // 当前直播间关键词屏蔽检查
      final block = followUserBlock.value;
      if (block == null) return;
      for (var keyword in block.blockWords) {
        if (keyword.trim().isEmpty) continue;
        Pattern? pattern;
        if (Utils.isRegexFormat(keyword)) {
          String removedSlash = Utils.removeRegexFormat(keyword);
          try {
            pattern = RegExp(removedSlash);
          } catch (e) {
            Log.d("关键词：$keyword 正则格式错误");
          }
        } else {
          pattern = keyword;
        }
        if (pattern != null && msg.message.contains(pattern)) {
          Log.d("关键词：$keyword\n已屏蔽${site.id}_$roomId消息内容：${msg.message}");
          return;
        }
      }
      // 当前直播间发言用户屏蔽
      // todo: 更精细化的uid匹配
      var accountInBlock = block.blockAccounts.any((item) => item.name == msg.userName);
      if (accountInBlock) {
        return;
      }

      //  messages.length>n 预加载部分弹幕后启用去重功能
      if (AppSettingsController.instance.danmakuMaskEnable.value && messages.length > 50) {
        if (danmakuBuffer.length >= _maxChatBacklog) danmakuBuffer.removeFirst();
        danmakuBuffer.addLast(msg);
      } else {
        _appendMessages([msg]);
        if (!liveStatus.value || isBackground) {
          return;
        }

        addDanmaku([
          DanmakuContentItem(
            msg.message,
            color: Color.fromARGB(
              255,
              msg.color.r,
              msg.color.g,
              msg.color.b,
            ),
            // 表情包（目前仅 B 站下发）：交给渲染层把 [占位符] 换成图片
            extra: msg.emoticons,
          ),
        ]);
      }
    } else if (msg.type == LiveMessageType.online) {
      online.value = msg.data;
    } else if (msg.type == LiveMessageType.superChat) {
      // set newest sc at the top， limit 20 better I think
      // unique ensures from front
      // 没想到 huya-data居然会有时间戳不准的问题
      LiveSuperChatMessage scData = msg.data;
      bool contain = superChats.any(
        (s) => s.price == scData.price && s.userName == scData.userName && s.message == scData.message,
      );
      if (!contain) {
        superChats.insert(0, msg.data);
        if (superChats.length > 20) {
          superChats.removeRange(20, superChats.length);
        }
        // 全屏下显示15s
        if (AppSettingsController.instance.autoShowFullSCEnable.value) {
          showSuperChatSheet(duration: 15);
        }
      }
    }
  }

  /// 添加当前房间屏蔽词
  void addCurBlockWord(String word) {
    final block = followUserBlock.value;
    if (block == null) return;
    if (word.trim().isEmpty) return;
    final error = roomKeywordError(word);
    if (error != null) {
      SmartDialog.showToast(error);
      return;
    }
    if (!block.blockWords.contains(word)) {
      block.blockWords.add(word);
      FollowBlockService.instance.addBlockWord(siteId: site.id, roomId: roomId, word: word);
      followUserBlock.refresh();
    }
    SmartDialog.showToast("已屏蔽词:$word");
  }

  void delCurBlockWord(String word) {
    final block = followUserBlock.value;
    if (block == null) return;
    if (block.blockWords.contains(word)) {
      block.blockWords.remove(word);
      FollowBlockService.instance.removeBlockWord(siteId: site.id, roomId: roomId, word: word);
      followUserBlock.refresh();
    }
  }

  /// 添加当前房间屏蔽用户
  void addCurBlockAccount(String accName) {
    final block = followUserBlock.value;
    if (block == null) return;
    bool exists = block.blockAccounts.any((acc) => acc.name == accName);
    if (!exists && accName != "") {
      //todo: temp use uid == 0
      var accInMessage = messages.firstWhereOrNull((e) => e.userName == accName);
      var accId = accInMessage?.userId ?? "0";
      var acc = FollowUserBlockAccount(uid: accId, name: accName);
      block.blockAccounts.add(acc);
      FollowBlockService.instance.addBlockAccount(siteId: site.id, roomId: roomId, account: acc);
      followUserBlock.refresh();
    }
    SmartDialog.showToast("已屏蔽用户:$accName");
  }

  void delCurBlockAccount(String accName) {
    final block = followUserBlock.value;
    if (block == null) return;
    bool exists = block.blockAccounts.any((acc) => acc.name == accName);
    if (exists) {
      block.blockAccounts.removeWhere((e) => e.name == accName);
      FollowBlockService.instance.removeBlockAccount(siteId: site.id, roomId: roomId, name: accName);
      followUserBlock.refresh();
    }
  }

  /// 添加一条系统消息
  LiveMessage? _connectionStatus;

  // 只替换本房间的连接进度，不按文案匹配用户消息或其他系统通知。
  void _clearConnectionStatus() {
    final previous = _connectionStatus;
    _connectionStatus = null;
    if (previous == null) return;
    final index = messages.indexWhere((item) => identical(item, previous));
    if (index >= 0) messages.removeAt(index);
  }

  void addSysMsg(String msg, {bool connectionStatus = false}) {
    final item = LiveMessage(
      type: LiveMessageType.chat,
      userName: "LiveSysMessage",
      message: msg,
      color: LiveMessageColor.white,
    );
    if (connectionStatus) {
      _clearConnectionStatus();
      _connectionStatus = item;
    }
    _appendMessages([item]);
  }

  /// 接收到WebSocket关闭信息
  void onWSClose(String msg) {
    addSysMsg(msg, connectionStatus: true);
  }

  /// WebSocket准备就绪
  void onWSReady() {
    addSysMsg("弹幕服务器连接正常", connectionStatus: true);
  }

  void watchPlaybackAccount() {
    if (!Get.isRegistered<PlatformService>()) return;
    final accounts = PlatformService.instance.accountList;
    Account? active() => accounts.firstWhereOrNull((a) => a.siteId == site.id && a.isActive);
    _activeAccount = active();
    _accountWorker ??= ever(accounts, (_) {
      final old = _activeAccount;
      final next = _activeAccount = active();
      if (isClosed || (old?.uid == next?.uid && old?.credential == next?.credential)) return;
      // 只有当前站点的登录状态改变才需要重新读取菜单和线路。
      _clearPlayback();
      unawaited(player.stop());
      refreshRoom();
    });
  }

  void _clearPlayback() {
    notificationPaused.value = false;
    _playRequest++;
    _menuVersion++;
    _cancelRetry();
    _step = _PlaybackStep.idle;
    _recovery = PlaybackRecovery();
    currentQuality = currentLineIndex = -1;
    qualities.clear();
    playUrls.clear();
    playHeaders = null;
    currentQualityInfo.value = currentLineInfo.value = errorMsg.value = '';
  }

  // 斗鱼的轮播标记只表示房间状态，直播接口没有对应播放线路。
  bool _hasStream(LiveRoomDetail room) => room.status || (room.isRecord && site.id != Constant.kDouyu);

  /// 加载直播间信息
  void loadData() async {
    final request = ++_roomRequest;
    watchPlaybackAccount();
    _clearPlayback();
    try {
      SmartDialog.showLoading(msg: "");
      error = null;
      _roomErrorStack = null;
      loadError.value = false;
      addSysMsg("正在读取直播间信息", connectionStatus: true);
      final room = await site.liveSite.getRoomDetail(roomId: roomId);
      if (request != _roomRequest || isClosed) return;
      _clearConnectionStatus();
      detail.value = room;

      if (site.id == Constant.kDouyin) {
        // 1.6.0之前收藏的WebRid
        // 1.6.0收藏的RoomID
        // 1.6.0之后改回WebRid
        if (detail.value!.roomId != roomId) {
          var oldId = roomId;
          rxRoomId.value = detail.value!.roomId;
          if (FollowService.instance.getFollowExist("${site.id}_$oldId")) {
            // 更新关注列表
            DBService.instance.deleteFollow("${site.id}_$oldId");
            DBService.instance.addFollow(
              FollowUser(
                id: "${site.id}_$roomId",
                roomId: roomId,
                siteId: site.id,
                userName: detail.value!.userName,
                face: detail.value!.userAvatar,
                addTime: DateTime.now(),
              ),
            );
          } else {
            followed.value = DBService.instance.getFollowExist("${site.id}_$roomId");
          }
        }
      }

      addHistory();
      // 确认房间关注状态
      followed.value = FollowService.instance.getFollowExist("${site.id}_$roomId");
      online.value = detail.value!.online;
      liveStatus.value = _hasStream(room);
      followUserBlock.value = FollowBlockService.instance.getBlock(siteId: site.id, roomId: roomId);
      if (liveStatus.value) {
        getSuperChatMessage();
        unawaited(getPlayQualities());
        addSysMsg("开始连接弹幕服务器", connectionStatus: true);
        initDanmau();
        liveDanmaku.start(detail.value?.danmakuData);
      } else {
        await player.stop();
      }
      if (request != _roomRequest || isClosed) return;
      if (room.isRecord) {
        addSysMsg("当前主播未开播，正在轮播录像");
      }
    } catch (e, stack) {
      if (request != _roomRequest || isClosed) return;
      _clearConnectionStatus();
      Log.w('读取直播间信息失败');
      error = e;
      _roomErrorStack = stack;
      loadError.value = true;
    } finally {
      if (request == _roomRequest) SmartDialog.dismiss(status: SmartStatus.loading);
    }
  }

  Future<void> getPlayQualities() => _selectPlayback();

  Future<int> getQualityLevel() async {
    var qualityLevel = AppSettingsController.instance.qualityLevel.value;
    try {
      var connectivityResult = await (Connectivity().checkConnectivity());
      if (connectivityResult.first == ConnectivityResult.mobile) {
        qualityLevel = AppSettingsController.instance.qualityLevelCellular.value;
      }
    } catch (e) {
      Log.logPrint(e);
    }
    return qualityLevel;
  }

  Future<void> getPlayUrl({int? qualityIndex}) => _selectPlayback(qualityIndex: qualityIndex ?? currentQuality);

  Future<void> changePlayLine(int index) => _selectPlayback(lineIndex: index);

  /// 请求期间保留在播菜单。后来的切换、换房或退出都使之前的响应失效。
  Future<void> _selectPlayback({int? qualityIndex, int? lineIndex, bool automatic = false, bool reopen = false}) async {
    final current = detail.value;
    if (current == null || isClosed) return;
    var room = current;
    if (qualityIndex != null && !qualities.asMap().containsKey(qualityIndex)) return;
    if (lineIndex != null && !playUrls.asMap().containsKey(lineIndex)) return;
    if (automatic && notificationPaused.value) return;
    notificationPaused.value = false;
    final request = ++_playRequest;
    bool stale() => request != _playRequest || isClosed;
    _cancelRetry();
    final plan = automatic ? _recovery : PlaybackRecovery();
    final initial = qualityIndex == null && lineIndex == null && !reopen;
    var menu = qualities.toList();
    var index = initial ? -1 : qualityIndex ?? currentQuality;
    Object? wanted = index < 0 ? null : PlaybackRecovery.qualityId(menu[index]);
    while (!stale()) {
      _step = automatic || reopen ? _PlaybackStep.recovering : _PlaybackStep.selecting;
      _openFailure = null;
      try {
        if (reopen) {
          if (!plan.tryReopen()) throw PlaybackFailure.expired;
          menu = [];
          room = await site.liveSite.getRoomDetail(roomId: roomId);
          if (stale()) return;
          if (!_hasStream(room)) {
            detail.value = room;
            liveStatus.value = false;
            _clearPlayback();
            await player.stop();
            return;
          }
          lineIndex = null;
        }
        if (initial || reopen) {
          menu = await site.liveSite.getPlayQualities(detail: room);
          if (stale()) return;
          if (menu.isEmpty) throw PlaybackFailure.other;
          index = wanted == null ? -1 : menu.indexWhere((item) => PlaybackRecovery.qualityId(item) == wanted);
          if (index < 0) {
            final level = await getQualityLevel();
            if (stale()) return;
            index = switch (level) { 2 => 0, 0 => menu.length - 1, _ => menu.length ~/ 2 };
          }
        }
        var urls = playUrls.toList();
        var headers = playHeaders;
        if (lineIndex == null) {
          wanted = PlaybackRecovery.qualityId(menu[index]);
          var result = await site.liveSite.getPlayUrls(detail: room, quality: menu[index]);
          if (stale()) return;
          // B 站可能只返回低于所选档位的线路。首播仅尝试相邻下一档，手选不代替用户降档。
          if (initial && !reopen && site.id == Constant.kBiliBili && result.urls.isEmpty && index + 1 < menu.length) {
            index++;
            wanted = PlaybackRecovery.qualityId(menu[index]);
            result = await site.liveSite.getPlayUrls(detail: room, quality: menu[index]);
            if (stale()) return;
          }
          final refreshedRoom = result.refreshedRoom;
          if (refreshedRoom != null) {
            // 房间页可能同时增删、调整了其他档位。只提交与新线路对应的菜单。
            if (refreshedRoom.roomId != room.roomId) throw PlaybackFailure.other;
            final updated = await site.liveSite.getPlayQualities(detail: refreshedRoom);
            if (stale()) return;
            index = updated.indexWhere((item) => PlaybackRecovery.qualityId(item) == wanted);
            if (index < 0) throw PlaybackFailure.expired;
            room = refreshedRoom;
            menu = updated;
          }
          urls = result.urls.where((url) => url.trim().isNotEmpty).toSet().toList();
          if (urls.isEmpty) throw PlaybackFailure.other;
          headers = PlaybackRecovery.mediaHeaders(result.headers);
          await initializePlayer();
          if (stale()) return;
        }
        var line = lineIndex ?? 0;
        // 首播和自动重试沿用同一个次数上限。手动切换失败时保留在播选项。
        while (true) {
          // media_kit 只暂停已经打开的流，不能阻止延迟的 open() 在后台重新开始播放。
          while (_pauseInBackground) {
            _step = _PlaybackStep.recovering;
            await (_foregroundWaiter ??= Completer<void>()).future;
            if (stale()) return;
          }
          _step = _PlaybackStep.opening;
          var url = urls[line];
          if (AppSettingsController.instance.playerForceHttps.value) {
            url = url.replaceFirst(RegExp('^http://'), 'https://');
          }
          try {
            await player.open(Media(url, httpHeaders: headers ?? const {}));
          } catch (error) {
            if (stale()) return;
            _recordOpenFailure(PlaybackFailure.classify(error));
          }
          if (stale()) return;
          if (_openFailure == null) break;
          if (_openFailure != PlaybackFailure.other || (!automatic && playUrls.isNotEmpty)) throw _openFailure!;
          final delay = plan.retryDelay(line, urls.length);
          if (delay == null) throw _openFailure!;
          final waiter = _retryWaiter = Completer<void>();
          _retry = Timer(delay, _cancelRetry);
          await waiter.future;
          if (stale()) return;
          if (_openFailure != PlaybackFailure.other) throw _openFailure!;
          final retry = plan.retry(line, urls.length);
          if (retry == null) throw _openFailure!;
          _openFailure = null;
          line = retry.line;
        }
        if (lineIndex == null) {
          _menuVersion++;
          detail.value = room;
          qualities.assignAll(menu);
          currentQuality = index;
          currentQualityInfo.value = menu[index].quality;
          playUrls.assignAll(urls);
          playHeaders = headers;
        }
        currentLineIndex = line;
        currentLineInfo.value = '线路${line + 1}';
        errorMsg.value = '';
        _recovery = plan;
        _step = _PlaybackStep.idle;
        return;
      } catch (error) {
        if (stale()) return;
        final failure = _openFailure ?? PlaybackFailure.classify(error);
        if (failure == PlaybackFailure.expired && !reopen) {
          reopen = true;
          continue;
        }
        _step = _PlaybackStep.idle;
        if (failure.restricted || automatic || plan.reopened) _recovery.blocked = true;
        // 首播失败也允许手动选择其他真实档位，不把失败的档位标为正在播放。
        if (initial && qualities.isEmpty && menu.isNotEmpty) {
          _menuVersion++;
          detail.value = room;
          qualities.assignAll(menu);
        }
        if (automatic || playUrls.isEmpty) errorMsg.value = failure.message;
        showPlaybackMessage(failure.message);
        return;
      }
    }
  }

  void onPlaybackPosition(Duration position) {
    if (_probingBackground) {
      final last = _probePosition;
      _probePosition = position;
      if (last != null) {
        final delta = position - last;
        // 不把单次迟到的进度或直播时间戳跳变当成播放已恢复。
        if (delta.isNegative || delta > const Duration(seconds: 1)) {
          _probeProgress = Duration.zero;
        } else {
          _probeProgress += delta;
        }
        if (_probeProgress >= const Duration(milliseconds: 1500)) {
          _cancelRetry();
          Log.d('后台播放进度持续推进，取消本次普通错误重试');
        }
      }
    }
    if (_step == _PlaybackStep.idle && _retry?.isActive != true && playUrls.isNotEmpty) {
      _recovery.recordPosition(position);
    }
  }

  bool get _pauseInBackground => isBackground && !pipActiveOrPending && AppSettingsController.instance.playerAutoPause.value;

  void _releaseForegroundWaiter() {
    _foregroundWaiter?.complete();
    _foregroundWaiter = null;
  }

  void _cancelRetry() {
    _probingBackground = false;
    _probePosition = null;
    _probeProgress = Duration.zero;
    _releaseForegroundWaiter();
    _retry?.cancel();
    _retry = null;
    _retryWaiter?.complete();
    _retryWaiter = null;
  }

  void _recordOpenFailure(PlaybackFailure failure) {
    // 同一错误可能有多条回调，不能用后续的断线消息覆盖限流或拒绝访问。
    if (_openFailure?.restricted == true) return;
    if (_openFailure == null || failure != PlaybackFailure.other) _openFailure = failure;
    if (failure != PlaybackFailure.other) _cancelRetry();
  }

  void showPlaybackMessage(String message) => SmartDialog.showToast(message);

  @override
  void mediaEnd() {
    super.mediaEnd();
    // 换源过程中上一条流也会结束，不能据此判断新流打开失败。
    if (_step != _PlaybackStep.opening) _recover(PlaybackFailure.other, ended: true);
  }

  @override
  void mediaError(String error) => _recover(PlaybackFailure.classify(error));

  void _recover(PlaybackFailure failure, {bool ended = false}) {
    if (isClosed || notificationPaused.value) return;
    if (_step == _PlaybackStep.opening) {
      _recordOpenFailure(failure);
      return;
    }
    if (_step == _PlaybackStep.recovering && failure.restricted) {
      // 过期刷新时收到拒绝，停止取流。首播还没有已提交的线路，也要提示原因。
      _playRequest++;
      _cancelRetry();
      _step = _PlaybackStep.idle;
    } else if (_step != _PlaybackStep.idle || playUrls.isEmpty || _recovery.blocked) {
      return;
    }
    // 同一故障可能同时报告 error 和 completed。限制类错误优先取消等待中的自动请求。
    if (failure == PlaybackFailure.other && _retry?.isActive == true && !(ended && _probingBackground)) return;
    _cancelRetry();
    if (failure == PlaybackFailure.expired && !_recovery.reopened) {
      // 从排队起就合并重复的 410，避免反复重置计时器。
      _step = _PlaybackStep.recovering;
      _retry = Timer(const Duration(milliseconds: 450), () => _selectPlayback(automatic: true, reopen: true));
      return;
    }
    if (failure == PlaybackFailure.other) {
      final delay = _recovery.retryDelay(currentLineIndex, playUrls.length);
      if (delay != null) {
        // 音频继续推进时，不因普通错误提示直接重开直播。明确结束、过期、限流不适用。
        _probingBackground = isBackground && !ended && !_pauseInBackground;
        _retry = Timer(_probingBackground ? const Duration(seconds: 3) : delay, () {
          _probingBackground = false;
          final retry = _recovery.retry(currentLineIndex, playUrls.length);
          if (retry != null) _selectPlayback(automatic: true, lineIndex: retry.line);
        });
        return;
      }
    }
    _recovery.blocked = true;
    errorMsg.value = failure.message;
    showPlaybackMessage(failure.message);
  }

  /// 读取SC
  void getSuperChatMessage() async {
    final room = detail.value;
    if (room == null) return;
    final request = _roomRequest;
    try {
      final sc = await site.liveSite.getSuperChatMessage(roomId: room.roomId);
      if (request != _roomRequest || isClosed) return;
      superChats.addAll(sc);
    } catch (_) {
      if (request != _roomRequest || isClosed) return;
      addSysMsg("SC读取失败");
    }
  }

  /// 移除掉已到期的SC
  void removeSuperChats() async {
    var now = DateTime.now().millisecondsSinceEpoch;
    superChats.removeWhere((x) => x.endTime.millisecondsSinceEpoch <= now);
  }

  /// 添加历史记录
  void addHistory() {
    if (detail.value == null) {
      return;
    }
    var id = "${site.id}_$roomId";
    History history = History(
      id: id,
      roomId: roomId,
      siteId: site.id,
      userName: detail.value?.userName ?? "",
      face: detail.value?.userAvatar ?? "",
      updateTime: DateTime.now(),
    );
    HistoryService.instance.start(history);
  }

  /// 关注用户
  Future<void> followUser() async {
    if (detail.value == null) {
      return;
    }
    var id = "${site.id}_$roomId";
    var historyDurationSec = HistoryService.instance.getHistoryDurationSec(followUserId: id);
    await FollowService.instance.addFollow(
      FollowUser(
        id: id,
        roomId: roomId,
        siteId: site.id,
        userName: detail.value?.userName ?? "",
        face: detail.value?.userAvatar ?? "",
        addTime: DateTime.now(),
        lastWatchTime: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        watchDurationSec: historyDurationSec,
      )
        ..liveStatus.value = liveStatus.value ? 2 : 1
        ..cover.value = detail.value?.cover ?? "",
    );
    if (!isClosed && id == "${site.id}_$roomId") followed.value = true;
    EventBus.instance.emit(Constant.kUpdateFollow, id);
  }

  /// 取消关注用户
  void removeFollowUser() async {
    if (detail.value == null) {
      return;
    }
    final id = "${site.id}_$roomId";
    if (!await Utils.showAlertDialog("确定要取消关注该用户吗？", title: "取消关注")) {
      return;
    }

    if (isClosed || id != "${site.id}_$roomId") return;
    await FollowService.instance.removeFollowUser(id);
    if (!isClosed && id == "${site.id}_$roomId") followed.value = false;
    EventBus.instance.emit(Constant.kUpdateFollow, id);
  }

  void share() {
    if (detail.value == null) {
      return;
    }
    SharePlus.instance.share(ShareParams(text: detail.value!.url));
  }

  void copyUrl() {
    if (detail.value == null) {
      return;
    }
    Utils.copyToClipboard(detail.value!.url);
    SmartDialog.showToast("已复制直播间链接");
  }

  Future<void> visitWebLive() async {
    final room = detail.value;
    if (room == null) return;
    final uri = Uri.parse(room.url);
    if (await canLaunchUrl(uri) || runningInSandbox()) {
      await launchUrl(uri);
    } else {
      throw '无法打开网页 $uri';
    }
  }

  /// 底部打开播放器设置
  void showDanmuSettingsSheet() {
    Utils.showBottomSheet(
      title: "弹幕设置",
      child: ListView(
        padding: AppStyle.edgeInsetsA12,
        children: [
          DanmuSettingsView(
            danmakuController: danmakuController,
            onTapDanmuShield: () {
              Get.back();
              showFollowBlockShield();
            },
          ),
        ],
      ),
    );
  }

  void showVolumeSlider(BuildContext targetContext) {
    SmartDialog.showAttach(
      targetContext: targetContext,
      alignment: Alignment.topCenter,
      displayTime: const Duration(seconds: 3),
      maskColor: const Color(0x00000000),
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            borderRadius: AppStyle.radius32,
            color: Theme.of(context).colorScheme.surface,
          ),
          padding: AppStyle.edgeInsetsA4,
          child: Obx(
            () => SizedBox(
              width: 200,
              child: Slider(
                min: 0,
                max: 100,
                value: AppSettingsController.instance.playerVolume.value,
                onChanged: (newValue) {
                  player.setVolume(newValue);
                  AppSettingsController.instance.setPlayerVolume(newValue);
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void showQualitySheet() {
    final version = menuVersion;
    Utils.showBottomSheet(
      title: "切换清晰度",
      child: PlayerOptionList(
        labels: qualities.map((quality) => quality.quality).toList(),
        selected: currentQuality,
        onSelected: (value) async {
          Get.back();
          if (version == menuVersion) await getPlayUrl(qualityIndex: value);
        },
      ),
    );
  }

  void showPlayUrlsSheet() {
    final version = menuVersion;
    final formats = playUrls.map((url) => url.contains('.flv') ? 'FLV' : 'HLS').toList();
    Utils.showBottomSheet(
      title: '切换线路',
      child: PlayerOptionList(
        labels: List.generate(formats.length, (i) => '线路${i + 1}'),
        selected: currentLineIndex,
        format: (i) => formats[i],
        onSelected: (value) {
          Get.back();
          if (version == menuVersion) changePlayLine(value);
        },
      ),
    );
  }

  void showPlayerSettingsSheet() {
    final settings = AppSettingsController.instance;
    Utils.showBottomSheet(
      title: '画面尺寸',
      child: Obx(() => PlayerOptionList.scale(
            width: settings.aspectWidth.value,
            height: settings.aspectHeight.value,
            selected: settings.scaleMode.value,
            onSelected: (value) {
              settings.setScaleMode(value);
              updateScaleMode();
            },
          )),
    );
  }

  Future<void> showAspectRatioSheet() async {
    final settings = AppSettingsController.instance;
    final result = await Utils.showBottomSheet<(int, int)>(
      title: '自定义缩放比例',
      wrapContent: true,
      child: RoomAspectRatioInput(width: settings.aspectWidth.value, height: settings.aspectHeight.value),
    );
    if (result == null || isClosed) return;
    final (width, height) = result;
    settings.setAspectWidth(width);
    settings.setAspectHeight(height);
    settings.setAspectByUser(width / height);
    settings.setScaleMode(5);
    updateScaleMode();
  }

  void showFollowBlockShield({bool blockWords = true}) {
    if (followUserBlock.value == null) {
      SmartDialog.showToast('直播间信息尚未加载');
      return;
    }
    Utils.showBottomSheet(
      title: "当前主播${blockWords ? "关键词" : "用户"}屏蔽",
      child: ListView(
        padding: AppStyle.edgeInsetsA12,
        children: [
          RoomBlockInput(
            blockWords: blockWords,
            onAddWord: addCurBlockWord,
            onAddAccount: addCurBlockAccount,
          ),
          AppStyle.vGap12,
          Obx(() {
            final block = followUserBlock.value;
            if (block == null) return const SizedBox.shrink();
            final len = blockWords ? block.blockWords.length : block.blockAccounts.length;
            return Text(
              "已添加$len个${blockWords ? "关键词" : "用户"}（点击移除）",
              style: Get.textTheme.titleSmall,
            );
          }),
          AppStyle.vGap12,
          Obx(() {
            final block = followUserBlock.value;
            if (block == null) return const SizedBox.shrink();

            final List<({String label, VoidCallback onTap})> items = blockWords
                ? block.blockWords
                    .map(
                      (item) => (
                        label: item,
                        onTap: () => delCurBlockWord(item),
                      ),
                    )
                    .toList()
                : block.blockAccounts
                    .map(
                      (item) => (
                        label: item.name,
                        onTap: () => delCurBlockAccount(item.name),
                      ),
                    )
                    .toList();

            return Wrap(
              runSpacing: 12,
              spacing: 12,
              children: items
                  .map(
                    (item) => InkWell(
                      borderRadius: AppStyle.radius24,
                      onTap: item.onTap,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Get.theme.colorScheme.surfaceContainerHigh,
                          borderRadius: AppStyle.radius24,
                        ),
                        padding: AppStyle.edgeInsetsH12.copyWith(top: 4, bottom: 4),
                        child: Text(item.label, style: Get.textTheme.bodyMedium),
                      ),
                    ),
                  )
                  .toList(),
            );
          })
        ],
      ),
    );
  }

  void showFollowUserSheet() {
    Utils.showBottomSheet(
      title: "关注列表",
      child: PlayerFollowList(
        isPlaying: (item) => site.id == item.siteId && roomId == item.roomId,
        onSelected: (site, roomId) {
          Get.back();
          resetRoom(site, roomId);
        },
      ),
    );
  }

  // 转屏过渡或分屏时，菜单布局以实际窗口方向为准。
  bool get usePortraitControls {
    final context = globalPlayerKey.currentContext ?? Get.context;
    if (context == null || !context.mounted) return isVertical.value;
    final direction = MediaQuery.maybeOrientationOf(context);
    return direction == null ? isVertical.value : direction == Orientation.portrait;
  }

  // 弹出sc列表
  void showSuperChatSheet({int? duration}) {
    if (fullScreenState.value) {
      if (duration == null && usePortraitControls) {
        Utils.showBottomSheet(
          title: "SC列表",
          child: Obx(
            () => Stack(
              children: [
                ListView.separated(
                  padding: AppStyle.edgeInsetsA12,
                  itemCount: superChats.length,
                  separatorBuilder: (_, i) => AppStyle.vGap12,
                  itemBuilder: (_, i) {
                    var item = superChats[i];
                    return SuperChatCard(
                      item,
                    );
                  },
                ),
              ],
            ),
          ),
        );
      } else {
        // 完全封装
        Utils.showScRightDialog(
          title: duration == null ? "SC列表" : null,
          duration: duration,
          child: Obx(
            () => Stack(
              children: [
                ListView.separated(
                  padding: AppStyle.edgeInsetsA12,
                  itemCount: duration == null ? superChats.length : math.min(superChats.length, 3),
                  separatorBuilder: (_, i) => AppStyle.vGap12,
                  itemBuilder: (_, i) {
                    var item = superChats[i];
                    return SuperChatCard(
                      item,
                    );
                  },
                ),
              ],
            ),
          ),
        );
      }
    }
  }

  void showAutoExitSheet() {
    if (AppSettingsController.instance.autoExitEnable.value && !delayAutoExit.value) {
      SmartDialog.showToast("已设置了全局定时关闭");
      return;
    }
    Utils.showBottomSheet(
      title: '定时关闭',
      wrapContent: true,
      child: Obx(() => Column(mainAxisSize: MainAxisSize.min, children: [
            if (autoExitEnable.value)
              Padding(
                padding: AppStyle.edgeInsetsH16,
                child: Obx(() => AutoExitCountdown(seconds: countdown.value, minutes: autoExitMinutes.value)),
              ),
            AutoExitControls(
              room: true,
              enabled: autoExitEnable.value,
              minutes: autoExitMinutes.value,
              onChanged: (enabled) {
                autoExitEnable.value = enabled;
                setAutoExit();
              },
              onDuration: (minutes) {
                if (isClosed || !autoExitEnable.value) return;
                autoExitMinutes.value = minutes;
                AppSettingsController.instance.setRoomAutoExitDuration(minutes);
                setAutoExit();
              },
            ),
          ])),
    );
  }

  Future<void> openNaviteAPP() async {
    final current = detail.value;
    if (current == null) {
      SmartDialog.showToast('房间信息尚未加载');
      return;
    }
    var naviteUrl = "";
    var webUrl = "";
    try {
      if (site.id == Constant.kBiliBili) {
        naviteUrl = "bilibili://live/${current.roomId}";
        webUrl = "https://live.bilibili.com/${current.roomId}";
      } else if (site.id == Constant.kDouyin && current.danmakuData is DouyinDanmakuArgs) {
        final args = current.danmakuData as DouyinDanmakuArgs;
        naviteUrl = "snssdk1128://webcast_room?room_id=${args.roomId}";
        webUrl = "https://live.douyin.com/${args.webRid}";
      } else if (site.id == Constant.kHuya && current.danmakuData is HuyaDanmakuArgs) {
        final args = current.danmakuData as HuyaDanmakuArgs;
        naviteUrl =
            "yykiwi://homepage/index.html?banneraction=https%3A%2F%2Fdiy-front.cdn.huya.com%2Fzt%2Ffrontpage%2Fcc%2Fupdate.html%3Fhyaction%3Dlive%26channelid%3D${args.subSid}%26subid%3D${args.subSid}%26liveuid%3D${args.subSid}%26screentype%3D1%26sourcetype%3D0%26fromapp%3Dhuya_wap%252Fclick%252Fopen_app_guide%26&fromapp=huya_wap/click/open_app_guide";
        webUrl = "https://www.huya.com/${current.roomId}";
      } else if (site.id == Constant.kDouyu) {
        naviteUrl = "douyulink://?type=90001&schemeUrl=douyuapp%3A%2F%2Froom%3FliveType%3D0%26rid%3D${current.roomId}";
        webUrl = "https://www.douyu.com/${current.roomId}";
      }
      if (naviteUrl.isEmpty || webUrl.isEmpty) throw StateError('当前平台不支持打开外部 APP');
      if (await launchUrlString(naviteUrl, mode: LaunchMode.externalApplication)) return;
      SmartDialog.showToast('无法打开APP，将使用浏览器打开');
      if (!await launchUrlString(webUrl, mode: LaunchMode.externalApplication)) {
        SmartDialog.showToast('无法打开浏览器链接');
      }
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast('无法打开外部链接');
    }
  }

  void resetRoom(Site site, String roomId) async {
    if (this.site == site && this.roomId == roomId) {
      return;
    }

    final request = ++_roomRequest;
    _clearPlayback();
    rxSite.value = site;
    rxRoomId.value = roomId;
    detail.value = null;
    online.value = 0;
    followed.value = false;
    liveStatus.value = false;
    isVertical.value = site.id == Constant.kDouyin;
    disableAutoScroll.value = false;
    followUserBlock.value = null;
    watchPlaybackAccount();

    // 清除全部消息
    liveDanmaku.stop();
    danmakuBuffer.clear();
    _chatOffset = null;
    _connectionStatus = null;
    messages.clear();
    superChats.clear();
    danmakuController?.clear();
    // 表情包是分房间下发的，换房间后上一个房间的合成位图没有复用价值
    DanmakuEmoticonRenderer.clearCache();

    // 重新设置LiveDanmaku
    liveDanmaku = site.liveSite.getDanmaku();
    rustDanmakuMask.reset();

    // 停止播放
    await player.stop();
    if (request != _roomRequest || isClosed) return;

    // 刷新信息
    resetRoomFullscreen();
    loadData();
    HistoryService.instance.reset("${site.id}_$roomId");
  }

  void copyErrorDetail() {
    Utils.copyToClipboard([
      '直播平台：${site.name}',
      '房间号：$roomId',
      '错误信息：$roomLoadMessage',
      if (error != null) '类型：${error.runtimeType}',
      if (_roomErrorStack != null) _roomErrorStack.toString(),
    ].join('\n'));
    SmartDialog.showToast("已复制错误信息");
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.paused && !isBackground) {
      isBackground = true;
      suppressAutoFullscreenOnResume();
      danmakuController?.clear();
    } else if (state == AppLifecycleState.resumed && isBackground) {
      isBackground = false;
      _releaseForegroundWaiter();
      danmakuController?.resume();
    } else {
      return;
    }
    _syncPlayback();
  }

  @override
  void onClose() {
    _tracksSubscription?.cancel();
    _playingListener?.cancel();
    _autoPauseWorker?.dispose();
    _androidPlayback?.dispose();
    _playRequest++;
    _cancelRetry();
    _positionSubscription?.cancel();
    _accountWorker?.dispose();
    _activeAccount = null;
    WidgetsBinding.instance.removeObserver(this);
    subscription?.cancel();
    scrollController.dispose();
    autoExitTimer?.cancel();
    _autoExitGraceTimer?.cancel();
    danmakuTimer?.cancel();
    HistoryService.instance.stop();

    liveDanmaku.stop();
    danmakuBuffer.clear();
    danmakuController = null;
    // 直接退出直播间不经过 resetRoom，这里补一次：表情是分房间下发的，
    // 留在静态缓存里的源图句柄与合成位图出房间后就没有复用价值了。
    DanmakuEmoticonRenderer.clearCache();
    rustDanmakuMask.dispose();
    super.onClose();
  }
}
