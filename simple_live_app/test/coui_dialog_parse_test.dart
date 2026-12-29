import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/app/utils/url_parse.dart';
import 'package:simple_live_app/modules/mine/parse/parse_controller.dart';
import 'package:simple_live_app/modules/mine/parse/parse_page.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _SlowParse extends UrlParse {
  final result = Completer<List>();
  int calls = 0;
  @override
  Future<List> parse(String url) {
    calls++;
    expect(url, '分享链接');
    return result.future;
  }
}

class _DemoSite extends LiveSite {
  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async =>
      [LivePlayQuality(quality: '原画', data: null)];
  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async =>
      LivePlayUrl(urls: ['', 'demo', 'demo']);
}

Future<void> _mount(WidgetTester tester,
    {Widget home = const Scaffold(), Size size = const Size(390, 800), double scale = 1}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(GetMaterialApp(
    theme: CouiTheme.build(brightness: Brightness.dark),
    builder: (context, child) =>
        MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
    home: home,
  ));
  await tester.pumpAndSettle();
}

Future<void> _animate(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  testWidgets('确认框竖屏靠底、旋转后居中，长文可滚动且保留操作', (tester) async {
    await _mount(tester);
    final result = Utils.showAlertDialog('测试说明\n' * 80, title: '确认操作');
    await tester.pumpAndSettle();
    final panel = find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first;
    expect(tester.getRect(panel).bottom, closeTo(768, 1));
    expect(find.text('确定').hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(780, 320);
    await tester.pumpAndSettle();
    expect(tester.getCenter(panel), const Offset(390, 160));
    expect(tester.getSize(panel).width, lessThanOrEqualTo(392));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
  });

  testWidgets('手势安全区包含在底部间距内，遇到较高导航条额外留白', (tester) async {
    await _mount(tester);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 22);
    tester.view.viewPadding = tester.view.padding;
    final result = Utils.showMessageDialog('内容', title: '提示');
    await tester.pumpAndSettle();
    final panel = find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first;
    expect(tester.getRect(panel).bottom, closeTo(768, 1));
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    tester.view.viewPadding = tester.view.padding;
    await tester.pumpAndSettle();
    expect(tester.getRect(panel).bottom, closeTo(742, 1));
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(await result, isTrue);
  });

  testWidgets('首次阅读必须明确选择，日常查看允许返回且不提供退出操作', (tester) async {
    await _mount(tester, size: const Size(270, 530), scale: 1.4);
    await tester.runAsync(() => rootBundle.loadString('assets/statement.txt'));
    final consent = Utils.requestStatementConsent();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('退出'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(find.text('已阅读并同意').hitTestable(), findsOneWidget);
    await tester.tap(find.text('已阅读并同意'));
    await tester.pumpAndSettle();
    expect(await consent, isTrue);
    final view = Utils.showStatement();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('退出'), findsNothing);
    expect(find.text('知道了'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await view;
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('极矮屏选项可滚动，选择后返回正确的键', (tester) async {
    await _mount(tester, size: const Size(480, 150), scale: 1.4);
    final result = Utils.showMapOptionDialog({for (int i = 0; i < 12; i++) i: '排序方式 $i'}, 3, title: '排序');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('排序方式 11'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('排序方式 11'));
    await tester.pumpAndSettle();
    expect(await result, 11);
  });

  testWidgets('同一输入可用于跳转和取直链，空白与不支持的分享文字不丢失不崩溃', (tester) async {
    final controller = Get.put(ParseController());
    await _mount(tester, home: const ParsePage(), size: const Size(260, 630), scale: 1.4);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.text('获取直链'));
    await tester.pumpAndSettle();
    expect(find.text('请先输入直播间链接'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '分享文字');
    for (final label in ['获取直链', '打开直播间']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.textContaining('未识别到直播间'), findsOneWidget);
      expect(controller.input.text, '分享文字');
    }
    tester.view.physicalSize = const Size(620, 250);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 450));
    await tester.pumpAndSettle();
    expect(find.byTooltip('清空链接').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('清空链接'));
    await tester.pumpAndSettle();
    expect(controller.input.text, isEmpty);
    expect(controller.error.value, isEmpty);
  });

  testWidgets('解析期间不重复发送，退出后忽略延迟返回的结果', (tester) async {
    final parser = _SlowParse();
    final c = Get.put(ParseController(parser: parser));
    await _mount(tester);
    c.input.text = ' 分享链接 ';
    final request = c.submit();
    await c.submit(direct: true);
    expect(parser.calls, 1);
    expect(c.busy.value, isTrue);
    await Get.delete<ParseController>();
    parser.result.complete(['123', Sites.allSites.values.first]);
    await request;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('直链面板过滤空线路，重复地址保留序号，取消后可重试', (tester) async {
    final parser = _SlowParse();
    final c = Get.put(ParseController(parser: parser));
    await _mount(tester, home: const ParsePage());
    c.input.text = '分享链接';
    parser.result
        .complete(['123', Site(id: 'demo', liveSite: _DemoSite(), name: 'demo', iconData: Icons.tv, logo: '')]);
    await tester.tap(find.text('获取直链'));
    await _animate(tester);
    await tester.tap(find.text('原画'));
    await _animate(tester);
    expect(find.text('线路 1'), findsOneWidget);
    expect(find.text('线路 2'), findsOneWidget);
    expect(find.text('线路 3'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(c.busy.value, isFalse);
    expect(c.input.text, '分享链接');
  });

  test('支持分享文字、斗鱼专题与抖音回流链接', () async {
    final parser = UrlParse.instance;
    expect((await parser.parse('来围观 https://live.bilibili.com/12345?share=true ')).first, '12345');
    expect((await parser.parse('https://www.douyu.com/topic/demo?rid=123')).first, '123');
    expect((await parser.parse('https://webcast.amemv.com/douyin/webcast/reflow/234')).first, '234');
    expect(await parser.parse('b23.tv'), isEmpty);
  });
}
