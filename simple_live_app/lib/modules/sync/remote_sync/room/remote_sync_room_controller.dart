import 'dart:async';
import 'dart:convert';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/sync/sync_qr_info.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/signalr_service.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';

class RemoteSyncRoomController extends BaseController {
  final String roomId;
  final SignalRService signalR;
  bool _disposed = false;
  bool get _inactive => _disposed || isClosed;

  RemoteSyncRoomController(this.roomId, {SignalRService? signalR}) : signalR = signalR ?? SignalRService() {
    if (roomId.isNotEmpty) {
      currentRoomId.value = roomId;
    }
  }
  StreamSubscription? _roomDestroyedSubscription;
  StreamSubscription? _roomUserUpdatedSubscription;
  StreamSubscription? _onFavoriteSubscription;
  StreamSubscription? _onHistorySubscription;
  StreamSubscription? _onShieldWordSubscription;
  StreamSubscription? _onBiliAccountSubscription;
  var currentRoomId = "--".obs;
  RxList<RoomUser> roomUsers = <RoomUser>[].obs;

  Timer? _timer;
  var countDown = 600.obs;

  @override
  void onInit() {
    connect();
    super.onInit();
  }

  Future<void> connect() async {
    if (_inactive) return;
    listenSignalR();
    try {
      await signalR.connect();
      if (_inactive) return;
      if (signalR.state == SignalRConnectionState.connected) {
        if (roomId.isEmpty) {
          await createRoom();
        } else {
          await joinRoom(roomId);
        }
      }
    } catch (e) {
      if (_inactive) return;
      SmartDialog.showToast("连接失败");
      Get.back();
      Log.logPrint(e);
    }
  }

  Future<void> createRoom() async {
    if (_inactive) return;
    try {
      var resp = await signalR.createRoom();
      if (_inactive) return;
      if (resp.isSuccess) {
        currentRoomId.value = resp.data!;
        _startTimer();
      } else {
        SmartDialog.showToast(resp.message);
        Get.back();
      }
    } catch (e) {
      if (_inactive) return;
      SmartDialog.showToast("创建房间失败");
      Get.back();
    }
  }

  void _startTimer() {
    if (_inactive) return;
    // 倒计时10分钟，自动关闭页面。
    _timer?.cancel();
    countDown.value = 600;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_inactive) {
        timer.cancel();
        return;
      }
      countDown--;
      if (countDown <= 0) {
        timer.cancel();
        Get.back();
      }
    });
  }

  Future<void> joinRoom(String roomId) async {
    if (_inactive) return;
    try {
      var resp = await signalR.joinRoom(roomId);
      if (_inactive) return;
      if (!resp.isSuccess) {
        SmartDialog.showToast(resp.message);
        Get.back();
      }
    } catch (e) {
      if (_inactive) return;
      SmartDialog.showToast("加入房间失败");
      Get.back();
    }
  }

  void listenSignalR() {
    if (_inactive || _roomDestroyedSubscription != null) return;
    _roomDestroyedSubscription = signalR.onRoomDestroyedStream.listen((roomId) {
      if (_inactive) return;
      SmartDialog.showToast("房间已被销毁");
      Get.back();
    });
    _roomUserUpdatedSubscription = signalR.onRoomUserUpdatedStream.listen(
      (roomUsers) {
        if (_inactive) return;
        this.roomUsers.assignAll(roomUsers);
      },
    );
    _onFavoriteSubscription = signalR.onFavoriteStream.listen((data) {
      if (_inactive) return;
      onReceiveFavorite(data.$1, data.$2);
    });
    _onHistorySubscription = signalR.onHistoryStream.listen((data) {
      if (_inactive) return;
      onReceiveHistory(data.$1, data.$2);
    });
    _onShieldWordSubscription = signalR.onShieldWordStream.listen((data) {
      if (_inactive) return;
      onReceiveShieldWord(data.$1, data.$2);
    });
    _onBiliAccountSubscription = signalR.onBiliAccountStream.listen((_) {
      if (_inactive) return;
      SmartDialog.showToast("暂不支持同步哔哩哔哩账号，请在本机登录");
    });
  }

  Future<void> onReceiveFavorite(bool overlay, String data) async {
    try {
      final users = SyncService.decodeRecords(data, FollowUser.fromJson);
      if (overlay) {
        await DBService.instance.followBox.clear();
      }
      await DBService.instance.followBox.putAll({for (final user in users) user.id: user});
      EventBus.instance.emit(Constant.kUpdateFollow, 0);
      SmartDialog.showToast("已同步关注列表");
    } catch (e) {
      SmartDialog.showToast("同步失败:$e");
      Log.logPrint(e);
    }
  }

  Future<void> onReceiveHistory(bool overlay, String data) async {
    try {
      final histories = SyncService.decodeRecords(data, History.fromJson);
      await SyncService.receiveHistories(histories, overlay: overlay);
      SmartDialog.showToast('已同步历史记录');
      EventBus.instance.emit(Constant.kUpdateHistory, 0);
    } catch (e) {
      SmartDialog.showToast("同步失败:$e");
      Log.logPrint(e);
    }
  }

  void onReceiveShieldWord(bool overlay, String data) async {
    try {
      var jsonBody = json.decode(data);
      if (overlay) {
        AppSettingsController.instance.clearShieldList();
      }
      for (var item in jsonBody) {
        // add to Hive
        AppSettingsController.instance.addShieldList(item);
      }
      SmartDialog.showToast('已同步屏蔽词');
    } catch (e) {
      SmartDialog.showToast("同步失败:$e");
      Log.logPrint(e);
    }
  }

  Future<bool> showOverlayDialog() async {
    var overlay = await Utils.showAlertDialog(
      "是否覆盖远端数据？",
      title: "数据覆盖",
      confirm: "覆盖",
      cancel: "不覆盖",
    );
    return overlay;
  }

  void syncFollow() async {
    try {
      if (roomUsers.length <= 1) {
        SmartDialog.showToast("无设备连接");
        return;
      }

      var overlay = await showOverlayDialog();
      SmartDialog.showLoading(msg: "发送中...");
      var users = DBService.instance.getFollowList();
      var data = json.encode(users.map((e) => e.toJson()).toList());

      var resp = await signalR.sendContent(
        roomName: currentRoomId.value,
        action: "SendFavorite",
        overlay: overlay,
        content: data,
      );
      if (resp.isSuccess) {
        SmartDialog.showToast("已发送关注列表");
      } else {
        SmartDialog.showToast("发送失败:${resp.message}");
      }
    } catch (e) {
      SmartDialog.showToast("发送失败:$e");
      Log.logPrint(e);
    } finally {
      SmartDialog.dismiss();
    }
  }

  void syncHistory() async {
    try {
      if (roomUsers.length <= 1) {
        SmartDialog.showToast("无设备连接");
        return;
      }
      var overlay = await showOverlayDialog();
      SmartDialog.showLoading(msg: "发送中...");
      var histores = DBService.instance.getHistories();
      var data = json.encode(histores.map((e) => e.toJson()).toList());
      var resp = await signalR.sendContent(
        roomName: currentRoomId.value,
        action: "SendHistory",
        overlay: overlay,
        content: data,
      );
      if (resp.isSuccess) {
        SmartDialog.showToast("已发送历史记录");
      } else {
        SmartDialog.showToast("发送失败:${resp.message}");
      }
    } catch (e) {
      SmartDialog.showToast("发送失败:$e");
      Log.logPrint(e);
    } finally {
      SmartDialog.dismiss();
    }
  }

  void syncBlockedWord() async {
    try {
      if (roomUsers.length <= 1) {
        SmartDialog.showToast("无设备连接");
        return;
      }
      var overlay = await showOverlayDialog();
      SmartDialog.showLoading(msg: "发送中...");
      var shieldList = AppSettingsController.instance.shieldList;
      var data = json.encode(shieldList.toList());

      var resp = await signalR.sendContent(
        roomName: currentRoomId.value,
        action: "SendShieldWord",
        overlay: overlay,
        content: data,
      );
      if (resp.isSuccess) {
        SmartDialog.showToast("已发送屏蔽词");
      } else {
        SmartDialog.showToast("发送失败:${resp.message}");
      }
    } catch (e) {
      SmartDialog.showToast("发送失败:$e");
      Log.logPrint(e);
    } finally {
      SmartDialog.dismiss();
    }
  }

  void showQRInfo() {
    showCouiBottomSheet<void>(
      Get.context!,
      title: '房间信息',
      // A scannable QR code must fit as a whole, not just be scrollable inside
      // the default 64%-height list viewport on a short landscape screen.
      heightFactor: 1,
      wrapContent: true,
      child: Obx(() => SyncQrInfo(data: currentRoomId.value, label: currentRoomId.value)),
    );
  }

  @override
  void onClose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _roomDestroyedSubscription?.cancel();
    _roomUserUpdatedSubscription?.cancel();
    _onFavoriteSubscription?.cancel();
    _onHistorySubscription?.cancel();
    _onShieldWordSubscription?.cancel();
    _onBiliAccountSubscription?.cancel();
    signalR.dispose();
    super.onClose();
  }
}
