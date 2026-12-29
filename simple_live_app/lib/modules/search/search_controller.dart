import 'package:material_ui/material_ui.dart';

import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/search/search_list_controller.dart';

class AppSearchController extends GetxController with GetSingleTickerProviderStateMixin {
  late TabController tabController;
  int _lastIndex = 0;

  var searchMode = 0.obs;

  AppSearchController() {
    tabController = TabController(length: Sites.supportSites.length, vsync: this);
    // The animation passes through intermediate tabs even when the user skips them.
    tabController.addListener(() {
      final index = tabController.index;
      if (_lastIndex == index) return;
      _lastIndex = index;
      final controller = Get.find<SearchListController>(tag: Sites.supportSites[index].id);

      if (!controller.loadding &&
          controller.list.isEmpty &&
          !controller.pageEmpty.value &&
          controller.keyword.isNotEmpty) {
        controller.refreshData();
      }
    });
  }

  final searchController = TextEditingController();

  @override
  void onInit() {
    for (final site in Sites.supportSites) {
      Get.put(SearchListController(site), tag: site.id);
    }
    super.onInit();
  }

  void doSearch() {
    final keyword = searchController.text.trim();
    final sites = Sites.supportSites;
    for (final site in sites) {
      final controller = Get.find<SearchListController>(tag: site.id);
      controller.searchMode.value = searchMode.value;
      if (keyword.isEmpty || site.id != sites[tabController.index].id) {
        controller.clear();
        controller.keyword = keyword;
      } else {
        controller.keyword = keyword;
        controller.refreshData();
      }
    }
  }

  void clearSearch() {
    searchController.clear();
    doSearch();
  }

  @override
  void onClose() {
    tabController.dispose();
    searchController.dispose();
    super.onClose();
  }
}
