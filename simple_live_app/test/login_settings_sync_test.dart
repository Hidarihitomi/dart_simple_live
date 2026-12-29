import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/settings_sync_resource.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
}

const _localOnly = [
  LocalStorageService.kBilibiliCookie,
  LocalStorageService.kDouyuCookie,
  LocalStorageService.kDouyuDyDid,
  LocalStorageService.kDouyuLTP0,
  LocalStorageService.kDouyinCookie,
  LocalStorageService.retiredHuyaSetting,
  LocalStorageService.kWebDAVPassword,
];

void main() {
  final resource = SettingsSyncResource();
  final platform = Platform.operatingSystem;
  const version = LocalStorageService.kHiveDbVer;
  const theme = LocalStorageService.kThemeMode;
  final local = {for (final key in _localOnly) key: 'local-$key', theme: 1, version: 13500};
  final remote = {for (final key in _localOnly) key: 'remote-$key', theme: 2};
  late Box box;

  setUp(() async {
    box = await Hive.openBox('test-settings', bytes: Uint8List(0));
    await box.putAll(local);
    Get.put(LocalStorageService()..settingsBox = box);
    Get.put<AppSettingsController>(_Settings()..dbVer = 13500);
  });
  tearDown(() async {
    Get.reset();
    await box.close();
  });

  test('单独备份设置不携带旧账号键，也不删除本地值', () async {
    final outgoing = await resource.loadLocal();
    expect(outgoing, {
      version: 13500,
      platform: {theme: 1}
    });
    final archive = Archive();
    resource.saveRemote(archive, outgoing);
    expect(resource.loadRemote(archive), outgoing);
    expect(box.toMap(), local);
  });

  test('从旧设置恢复只更新普通选项及版本，不覆盖本机账号和 WebDAV 密码', () async {
    await resource.saveLocal({version: 14000, platform: remote});
    expect(box.toMap(), {...local, theme: 2, version: 14000});
    expect(remote.keys, containsAll(_localOnly));
  });

  test('旧设置恢复不能重新创建已迁移的本地账号键', () async {
    await box.deleteAll(_localOnly);
    await resource.saveLocal({version: 14000, platform: remote});
    expect(box.toMap(), {theme: 2, version: 14000});
  });

  test('双向同步过滤其他平台的旧账号键，保留独立账号文件和普通设置', () async {
    final archive = Archive();
    final old = {version: 14000, platform: remote, 'other': remote};
    final bytes = utf8.encode(jsonEncode({'data': old}));
    archive.addFile(ArchiveFile(resource.fileName, bytes.length, bytes));
    final independent = utf8.encode('separate-account-resource');
    archive.addFile(ArchiveFile('slive_account.json', independent.length, independent));
    final clean = {
      version: 14000,
      platform: {theme: 2},
      'other': {theme: 2}
    };
    expect(resource.loadRemote(archive), clean);
    final outgoing = resource.merge(await resource.loadLocal(), old);
    resource.saveRemote(archive, outgoing);
    final saved = jsonDecode(utf8.decode(archive.findFile(resource.fileName)!.content));
    expect(saved['data'], clean);
    expect(archive.findFile('slive_account.json')!.content, independent);
    expect(old[platform], remote);
    expect(box.toMap(), local);
  });
}
