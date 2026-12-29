import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// Each controller belongs to one site. Rankings can overlap across pages.
abstract class LiveListController<T> extends BasePageController<T> {
  final _roomIds = <String>{};

  @override
  void resetPages() {
    _roomIds.clear();
    super.resetPages();
  }

  @override
  List<T> filterPage(List<T> items) {
    return items.where((item) {
      final id = switch (item) {
        LiveRoomItem(:final roomId) || LiveAnchorItem(:final roomId) => roomId.trim(),
        _ => '',
      };
      // Offline anchors can have no room ID. Never merge them all as one user.
      return id.isEmpty || id == '0' || id == 'null' || _roomIds.add(id);
    }).toList();
  }
}
