import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/main.dart';
import 'package:simple_live_app/models/font_model.dart';
import 'package:simple_live_app/modules/mine/mine_page.dart';
import 'package:simple_live_app/modules/settings/appstyle_settings/appstyle_setting_contorller.dart';
import 'package:simple_live_app/modules/settings/appstyle_settings/appstyle_setting_page.dart';
import 'package:simple_live_app/services/local_storage_service.dart';

class _Settings extends AppSettingsController {
  @override
  // Use an in-memory home order without opening the production Hive database.
  // ignore: must_call_super
  Future<void> onInit() async {
    homeSort.assignAll(['user', 'follow', 'category', 'recommend']);
    themeMode.value = ThemeMode.dark.index;
  }
}

class _Storage extends LocalStorageService {
  final values = <dynamic, dynamic>{};

  @override
  Future<void> setValue<T>(dynamic key, T value) async {
    values[key] = value;
  }
}

void main() {
  for (final textScale in [1.25, 2.0]) {
    testWidgets('系统字体 $textScale 倍时从我的打开外观设置，切换模式和主题色不重置路由', (tester) async {
      Get.testMode = true;
      addTearDown(() => Get.reset());
      final storage = _Storage();
      Get.put<LocalStorageService>(storage);
      Get.put<AppSettingsController>(_Settings());
      final style = Get.put(AppStyleSettingController());
      final font = FontModel(id: 'default', name: '默认字体', files: [], desc: '', official: '');
      style.fontMap[font] = font.name;
      style.curFontModel.value = font;
      Utils.packageInfo =
          PackageInfo(appName: 'Slive', packageName: 'com.slotsun.slive', version: '1.8.15', buildNumber: '10815');
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(const MyApp());
      await tester.pumpAndSettle();
      expect(find.byType(MinePage), findsOneWidget);
      expect(Theme.of(tester.element(find.byType(MinePage))).brightness, Brightness.dark);
      final mineContext = tester.element(find.byType(MinePage));
      expect(MediaQuery.textScalerOf(mineContext).scale(16), 16 * textScale);
      Brightness? navIcons() => tester
          .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(find.byType(AnnotatedRegion<SystemUiOverlayStyle>))
          .first
          .value
          .systemNavigationBarIconBrightness;
      expect(navIcons(), Brightness.light);
      await tester.ensureVisible(find.text('外观设置'));
      await tester.tap(find.text('外观设置'));
      await tester.pumpAndSettle();
      ThemeData current() => Theme.of(tester.element(find.byType(AppStyleSettingPage)));
      expect(MediaQuery.textScalerOf(tester.element(find.byType(AppStyleSettingPage))).scale(16), 16 * textScale);
      expect(current().brightness, Brightness.dark);
      await tester.tap(find.text('浅色模式'));
      await tester.pumpAndSettle();
      expect(storage.values[LocalStorageService.kThemeMode], ThemeMode.light.index);
      expect(current().brightness, Brightness.light);
      expect(navIcons(), Brightness.dark);
      final previous = current().colorScheme.primary;
      style.setStyleColor(0xff26a69a);
      await tester.pumpAndSettle();
      expect(storage.values[LocalStorageService.kStyleColor], 0xff26a69a);
      expect(current().colorScheme.primary, isNot(previous));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(find.byType(MinePage))).brightness, Brightness.light);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
