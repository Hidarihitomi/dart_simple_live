import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:remixicon/remixicon.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/sync/local_sync/local_sync_controller.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class LocalSyncPage extends GetView<LocalSyncController> {
  const LocalSyncPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('局域网数据同步'),
        actions: [
          IconButton(
            tooltip: '本机信息',
            onPressed: () {
              FocusScope.of(context).unfocus();
              controller.showInfo();
            },
            icon: const Icon(Icons.qr_code),
          ),
        ],
      ),
      body: SettingsListView(
        children: [
          SettingsCard(
            child: Padding(
              padding: AppStyle.edgeInsetsA16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: controller.addressController,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    enableSuggestions: false,
                    autocorrect: false,
                    onSubmitted: (e) {
                      controller.connect();
                    },
                    decoration: InputDecoration(
                      labelText: '客户端地址',
                      hintText: '请输入地址或扫码自动填写',
                      suffixIcon: Platform.isAndroid || Platform.isIOS
                          ? IconButton(
                              tooltip: '扫一扫',
                              onPressed: controller.toScanQr,
                              icon: const Icon(Remix.qr_scan_line),
                            )
                          : null,
                    ),
                  ),
                  AppStyle.vGap12,
                  FilledButton(
                    onPressed: () => controller.connect(),
                    child: const Text('连接'),
                  ),
                ],
              ),
            ),
          ),
          Obx(() => SettingsHeading(
                '已发现设备 (${SyncService.instance.scanClients.length})',
                trailing: IconButton(
                  tooltip: '刷新设备',
                  onPressed: () => SyncService.instance.refreshClients(),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              )),
          SettingsCard(
            child: Obx(
              () => ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                separatorBuilder: (BuildContext context, int index) => AppStyle.divider,
                itemCount: SyncService.instance.scanClients.length,
                itemBuilder: (BuildContext context, int index) {
                  final client = SyncService.instance.scanClients[index];
                  return SettingsAction(
                    title: client.name,
                    subtitle: client.address,
                    leading: const Icon(Remix.device_line),
                    onTap: () => controller.connectClient(client),
                  );
                },
              ),
            ),
          ),
          Padding(
            padding: AppStyle.edgeInsetsH16.copyWith(top: 8),
            child: Text(
              '如果无法扫描到设备，请手动输入地址',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
