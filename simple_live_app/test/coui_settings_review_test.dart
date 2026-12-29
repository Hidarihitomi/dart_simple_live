import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_controller.dart';
import 'package:simple_live_app/modules/settings/indexed_settings/indexed_settings_page.dart';
import 'package:simple_live_app/modules/settings/play_settings_page.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_number.dart';

class _Settings extends AppSettingsController {
  @override
  // Avoid initializing the real storage and platform services.
  // ignore: must_call_super
  Future<void> onInit() async {
    homeSort.assignAll(['recommend', 'follow', 'category', 'user']);
    siteSort.assignAll(['bilibili', 'twitch', 'douyu', 'huya', 'douyin']);
  }
}

class _Storage extends LocalStorageService {
  final values = <dynamic, dynamic>{};

  @override
  Future<void> setValue<T>(dynamic key, T value) async {
    values[key] = value;
  }
}

Widget _app(Widget page) => MaterialApp(theme: CouiTheme.build(brightness: Brightness.dark), home: page);

void main() {
  testWidgets('主页及平台拖动使用实际落点，保留隐藏平台且持久化排序', (tester) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    final storage = _Storage();
    Get.put<LocalStorageService>(storage);
    final settings = Get.put<AppSettingsController>(_Settings());
    final controller = Get.put(IndexedSettingsController());
    await tester.pumpWidget(_app(const IndexedSettingsPage()));
    await tester.pumpAndSettle();
    final lists = find.byType(ReorderableListView);
    expect(lists, findsNWidgets(2));
    tester.widget<ReorderableListView>(lists.first).onReorderItem!(0, 1);
    await tester.pumpAndSettle();
    expect(settings.homeSort.toList(), ['follow', 'recommend', 'category', 'user']);
    expect(storage.values[LocalStorageService.kHomeSort], 'follow,recommend,category,user');
    expect(tester.getTopLeft(find.text('关注')).dy, lessThan(tester.getTopLeft(find.text('首页')).dy));
    tester.widget<ReorderableListView>(lists.last).onReorderItem!(0, 3);
    await tester.pumpAndSettle();
    expect(controller.visibleSites, ['douyu', 'huya', 'douyin', 'bilibili']);
    expect(storage.values[LocalStorageService.kSiteSort], 'douyu,twitch,huya,douyin,bilibili');
    tester.widget<ReorderableListView>(lists.last).onReorderItem!(3, 0);
    await tester.pumpAndSettle();
    expect(storage.values[LocalStorageService.kSiteSort], 'bilibili,twitch,douyu,huya,douyin');
    expect(tester.takeException(), isNull);
  });

  testWidgets('直播设置显示播放器保存的自定义比例，切换后可再次选回', (tester) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    final storage = _Storage();
    Get.put<LocalStorageService>(storage);
    final settings = Get.put<AppSettingsController>(_Settings());
    settings.scaleMode.value = 5;
    settings.aspectWidth.value = 21;
    settings.aspectHeight.value = 9;
    await tester.pumpWidget(_app(const PlaySettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('自定义（21:9）'), findsOneWidget);
    await tester.tap(find.text('画面尺寸'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('16:9'));
    await tester.pumpAndSettle();
    expect(settings.scaleMode.value, 3);
    await tester.tap(find.text('画面尺寸'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义（21:9）'));
    await tester.pumpAndSettle();
    expect(storage.values[LocalStorageService.kPlayerScaleMode], 5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('放大文字时弹幕数值控件换行，缩窄至分屏后加减按钮仍然可用', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final changes = <int>[];
    await tester.pumpWidget(_app(MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2)),
      child: Scaffold(
          body: SettingsListView(children: [
        SettingsCard(
            child: SettingsNumber(
                title: '显示区域', value: 100, min: 10, max: 100, step: 10, unit: '%', onChanged: changes.add)),
      ])),
    )));
    expect(
        tester.getTopLeft(find.byIcon(Icons.add_rounded)).dy, greaterThan(tester.getBottomLeft(find.text('显示区域')).dy));
    await tester.binding.setSurfaceSize(const Size(240, 620));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.remove_rounded));
    await tester.pumpAndSettle();
    expect(changes, [90]);
  });
}
