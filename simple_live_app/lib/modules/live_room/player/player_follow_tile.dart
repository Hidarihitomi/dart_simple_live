import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/widgets/follow_user_item.dart';
import 'package:simple_live_app/widgets/net_image.dart';

class PlayerFollowTile extends StatelessWidget {
  const PlayerFollowTile({super.key, required this.item, required this.playing, required this.onTap});

  final FollowUser item;
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final site = Sites.allSites[item.siteId]!;
    final tag = item.tag.trim();
    final remark = item.remark?.trim() ?? '';
    final meta = TextStyle(fontSize: 12, color: colors.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Semantics(
        selected: playing,
        button: true,
        child: Material(
          color: playing ? colors.primary.withValues(alpha: .08) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(children: [
                ClipOval(child: NetImage(item.face, width: 34, height: 34)),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  LayoutBuilder(builder: (context, constraints) {
                    final stacked = constraints.maxWidth < MediaQuery.textScalerOf(context).scale(15) * 10;
                    final name = Text(remark.isEmpty ? item.userName : remark,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                        maxLines: stacked ? 2 : 1,
                        overflow: TextOverflow.ellipsis);
                    final status = Obx(() {
                      final state = LiveStatus.fromCode(item.liveStatus.value, playing: playing);
                      return Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.circle, size: 6, color: playing ? colors.primary : state.color),
                        const SizedBox(width: 4),
                        Flexible(
                            child: Text(state.label, style: playing ? meta.copyWith(color: colors.primary) : meta)),
                      ]);
                    });
                    if (stacked) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, status]);
                    return Row(children: [Expanded(child: name), const SizedBox(width: 6), status]);
                  }),
                  const SizedBox(height: 2),
                  Text.rich(
                      TextSpan(children: [
                        WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Image.asset(site.logo, width: 14, height: 14, semanticLabel: site.name)),
                        TextSpan(text: '  ${(item.watchDurationSec / 3600).toStringAsFixed(1)}h'),
                        if (tag.isNotEmpty && tag != '全部') TextSpan(text: ' · $tag'),
                      ]),
                      style: meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                ])),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
