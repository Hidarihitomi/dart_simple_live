import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/encrypt/aes_util.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/db/follow_user_tag.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/services/secure_store_service.dart';

class MigrationService {
  /// 将Hive数据迁移到Application Support
  static Future migrateData() async {
    if (Platform.isAndroid || Platform.isIOS) {
      return;
    }
    var hiveFileList = [
      "followuser",
      //旧版本写错成hostiry了
      "hostiry",
      "followusertag",
      "localstorage",
      "danmushield",
    ];
    try {
      var newDir = await getApplicationSupportDirectory();
      var hiveFile = File(p.join(newDir.path, "followuser.hive"));
      if (await hiveFile.exists()) {
        return;
      }

      var oldDir = await getApplicationDocumentsDirectory();
      for (var element in hiveFileList) {
        var oldFile = File(p.join(oldDir.path, "$element.hive"));
        if (await oldFile.exists()) {
          var fileName = "$element.hive";
          if (element == "hostiry") {
            fileName = "history.hive";
          }
          await oldFile.copy(p.join(newDir.path, fileName));
          await oldFile.delete();
        }
        var lockFile = File(p.join(oldDir.path, "$element.lock"));
        if (await lockFile.exists()) {
          await lockFile.delete();
        }
      }
    } catch (e) {
      Log.logPrint(e);
    }
  }

  /// 数据迁移根据版本：from 1.7.8
  static Future<void> migrateDataByVersion() async {
    int curAppVer = Utils.parseVersion(Utils.packageInfo.version);
    int curDBVer = LocalStorageService.instance.getValue(LocalStorageService.kHiveDbVer, 10708);
    Log.i("curDBVer: $curDBVer, curAppVer: $curAppVer");
    if (curDBVer <= 10708) {
      LocalStorageService.instance.settingsBox.delete(LocalStorageService.kWebDAVLastUploadTime);
      LocalStorageService.instance.settingsBox.delete(LocalStorageService.kWebDAVLastRecoverTime);
    }
    // follow_user 添加 tag属性
    // 从followUserTag 读取 标签
    if (curDBVer <= 10709) {
      List tagList = DBService.instance.tagBox.values.toList();
      List<FollowUser> followList = DBService.instance.followBox.values.toList();
      for (int i = 0; i < followList.length; i++) {
        for (FollowUserTag tag in tagList) {
          if (tag.userId.contains(followList[i].id)) {
            followList[i].tag = tag.tag;
            DBService.instance.addFollow(followList[i]);
            break;
          }
        }
      }
    }
    // sortkey-romanName
    if (curDBVer <= 10805) {
      await FollowService.instance.followUserAllDataCheck();
    }

    // 旧版记录在 FollowUser 构造时已从字段 6 恢复秒数，写回字段 11。
    if (curDBVer <= 10807) {
      for (final follow in DBService.instance.followBox.values.toList()) {
        await DBService.instance.addFollow(follow);
      }
    }
    // set follow.lastWatchTime as cur timestamp after v10810
    if (curDBVer <= 10809) {
      var followList = DBService.instance.followBox.values.toList();
      var now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      for (FollowUser follow in followList) {
        if (follow.lastWatchTime == 0) {
          follow.lastWatchTime = now;
          DBService.instance.addFollow(follow);
        }
      }
      Log.i("Migration: initialized lastWatchTime for ${followList.length} follows");
    }

    final box = LocalStorageService.instance.settingsBox;
    if (box.containsKey(LocalStorageService.retiredHuyaSetting)) {
      await box.delete(LocalStorageService.retiredHuyaSetting);
    }
    await _migrateAccounts();
    await LocalStorageService.instance.settingsBox.put(LocalStorageService.kHiveDbVer, curAppVer);
  }

  // 1.8.15 前的账号存于设置中。以旧字段是否仍在为准，允许上次未完成的迁移重试。
  static Future<void> _migrateAccounts() async {
    const sources = [
      (Constant.kBiliBili, LocalStorageService.kBilibiliCookie),
      (Constant.kDouyu, LocalStorageService.kDouyuCookie),
      (Constant.kDouyin, LocalStorageService.kDouyinCookie),
    ];
    final box = LocalStorageService.instance.settingsBox;
    // getValue 会记录所读的值，敏感字段只从本地存储直接读取。
    String read(String key) {
      final value = box.get(key);
      return value is String ? value.trim() : '';
    }

    if (!sources.any((source) => read(source.$2).isNotEmpty)) return;
    final db = DBService.instance;
    final accounts = db.getAllAccounts();
    final ids = accounts.map((account) => account.id).toSet();
    final settings = AppSettingsController.instance;
    if (settings.appSafeEnable.value && !settings.appStoreKey.value) return;
    String? key;
    for (final (index, (siteId, cookieKey)) in sources.indexed) {
      final cookie = read(cookieKey);
      if (cookie.isEmpty) continue;
      final existing = accounts.where((account) => account.siteId == siteId);
      // 仅补上 PlatformService 在之前的启动中生成的空占位。显式退出过的账号不能自动恢复。
      if (existing.any((account) => account.updatedAt != 0 || account.isActive || account.credential.isNotEmpty)) {
        continue;
      }
      final isDouyu = siteId == Constant.kDouyu;
      var credential = jsonEncode({
        'cookie': cookie,
        if (isDouyu) 'dy_did': read(LocalStorageService.kDouyuDyDid),
        if (isDouyu) 'LTP0': read(LocalStorageService.kDouyuLTP0),
      });
      try {
        if (settings.appSafeEnable.value) {
          key ??= await SecureStoreService.instance.getAppSecureKey();
          if (key == null || key.isEmpty) return;
          credential = await AesUtils.encrypt(credential, key);
        }
        var id = index;
        while (ids.contains(id.toString()) || db.accountBox.containsKey(id.toString())) {
          id++;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final account = existing.firstOrNull ??
            Account(
              id: id.toString(),
              siteId: siteId,
              createdAt: now,
              updatedAt: 0,
              isActive: false,
              credential: '',
              supportCookieLogin: true,
              supportQRLogin: siteId != Constant.kDouyin,
              supportWebLogin: siteId == Constant.kBiliBili,
            );
        await db.addAccount(account.copyWith(credential: credential, updatedAt: now));
        ids.add(account.id);
        await box.deleteAll([
          cookieKey,
          if (isDouyu) LocalStorageService.kDouyuDyDid,
          if (isDouyu) LocalStorageService.kDouyuLTP0,
        ]);
      } catch (_) {
        // 单个平台失败不能阻止其他账号启动，也不能在写入完成前删除旧值。
        Log.w('旧版账号迁移未完成，已保留原数据');
      }
    }
  }
}
