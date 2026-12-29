import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/settings/appstyle_settings/appstyle_setting_contorller.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_menu.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class AppStyleSettingPage extends GetView<AppStyleSettingController> {
  const AppStyleSettingPage({super.key});

  Widget _fontSettings() {
    final font = controller.curFontModel.value;
    if (font == null) return const SettingsAction(title: '暂无可用字体');
    if (controller.fontState.value == DownloadState.downloading) {
      return SettingsAction(
        title: font.name,
        trailing: const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final ready = controller.fontState.value == DownloadState.downloaded;
    return SettingsMenu(
      title: font.name,
      value: font,
      valueMap: controller.fontMap,
      onChanged: controller.onFontSelected,
      trailing: Wrap(
        spacing: 4,
        alignment: WrapAlignment.end,
        children: [
          IconButton(
            tooltip: '重置为默认字体',
            onPressed: controller.fontReset,
            icon: const Icon(Icons.settings_backup_restore_outlined),
          ),
          if (ready)
            IconButton(
              tooltip: '删除字体',
              onPressed: controller.fontDelete,
              icon: const Icon(Icons.delete_outline_outlined),
            ),
          IconButton(
            tooltip: ready ? '应用字体' : '下载字体',
            icon: Icon(ready ? Icons.check_circle_outline_outlined : Icons.download_outlined),
            onPressed: ready ? controller.changeFontFamily : controller.downloadFont,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("外观设置"),
      ),
      body: SettingsListView(
        children: [
          const SettingsHeading("显示主题", first: true),
          SettingsCard(
            child: Obx(
              () => RadioGroup<int>(
                groupValue: controller.themeMode.value,
                onChanged: (e) {
                  controller.setTheme(e ?? 0);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final mode in const [
                      ('跟随系统', Icons.brightness_auto_outlined),
                      ('浅色模式', Icons.light_mode_outlined),
                      ('深色模式', Icons.dark_mode_outlined),
                    ].indexed)
                      RadioListTile<int>(
                        title: Text(mode.$2.$1),
                        value: mode.$1,
                        selected: controller.themeMode.value == mode.$1,
                        controlAffinity: ListTileControlAffinity.trailing,
                        contentPadding: AppStyle.edgeInsetsH16,
                        secondary: Icon(mode.$2.$2),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SettingsHeading("主题颜色"),
          SettingsCard(
            child: Obx(
              () => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SettingsSwitch(
                    value: controller.isDynamic.value,
                    title: "动态取色",
                    onChanged: controller.setIsDynamic,
                  ),
                  if (!controller.isDynamic.value) AppStyle.divider,
                  if (!controller.isDynamic.value)
                    Padding(
                      padding: AppStyle.edgeInsetsA12,
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          for (final entry in const {
                            '蓝色': Color(CouiTheme.defaultBlue),
                            '天蓝': Color(0xff3498db),
                            '青色': Color(0xff26C6DA),
                            '青绿': Color(0xff26A69A),
                            '黄色': Color(0xffFFF176),
                            '橙色': Color(0xffFF9800),
                            '红色': Color(0xffEF5350),
                            '粉色': Color(0xffF06292),
                            '紫色': Color(0xff9575CD),
                          }.entries)
                            _colorOption(entry.key, entry.value),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SettingsHeading("字体设置"),
          SettingsCard(
            child: Obx(_fontSettings),
          ),
        ],
      ),
    );
  }

  Widget _colorOption(String name, Color color) {
    final selected = controller.styleColor.value == color.toARGB32();
    return Semantics(
      label: name,
      selected: selected,
      button: true,
      child: InkResponse(
        onTap: () => controller.setStyleColor(color.toARGB32()),
        radius: 24,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(width: 2, color: selected ? color : Colors.transparent),
            ),
            padding: const EdgeInsets.all(2),
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: selected
                  ? Icon(Icons.check_rounded,
                      size: 19, color: color.computeLuminance() > 0.35 ? Colors.black : Colors.white)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
