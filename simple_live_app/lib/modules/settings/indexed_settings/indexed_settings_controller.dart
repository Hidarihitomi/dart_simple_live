import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';

class IndexedSettingsController extends GetxController {
  RxList<String> siteSort = RxList<String>();
  RxList<String> homeSort = RxList<String>();
  @override
  void onInit() {
    siteSort = AppSettingsController.instance.siteSort;
    homeSort = AppSettingsController.instance.homeSort;
    super.onInit();
  }

  List<String> get visibleSites => siteSort.where((key) => key != Constant.kTwitch).toList();

  // onReorderItem already adjusts the target index for the removed item.
  void updateSiteSort(int oldIndex, int newIndex) {
    final visible = visibleSites;
    visible.insert(newIndex, visible.removeAt(oldIndex));
    // Keep hidden platforms in their saved slots even after importing an older order.
    var i = 0;
    AppSettingsController.instance.setSiteSort([
      for (final key in siteSort) key == Constant.kTwitch ? key : visible[i++],
    ]);
  }

  void updateHomeSort(int oldIndex, int newIndex) {
    final order = homeSort.toList();
    order.insert(newIndex, order.removeAt(oldIndex));
    AppSettingsController.instance.setHomeSort(order);
  }
}
