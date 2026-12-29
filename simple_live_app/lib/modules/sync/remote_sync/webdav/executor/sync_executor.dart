import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/interface/sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/blockwords_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/follow_block_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/follow_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/history_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/settings_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/user_account_cookie_sync_resource.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/common/sync_mode.dart';
import 'package:simple_live_app/requests/webdav_client.dart';
import 'package:synchronized/synchronized.dart';

class SyncExecutor {
  static final SyncExecutor instance = SyncExecutor._();

  late DAVClient _davClient;
  final _lock = Lock();

  SyncExecutor._();

  List<SyncResource> _resources = [];

  void buildExecutorAttr(
    DAVClient davClient, {
    bool isSyncFollows = true,
    bool isSyncHistories = true,
    bool isSyncBlockWord = true,
    bool isSyncAccount = true,
    bool isSyncSetting = true,
  }) {
    _davClient = davClient;
    _resources = [
      if (isSyncFollows) FollowSyncResource(),
      if (isSyncHistories) HistorySyncResource(),
      if (isSyncBlockWord) BlockwordsSyncResource(),
      if (isSyncAccount) UserAccountCookieSyncResource(),
      if (isSyncSetting) SettingsSyncResource(),
      FollowBlockSyncResource(),
    ]; // 整体替换 防止单例无限add, fuck ai
  }

  Future<void> sync(SyncMode mode) {
    final client = _davClient;
    final resources = _resources;
    return _lock.synchronized(() => _sync(client, resources, mode));
  }

  Future<void> _sync(DAVClient client, List<SyncResource> resources, SyncMode mode) async {
    final bidirectional = mode == SyncMode.bidirectional;
    final remoteArchive = mode == SyncMode.uploadAll ? null : await _fetch(client, allowMissing: bidirectional);
    // Bidirectional sync replaces selected entries only. Keep the rest of the remote backup.
    final uploadArchive = bidirectional && remoteArchive != null ? remoteArchive : Archive();
    final commits = <Future<void> Function()>[];

    for (final resource in resources) {
      final remote = remoteArchive == null ? null : resource.loadRemote(remoteArchive);
      if (mode == SyncMode.recoveryAll) {
        if (remote != null) await resource.saveLocal(remote);
        continue;
      }

      final local = await resource.loadLocal();
      final outgoing = remote == null ? local : resource.merge(local, remote);
      resource.saveRemote(uploadArchive, outgoing);
      if (resource is WatchSyncResource) {
        commits.add(resource.prepareCommit(local, outgoing, bidirectional: bidirectional));
      } else if (bidirectional) {
        commits.add(() => resource.saveLocal(outgoing));
      }
    }

    if (mode == SyncMode.recoveryAll) return;
    final bytes = Uint8List.fromList(ZipEncoder().encode(uploadArchive));
    if (!await client.backup(bytes)) throw StateError('WebDAV 上传失败');
    for (final commit in commits) {
      await commit();
    }
  }

  // 只有明确缺少远端备份时才允许首次双向同步。网络错误不能被当成空备份。
  Future<Archive?> _fetch(DAVClient client, {required bool allowMissing}) async {
    final List<int> data;
    try {
      data = await client.recovery();
    } on DioException catch (error) {
      if (allowMissing && error.response?.statusCode == 404) return null;
      rethrow;
    }
    return Isolate.run(() => ZipDecoder().decodeBytes(data));
  }
}
