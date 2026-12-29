import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/modules/home/home_controller.dart';
import 'package:simple_live_app/modules/home/home_list_view.dart';
import 'package:simple_live_app/modules/home/site_tabs.dart';

class HomePage extends GetView<HomeController> {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return SitePage(
      controller: controller.tabController,
      title: '热门直播',
      pageBuilder: HomeListView.new,
      onSearch: controller.toSearch,
    );
  }
}
