import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

class DanmuSettingsPage extends StatelessWidget {
  const DanmuSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("弹幕设置"),
      ),
      body: SettingsListView(
        children: const [
          DanmuSettingsView(),
        ],
      ),
    );
  }
}

class DanmuSettingsView extends GetView<AppSettingsController> {
  static const _fontWeights = ["极细", "很细", "细", "正常", "小粗", "偏粗", "粗", "很粗", "极粗"];

  final Function()? onTapDanmuShield;
  final DanmakuController? danmakuController;

  const DanmuSettingsView({
    this.onTapDanmuShield,
    this.danmakuController,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsHeading("弹幕筛选", first: true),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SettingsAction(
                title: "关键词屏蔽",
                onTap: onTapDanmuShield ?? () => Get.toNamed(RoutePath.kSettingsDanmuShield),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "弹幕去重",
                  subtitle: "测试性功能",
                  value: controller.danmakuMaskEnable.value,
                  onChanged: (e) {
                    controller.setDanmakuMaskEnable(e);
                  },
                ),
              ),
            ],
          ),
        ),
        const SettingsHeading("弹幕设置"),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Obx(
                () => SettingsSwitch(
                  title: "默认开关",
                  value: controller.danmuEnable.value,
                  onChanged: (e) {
                    controller.setDanmuEnable(e);
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  title: "表情包",
                  subtitle: "把 B 站弹幕与聊天区的表情渲染成图片",
                  value: controller.danmuEmoticonEnable.value,
                  onChanged: (e) {
                    controller.setDanmuEmoticonEnable(e);
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "显示区域",
                  value: (controller.danmuArea.value * 100).round(),
                  min: 10,
                  max: 100,
                  step: 10,
                  unit: "%",
                  onChanged: (e) {
                    controller.setDanmuArea(e / 100.0);
                    updateDanmuOption(
                      danmakuController?.option.copyWith(area: e / 100.0),
                    );
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "不透明度",
                  value: (controller.danmuOpacity.value * 100).round(),
                  min: 10,
                  max: 100,
                  step: 10,
                  unit: "%",
                  onChanged: (e) {
                    controller.setDanmuOpacity(e / 100.0);
                    updateDanmuOption(
                      danmakuController?.option.copyWith(opacity: e / 100.0),
                    );
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "字体大小",
                  value: controller.danmuSize.toInt(),
                  min: 8,
                  max: 48,
                  onChanged: (e) {
                    controller.setDanmuSize(e.toDouble());
                    updateDanmuOption(
                      danmakuController?.option.copyWith(fontSize: e.toDouble()),
                    );
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "字体粗细",
                  value: controller.danmuFontWeight.value.clamp(0, _fontWeights.length - 1),
                  min: 0,
                  max: _fontWeights.length - 1,
                  valueFormatter: (index) => _fontWeights[index],
                  onChanged: (e) {
                    controller.setDanmuFontWeight(e);
                    updateDanmuOption(
                      danmakuController?.option.copyWith(
                        fontWeight: e,
                      ),
                    );
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "滚动速度",
                  subtitle: "弹幕持续时间(秒)，越小速度越快",
                  value: controller.danmuSpeed.toInt(),
                  min: 4,
                  max: 20,
                  onChanged: (e) {
                    controller.setDanmuSpeed(e.toDouble());
                    updateDanmuOption(
                      danmakuController?.option.copyWith(duration: e.toDouble()),
                    );
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "字体描边",
                  value: controller.danmuStrokeWidth.toInt(),
                  min: 0,
                  max: 10,
                  onChanged: (e) {
                    controller.setDanmuStrokeWidth(e.toDouble());
                    updateDanmuOption(
                      danmakuController?.option.copyWith(strokeWidth: e.toDouble()),
                    );
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "顶部边距",
                  subtitle: "曲面屏显示不全可设置此选项",
                  value: controller.danmuTopMargin.toInt(),
                  min: 0,
                  max: 48,
                  step: 4,
                  onChanged: (e) {
                    controller.setDanmuTopMargin(e.toDouble());
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsNumber(
                  title: "底部边距",
                  subtitle: "曲面屏显示不全可设置此选项",
                  value: controller.danmuBottomMargin.toInt(),
                  min: 0,
                  max: 48,
                  step: 4,
                  onChanged: (e) {
                    controller.setDanmuBottomMargin(e.toDouble());
                  },
                ),
              ),
              if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) AppStyle.divider,
              Visibility(
                visible: Platform.isWindows || Platform.isLinux || Platform.isMacOS,
                child: Obx(
                  () => SettingsSwitch(
                    title: "弹幕随窗口大小缩放",
                    subtitle: '以窗口高度为准,窗口变化后生效',
                    value: controller.danmakuFontClamped.value,
                    onChanged: (e) {
                      controller.setDanmakuFontClamped(e);
                      // 直接调用 window_service.danmakuFontClamped() 多链路调用通知过重，用户手动即可
                    },
                  ),
                ),
              ),
              Obx(
                () => Visibility(
                  visible: controller.danmakuFontClamped.value,
                  child: SettingsNumber(
                    title: '弹幕随窗口大小放大比率',
                    subtitle: '范围：0~15,越大越快',
                    value: controller.danmakuFontClampUpSens.value.toInt(),
                    min: 0,
                    max: 15,
                    onChanged: (e) {
                      controller.setDanmakuFontClampUpSens(e.toDouble());
                    },
                  ),
                ),
              ),
              Obx(
                () => Visibility(
                  visible: controller.danmakuFontClamped.value,
                  child: SettingsNumber(
                    title: '弹幕随窗口大小缩放比率',
                    subtitle: '范围：0~10,越大越快',
                    value: controller.danmakuFontClampDownSens.value.toInt(),
                    min: 0,
                    max: 10,
                    onChanged: (e) {
                      controller.setDanmakuFontClampDownSens(e.toDouble());
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SettingsHeading("弹幕去重参数设置"),
        SettingsCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Obx(
                () => SettingsNumber(
                  title: "去重窗口大小(秒)",
                  value: AppSettingsController.instance.danmuWindowMs.value,
                  step: 1,
                  max: 45,
                  min: 10,
                  onChanged: (e) {
                    AppSettingsController.instance.setDanmuWindowMs(e);
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  value: AppSettingsController.instance.danmuTextNormalization.value,
                  title: "文本归一化",
                  onChanged: (e) {
                    AppSettingsController.instance.setDanmuTextNormalization(e);
                  },
                ),
              ),
              AppStyle.divider,
              Obx(
                () => SettingsSwitch(
                  value: AppSettingsController.instance.danmuFrequencyControl.value,
                  title: "弹幕显示频率",
                  onChanged: (e) {
                    AppSettingsController.instance.setDanmuFrequencyControl(e);
                  },
                ),
              ),
              Obx(
                () => Visibility(
                  visible: AppSettingsController.instance.danmuFrequencyControl.value,
                  child: SettingsNumber(
                    title: "显示频率(次)",
                    value: AppSettingsController.instance.danmuMaxFrequency.value,
                    step: 1,
                    max: 10,
                    min: 1,
                    onChanged: (e) {
                      AppSettingsController.instance.setDanmuMaxFrequency(e);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void updateDanmuOption(DanmakuOption? option) {
    if (danmakuController == null || option == null) return;
    danmakuController!.updateOption(option);
  }
}
