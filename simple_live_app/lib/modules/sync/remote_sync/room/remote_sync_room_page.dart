import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/services/signalr_service.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class RemoteSyncRoomPage extends GetView<RemoteSyncRoomController> {
  const RemoteSyncRoomPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("数据同步")),
      body: SettingsListView(
        children: [
          SettingsHeading('房间号',
              first: true,
              trailing: StreamBuilder<SignalRConnectionState>(
                stream: controller.signalR.stateStream,
                initialData: controller.signalR.state,
                builder: (context, snapshot) {
                  final colors = Theme.of(context).colorScheme;
                  final (label, color) = switch (snapshot.data) {
                    SignalRConnectionState.connected => ('已连接', colors.primary),
                    SignalRConnectionState.disconnected => ('连接已断开', colors.error),
                    _ => ('连接中', colors.onSurfaceVariant),
                  };
                  return Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color));
                },
              )),
          SettingsCard(child: Obx(() {
            final id = controller.currentRoomId.value;
            final ready = id.isNotEmpty && id != '--';
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: LayoutBuilder(builder: (context, constraints) {
                    final number = SelectableText(id, style: Theme.of(context).textTheme.titleLarge);
                    final actions = Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                          tooltip: '复制房间号',
                          icon: const Icon(Icons.copy, size: 20),
                          onPressed: ready ? () => Utils.copyToClipboard(id) : null),
                      IconButton(
                          tooltip: '显示房间二维码',
                          icon: const Icon(Icons.qr_code, size: 20),
                          onPressed: ready ? controller.showQRInfo : null),
                    ]);
                    if (constraints.maxWidth < 104 + MediaQuery.textScalerOf(context).scale(22) * 4) {
                      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [number, actions]);
                    }
                    return Row(children: [Expanded(child: number), actions]);
                  })),
              if (controller.roomId.isEmpty && ready) ...[
                AppStyle.divider,
                SettingsAction(leading: const Icon(Remix.timer_line), title: '房间将在 ${controller.countDown.value} 秒后关闭'),
              ],
            ]);
          })),
          const SettingsHeading("同步数据至其他设备"),
          SettingsCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SettingsAction(
                  leading: const Icon(Remix.heart_line),
                  title: "发送关注列表",
                  onTap: () {
                    controller.syncFollow();
                  },
                ),
                AppStyle.divider,
                SettingsAction(
                  leading: const Icon(Icons.history),
                  title: "发送观看记录",
                  onTap: () {
                    controller.syncHistory();
                  },
                ),
                AppStyle.divider,
                SettingsAction(
                  leading: const Icon(Remix.shield_keyhole_line),
                  title: "发送弹幕屏蔽词",
                  onTap: () {
                    controller.syncBlockedWord();
                  },
                ),
                AppStyle.divider,
                const SettingsAction(
                  leading: Icon(Remix.account_circle_line),
                  title: "哔哩哔哩账号",
                  subtitle: "暂不支持同步，请在目标设备上登录",
                ),
              ],
            ),
          ),
          const SettingsHeading("已连接设备"),
          SettingsCard(
            child: Obx(
              () => ListView.separated(
                padding: EdgeInsets.zero,
                itemCount: controller.roomUsers.length,
                shrinkWrap: true,
                separatorBuilder: (context, index) => AppStyle.divider,
                physics: const NeverScrollableScrollPhysics(),
                itemBuilder: (BuildContext context, int index) {
                  final user = controller.roomUsers[index];
                  final labels = [
                    if (user.isCreator == true) '创建者',
                    if (controller.signalR.hubConnection?.connectionId == user.connectionId) '本机',
                    '${user.app} v${user.version}',
                  ];
                  return SettingsAction(
                    leading: buildIcon(user.platform),
                    title: user.shortId,
                    subtitle: labels.join(' · '),
                  );
                },
              ),
            ),
          )
        ],
      ),
    );
  }

  Widget buildIcon(String platform) {
    if (platform == "android") {
      return const Icon(Remix.android_line);
    } else if (platform == "ios") {
      return const Icon(Remix.apple_line);
    } else if (platform == "tv") {
      return const Icon(Remix.tv_2_line);
    } else if (platform == "windows") {
      return const Icon(Remix.microsoft_fill);
    } else if (platform == "xbox") {
      return const Icon(Remix.xbox_line);
    } else if (platform == "macos") {
      return const Icon(Remix.mac_line);
    } else if (platform == "linux") {
      return const Icon(Remix.ubuntu_line);
    } else {
      return const Icon(Remix.device_line);
    }
  }
}
