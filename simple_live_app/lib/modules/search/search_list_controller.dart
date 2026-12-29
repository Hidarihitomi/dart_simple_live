import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/controller/live_list_controller.dart';
import 'package:simple_live_app/app/sites.dart';

class SearchListController extends LiveListController {
  String keyword = "";

  /// 搜索模式，0=直播间，1=主播
  var searchMode = 0.obs;
  final Site site;
  SearchListController(
    this.site,
  );

  @override
  Future refreshData() async {
    if (keyword.isEmpty) {
      return;
    }
    return await super.refreshData();
  }

  @override
  Future<PageData> getData(int page, int pageSize) async {
    if (keyword.isEmpty) {
      return const PageData([]);
    }
    if (searchMode.value == 1) {
      // 搜索主播
      var result = await site.liveSite.searchAnchors(keyword, page: page);
      return PageData(result.items, hasMore: result.hasMore);
    }
    var result = await site.liveSite.searchRooms(keyword, page: page);

    return PageData(result.items, hasMore: result.hasMore);
  }

  void clear() {
    keyword = '';
    resetPages();
  }
}
