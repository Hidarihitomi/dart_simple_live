import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_core/simple_live_core.dart';

class LiveRoomCard extends StatelessWidget {
  final Site site;
  final LiveRoomItem item;
  final String? tag;
  final String? status;
  final VoidCallback? onLongPress;
  final VoidCallback? onFollowRemove;

  const LiveRoomCard(this.site, this.item, {super.key, this.tag, this.status, this.onLongPress, this.onFollowRemove});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return CouiSurface(
      radius: 16,
      child: InkWell(
        onTap: () => AppNavigator.toLiveRoomDetail(site: site, roomId: item.roomId),
        onLongPress: onLongPress,
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: colors.surfaceContainerHigh, child: NetImage(item.cover)),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 18, 10, 7),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                      child: DefaultTextStyle(
                        style: Theme.of(context).textTheme.labelSmall!.copyWith(color: Colors.white),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (tag?.isNotEmpty == true && tag != '全部') ...[
                              const Icon(Remix.price_tag_3_line, size: 13, color: Colors.white),
                              const SizedBox(width: 3),
                              Expanded(child: Text(tag!)),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              flex: 2,
                              child: DecoratedBox(
                                decoration: const ShapeDecoration(color: Color(0x88000000), shape: StadiumBorder()),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                                    if (status == null) ...[
                                      const Icon(Icons.visibility_outlined, size: 13, color: Colors.white),
                                      const SizedBox(width: 3),
                                    ],
                                    Flexible(child: Text(status ?? Utils.onlineToString(item.online))),
                                  ]),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(10, 8, onFollowRemove == null ? 10 : 2, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title.trim().isEmpty ? item.userName : item.title.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(site.iconData, semanticLabel: site.name, size: 14, color: colors.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                item.userName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (onFollowRemove != null)
                    IconButton(
                      onPressed: onFollowRemove,
                      tooltip: '取消关注',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Remix.dislike_line, size: 19),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
