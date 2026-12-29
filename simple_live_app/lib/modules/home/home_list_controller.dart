import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/controller/live_list_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_core/simple_live_core.dart';

class HomeListController extends LiveListController<LiveRoomItem> {
  final Site site;
  HomeListController(this.site);

  @override
  int get duplicatePageRetries => 1;

  @override
  Future<PageData<LiveRoomItem>> getData(int page, int pageSize) async {
    var result = await site.liveSite.getRecommendRooms(page: page);

    return PageData(result.items, hasMore: result.hasMore);
  }
}
