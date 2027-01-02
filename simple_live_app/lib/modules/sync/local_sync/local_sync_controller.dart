import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/modules/sync/sync_qr_info.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/requests/sync_client_request.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/routes/route_path.dart';

import 'package:simple_live_app/services/sync_service.dart';

class LocalSyncController extends BaseController {
  final String? address;
  LocalSyncController(this.address);

  bool _disposed = false;
  int _generation = 0;
  int _scanGeneration = 0;
  static int _nextDialogId = 0;
  final int _dialogId = _nextDialogId++;
  String? _loadingTag;

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  Future<void> _dismissLoading() {
    final tag = _loadingTag;
    _loadingTag = null;
    return tag == null ? Future<void>.value() : SmartDialog.dismiss(tag: tag);
  }

  @override
  void onClose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _scanGeneration++;
    unawaited(_dismissLoading());
    addressController.dispose();
    super.onClose();
  }

  @override
  void onInit() {
    SyncService.instance.refreshClients();
    Future.delayed(Duration.zero, initConnect);
    super.onInit();
  }

  void initConnect() {
    if (_disposed) return;
    if (address != null && address!.isNotEmpty) {
      addressController.text = address!;
      connect();
    }
  }

  TextEditingController addressController = TextEditingController();
  SyncClientRequest request = SyncClientRequest();

  Future<void> connect() async {
    if (_disposed) return;
    var address = addressController.text;
    if (address.isEmpty) {
      SmartDialog.showToast("请输入地址");
      return;
    }
    if (address.startsWith('http')) {
      var uri = Uri.tryParse(address);
      if (uri != null) {
        address = uri.host;
      }
    } else if (address.contains(':')) {
      var parts = address.split(":");
      address = parts.first;
    }

    var client = SyncClinet(
      id: 'manual',
      address: address,
      port: SyncService.httpPort,
      name: "手动输入",
      type: Platform.operatingSystem,
    );
    await connectClient(client);
  }

  Future<void> connectClient(SyncClinet client) async {
    if (_disposed) return;
    final generation = ++_generation;
    await _dismissLoading();
    if (!_isCurrent(generation)) return;
    final tag = 'local-sync-$_dialogId-$generation';
    _loadingTag = tag;
    unawaited(SmartDialog.show<void>(
      tag: tag,
      clickMaskDismiss: false,
      backType: SmartBackType.block,
      useAnimation: false,
      builder: (_) => const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 16),
              Flexible(child: Text('连接中...')),
            ],
          ),
        ),
      ),
    ));
    try {
      final info = await request.getClientInfo(client);
      if (!_isCurrent(generation)) return;
      await _dismissLoading();
      if (!_isCurrent(generation)) return;
      // Navigation's Future completes only after leaving the device page.
      unawaited(AppNavigator.toSyncDevice(client, info));
    } catch (e) {
      if (!_isCurrent(generation)) return;
      await _dismissLoading();
      if (!_isCurrent(generation)) return;
      SmartDialog.showToast("连接失败:$e");
    }
  }

  Future<void> toScanQr() async {
    if (_disposed) return;
    final generation = ++_scanGeneration;
    final result = await Get.toNamed(RoutePath.kSyncScan);
    if (_disposed || generation != _scanGeneration || result is! String || result.isEmpty) {
      return;
    }
    var addressList = result.split(";");
    if (addressList.length >= 2) {
      //弹窗选择
      showPickerAddress(addressList);
    } else {
      addressController.text = result;
      //connect();
    }
  }

  void showPickerAddress(List<String> addressList) {
    if (_disposed) return;
    SmartDialog.showToast("扫描到多个地址，请选择一个连接");
    Utils.showBottomSheet(
      title: '请选择地址',
      child: ListView.builder(
        itemBuilder: (_, i) {
          return ListTile(
            title: Text(addressList[i]),
            onTap: () {
              if (_disposed) return;
              Get.back();
              addressController.text = addressList[i];
              // connect();
            },
          );
        },
        itemCount: addressList.length,
      ),
    );
  }

  void showInfo() {
    if (_disposed) return;
    final service = SyncService.instance;
    Utils.showBottomSheet(
      title: '本机信息',
      wrapContent: true,
      child: Obx(() {
        if (!service.httpRunning.value) {
          return Padding(
              padding: const EdgeInsets.all(20),
              child: Text('HTTP 服务未启动：${service.httpErrorMsg.value}，请尝试重启应用', textAlign: TextAlign.center));
        }
        final addresses = service.ipAddress.value;
        final label =
            addresses.split(';').where((e) => e.isNotEmpty).map((e) => '$e:${SyncService.httpPort}').join('；');
        return SyncQrInfo(data: addresses, label: label, onTap: () => Get.back());
      }),
    );
  }
}
