import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/event_bus.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/interface/sync_resource.dart';
import 'package:simple_live_app/services/db_service.dart';

class UserAccountCookieSyncResource implements SyncResource<List<Account>> {
  @override
  String get fileName => "slive_account.json";

  @override
  Future<List<Account>> loadLocal() async {
    return DBService.instance.getAllAccounts();
  }

  @override
  List<Account>? loadRemote(Archive archive) {
    final file = archive.findFile(fileName);
    if (file == null) return null;
    final jsonData = jsonDecode(utf8.decode(file.content))['data'];
    List<Account>? res = (jsonData as List).map((e) => Account.fromJson(e)).toList();
    return res;
  }

  @override
  Future<void> saveLocal(List<Account> data) async {
    final box = DBService.instance.accountBox;
    // 全量恢复只采用备份里的站点，但站点的存储键仍由本机分配。
    final accounts = _withLocalIds(box.values, _latestBySite(data));
    final updates = {for (final account in accounts) account.id: account};
    final removed = box.keys.where((key) => !updates.containsKey(key)).toList();
    // 先批量写入，再移除不在恢复清单中的旧键，写入失败时原账号仍在。
    await box.putAll(updates);
    if (removed.isNotEmpty) await box.deleteAll(removed);
    EventBus.instance.emit(Constant.kUpdateAccount, 0);
  }

  @override
  void saveRemote(Archive archive, List<Account> data) {
    final bytes = utf8.encode(jsonEncode({
      'data': data.map((e) => e.toJson()).toList(),
    }));
    archive.addFile(
      ArchiveFile(fileName, bytes.length, bytes),
    );
  }

  @override
  List<Account> merge(List<Account> local, List<Account> remote) {
    // 同时间戳时优先本机，远端独有的站点也参与合并。
    return _withLocalIds(local, _latestBySite(local.followedBy(remote)));
  }

  Iterable<Account> _latestBySite(Iterable<Account> accounts) {
    final latest = <String, Account>{};
    for (final account in accounts) {
      final current = latest[account.siteId];
      if (current == null || account.updatedAt > current.updatedAt) latest[account.siteId] = account;
    }
    return latest.values;
  }

  List<Account> _withLocalIds(Iterable<Account> local, Iterable<Account> selected) {
    final ids = {for (final account in local) account.siteId: account.id};
    final used = ids.values.toSet();
    var next = 0;
    return selected.map((account) {
      final localId = ids[account.siteId];
      if (localId != null) return account.copyWith(id: localId);
      if (used.add(account.id)) return account;
      // 不同设备可能把同一个编号分给了不同平台。
      while (!used.add(next.toString())) {
        next++;
      }
      return account.copyWith(id: next.toString());
    }).toList();
  }
}
