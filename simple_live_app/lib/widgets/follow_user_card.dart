import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

class FollowUserCard extends StatelessWidget {
  final FollowUser item;
  final VoidCallback? onLongPress;
  final VoidCallback? onFollowRemove;

  const FollowUserCard(this.item, {super.key, this.onLongPress, this.onFollowRemove});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final status = LiveStatus.fromCode(item.liveStatus.value);
      return LiveRoomCard(
        Sites.allSites[item.siteId]!,
        LiveRoomItem(
          roomId: item.roomId,
          cover: item.cover.value.isEmpty ? item.face : item.cover.value,
          title: item.title.value,
          userName: item.remark?.isNotEmpty == true ? item.remark! : item.userName,
          online: item.online.value,
        ),
        tag: item.tag,
        status: status == LiveStatus.living ? null : status.label,
        onFollowRemove: onFollowRemove,
        onLongPress: onLongPress,
      );
    });
  }
}
