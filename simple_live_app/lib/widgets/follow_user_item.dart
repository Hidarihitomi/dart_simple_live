import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/widgets/net_image.dart';

class FollowUserItem extends StatelessWidget {
  final FollowUser item;
  final Function()? onRemove;
  final Function()? onTap;
  final Function()? onLongPress;
  final bool playing;

  const FollowUserItem({
    required this.item,
    this.onRemove,
    this.onTap,
    this.onLongPress,
    this.playing = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final site = Sites.allSites[item.siteId]!;
    final colors = Theme.of(context).colorScheme;
    final secondary = colors.onSurfaceVariant;
    return ListTile(
      contentPadding: EdgeInsetsDirectional.only(start: 14, end: onRemove == null ? 14 : 4),
      horizontalTitleGap: 12,
      selected: playing,
      selectedColor: colors.primary,
      selectedTileColor: colors.primary.withValues(alpha: .09),
      leading: NetImage(item.face, width: 44, height: 44, borderRadius: 22),
      title: LayoutBuilder(builder: (context, constraints) {
        final stacked = constraints.maxWidth < MediaQuery.textScalerOf(context).scale(12) * 10;
        final name = Text(
          item.remark?.isNotEmpty == true ? item.remark! : item.userName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        );
        final status = Obx(() {
          final state = LiveStatus.fromCode(item.liveStatus.value, playing: playing);
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle, size: 7, color: playing ? colors.primary : state.color),
              AppStyle.hGap4,
              Flexible(
                  child:
                      Text(state.label, style: TextStyle(fontSize: 12, color: playing ? colors.primary : secondary))),
            ],
          );
        });
        if (stacked) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, status]);
        return Row(children: [Expanded(child: name), AppStyle.hGap8, status]);
      }),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text.rich(
          TextSpan(children: [
            WidgetSpan(alignment: PlaceholderAlignment.middle, child: Image.asset(site.logo, width: 15, height: 15)),
            TextSpan(text: '  ${site.name}  ·  ${(item.watchDurationSec / 3600).toStringAsFixed(1)}h'),
            if (item.tag.isNotEmpty) TextSpan(text: '  ·  ${item.tag}'),
          ]),
          style: TextStyle(fontSize: 12, color: secondary),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      trailing: onRemove == null
          ? null
          : IconButton(tooltip: '取消关注', onPressed: onRemove, icon: const Icon(Remix.dislike_line, size: 20)),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

enum LiveStatus {
  reading('读取中', Colors.grey),
  notLiving('未开播', Colors.grey),
  living('直播中', Colors.green),
  watching('观看中', Colors.red);

  const LiveStatus(this.label, this.color);

  final String label;
  final Color color;

  static LiveStatus fromCode(int status, {bool playing = false}) {
    if (playing) {
      return LiveStatus.watching;
    }
    if (status == 0) {
      return LiveStatus.reading;
    } else if (status == 1) {
      return LiveStatus.notLiving;
    } else {
      return LiveStatus.living;
    }
  }
}
