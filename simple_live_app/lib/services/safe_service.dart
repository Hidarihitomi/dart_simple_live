import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils/encrypt/aes_util.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/secure_store_service.dart';
import 'package:synchronized/synchronized.dart';

enum AccountUpdate { reset }

class SafeService extends GetxService {
  static SafeService get instance => Get.find<SafeService>();

  // 账号写入与整库加解密、重置互斥，避免异步加解密期间存储模式改变。
  final _accountLock = Lock();
  Future<void>? _initialization;

  bool get accountsLocked {
    final settings = AppSettingsController.instance;
    return settings.appSafeEnable.value && !settings.appStoreKey.value;
  }

  Future<String?> _readKey() async {
    try {
      final key = await SecureStoreService.instance.getAppSecureKey();
      if (key != null && key.isNotEmpty) return key;
    } catch (_) {
      Log.w('无法读取安全存储');
    }
    AppSettingsController.instance.appStoreKey.value = false;
    return null;
  }

  /// Hive 返回对象引用。解密只生成副本，绝不将明文写回原对象。
  Future<List<Account>> getDecodeAccounts() => _accountLock.synchronized(() async {
        final list = DBService.instance.getAllAccounts();
        if (!AppSettingsController.instance.appSafeEnable.value) {
          return list.map((account) => account.copyWith()).toList();
        }
        final key = accountsLocked ? null : await _readKey();
        final decoded = <Account>[];
        for (final account in list) {
          if (key != null && account.credential.isNotEmpty) {
            try {
              final plain = await AesUtils.decrypt(account.credential, key);
              decoded.add(account.copyWith(credential: plain));
              continue;
            } catch (_) {
              Log.w('账号数据解密失败，已跳过恢复');
            }
          }
          decoded.add(account.copyWith(userName: '', avatar: '', uid: '', credential: '', isActive: false));
        }
        return decoded;
      });

  /// 凭据未变化时，用户资料和激活状态仍可能有变更。
  Future<void> encodeAccount(Account ac, {bool Function()? canCommit}) => _accountLock.synchronized(() async {
        bool allowed() => !accountsLocked && (canCommit?.call() ?? true);
        if (!allowed()) throw StateError('账号已锁定或操作已取消');
        final db = DBService.instance;
        final previous = db.getAccount(ac.id);
        if (previous.siteId != ac.siteId) throw StateError('账号与平台不匹配');
        var credential = ac.credential;
        if (AppSettingsController.instance.appSafeEnable.value && credential.isNotEmpty) {
          final key = await _readKey();
          if (key == null) throw StateError('账号已锁定');
          credential = await AesUtils.encrypt(credential, key);
        }
        if (!allowed()) throw StateError('账号操作已取消');
        final stored = ac.copyWith(credential: credential);
        await db.addAccount(stored);
        // 页面可能在磁盘写入期间关闭。只回滚本次写入，不覆盖外部恢复的数据。
        if (!allowed()) {
          if (identical(db.accountBox.get(ac.id), stored)) await db.addAccount(previous);
          throw StateError('账号操作已取消');
        }
      });

  /// webdavPassword
  Future<String> getDecodeWPassword() async {
    var wPassword = LocalStorageService.instance.getValue(LocalStorageService.kWebDAVPassword, '');
    if (wPassword.isNotEmpty && AppSettingsController.instance.appSafeEnable.value) {
      if (AppSettingsController.instance.appStoreKey.value) {
        var secretKey = await SecureStoreService.instance.getAppSecureKey();
        try {
          wPassword = await AesUtils.decrypt(wPassword, secretKey!);
        } catch (e) {
          wPassword = '';
        }
      } else {
        wPassword = '';
      }
    }
    return wPassword;
  }

  // 保存 WebDAV 登录信息时也要尊重账号锁，不能隐式重置平台账号。
  Future<void> encodeWPassword(String password) => _accountLock.synchronized(() async {
        if (accountsLocked) throw StateError('账号已锁定');
        var stored = password;
        if (password.isNotEmpty && AppSettingsController.instance.appSafeEnable.value) {
          final key = await _readKey();
          if (key == null) throw StateError('账号已锁定');
          stored = await AesUtils.encrypt(password, key);
        }
        if (accountsLocked) throw StateError('账号已锁定');
        await LocalStorageService.instance.setValue(LocalStorageService.kWebDAVPassword, stored);
      });

  Future<void> decodeData() => _accountLock.synchronized(_decodeData);

  Future<void> _decodeData() async {
    // check secretKey right-> decode
    var secretKey = await SecureStoreService.instance.getAppSecureKey();
    if (secretKey != null && secretKey.isNotEmpty) {
      // decode account.credential
      List<Account> accounts = DBService.instance.getAllAccounts();
      for (final account in accounts) {
        if (account.credential.isEmpty) {
          continue;
        }
        try {
          String plain = await AesUtils.decrypt(account.credential, secretKey);
          Account upgradeAc = account.copyWith(credential: plain);
          await DBService.instance.addAccount(upgradeAc);
        } catch (_) {
          Log.w('账号数据解密失败');
        }
      }
      // decode webdev.password
      String wPassword = LocalStorageService.instance.getValue(LocalStorageService.kWebDAVPassword, "");
      if (wPassword.isNotEmpty) {
        try {
          String plain = await AesUtils.decrypt(wPassword, secretKey);
          LocalStorageService.instance.setValue(LocalStorageService.kWebDAVPassword, plain);
        } catch (e, s) {
          Log.e('decode_webdav_password: $e', s);
        }
      }

      AppSettingsController.instance.setAppAuthorName('AoZora');
      AppSettingsController.instance.setAppSafeEnable(false);
      SmartDialog.showToast('已解密敏感数据');
    }
  }

  Future<void> encodeData() => _accountLock.synchronized(_encodeData);

  Future<void> _encodeData() async {
    var secretKey = await SecureStoreService.instance.getAppSecureKey();
    if (secretKey != null && secretKey.isNotEmpty) {
      List<Account> accounts = DBService.instance.getAllAccounts();
      for (final account in accounts) {
        if (account.credential.isEmpty) {
          continue;
        }
        try {
          String plain = await AesUtils.encrypt(account.credential, secretKey);
          Account upgradeAc = account.copyWith(credential: plain);
          await DBService.instance.addAccount(upgradeAc);
        } catch (_) {
          Log.w('账号数据加密失败');
        }
      }
      // encode webdev.password
      String wPassword = LocalStorageService.instance.getValue(LocalStorageService.kWebDAVPassword, "");
      if (wPassword.isNotEmpty) {
        String plain = await AesUtils.encrypt(wPassword, secretKey);
        LocalStorageService.instance.setValue(LocalStorageService.kWebDAVPassword, plain);
      }

      String authorName = await AesUtils.encrypt(AppSettingsController.instance.appAuthorName, secretKey);
      AppSettingsController.instance.setAppAuthorName(authorName);
      AppSettingsController.instance.setAppSafeEnable(true);
      SmartDialog.showToast('已加密敏感数据');
    } else {
      SmartDialog.showToast('key无效');
    }
  }

  /// 检查数据和key关联性
  Future<void> checkKeyValid() async {
    final key = await _readKey();
    if (key == null) return;
    final settings = AppSettingsController.instance;
    try {
      settings.appStoreKey.value =
          !settings.appSafeEnable.value || await AesUtils.decrypt(settings.appAuthorName, key) == 'AoZora';
    } catch (_) {
      settings.appStoreKey.value = false;
    }
  }

  /// 重置所有敏感数据
  Future<void> reset() => _accountLock.synchronized(_reset);

  Future<void> _reset() async {
    List<Account> list = DBService.instance.getAllAccounts();
    for (final account in list) {
      var logout = account.copyWith(
        userName: '',
        avatar: '',
        uid: '',
        credential: '',
        isActive: false,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      await DBService.instance.addAccount(logout);
    }
    await SecureStoreService.instance.removeAppSecretKey();
    LocalStorageService.instance.setValue(LocalStorageService.kWebDAVPassword, '');
    AppSettingsController.instance.setAppAuthorName('AoZora');
    AppSettingsController.instance.setAppSafeEnable(false);
    AppSettingsController.instance.appStoreKey.value = false;
    EventBus.instance.emit(Constant.kUpdateAccount, AccountUpdate.reset);
    SmartDialog.showToast('已重置敏感数据');
  }

  @override
  Future<void> onInit() {
    if (_initialization != null) return _initialization!;
    super.onInit();
    return _initialization = checkKeyValid();
  }
}
