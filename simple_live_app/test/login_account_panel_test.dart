import 'dart:async';
import 'dart:convert';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/modules/mine/account/account_controller.dart';
import 'package:simple_live_app/modules/mine/account/account_page.dart';
import 'package:simple_live_app/modules/mine/account/web_login/login_spec.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_app/services/safe_service.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/coui/coui_edit_dialog.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/site_setting_card.dart';

class _Safe extends SafeService {
  final locked = false.obs;

  @override
  bool get accountsLocked => locked.value;

  @override
  Future<void> checkKeyValid() async {}
}

class _Platform extends PlatformService {
  @override
  // ignore: must_call_super
  Future<void> onInit() async {}

  int logins = 0;
  int verifications = 0;
  int logouts = 0;
  bool accept = true;
  Set<String> fields = {};
  Completer<bool>? checking;
  Completer<bool>? saving;

  @override
  Future<bool> accountLogin(Account ac, {bool Function()? canCommit}) async {
    logins++;
    fields = (jsonDecode(ac.credential) as Map<String, dynamic>).keys.toSet();
    final ok = saving == null ? accept : await saving!.future;
    if (!ok || canCommit?.call() != true) return false;
    accountList[_index(ac)] = ac.copyWith(isActive: true, userName: '示例账号');
    return true;
  }

  int _index(Account ac) => accountList.indexWhere((item) => item.id == ac.id);

  @override
  Future<bool> verifyAccount(Account ac) async {
    verifications++;
    final ok = checking == null ? accept : await checking!.future;
    accountList[_index(ac)] = ac.copyWith(isActive: ok);
    return ok;
  }

  @override
  Future<void> accountLogout(Account ac) async {
    logouts++;
    accountList[_index(ac)] = ac.copyWith(isActive: false, credential: '', userName: '');
  }
}

const _sites = [Constant.kBiliBili, Constant.kDouyu, Constant.kDouyin, Constant.kHuya];

void main() {
  late _Safe safe;
  late _Platform platform;

  Future<void> open(WidgetTester tester, {Size size = const Size(360, 780), double scale = 1}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await tester.pumpWidget(GetMaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      builder: FlutterSmartDialog.init(),
      home: const AccountPage(),
      getPages: [
        GetPage(name: RoutePath.kAccountWebLogin, page: () => const Scaffold(body: Text('网页测试页'))),
        GetPage(name: RoutePath.kAccountQRLogin, page: () => const Scaffold(body: Text('扫码测试页'))),
      ],
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder row(String id) =>
      find.descendant(of: find.byType(SiteSettingCard), matching: find.text(Sites.allSites[id]!.name));

  Future<void> finishToast(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  setUp(() {
    Get.testMode = true;
    safe = _Safe();
    platform = _Platform();
    for (final id in _sites) {
      platform.accountList
          .add(Account(id: id, siteId: id, isActive: false, credential: '', createdAt: 0, updatedAt: 0));
    }
    Get.put<SafeService>(safe);
    Get.put<PlatformService>(platform);
    Get.put(AccountController());
  });
  tearDown(() => Get.reset());

  testWidgets('Android 四平台忽略旧能力标记，网页与扫码按平台分流，取消后可重新操作', (tester) async {
    await open(tester, size: const Size(288, 720), scale: 1.5);
    for (final id in _sites) {
      for (final scan in [false, true]) {
        await tap(tester, row(id));
        expect(find.byType(CouiBottomSheet), findsOneWidget);
        expect(find.text('网页登录'), findsOneWidget);
        expect(find.text('扫码登录'), findsOneWidget);
        expect(find.text('手动 Cookie 登录'), findsOneWidget);
        await tap(tester, find.text(scan ? '扫码登录' : '网页登录'));
        if (scan && id != Constant.kDouyin) {
          expect(find.text('扫码测试页'), findsOneWidget);
          expect((Get.arguments as Account).siteId, id);
        } else {
          expect(find.text('网页测试页'), findsOneWidget);
          final request = Get.arguments as WebLoginRequest;
          expect(request.account.siteId, id);
          expect(request.qrMode, scan);
        }
        Get.back(result: false);
        await tester.pumpAndSettle();
      }
    }
    expect(platform.logins, 0);
    expect(tester.takeException(), isNull);
  });

  for (final target in [TargetPlatform.windows, TargetPlatform.iOS]) {
    testWidgets('$target 仅展示可用网页登录及原生扫码，窄横屏可滚动', (tester) async {
      await open(tester, size: const Size(550, 232), scale: 1.4);
      for (final id in _sites) {
        await tap(tester, row(id));
        expect(find.text('网页登录'),
            target == TargetPlatform.iOS && id == Constant.kBiliBili ? findsOneWidget : findsNothing);
        expect(find.text('扫码登录'), id != Constant.kDouyin ? findsOneWidget : findsNothing);
        await tester.ensureVisible(find.text('手动 Cookie 登录'));
        await tester.pumpAndSettle();
        expect(find.text('手动 Cookie 登录').hitTestable(), findsOneWidget);
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(target));
  }

  testWidgets('手动登录默认空白且全部遮挡，拒绝空输入并允许在原表单重试，斗鱼仅保留 Cookie', (tester) async {
    platform.accountList[1] = platform.accountList[1].copyWith(credential: 'stored');
    platform.accept = false;
    await open(tester);
    await tap(tester, row(Constant.kDouyu));
    await tap(tester, find.text('手动 Cookie 登录'));
    final fields = find.byType(TextField);
    expect(fields, findsOneWidget);
    expect(find.textContaining('dy_did'), findsNothing);
    expect(find.textContaining('LTP0'), findsNothing);
    for (final input in tester.widgetList<TextField>(fields)) {
      expect(input.obscureText, isTrue);
      expect(input.controller!.text, isEmpty);
      expect(input.enableSuggestions, isFalse);
      expect(input.autocorrect, isFalse);
    }
    await tap(tester, find.text('登录'));
    expect(find.text('内容格式不正确'), findsOneWidget);
    await tester.enterText(fields.first, 'invalid');
    await tap(tester, find.text('登录'));
    expect(platform.logins, 0);
    await tester.enterText(fields.first, 'sample=one');
    await tap(tester, find.text('登录'));
    expect(platform.logins, 1);
    expect(platform.fields, {'cookie'});
    expect(find.byType(CouiEditDialog), findsOneWidget);
    expect(find.text('登录失败，请检查后重试'), findsOneWidget);
    expect(tester.widget<TextField>(fields.first).controller!.text, isNotEmpty);
    expect(platform.accountList[1].credential, 'stored');
    platform.accept = true;
    await tap(tester, find.text('重试'));
    await finishToast(tester);
    expect(platform.logins, 2);
    expect(find.text('示例账号'), findsOneWidget);
  });

  testWidgets('刷新期间屏蔽重复操作，失效可重新验证、重新登录或确认清除', (tester) async {
    platform.accountList[0] = platform.accountList[0].copyWith(isActive: true, credential: 'stored', userName: '示例账号');
    await open(tester);
    await tap(tester, row(Constant.kBiliBili));
    expect(find.text('网页登录'), findsNothing);
    expect(find.text('退出登录'), findsOneWidget);
    platform.checking = Completer<bool>();
    await tester.tap(find.text('刷新账号信息'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(row(Constant.kBiliBili));
    await tester.tap(row(Constant.kDouyu));
    await tester.pump();
    expect(platform.verifications, 1);
    expect(find.byType(CouiBottomSheet), findsNothing);
    platform.checking!.complete(false);
    await tester.pumpAndSettle();
    await finishToast(tester);
    expect(find.text('需要重新验证'), findsOneWidget);
    await tap(tester, row(Constant.kBiliBili));
    expect(find.text('重新验证'), findsOneWidget);
    expect(find.text('网页登录'), findsOneWidget);
    expect(find.text('扫码登录'), findsOneWidget);
    await tap(tester, find.text('清除登录信息'));
    await tap(tester, find.text('取消'));
    expect(platform.logouts, 0);
    await tap(tester, row(Constant.kBiliBili));
    await tap(tester, find.text('清除登录信息'));
    await tap(tester, find.text('清除'));
    await finishToast(tester);
    expect(platform.logouts, 1);
    expect(platform.accountList[0].credential, isEmpty);
  });

  testWidgets('锁定时隐藏资料并禁操作，解锁后可确认退出，移除虎牙独立播放配置', (tester) async {
    platform.accountList[0] = platform.accountList[0].copyWith(isActive: true, credential: 'stored', userName: '示例账号');
    safe.locked.value = true;
    await open(tester);
    expect(find.text('已锁定'), findsNWidgets(4));
    expect(find.text('示例账号'), findsNothing);
    await tap(tester, row(Constant.kBiliBili));
    expect(find.byType(CouiBottomSheet), findsNothing);
    expect(find.text('点击拉取最新配置'), findsNothing);
    expect(find.text('播放配置'), findsNothing);
    expect(find.text('虎牙直播'), findsOneWidget);
    safe.locked.value = false;
    await tester.pumpAndSettle();
    await tap(tester, row(Constant.kBiliBili));
    await tap(tester, find.text('退出登录'));
    expect(platform.logouts, 0);
    await tap(tester, find.text('退出'));
    await finishToast(tester);
    expect(platform.logouts, 1);
  });

  testWidgets('提交期间重新锁定会取消保存，不展示输入或自动重开弹窗', (tester) async {
    await open(tester);
    await tap(tester, row(Constant.kDouyin));
    await tap(tester, find.text('手动 Cookie 登录'));
    expect(find.byType(TextField), findsOneWidget);
    platform.saving = Completer<bool>();
    await tester.enterText(find.byType(TextField), 'sample=one');
    await tester.tap(find.text('登录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(platform.logins, 1);
    safe.locked.value = true;
    platform.saving!.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(CouiEditDialog), findsNothing);
    expect(platform.accountList[2].credential, isEmpty);
    expect(find.text('已锁定'), findsNWidgets(4));
  });

  testWidgets('确认框等待期间账号被同步替换，旧确认不会清除新账号', (tester) async {
    platform.accountList[0] = platform.accountList[0].copyWith(isActive: true, credential: 'stored');
    await open(tester);
    await tap(tester, row(Constant.kBiliBili));
    await tap(tester, find.text('退出登录'));
    platform.accountList[0] = platform.accountList[0].copyWith(credential: 'changed', userName: '更新后的账号');
    await tester.pumpAndSettle();
    await tap(tester, find.text('退出'));
    await finishToast(tester);
    expect(platform.logouts, 0);
    expect(find.text('更新后的账号'), findsOneWidget);
  });
}
