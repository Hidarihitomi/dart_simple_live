import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/services/follow_service.dart';
import 'package:simple_live_app/widgets/desktop_refresh_button.dart';
import 'package:simple_live_app/modules/live_room/player/player_follow_tile.dart';

class PlayerFollowList extends StatelessWidget {
  const PlayerFollowList({super.key, required this.isPlaying, required this.onSelected});

  final bool Function(FollowUser item) isPlaying;
  final void Function(Site site, String roomId) onSelected;

  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isLinux || Platform.isWindows || Platform.isMacOS;
    final service = FollowService.instance;
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: service.loadData,
          child: Obx(() {
            final rooms = service.liveList.where((item) => Sites.allSites.containsKey(item.siteId)).toList();
            if (rooms.isEmpty) {
              final updating = service.updating.value;
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, 24, 16, desktop ? 64 : 16),
                children: [
                  Icon(updating ? Icons.sync_rounded : Icons.live_tv_rounded, size: 32),
                  const SizedBox(height: 12),
                  Text(updating ? '正在更新直播状态' : '暂无关注的主播开播',
                      textAlign: TextAlign.center, semanticsLabel: updating ? '正在更新直播状态' : '暂无关注的主播开播，可下拉刷新'),
                  if (!updating && !desktop) TextButton(onPressed: service.loadData, child: const Text('刷新')),
                ],
              );
            }
            return ListView.builder(
              padding: EdgeInsets.fromLTRB(8, 4, 8, desktop ? 64 : 8),
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: rooms.length,
              itemBuilder: (_, i) {
                final item = rooms[i];
                return Obx(() => PlayerFollowTile(
                      item: item,
                      playing: isPlaying(item),
                      onTap: () {
                        final site = Sites.allSites[item.siteId];
                        if (site != null) onSelected(site, item.roomId);
                      },
                    ));
              },
            );
          }),
        ),
        if (desktop)
          Positioned(
            right: 12,
            bottom: 12,
            child: Obx(() => DesktopRefreshButton(
                  refreshing: service.updating.value,
                  onPressed: service.loadData,
                )),
          ),
      ],
    );
  }
}
