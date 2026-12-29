import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class QRLoginController extends GetxController with WidgetsBindingObserver {
  final Account account = Get.arguments;
  late final Site site;
  final qrcodeUrl = ''.obs;
  final qrStatus = QRStatus.loading.obs;

  static const _interval = Duration(seconds: 3);
  Timer? timer;
  int _generation = 0;
  QRCode? _code;
  Completer<void>? _resumed;
  bool _left = false;
  bool cancelled = false;

  @override
  void onInit() {
    super.onInit();
    site = Sites.allSites[account.siteId]!;
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final state = binding.lifecycleState;
    if (state != null) didChangeAppLifecycleState(state);
    loadQRCode();
  }

  bool _current(int generation) => !_left && !isClosed && generation == _generation;

  // 等到前台再处理已返回的授权结果，避免丢掉一次性确认，也不在后台跳转。
  Future<bool> _ready(int generation) async {
    while (_current(generation) && _resumed != null) {
      await _resumed!.future;
    }
    return _current(generation);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_left || isClosed) return;
    if (state != AppLifecycleState.resumed) {
      _resumed ??= Completer<void>();
      timer?.cancel();
      return;
    }
    if (_resumed == null) return;
    _resumed!.complete();
    _resumed = null;
    // timer 非空才表示正在等下一轮。请求尚未返回时由它自己安排下一轮。
    if (timer != null) _schedule(_generation);
  }

  void _release() {
    timer?.cancel();
    timer = null;
    _code = null;
    site.liveSite.cancelQRCode();
  }

  void _stop(QRStatus status) {
    _release();
    qrcodeUrl.value = '';
    qrStatus.value = status;
  }

  void loadQRCode() async {
    if (_left || isClosed) return;
    final generation = ++_generation;
    if (generation > 1) _release();
    cancelled = false;
    qrcodeUrl.value = '';
    qrStatus.value = QRStatus.loading;
    try {
      if (!await _ready(generation)) return;
      final code = await site.liveSite.getQRCode();
      if (!await _ready(generation)) return;
      if (code.key.trim().isEmpty || code.url.trim().isEmpty) {
        _stop(QRStatus.failed);
        return;
      }
      _code = code;
      qrcodeUrl.value = code.url;
      qrStatus.value = QRStatus.unscanned;
      _schedule(generation);
    } catch (_) {
      if (_current(generation)) _stop(QRStatus.failed);
    }
  }

  void _schedule(int generation) {
    if (!_current(generation) || _code == null) return;
    timer?.cancel();
    final expiry = _code!.expireAt;
    if (expiry != null && expiry > 0) {
      final expiresAt = DateTime.fromMillisecondsSinceEpoch(expiry < 1000000000000 ? expiry * 1000 : expiry);
      final remaining = expiresAt.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        _stop(QRStatus.expired);
        return;
      }
      if (remaining <= _interval) {
        timer = Timer(remaining, () => _stop(QRStatus.expired));
        return;
      }
    }
    timer = Timer(_interval, () {
      timer = null;
      _poll(generation);
    });
  }

  Future<void> _poll(int generation) async {
    if (!_current(generation) || _code == null) return;
    try {
      final result = await site.liveSite.getQRPollResult(qrcodeKey: _code!.key);
      if (!await _ready(generation)) return;
      if (result.status == QRStatus.expired || result.status == QRStatus.failed) {
        cancelled = result.status == QRStatus.failed && result.message == '已取消登录';
        _stop(result.status);
        return;
      }
      if (result.status == QRStatus.scanned) qrStatus.value = QRStatus.scanned;
      if (result.status != QRStatus.scanned || result.credential.trim().isEmpty) {
        _schedule(generation);
        return;
      }
      final success = await PlatformService.instance.accountLogin(
        account.copyWith(credential: result.credential),
        canCommit: () => _current(generation),
      );
      if (!await _ready(generation)) return;
      if (!success) {
        _stop(QRStatus.failed);
        return;
      }
      leave();
      Get.back(result: true);
    } catch (_) {
      // 异常可能带有平台返回的信息，页面只使用统一的失败提示。
      if (_current(generation)) _stop(QRStatus.failed);
    }
  }

  // 路由关闭动画结束前 GetX 控制器仍然存活，返回时应立即令请求失效。
  void leave() {
    if (_left) return;
    _left = true;
    ++_generation;
    _release();
    _resumed?.complete();
    _resumed = null;
  }

  @override
  void onClose() {
    leave();
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }
}
