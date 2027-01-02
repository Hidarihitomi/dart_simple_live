import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class DanmuShieldPage extends GetView<DanmuShieldController> {
  const DanmuShieldPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("弹幕屏蔽"),
      ),
      body: SettingsListView(
        children: [
          SettingsCard(
            child: Padding(
              padding: AppStyle.edgeInsetsA16,
              child: Column(
                children: [
                  Obx(() => TextField(
                        controller: controller.textEditingController,
                        decoration: InputDecoration(
                          hintText: '关键词或正则表达式',
                          errorText: controller.inputError.value,
                          errorMaxLines: 10,
                          suffixIcon: IconButton(
                            tooltip: '添加',
                            onPressed: controller.add,
                            icon: Icon(Icons.add_circle_rounded, color: Theme.of(context).colorScheme.primary),
                          ),
                        ),
                        onChanged: (_) => controller.inputError.value = null,
                        onSubmitted: (_) => controller.add(),
                      )),
                  AppStyle.vGap12,
                  Text(
                    r'用两个 / 包围正则表达式。例如 /\d+/ 可以屏蔽所有数字。',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          Obx(() => SettingsHeading('已添加 ${controller.settingsController.shieldList.length} 个关键词（点击移除）')),
          Obx(() => Wrap(
                runSpacing: 4,
                spacing: 8,
                children: [
                  for (final item in controller.settingsController.shieldList)
                    ActionChip(
                      label: Text(item.trim().isEmpty ? '空白关键词（已忽略）' : item, overflow: TextOverflow.ellipsis),
                      avatar: const Icon(Icons.close_rounded, size: 16),
                      backgroundColor: Theme.of(context).colorScheme.surface,
                      side: BorderSide.none,
                      shape: const StadiumBorder(),
                      onPressed: () => controller.remove(item),
                    ),
                ],
              )),
        ],
      ),
    );
  }
}
