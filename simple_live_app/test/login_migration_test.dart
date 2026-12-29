import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/encrypt/aes_util.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/migration_service.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_app/services/safe_service.dart';
import 'package:simple_live_app/services/secure_store_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Store extends SecureStoreService {
  String? key;

  @override
  Future<String?> getAppSecureKey({String path = ''}) async => key;
}

class _Database extends DBService {
  final entered = Completer<void>();
  final resume = Completer<void>();
  bool delayDouyu = false;
  bool rejectDouyu = false;

  @override
  Future<void> addAccount(Account account) async {
    if (account.siteId == Constant.kDouyu && account.credential.isNotEmpty) {
      if (delayDouyu) {
        entered.complete();
        await resume.future;
      }
      if (rejectDouyu) throw StateError('模拟写入失败');
    }
    await super.addAccount(account);
  }
}

class _Site extends LiveSite {
  int checks = 0;

  @override
  void setSiteAttrs(String data) {}

  @override
  void clearAccount() {}

  @override
  Future<AccountInfo> getAccountInfo({required String credential}) async {
    checks++;
    return AccountInfo(credential: credential, name: '测试账号', uid: '7', isValid: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const bili = LocalStorageService.kBilibiliCookie;
  const douyu = LocalStorageService.kDouyuCookie;
  const did = LocalStorageService.kDouyuDyDid;
  const ltp = LocalStorageService.kDouyuLTP0;
  const douyin = LocalStorageService.kDouyinCookie;
  final originals = Map.of(Sites.allSites);
  late _Database db;
  late _Store store;
  late AppSettingsController settings;
  late Box box;
  late _Site site;

  setUpAll(() => Hive.registerAdapter(AccountAdapter()));
  setUp(() async {
    Get.testMode = true;
    Utils.packageInfo =
        PackageInfo(appName: 'Slive', packageName: 'com.slotsun.slive', version: '1.8.16', buildNumber: '10816');
    final local = Get.put(LocalStorageService());
    box = local.settingsBox = await Hive.openBox('settings', bytes: Uint8List(0));
    await box.put(LocalStorageService.kHiveDbVer, 10814);
    db = _Database();
    Get.put<DBService>(db);
    db.accountBox = await Hive.openBox<Account>('accounts', bytes: Uint8List(0));
    settings = Get.put<AppSettingsController>(_Settings());
    store = _Store();
    Get.put<SecureStoreService>(store);
    site = _Site();
    for (final entry in originals.entries) {
      final s = entry.value;
      Sites.allSites[entry.key] = Site(id: s.id, name: s.name, iconData: s.iconData, logo: s.logo, liveSite: site);
    }
  });
  tearDown(() async {
    if (Get.isRegistered<PlatformService>()) PlatformService.instance.onClose();
    Sites.allSites.addAll(originals);
    Get.reset();
    await Hive.close();
  });

  Future<PlatformService> start() async {
    await Get.put(SafeService()).onInit();
    final platform = Get.put(PlatformService());
    await platform.ready;
    await pumpEventQueue();
    return platform;
  }

  test('升级只移除已淘汰的虎牙播放配置，保留原账号和其他播放偏好', () async {
    final account =
        Account(id: '3', siteId: Constant.kHuya, credential: '{"cookie":"saved"}', createdAt: 1, updatedAt: 2);
    await db.addAccount(account);
    await box.putAll({'HuyaSdkUa': 'old', LocalStorageService.kDouyinHlsFirst: true});
    await MigrationService.migrateDataByVersion();
    expect(box.containsKey('HuyaSdkUa'), isFalse);
    expect(box.get(LocalStorageService.kDouyinHlsFirst), isTrue);
    expect(db.getAccount('3'), same(account));
  });

  test('无旧账号不建空记录，平台服务按需补齐且不抢占远端时间', () async {
    await box.putAll({bili: '  ', douyu: '', did: 'optional', douyin: 1});
    await MigrationService.migrateDataByVersion();
    expect(db.getAllAccounts(), isEmpty);
    final platform = await start();
    expect(platform.accountList, hasLength(4));
    expect(db.getAllAccounts().every((a) => a.updatedAt == 0 && a.credential.isEmpty), isTrue);
    expect(site.checks, 0);
  });

  test('旧库编号被其他平台占用时避让，已登录和已退出账号均不覆盖，重复启动保持不变', () async {
    final old =
        Account(id: '0', siteId: Constant.kDouyin, credential: '{"cookie":"saved"}', createdAt: 1, updatedAt: 2);
    final logout =
        Account(id: '1', siteId: Constant.kDouyu, credential: '', isActive: false, createdAt: 2, updatedAt: 3);
    await db.addAccount(old);
    await db.addAccount(logout);
    await box.putAll({bili: 'offline-bili', douyu: 'offline-douyu', douyin: 'offline-douyin'});
    await MigrationService.migrateDataByVersion();
    final migrated = db.getAccount('2');
    expect(migrated.siteId, Constant.kBiliBili);
    expect(jsonDecode(migrated.credential), {'cookie': 'offline-bili'});
    expect(migrated.isActive, isFalse);
    expect(box.containsKey(bili), isFalse);
    await MigrationService.migrateDataByVersion();
    expect(db.getAllAccounts(), hasLength(3));
    expect(db.getAccount('0'), same(old));
    expect(db.getAccount('1'), same(logout));
    expect(db.getAccount('2'), same(migrated));
  });

  test('斗鱼写入完成前保留全部旧字段，成功后同时移除，启动只核验一次', () async {
    await box.putAll({douyu: 'offline', did: 'id', ltp: 'optional'});
    db.delayDouyu = true;
    final migration = MigrationService.migrateDataByVersion();
    await db.entered.future;
    expect([douyu, did, ltp].every(box.containsKey), isTrue);
    db.delayDouyu = false;
    db.resume.complete();
    await migration;
    expect([douyu, did, ltp].any(box.containsKey), isFalse);
    final account = db.getAllAccounts().single;
    expect(jsonDecode(account.credential), {'cookie': 'offline', 'dy_did': 'id', 'LTP0': 'optional'});
    expect(account.isActive, isFalse);
    final platform = await start();
    expect(site.checks, 1);
    expect(platform.accountList.singleWhere((ac) => ac.siteId == Constant.kDouyu).isActive, isTrue);
  });

  test('单站写入失败不清除旧值，不阻断其他平台，下次启动可补回空占位', () async {
    await box.putAll({douyu: 'offline', did: 'id', ltp: 'optional', douyin: 'other'});
    db.rejectDouyu = true;
    await MigrationService.migrateDataByVersion();
    expect([douyu, did, ltp].every(box.containsKey), isTrue);
    expect(box.containsKey(douyin), isFalse);
    expect(db.getAllAccounts().single.siteId, Constant.kDouyin);
    final platform = await start();
    final blank = platform.accountList.singleWhere((a) => a.siteId == Constant.kDouyu);
    expect(blank.credential, isEmpty);
    expect(blank.updatedAt, 0);
    expect(box.get(LocalStorageService.kHiveDbVer), 10816);
    db.rejectDouyu = false;
    await MigrationService.migrateDataByVersion();
    expect([douyu, did, ltp].any(box.containsKey), isFalse);
    expect(db.getAllAccounts(), hasLength(4));
    expect(jsonDecode(db.getAccount(blank.id).credential)['cookie'], 'offline');
  });

  test('账号已锁定则延后迁移，解锁后以密文保存，平台能正常启动', () async {
    settings.appSafeEnable.value = true;
    await box.put(bili, 'offline');
    await MigrationService.migrateDataByVersion();
    expect(box.containsKey(bili), isTrue);
    expect(db.getAllAccounts(), isEmpty);
    final key = await AesUtils.generateKey();
    settings.appAuthorName = await AesUtils.encrypt('AoZora', key);
    store.key = key;
    settings.appStoreKey.value = true;
    await MigrationService.migrateDataByVersion();
    expect(box.containsKey(bili), isFalse);
    final encrypted = db.getAllAccounts().single.credential;
    expect(jsonDecode(await AesUtils.decrypt(encrypted, key))['cookie'], 'offline');
    final platform = await start();
    expect(site.checks, 1);
    expect(platform.accountList.singleWhere((a) => a.siteId == Constant.kBiliBili).isActive, isTrue);
  });
}
