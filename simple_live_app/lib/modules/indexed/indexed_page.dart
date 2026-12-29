import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/widgets/coui/coui_navigation.dart';

import 'indexed_controller.dart';

class IndexedPage extends GetView<IndexedController> {
  const IndexedPage({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final rail = size.width > size.height || size.width >= 840;
    return Obx(() {
      final navigation = CouiNavigation(
        items: controller.items.toList(),
        selectedIndex: controller.index.value,
        onSelected: controller.setIndex,
        vertical: rail,
      );
      return Scaffold(
        // Scaffold reports the measured pill and gesture area in the body's bottom padding.
        // Keep the viewport full height and use that padding only at the end of each list.
        extendBody: true,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Row(
            children: [
              if (rail) navigation,
              Expanded(
                child: IndexedStack(
                  index: controller.index.value,
                  children: controller.pages.toList(),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: rail ? null : navigation,
      );
    });
  }
}
