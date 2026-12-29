import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils/encrypt/aes_util.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_app/services/safe_service.dart';
import 'package:simple_live_app/services/secure_store_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

class _Storage extends LocalStorageService {
  @override
  T getValue<T>(dynamic key, T defaultValue) => defaultValue;

  @override
  Future<void> setValue<T>(dynamic key, T value) async {}
}

class _SecureStore extends SecureStoreService {
  String? value;
  int reads = 0;

  @override
  Future<void> removeAppSecretKey() async => value = null;

  @override
  Future<String?> getAppSecureKey({String path = ''}) async {
    reads++;
    return value;
  }
}

class _Database extends DBService {
  bool rejectWrites = false;
  Completer<void>? writing;
  Completer<void>? resume;

  @override
  Future<void> addAccount(Account account) async {
    if (rejectWrites) throw StateError('无法写入');
    await super.addAccount(account);
    if (writing != null && !writing!.isCompleted) {
      writing!.complete();
      await resume!.future;
    }
  }
}

class _Site extends LiveSite {
  int checks = 0;
  int cancellations = 0;
  String active = '';
  Future<AccountInfo> Function(String)? response;

  @override
  Future<AccountInfo> getAccountInfo({required String credential}) async {
    checks++;
    return await response?.call(credential) ?? _valid(credential);
  }

  @override
  void setSiteAttrs(String data) {
    if (jsonDecode(data)['cookie'] != null) active = data;
  }

  @override
  void clearAccount() => active = '';

  @override
  void cancelQRCode() => cancellations++;
}

const _sites = [Constant.kBiliBili, Constant.kDouyu, Constant.kDouyin, Constant.kHuya];
const _sample = '{"cookie":"sample-data"}';
const _replacement = '{"cookie":"replacement-data"}';
AccountInfo _valid(String credential) =>
    AccountInfo(isValid: true, credential: credential, name: '示例', uid: '1', avatar: '图像');
Account _saved({String id = '0', String siteId = Constant.kBiliBili, String credential = _sample}) => Account(
      id: id,
      siteId: siteId,
      createdAt: 42,
      updatedAt: 55,
      credential: credential,
      userName: '示例',
      uid: '1',
      avatar: '图像',
      isActive: true,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppSettingsController settings;
  late _Database db;
  late _SecureStore keys;
  late Map<String, _Site> sites;
  late PlatformService platform;
  final originals = Map.of(Sites.allSites);

  setUpAll(() => Hive.registerAdapter(AccountAdapter()));
  setUp(() async {
    Get.testMode = true;
    sites = {for (final id in _sites) id: _Site()};
    for (final id in _sites) {
      final original = originals[id]!;
      Sites.allSites[id] =
          Site(id: id, name: original.name, iconData: original.iconData, logo: original.logo, liveSite: sites[id]!);
    }
    Get.put<LocalStorageService>(_Storage());
    settings = Get.put<AppSettingsController>(_Settings());
    keys = _SecureStore();
    Get.put<SecureStoreService>(keys);
    db = _Database();
    Get.put<DBService>(db);
    db.accountBox = await Hive.openBox<Account>('accounts', bytes: Uint8List(0));
  });
  tearDown(() async {
    if (Get.isRegistered<PlatformService>()) platform.onClose();
    Sites.allSites.addAll(originals);
    Get.reset();
    await Hive.close();
  });

  Future<void> start() async {
    await Get.put(SafeService()).onInit();
    platform = Get.put(PlatformService());
    await platform.ready;
    await pumpEventQueue();
  }

  Account current([String siteId = Constant.kBiliBili]) =>
      platform.accountList.singleWhere((ac) => ac.siteId == siteId);
  _Site bili() => sites[Constant.kBiliBili]!;

  test('账号上锁后保存 WebDAV 登录信息不重置已有直播账号', () async {
    final saved = _saved();
    await db.addAccount(saved);
    settings.appSafeEnable.value = true;
    settings.appStoreKey.value = false;
    await expectLater(SafeService().encodeWPassword('example'), throwsStateError);
    expect(db.getAccount(saved.id), same(saved));
    expect(settings.appSafeEnable.value, isTrue);
    expect(keys.reads, 0);
  });

  test('单次恢复只补缺失平台，保留旧 ID 和未知记录，不校验空值或无效格式', () async {
    final other = _saved(siteId: 'legacy');
    await db.addAccount(other);
    await db.addAccount(_saved(id: '3', credential: '{"cookie":"  "}'));
    await db.addAccount(_saved(id: '7', siteId: Constant.kDouyu, credential: '{}'));
    await db.addAccount(_saved(id: '8', siteId: Constant.kDouyin, credential: 'invalid'));
    await start();
    await platform.ready;
    expect(keys.reads, 1);
    expect(platform.accountList.map((ac) => ac.siteId), _sites);
    expect(platform.accountList.every((ac) => !ac.isActive), isTrue);
    expect(sites.values.every((site) => site.checks == 0), isTrue);
    expect(db.getAllAccounts(), hasLength(5));
    expect(db.getAccount(other.id), same(other));
    expect(current().id, '3');
    expect(current(Constant.kHuya).updatedAt, 0);
    expect(other.toString(), isNot(contains('sample-data')));
  });

  test('旧库非空待验证记录启动仅请求一次，凭据不变时保存资料及激活状态', () async {
    final original = _saved().copyWith(userName: '旧称', isActive: false);
    await db.addAccount(original);
    await start();
    await platform.ready;
    expect(bili().checks, 1);
    expect(current().isActive, isTrue);
    expect(db.getAccount('0').userName, '示例');
    expect(db.getAccount('0').createdAt, original.createdAt);
    expect(bili().active, _sample);
    final first = db.getAccount('0');
    expect(await platform.verifyAccount(current()), isTrue);
    expect(db.getAccount('0'), same(first));
    bili().response = (value) async => _valid(value).copyWith(name: '新称', uid: '2', avatar: '新头像');
    expect(await platform.verifyAccount(current()), isTrue);
    expect(db.getAccount('0').userName, '新称');
    expect(current().uid, '2');
    expect(current().avatar, '新头像');
  });

  test('离线时恢复已存账号并保留原记录，明确过期才停用，手动重试可重新激活', () async {
    final original = _saved();
    await db.addAccount(original);
    bili().response = (_) async => throw TimeoutException('断网');
    await start();
    expect(current().isActive, isTrue);
    expect(bili().active, _sample);
    await expectLater(platform.verifyAccount(current()), throwsA(isA<TimeoutException>()));
    expect(db.getAccount('0'), same(original));
    bili().response = (_) async => AccountInfo();
    expect(await platform.accountLogin(current().copyWith(credential: _replacement)), isFalse);
    expect(db.getAccount('0'), same(original));
    expect(await platform.verifyAccount(current()), isFalse);
    expect(db.getAccount('0').isActive, isFalse);
    expect(db.getAccount('0').credential, _sample);
    expect(bili().active, isEmpty);
    bili().response = null;
    expect(await platform.verifyAccount(current()), isTrue);
    expect(db.getAccount('0').isActive, isTrue);
  });

  test('旧账号启动校验返回失效时不中断正在进行的扫码，显式退出只取消本站扫码', () async {
    await db.addAccount(_saved().copyWith(isActive: false));
    final response = Completer<AccountInfo>();
    bili().response = (_) => response.future;
    await start();
    expect(bili().checks, 1);
    response.complete(AccountInfo());
    await pumpEventQueue();
    expect(bili().cancellations, 0);
    expect(current().isActive, isFalse);
    await platform.accountLogout(current());
    expect(bili().cancellations, 1);
    expect(sites[Constant.kDouyu]!.cancellations, 0);
  });

  test('退出后晚到的启动校验不能覆盖退出，其他站点保持登录', () async {
    await db.addAccount(_saved());
    await db.addAccount(_saved(id: '1', siteId: Constant.kDouyu));
    final response = Completer<AccountInfo>();
    bili().response = (_) => response.future;
    await start();
    final stale = current();
    await platform.accountLogout(stale);
    response.complete(_valid(_replacement));
    await pumpEventQueue();
    await expectLater(platform.verifyAccount(stale), throwsStateError);
    expect(bili().checks, 1);
    expect(bili().active, isEmpty);
    expect(current().isActive, isFalse);
    final stored = db.getAccount('0');
    expect([stored.credential, stored.uid, stored.userName, stored.avatar], everyElement(isEmpty));
    expect(sites[Constant.kDouyu]!.active, _sample);
  });

  test('写入失败和页面取消都不能激活，写入时取消会回滚', () async {
    await start();
    final account = current().copyWith(credential: _sample);
    db.rejectWrites = true;
    expect(await platform.accountLogin(account), isFalse);
    expect(bili().active, isEmpty);
    expect(current().isActive, isFalse);
    db.rejectWrites = false;
    db.writing = Completer<void>();
    db.resume = Completer<void>();
    var visible = true;
    final result = platform.accountLogin(account, canCommit: () => visible);
    await db.writing!.future;
    expect(bili().active, isEmpty);
    expect(current().isActive, isFalse);
    visible = false;
    db.resume!.complete();
    expect(await result, isFalse);
    expect(bili().active, isEmpty);
    expect(db.getAccount('0').credential, isEmpty);
    expect(current().isActive, isFalse);
    expect(await platform.accountLogin(account, canCommit: () => false), isFalse);
    expect(bili().checks, 2);
  });

  test('账号锁定时不验证、不重置、不写明文；解锁后恢复副本，重新上锁立即停用', () async {
    final key = await AesUtils.generateKey();
    settings.appSafeEnable.value = true;
    settings.appAuthorName = await AesUtils.encrypt('AoZora', key);
    final stored = _saved(credential: await AesUtils.encrypt(_sample, key));
    final encrypted = stored.credential;
    await db.addAccount(stored);
    await start();
    expect(SafeService.instance.accountsLocked, isTrue);
    expect(db.getAllAccounts(), hasLength(1));
    expect(await platform.accountLogin(current().copyWith(credential: _sample)), isFalse);
    await expectLater(SafeService.instance.encodeAccount(_saved()), throwsStateError);
    await expectLater(platform.accountLogout(current()), throwsStateError);
    expect(bili().checks, 0);
    expect(current().credential, isEmpty);
    expect(current().userName, isEmpty);
    expect(db.getAccount('0').credential, encrypted);
    keys.value = key;
    await SafeService.instance.checkKeyValid();
    await pumpEventQueue();
    expect(current().credential, _sample);
    expect(bili().checks, 1);
    expect(db.getAccount('0').credential, encrypted);
    expect(await platform.accountLogin(current().copyWith(credential: _replacement)), isTrue);
    final saved = db.getAccount('0').credential;
    expect(saved, isNot(_replacement));
    expect(await AesUtils.decrypt(saved, key), _replacement);
    settings.appStoreKey.value = false;
    await pumpEventQueue();
    expect(bili().cancellations, 1);
    expect(bili().active, isEmpty);
    expect(current().isActive, isFalse);
    expect(current().credential, isEmpty);
    expect(db.getAccount('0').credential, saved);
  });

  test('恢复通知按库重读，设备同步按本地平台匹配，不覆盖其他 ID', () async {
    await start();
    EventBus.instance.emit(Constant.kUpdateAccount, _saved(id: current(Constant.kHuya).id));
    await pumpEventQueue();
    expect(bili().checks, 1);
    expect(db.getAccount(current().id).isActive, isTrue);
    expect(current(Constant.kHuya).isActive, isFalse);
    await db.accountBox.clear();
    EventBus.instance.emit(Constant.kUpdateAccount, 0);
    await pumpEventQueue();
    expect(bili().active, isEmpty);
    expect(current().isActive, isFalse);
    expect(db.getAllAccounts(), hasLength(4));
  });

  test('较早的登录响应不能替换较新的登录，退出抢占写入期间的旧登录', () async {
    await start();
    final initially = current();
    final pending = Completer<AccountInfo>();
    bili().response = (_) => pending.future;
    final older = platform.accountLogin(initially.copyWith(credential: _sample));
    bili().response = null;
    expect(await platform.accountLogin(initially.copyWith(credential: _replacement)), isTrue);
    pending.complete(_valid(_sample));
    expect(await older, isFalse);
    expect(bili().active, _replacement);
    expect(db.getAccount('0').credential, _replacement);

    db.writing = Completer<void>();
    db.resume = Completer<void>();
    final writing = platform.accountLogin(current().copyWith(credential: _sample));
    await db.writing!.future;
    final logout = platform.accountLogout(current());
    db.resume!.complete();
    expect(await writing, isFalse);
    await logout;
    expect(current().credential, isEmpty);
    expect(db.getAccount('0').credential, isEmpty);
    expect(bili().active, isEmpty);
  });

  testWidgets('重置敏感数据同步清除站点与界面状态，随后到达的旧请求不会恢复账号', (tester) async {
    await tester.pumpWidget(MaterialApp(builder: FlutterSmartDialog.init(), home: const Scaffold()));
    await db.addAccount(_saved());
    final pending = Completer<AccountInfo>();
    bili().response = (_) => pending.future;
    await Get.put(SafeService()).onInit();
    platform = Get.put(PlatformService());
    await platform.ready;
    expect(bili().active, _sample);
    await SafeService.instance.reset();
    await tester.pump();
    expect(bili().cancellations, 1);
    pending.complete(_valid(_replacement));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(current().credential, isEmpty);
    expect(db.getAccount('0').credential, isEmpty);
    expect(bili().active, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
