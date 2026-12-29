import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/modules/sync/remote_sync/webdav/resources/user_account_cookie_sync_resource.dart';
import 'package:simple_live_app/services/db_service.dart';

Account _sample(String site, String id, int time, {String value = 'sample'}) => Account(
      id: id,
      siteId: site,
      createdAt: 1,
      updatedAt: time,
      credential: value,
      isActive: value.isNotEmpty,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const bili = Constant.kBiliBili;
  const huya = Constant.kHuya;
  const douyu = Constant.kDouyu;
  final resource = UserAccountCookieSyncResource();
  late DBService db;
  setUpAll(() => Hive.registerAdapter(AccountAdapter()));
  setUp(() async {
    db = Get.put(DBService());
    db.accountBox = await Hive.openBox<Account>('merge-account-test', bytes: Uint8List(0));
  });
  tearDown(() async {
    Get.reset();
    await db.accountBox.close();
  });

  test('虎牙较新的记录与本机 B 站编号冲突时，双向同步及回写均保留两个站点', () async {
    await db.addAccount(_sample(bili, '0', 10));
    await db.addAccount(_sample(huya, '3', 10));
    final remote = _sample(huya, '0', 20, value: 'new');
    final merged = resource.merge(await resource.loadLocal(), [remote]);
    final archive = Archive();
    resource.saveRemote(archive, merged);
    final backup = resource.loadRemote(archive)!;
    expect({for (final a in backup) a.siteId: a.id}, {bili: '0', huya: '3'});
    expect(remote.id, '0');
    await resource.saveLocal(backup);
    expect(db.getAccount('0').siteId, bili);
    expect(db.getAccount('3').credential, 'new');
    expect(db.getAccount('3').updatedAt, 20);
  });

  test('旧库缺少的平台和未知平台可加入，远端重复编号不能覆盖其他平台', () async {
    final local = [_sample(bili, '0', 10), _sample(douyu, '1', 10)];
    final remote = [_sample(huya, '0', 2), _sample('other', '0', 3)];
    final merged = resource.merge(local, remote);
    expect(merged.map((a) => a.id).toSet(), hasLength(4));
    await resource.saveLocal(merged);
    expect(db.getAllAccounts().map((a) => a.siteId), unorderedEquals([bili, douyu, huya, 'other']));
    final again = resource.merge(merged, remote);
    expect(again.map((a) => a.toJson()), merged.map((a) => a.toJson()));
  });

  test('同站点严格按时间戳更新，同时间保留本机，较新的退出状态生效', () {
    final local = [_sample(bili, '0', 10), _sample(huya, '3', 10)];
    final remote = [
      _sample(bili, '3', 10, value: 'equal'),
      _sample(huya, '0', 20, value: ''),
      _sample(huya, '3', 15, value: 'older'),
    ];
    final merged = resource.merge(local, remote);
    expect(merged, hasLength(2));
    expect(merged.singleWhere((a) => a.siteId == bili).credential, 'sample');
    final logout = merged.singleWhere((a) => a.siteId == huya);
    expect(logout.id, '3');
    expect(logout.isActive, isFalse);
    expect(logout.credential, isEmpty);
    expect(logout.updatedAt, 20);
  });

  test('全量恢复采用备份内容且沿用本机同站编号，保留编号冲突的新平台', () async {
    await db.addAccount(_sample(bili, '0', 100));
    await db.addAccount(_sample(huya, '3', 100));
    await resource.saveLocal([_sample(douyu, '3', 1), _sample(huya, '0', 2)]);
    expect(db.getAllAccounts().map((a) => a.siteId), unorderedEquals([douyu, huya]));
    expect(db.getAccount('3').siteId, huya);
    expect(db.getAccount('3').updatedAt, 2);
    await resource.saveLocal([]);
    expect(db.getAllAccounts(), isEmpty);
  });
}
