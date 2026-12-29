import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class _Search extends SearchListController {
  _Search() : super(Sites.allSites.values.first);
  final requests = <Completer<List>>[];
  final pages = <int>[];
  @override
  Future<PageData> getData(int page, int pageSize) async {
    final request = Completer<List>();
    requests.add(request);
    pages.add(page);
    return PageData(await request.future, hasMore: true);
  }
}

class _Storage extends LocalStorageService {
  @override
  T getValue<T>(dynamic key, T defaultValue) => switch (key) {
        LocalStorageService.kHomeSort => 'user,user,old,follow' as T,
        LocalStorageService.kSiteSort => 'huya,, douyu ,twitch,douyu,unknown' as T,
        _ => defaultValue,
      };
}

void main() {
  test('连续搜索时保留后一次搜索结果，旧响应不能改写页码', () async {
    final search = _Search()..keyword = '旧';
    final first = search.refreshData();
    search.clear();
    search.keyword = '新';
    final second = search.refreshData();
    expect(search.pages, [1, 1]);
    search.requests.last.complete(['新结果']);
    await second;
    search.requests.first.complete(['旧结果']);
    await first;
    expect(search.list, ['新结果']);
    expect(search.currentPage, 2);
    expect(search.canLoadMore.value, isTrue);
  });

  test('其他平台重置后丢弃旧搜索错误，切回时可重新加载', () async {
    final search = _Search()..keyword = '上次';
    final old = search.refreshData();
    search.clear();
    search.requests.first.completeError(Exception('上次搜索超时'));
    await old;
    expect(search.pageError.value, isFalse);
    expect(search.list, isEmpty);
    expect(search.pageLoadding.value, isFalse);
    expect(search.canLoadMore.value, isFalse);
  });

  test('快速连点加载不会解除正在加载的锁，刷新后旧分页不能覆盖新结果', () async {
    final search = _Search()..keyword = '直播';
    final first = search.refreshData();
    await search.loadData();
    expect(search.pageLoadding.value, isTrue);
    await search.loadData();
    expect(search.pages, [1]);
    search.requests.first.complete(['1']);
    await first;
    final more = search.loadData();
    final reload = search.refreshData();
    expect(search.pages, [1, 2, 1]);
    search.requests[1].complete(['2']);
    await more;
    expect(search.pageLoadding.value, isTrue);
    expect(search.list, isEmpty);
    search.requests[2].complete(['刷新']);
    await reload;
    expect(search.list, ['刷新']);
    expect(search.currentPage, 2);
  });

  test('恢复旧的排序配置时保留有效顺序，剔除无效和重复项，补齐缺项', () {
    Get.put<LocalStorageService>(_Storage());
    addTearDown(() => Get.reset());
    final settings = AppSettingsController()
      ..initHomeSort()
      ..initSiteSort();
    expect(settings.homeSort, ['user', 'follow', 'recommend', 'category']);
    expect(settings.siteSort.take(3), [Constant.kHuya, Constant.kDouyu, Constant.kTwitch]);
    expect(settings.siteSort, unorderedEquals(Sites.allSites.keys));
  });
}
