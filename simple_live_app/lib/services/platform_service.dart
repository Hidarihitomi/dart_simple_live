import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/safe_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class PlatformService extends GetxService {
  static PlatformService get instance => Get.find<PlatformService>();

  static const _platforms = [Constant.kBiliBili, Constant.kDouyu, Constant.kDouyin, Constant.kHuya];
  final accountList = <Account>[].obs;
  final _requests = <String, Object>{};
  int _restoreVersion = 0;
  StreamSubscription<dynamic>? _subscription;
  Worker? _lockWorker;

  // Get.put 会调用 onInit，启动只等本地数据，联网校验在后台进行。
  late final Future<void> ready = _initialize();

  Future<void> _initialize() async {
    _updateDouyinAttr();
    final settings = AppSettingsController.instance;
    var locked = SafeService.instance.accountsLocked;
    _lockWorker = everAll([settings.appSafeEnable, settings.appStoreKey], (_) {
      final next = SafeService.instance.accountsLocked;
      if (locked == next) return;
      locked = next;
      unawaited(_onAccountUpdate(0));
    });
    _subscription = EventBus.instance.listen(Constant.kUpdateAccount, _onAccountUpdate);
    await _restoreAccounts();
  }

  Future<void> _onAccountUpdate(dynamic event) async {
    try {
      if (event is Account) {
        // 设备间同步的 ID 可能不同，只使用本地的对应平台记录。
        final local = accountList.firstWhereOrNull((item) => item.siteId == event.siteId);
        if (local != null) await accountLogin(local.copyWith(credential: event.credential));
      } else if (event == 0 || event == AccountUpdate.reset) {
        // 上锁和显式重置终止正在进行的扫码。普通重读或旧账号失效不应中断新登录。
        if (event == AccountUpdate.reset || SafeService.instance.accountsLocked) {
          for (final id in _platforms) {
            Sites.allSites[id]!.liveSite.cancelQRCode();
          }
        }
        await _restoreAccounts();
      }
    } catch (_) {
      Log.w('账号状态同步失败');
    }
  }

  bool _hasCredential(String credential) {
    if (credential.trim().isEmpty) return false;
    try {
      final data = jsonDecode(credential);
      final cookie = data is Map ? data['cookie'] : null;
      return cookie is String && cookie.trim().isNotEmpty;
    } on FormatException {
      return false;
    }
  }

  Future<void> _restoreAccounts() async {
    final version = ++_restoreVersion;
    _requests.clear();
    final safe = SafeService.instance;
    final accounts = await safe.getDecodeAccounts();
    if (version != _restoreVersion) return;
    final ids = accounts.map((ac) => ac.id).toSet();
    final restored = <Account>[];
    for (final (index, siteId) in _platforms.indexed) {
      var account = accounts.firstWhereOrNull((ac) => ac.siteId == siteId);
      if (account == null) {
        // 旧库可能只有部分平台，新增空记录不能覆盖已有 ID 和远端的更新时间。
        var id = index;
        while (ids.contains(id.toString())) {
          id++;
        }
        ids.add(id.toString());
        account = Account(
          id: id.toString(),
          siteId: siteId,
          credential: '',
          isActive: false,
          createdAt: DateTime.now().millisecondsSinceEpoch,
          updatedAt: 0,
        );
        if (!safe.accountsLocked) await DBService.instance.addAccount(account.copyWith());
        if (version != _restoreVersion) return;
      }
      if (safe.accountsLocked || !_hasCredential(account.credential)) {
        account = account.copyWith(userName: '', avatar: '', uid: '', credential: '', isActive: false);
      }
      restored.add(account);
    }
    for (final account in restored) {
      final site = Sites.allSites[account.siteId]!.liveSite;
      if (account.isActive) {
        try {
          site.setSiteAttrs(account.credential);
          continue;
        } catch (_) {
          // 备份中的平台附加字段可能无法解析，不应阻断其他平台启动。
          Log.w('账号附加信息不可用，等待重新验证');
        }
      }
      site.clearAccount();
    }
    accountList.assignAll(restored);
    for (final account in restored) {
      if (account.credential.isNotEmpty && !_requests.containsKey(account.siteId)) {
        unawaited(_verifyOnStartup(account));
      }
    }
  }

  Future<void> _verifyOnStartup(Account account) async {
    try {
      await verifyAccount(account);
    } catch (_) {
      // 网络暂不可用或已被新操作取代，保留上次成功写入的账号。
    }
  }

  Account _current(Account ac) {
    if (SafeService.instance.accountsLocked) throw StateError('账号已锁定');
    return accountList.firstWhere((item) => item.siteId == ac.siteId && item.id == ac.id);
  }

  void _replace(Account ac) {
    final index = accountList.indexWhere((item) => item.siteId == ac.siteId && item.id == ac.id);
    if (index >= 0) accountList[index] = ac;
  }

  Future<void> accountLogout(Account ac) async {
    final current = _current(ac);
    final request = _requests[ac.siteId] = Object();
    final logout = current.copyWith(
      userName: '',
      avatar: '',
      uid: '',
      credential: '',
      isActive: false,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    bool pending() => _requests[ac.siteId] == request;
    await SafeService.instance.encodeAccount(logout, canCommit: pending);
    if (!pending()) return;
    Sites.allSites[ac.siteId]!.liveSite
      ..cancelQRCode()
      ..clearAccount();
    _replace(logout);
  }

  Future<bool> accountLogin(Account ac, {bool Function()? canCommit}) async {
    try {
      return await _authenticate(ac, canCommit: canCommit, verifying: false);
    } catch (_) {
      // 由发起登录的界面提示，避免记录请求参数或凭据。
      return false;
    }
  }

  /// 仅明确失效返回 false。临时错误交给刷新入口处理，不清除登录态。
  Future<bool> verifyAccount(Account ac) => _authenticate(ac, verifying: true);

  Future<bool> _authenticate(Account ac, {required bool verifying, bool Function()? canCommit}) async {
    final current = _current(ac);
    if (!_hasCredential(ac.credential) ||
        (verifying && ac.credential != current.credential) ||
        canCommit?.call() == false) {
      throw StateError('账号不可用或操作已取消');
    }
    final request = _requests[ac.siteId] = Object();
    bool pending() =>
        _requests[ac.siteId] == request && !SafeService.instance.accountsLocked && (canCommit?.call() ?? true);
    final site = Sites.allSites[ac.siteId]!.liveSite;
    final info = await site.getAccountInfo(credential: ac.credential);
    if (!pending()) throw StateError('账号操作已取消');
    if (!info.isValid && !verifying) return false;
    if (info.isValid && !_hasCredential(info.credential)) throw StateError('账号响应不完整');
    var next = info.isValid
        ? current.copyWith(
            userName: info.name ?? '',
            avatar: info.avatar ?? '',
            uid: info.uid ?? '',
            credential: info.credential,
            isActive: true)
        : current.copyWith(isActive: false);
    final changed = current.userName != next.userName ||
        current.avatar != next.avatar ||
        current.uid != next.uid ||
        current.credential != next.credential ||
        current.isActive != next.isActive;
    if (changed) {
      next = next.copyWith(updatedAt: DateTime.now().millisecondsSinceEpoch);
      await SafeService.instance.encodeAccount(next, canCommit: pending);
      if (!pending()) throw StateError('账号操作已取消');
    }
    if (info.isValid) {
      site.setSiteAttrs(next.credential);
    } else {
      site.clearAccount();
    }
    if (changed) _replace(next);
    return info.isValid;
  }

  // ==================== 抖音 ====================

  LiveSite get _douyinSite => Sites.allSites[Constant.kDouyin]!.liveSite;

  void _updateDouyinAttr() {
    var douyinHlsFirst = LocalStorageService.instance.getValue(LocalStorageService.kDouyinHlsFirst, false);
    Map<String, dynamic> params = {
      'hlsFirst': douyinHlsFirst,
    };
    _douyinSite.setSiteAttrs(jsonEncode(params));
  }

  // ==================== 生命周期 ====================

  @override
  Future<void> onInit() {
    super.onInit();
    return ready;
  }

  @override
  void onClose() {
    _restoreVersion++;
    _requests.clear();
    _subscription?.cancel();
    _lockWorker?.dispose();
    super.onClose();
  }
}
