import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/controller/app_settings_controller.dart';
import 'package:simple_live_app/models/font_model.dart';
import 'package:simple_live_app/modules/settings/appstyle_settings/appstyle_setting_contorller.dart';
import 'package:simple_live_app/modules/settings/appstyle_settings/appstyle_setting_page.dart';
import 'package:simple_live_app/modules/settings/danmu_settings_page.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_controller.dart';
import 'package:simple_live_app/modules/settings/danmu_shield/danmu_shield_page.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _Settings extends AppSettingsController {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}

  @override
  void addShieldList(String e) => shieldList.add(e);

  @override
  void removeShieldList(String e) => shieldList.remove(e);
}

class _Storage extends LocalStorageService {
  @override
  Future<void> setValue<T>(dynamic key, T value) async {}
}

Widget _app(Widget page) => MaterialApp(theme: CouiTheme.build(brightness: Brightness.dark), home: page);

FontModel _font() =>
    FontModel(id: 'test', name: '测试字体', files: ['test/regular.otf', 'test/bold.otf'], desc: '', official: '');

void main() {
  late AppSettingsController settings;
  setUp(() {
    Get.testMode = true;
    Get.put<LocalStorageService>(_Storage());
    settings = Get.put<AppSettingsController>(_Settings());
  });
  tearDown(() => Get.reset());

  testWidgets('全局弹幕屏蔽拒绝空白和无效正则，保留输入供修正', (tester) async {
    Get.put(DanmuShieldController());
    await tester.pumpWidget(_app(const DanmuShieldPage()));
    final input = find.byType(TextField);
    await tester.enterText(input, '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(settings.shieldList, isEmpty);
    await tester.enterText(input, '/[/');
    await tester.tap(find.byTooltip('添加'));
    await tester.pumpAndSettle();
    expect(settings.shieldList, isEmpty);
    expect(tester.widget<TextField>(input).controller!.text, '/[/');
    expect(find.text('正则表达式格式不正确'), findsOneWidget);
    await tester.enterText(input, r'  /\d+/  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(settings.shieldList, {r'/\d+/'});
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await tester.tap(find.byType(ActionChip));
    await tester.pumpAndSettle();
    expect(settings.shieldList, isEmpty);
    settings.shieldList.add('');
    await tester.pumpAndSettle();
    await tester.tap(find.text('空白关键词（已忽略）'));
    await tester.pumpAndSettle();
    expect(settings.shieldList, isEmpty);
  });

  testWidgets('弹幕显示区域和不透明度百分比保存后不丢失 1%', (tester) async {
    settings.danmuArea.value = 0.29;
    settings.danmuOpacity.value = 0.57;
    await tester.pumpWidget(_app(const DanmuSettingsPage()));
    expect(find.text('29%'), findsOneWidget);
    expect(find.text('57%'), findsOneWidget);
    await tester.tap(find.text('不透明度'));
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byType(Slider)).onChanged!(58);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(settings.danmuOpacity.value, .58);
    expect(find.text('58%'), findsOneWidget);
  });

  test('字体目录中的临时文件、空文件和不完整字体不能当作已下载', () async {
    final root = await Directory.systemTemp.createTemp('03-settings-font-');
    addTearDown(() => root.delete(recursive: true));
    settings.dbPath = root.path;
    final fonts = AppStyleSettingController();
    final model = _font();
    fonts.fontMap[model] = model.name;
    final dir = await Directory('${root.path}/fonts/test').create(recursive: true);
    await File('${dir.path}/bold.otf.part').writeAsBytes([1]);
    expect(await fonts.fontDownloadCheck('test'), isFalse);
    await File('${dir.path}/regular.otf').writeAsBytes([1]);
    expect(await fonts.fontDownloadCheck('test'), isFalse);
    await File('${dir.path}/bold.otf').create();
    expect(await fonts.fontDownloadCheck('test'), isFalse);
    await File('${dir.path}/bold.otf').writeAsBytes([1]);
    expect(await fonts.fontDownloadCheck('test'), isTrue);
  });

  testWidgets('字体清单为空时外观页仍可用，窄屏字体按钮可以换行', (tester) async {
    final fonts = Get.put(AppStyleSettingController());
    await tester.binding.setSurfaceSize(const Size(208, 1024));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(const AppStyleSettingPage()));
    expect(tester.takeException(), isNull);
    expect(find.text('跟随系统'), findsOneWidget);
    expect(find.byTooltip('下载字体'), findsNothing);
    final model = _font();
    fonts.fontMap[model] = model.name;
    fonts.curFontModel.value = model;
    fonts.fontState.value = DownloadState.downloaded;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('应用字体'), findsOneWidget);
    expect(tester.getTopLeft(find.byTooltip('应用字体')).dy, greaterThan(tester.getTopLeft(find.byTooltip('删除字体')).dy));
    fonts.fontState.value = DownloadState.downloading;
    await tester.pump();
    expect(find.byTooltip('应用字体'), findsNothing);
    expect(find.byTooltip('删除字体'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
