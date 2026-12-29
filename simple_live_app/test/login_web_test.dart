import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/modules/mine/account/web_login/login_spec.dart';
import 'package:simple_live_app/modules/mine/account/web_login/web_login_controller.dart';
import 'package:simple_live_app/modules/mine/account/web_login/web_login_page.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _Service extends PlatformService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}
  Map<String, dynamic>? sent;
  int requests = 0;
  int commits = 0;
  Completer<bool>? waiting;
  bool accepted = false;

  @override
  Future<bool> accountLogin(Account ac, {bool Function()? canCommit}) async {
    requests++;
    sent = jsonDecode(ac.credential);
    if (!(await (waiting?.future ?? Future.value(accepted))) || canCommit?.call() != true) return false;
    commits++;
    return true;
  }
}

void main() {
  test('四个平台仅允许指定 HTTPS 主机和端口，拒绝未授权或不完整的登录', () {
    expect(LoginSpec.platforms.length, 4);
    for (final spec in LoginSpec.platforms.values) {
      expect(spec.allows(Uri.parse(spec.url)), isTrue);
      final host = Uri.parse(spec.url).host;
      for (final invalid in [
        'http://$host',
        'https://$host.invalid/',
        'https://a@$host/',
        'https://$host:8080',
        'file:///$host'
      ]) {
        expect(spec.allows(Uri.parse(invalid)), isFalse);
      }
      expect(spec.authorization({'unused': 'data'}), isNull);
      expect(spec.authorization({spec.fields.first: 'bad\r\nvalue'}), isNull);
      expect(spec.authorization({spec.fields.first: 'bad;others=2'}), isNull);
    }
    final bili = LoginSpec.platforms[Constant.kBiliBili]!;
    final douyu = LoginSpec.platforms[Constant.kDouyu]!;
    final huya = LoginSpec.platforms[Constant.kHuya]!;
    final douyin = LoginSpec.platforms[Constant.kDouyin]!;
    expect(bili.authorization({'SESSDATA': 'example', 'unneeded': '1'}), 'SESSDATA=example');
    expect(douyu.authorization({'acf_uid': '2'}), isNull);
    expect(douyu.authorization({'m_uid': '2', 'acf_jwt_token': 'test'}), isNotNull);
    expect(huya.authorization({'yyuid': '2'}), isNull);
    expect(huya.authorization({'yyuid': '2', 'udb_passdata': 'test'}), isNotNull);
    expect(douyin.authorization({'ttwid': 'example'}), isNull);
    expect(douyin.authorization({'sessionid_ss': 'example'}), 'sessionid_ss=example');
  });

  late _Service service;
  late AccountWebLoginController login;
  late Future<bool> result;
  late List<String> actions;
  late int reads;
  late Map<String, String> data;

  setUp(() {
    Get.testMode = true;
    service = _Service();
    Get.put<PlatformService>(service);
    actions = [];
    data = {};
    reads = 0;
  });
  tearDown(() => Get.reset());

  Future<void> open(WidgetTester tester, {bool scan = false, String id = Constant.kDouyin, bool loaded = true}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(350, 672);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: const Scaffold(body: Text('直播账号')),
      getPages: [
        GetPage(
            name: RoutePath.kAccountWebLogin,
            page: () => const AccountWebLoginPage(browser: ColoredBox(color: Colors.white)),
            bindings: [BindingsBuilder.put(() => AccountWebLoginController())]),
        GetPage(name: RoutePath.kAccountQRLogin, page: () => const Scaffold(body: Text('原生二维码'))),
      ],
    ));
    await tester.pumpAndSettle();
    final account = Account(id: id, siteId: id, credential: 'old', createdAt: 0, updatedAt: 0);
    result = scan ? AppNavigator.toQRCoreLogin(account: account) : AppNavigator.toAccountWebLogin(account: account);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    login = Get.find<AccountWebLoginController>();
    expect(login.request.account.credential, isEmpty);
    login.attach(read: () async {
      reads++;
      return data;
    }, perform: (name) async {
      actions.add(name);
    });
    login.event('loading', Uri.parse(login.spec.url).host);
    if (loaded) login.event('loaded');
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    Get.back();
    await tester.pumpAndSettle();
    expect(await result, false);
    expect(tester.takeException(), isNull);
  }

  testWidgets('抖音扫码页面在原网页内切换，窄屏、横屏及键盘展开无溢出', (tester) async {
    await open(tester, scan: true);
    expect(actions, ['focusQr']);
    await tester.tap(find.byTooltip('展开网页'));
    await tester.pump();
    expect(actions.last, 'resetZoom');
    await tester.tap(find.byTooltip('扫码登录'));
    await tester.pump();
    expect(actions.last, 'focusQr');
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in [const Size(280, 530), const Size(480, 180), const Size(530, 108)]) {
      tester.view.physicalSize = size;
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
    tester.view.physicalSize = const Size(350, 620);
    tester.view.viewInsets = const FakeViewPadding(bottom: 356);
    await tester.pump();
    await close(tester);
  });

  testWidgets('缺失凭据不提交，手动与自动验证不重入，失败保留页面，手动重试后只返回一次', (tester) async {
    await open(tester);
    await tester.tap(find.text('完成登录'));
    await tester.pump();
    expect(login.problem.value, contains('还未完成登录'));
    expect(service.requests, 0);
    data = {'sessionid': 'example', 'unneeded': 'discard'};
    final pending = service.waiting = Completer<bool>();
    await tester.pump(const Duration(milliseconds: 1250));
    expect(service.requests, 1);
    await login.check();
    await tester.pump(const Duration(seconds: 3));
    expect(service.requests, 1);
    pending.complete(false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(service.requests, 1);
    expect(login.problem.value, contains('重试'));
    service.waiting = null;
    service.accepted = true;
    await tester.tap(find.text('完成登录'));
    await tester.pumpAndSettle();
    expect(await result, true);
    expect(service.commits, 1);
    expect(find.text('直播账号'), findsOneWidget);
  });

  testWidgets('返回后抵达的验证结果不会提交，也不会关闭账号页面', (tester) async {
    await open(tester);
    data = {'sessionid': 'example'};
    final pending = service.waiting = Completer<bool>();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(reads, 1);
    expect(service.requests, 1);
    expect(service.sent, {'cookie': 'sessionid=example'});
    expect(login.checking.value, isTrue, reason: login.problem.value);
    Get.back();
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(await result, false);
    expect(service.commits, 0);
    expect(find.text('直播账号'), findsOneWidget);
  });

  testWidgets('后台暂停检查，回到前台继续，组件不可用或页面加载失败后停止检查', (tester) async {
    await open(tester);
    login.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 3));
    expect(reads, 0);
    login.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 2));
    expect(reads, 1);
    expect(actions, ['pause', 'resume']);
    login.event('unsupported');
    await tester.pump(const Duration(seconds: 5));
    expect(reads, 1);
    expect(find.textContaining('不支持独立登录'), findsOneWidget);
    login.reload();
    expect(actions.last, 'reload');
    login.event('failed');
    login.event('loaded');
    await tester.pump(const Duration(seconds: 3));
    expect(reads, 1);
    await close(tester);
  });

  testWidgets('打开原生扫码期间官网加载完成，取消扫码后恢复网页核验', (tester) async {
    await open(tester, id: Constant.kHuya, loaded: false);
    await tester.tap(find.byTooltip('扫码登录'));
    await tester.pump();
    login.event('loaded');
    await tester.pumpAndSettle();
    expect(find.text('原生二维码'), findsOneWidget);
    expect(reads, 0);
    Get.back(result: false);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 1300));
    expect(reads, 1);
    expect(actions, ['pause', 'resume']);
    await close(tester);
  });

  testWidgets('Android 通道仅在官方页面就绪后核验，打开或重载失败不会读取登录信息', (tester) async {
    await open(tester, loaded: false);
    const channel = MethodChannel('slive/login/34');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      actions.add(call.method);
      if (call.method == 'reload') throw PlatformException(code: 'webview');
      if (call.method == 'authorization') return <String, String>{};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await login.connect(34);
    await login.check();
    expect(actions, ['open']);
    login.event('loaded');
    await tester.pump(const Duration(seconds: 2));
    expect(actions, ['open', 'authorization']);
    login.reload();
    await tester.pump(const Duration(seconds: 2));
    expect(login.fatal.value, isTrue);
    expect(actions, ['open', 'authorization', 'reload']);
    await close(tester);
  });
}
