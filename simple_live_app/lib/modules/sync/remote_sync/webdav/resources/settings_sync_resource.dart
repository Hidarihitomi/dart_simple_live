import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/interface/sync_resource.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class SettingsSyncResource implements SyncResource<Map<String, dynamic>> {
  // 迁移未完成时旧账号可能仍在设置中。账号由独立资源同步，WebDAV 密码仅供本机使用。
  static const _localOnly = {
    LocalStorageService.kWebDAVPassword,
    LocalStorageService.kBilibiliCookie,
    LocalStorageService.kDouyuCookie,
    LocalStorageService.kDouyuDyDid,
    LocalStorageService.kDouyuLTP0,
    LocalStorageService.kDouyinCookie,
    LocalStorageService.retiredHuyaSetting,
  };

  // 双向同步会保留其他系统的旧备份，对每个平台的副本过滤，避免改动原始设置。
  Map<String, dynamic> _filtered(Map<String, dynamic> data) => {
        for (final entry in data.entries)
          if (!_localOnly.contains(entry.key))
            entry.key: entry.value is Map
                ? (Map.of(entry.value as Map)..removeWhere((key, _) => _localOnly.contains(key)))
                : entry.value,
      };

  @override
  String get fileName => "SimpleLive_Settings.json";

  @override
  Future<Map<String, dynamic>> loadLocal() async {
    var settingList = LocalStorageService.instance.settingsBox.toMap();
    settingList.remove(LocalStorageService.kHiveDbVer);
    return _filtered({
      LocalStorageService.kHiveDbVer: AppSettingsController.instance.dbVer,
      Platform.operatingSystem: settingList,
    });
  }

  @override
  Map<String, dynamic>? loadRemote(Archive archive) {
    final file = archive.findFile(fileName);
    if (file == null) return null;
    final jsonData = jsonDecode(utf8.decode(file.content));
    // {khiveDbVer:xx, platform_xx: settingMap}
    final data = jsonData['data'] as Map<String, dynamic>?;
    return data == null ? null : _filtered(data);
  }

  @override
  Future<void> saveLocal(Map<String, dynamic> data) async {
    try {
      var platform = Platform.operatingSystem;
      if (data.containsKey(platform)) {
        for (final entry in (data[platform] as Map).entries) {
          if (_localOnly.contains(entry.key)) continue;
          await LocalStorageService.instance.setValue(entry.key, entry.value);
        }
      } else {
        Log.i("缺少$platform对应平台用户设置备份");
      }
      // 低于v1.8.5需要升级数据
      await LocalStorageService.instance.setValue(
        LocalStorageService.kHiveDbVer,
        (data as Map).containsKey(LocalStorageService.kHiveDbVer) ? data[LocalStorageService.kHiveDbVer] : "10805",
      );
      // 同步后直接更新数值
      await AppSettingsController.instance.onInit();
    } catch (e) {
      Log.e("同步用户设置失败：$e", StackTrace.current);
    }
  }

  @override
  void saveRemote(Archive archive, Map<String, dynamic> data) {
    final bytes = utf8.encode(jsonEncode({'data': _filtered(data)}));
    archive.addFile(
      ArchiveFile(fileName, bytes.length, bytes),
    );
  }

  @override
  Map<String, dynamic> merge(Map<String, dynamic> local, Map<String, dynamic> remote) {
    return {...local, ...remote};
  }
}
