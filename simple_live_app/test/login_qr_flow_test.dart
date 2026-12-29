import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/modules/mine/account/qr_login/qr_login_controller.dart';
import 'package:simple_live_app/modules/mine/account/qr_login/qr_login_page.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Site extends Fake implements LiveSite {
  final loads = <Completer<QRCode>>[];
  final polls = <Completer<QRPollResult>>[];
  final pollKeys = <String>[];
  int released = 0;

  @override
  void cancelQRCode() => released++;

  @override
  Future<QRCode> getQRCode() {
    final load = Completer<QRCode>();
    loads.add(load);
    return load.future;
  }

  @override
  Future<QRPollResult> getQRPollResult({required String qrcodeKey}) {
    final poll = Completer<QRPollResult>();
    pollKeys.add(qrcodeKey);
    polls.add(poll);
    return poll.future;
  }
}

class _Platform extends PlatformService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}

  final verifying = Completer<bool>();
  int attempts = 0;
  int commits = 0;
  String? siteId;

  @override
  Future<bool> accountLogin(Account account, {bool Function()? canCommit}) async {
    attempts++;
    siteId = account.siteId;
    if (!await verifying.future || canCommit?.call() != true) return false;
    commits++;
    return true;
  }
}

class _Flow {
  final site = _Site();
  final platform = _Platform();
  late Future<dynamic> result;
  late QRLoginController controller;

  Future<void> open(WidgetTester tester, {String siteId = Constant.kBiliBili}) async {
    Get.testMode = true;
    Get.put<PlatformService>(platform);
    final original = Sites.allSites[siteId]!;
    Sites.allSites[siteId] =
        Site(id: siteId, name: original.name, iconData: original.iconData, logo: original.logo, liveSite: site);
    addTearDown(() {
      Sites.allSites[siteId] = original;
      Get.reset();
    });
    await tester.pumpWidget(GetMaterialApp(
      home: const Scaffold(body: Text('账号设置')),
      getPages: [
        GetPage(name: '/scan', page: () => const QRLoginPage(), binding: BindingsBuilder.put(() => QRLoginController()))
      ],
    ));
    result = Get.toNamed('/scan',
        arguments: Account(id: 'demo', siteId: siteId, credential: '', createdAt: 0, updatedAt: 0, isActive: false))!;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    controller = Get.find<QRLoginController>();
    expect(site.loads, hasLength(1));
  }

  Future<void> loaded(WidgetTester tester, {String key = 'demo', int? expires}) async {
    site.loads.last.complete(QRCode(key: key, url: 'offline-$key', expireAt: expires));
    await tester.pump();
    await tester.pump();
  }

  Future<void> poll(WidgetTester tester) => tester.pump(const Duration(seconds: 3));

  Future<void> cancel(WidgetTester tester) async {
    Get.back();
    await tester.pumpAndSettle();
    expect(await result, isNull);
  }
}

QRPollResult _authorized() => QRPollResult(status: QRStatus.scanned, credential: 'offline-demo');

void main() {
  for (final id in [Constant.kBiliBili, Constant.kDouyu, Constant.kHuya]) {
    testWidgets('$id 每次响应后等待三秒再查询，确认和验证成功才返回 true', (tester) async {
      final flow = _Flow();
      await flow.open(tester, siteId: id);
      await flow.loaded(tester);
      await tester.pump(const Duration(milliseconds: 2999));
      expect(flow.site.polls, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(flow.site.polls, hasLength(1));
      await tester.pump(const Duration(seconds: 12));
      expect(flow.site.polls, hasLength(1));
      flow.site.polls.single.complete(QRPollResult(status: QRStatus.scanned));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2999));
      expect(flow.site.polls, hasLength(1));
      expect(find.text('请在手机上确认登录'), findsOneWidget);
      expect(flow.platform.attempts, 0);
      await tester.pump(const Duration(milliseconds: 1));
      flow.site.polls.last.complete(_authorized());
      await tester.pump();
      await tester.pump(const Duration(seconds: 12));
      expect(flow.site.polls, hasLength(2));
      expect(flow.platform.attempts, 1);
      expect(flow.platform.siteId, id);
      expect(find.byType(QRLoginPage), findsOneWidget);
      flow.platform.verifying.complete(true);
      await tester.pumpAndSettle();
      expect(await flow.result, isTrue);
      expect(flow.platform.commits, 1);
      expect(flow.site.released, 1);
      expect(find.text('账号设置'), findsOneWidget);
    });
  }

  testWidgets('进入后台后停查，恢复时只启动一条轮询，后台返回的确认等前台处理', (tester) async {
    final flow = _Flow();
    await flow.open(tester);
    await flow.loaded(tester);
    final state = flow.controller.didChangeAppLifecycleState;
    state(AppLifecycleState.inactive);
    state(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 12));
    expect(flow.site.polls, isEmpty);
    state(AppLifecycleState.resumed);
    state(AppLifecycleState.resumed);
    await flow.poll(tester);
    expect(flow.site.polls, hasLength(1));
    state(AppLifecycleState.paused);
    flow.site.polls.single.complete(_authorized());
    await tester.pump();
    expect(flow.platform.attempts, 0);
    state(AppLifecycleState.resumed);
    await tester.pump();
    expect(flow.platform.attempts, 1);
    state(AppLifecycleState.paused);
    flow.platform.verifying.complete(true);
    await tester.pump();
    expect(find.byType(QRLoginPage), findsOneWidget);
    state(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(await flow.result, isTrue);
  });

  testWidgets('刷新以后忽略上次生成的旧码和延迟返回的旧轮询', (tester) async {
    final flow = _Flow();
    await flow.open(tester);
    flow.controller.loadQRCode();
    await tester.pump();
    await flow.loaded(tester, key: 'new');
    flow.site.loads.first.complete(QRCode(key: 'stale', url: 'stale'));
    await tester.pump();
    expect(flow.controller.qrcodeUrl.value, 'offline-new');
    await flow.poll(tester);
    expect(flow.site.pollKeys, ['new']);
    flow.controller.loadQRCode();
    await tester.pump();
    await flow.loaded(tester, key: 'latest');
    flow.site.polls.single.complete(_authorized());
    await tester.pump();
    expect(flow.platform.attempts, 0);
    await flow.poll(tester);
    expect(flow.site.pollKeys, ['new', 'latest']);
    expect(flow.site.released, 2);
    await flow.cancel(tester);
    flow.site.polls.last.complete(_authorized());
    await tester.pump();
    expect(flow.platform.attempts, 0);
  });

  for (final refresh in [false, true]) {
    testWidgets('认证期间${refresh ? "刷新" : "返回"}，旧结果不得写入或多退一页', (tester) async {
      final flow = _Flow();
      await flow.open(tester);
      await flow.loaded(tester);
      await flow.poll(tester);
      flow.site.polls.single.complete(_authorized());
      await tester.pump();
      expect(flow.platform.attempts, 1);
      if (refresh) {
        flow.controller.loadQRCode();
      } else {
        Get.back();
      }
      flow.platform.verifying.complete(true);
      await tester.pump();
      expect(flow.platform.commits, 0);
      if (refresh) {
        await flow.loaded(tester, key: 'latest');
        expect(flow.controller.qrcodeUrl.value, 'offline-latest');
        await flow.cancel(tester);
      } else {
        await tester.pumpAndSettle();
        expect(await flow.result, isNull);
        expect(find.text('账号设置'), findsOneWidget);
      }
    });
  }

  testWidgets('无效和过期二维码、平台失败、网络异常只显示统一提示并停止轮询', (tester) async {
    final flow = _Flow();
    await flow.open(tester);
    await flow.loaded(tester, key: '');
    expect(flow.controller.qrStatus.value, QRStatus.failed);
    await tester.tap(find.text('重试'));
    await tester.pump();
    await flow.loaded(tester, expires: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 1);
    expect(flow.controller.qrStatus.value, QRStatus.expired);
    expect(flow.site.polls, isEmpty);
    for (final status in [QRStatus.expired, QRStatus.failed, null]) {
      flow.controller.loadQRCode();
      await tester.pump();
      await flow.loaded(tester);
      await flow.poll(tester);
      final count = flow.site.polls.length;
      if (status == null) {
        flow.site.polls.last.completeError(StateError('not-for-display'));
      } else {
        flow.site.polls.last.complete(QRPollResult(status: status, message: 'not-for-display'));
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 12));
      expect(flow.controller.qrStatus.value, status ?? QRStatus.failed);
      expect(flow.controller.qrcodeUrl.value, isEmpty);
      expect(find.textContaining('not-for-display'), findsNothing);
      expect(flow.site.polls, hasLength(count));
    }
    await flow.cancel(tester);
  });

  testWidgets('虎牙手机端取消，显示固定文案，释放请求并允许重试', (tester) async {
    final flow = _Flow();
    await flow.open(tester, siteId: Constant.kHuya);
    await flow.loaded(tester);
    await flow.poll(tester);
    flow.site.polls.single.complete(QRPollResult(status: QRStatus.failed, message: '已取消登录'));
    await tester.pumpAndSettle();
    expect(find.text('已取消登录'), findsOneWidget);
    expect(flow.site.released, 1);
    expect(flow.platform.attempts, 0);
    await tester.tap(find.text('重试'));
    await tester.pump();
    await flow.loaded(tester);
    await tester.pumpAndSettle();
    expect(find.text('已取消登录'), findsNothing);
    await flow.cancel(tester);
  });

  testWidgets('平台未通过账号校验时停留在扫码页，允许重试', (tester) async {
    final flow = _Flow();
    await flow.open(tester);
    await flow.loaded(tester);
    await flow.poll(tester);
    flow.site.polls.single.complete(_authorized());
    flow.platform.verifying.complete(false);
    await tester.pumpAndSettle();
    expect(flow.platform.commits, 0);
    expect(find.text('重试'), findsOneWidget);
    await flow.cancel(tester);
  });
}
