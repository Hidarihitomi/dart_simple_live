import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/mine/account/qr_login/qr_login_controller.dart';
import 'package:simple_live_app/modules/mine/account/qr_login/qr_login_page.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _OfflineController extends Fake implements QRLoginController {
  @override
  final site = Sites.allSites.values.first;
  @override
  final qrStatus = QRStatus.unscanned.obs;
  @override
  final qrcodeUrl = 'slive-offline-demo'.obs;
  @override
  Timer? timer;
  int retries = 0;
  @override
  void loadQRCode() => retries++;
}

class _LoginPage extends QRLoginPage {
  const _LoginPage(this.controller);
  @override
  final QRLoginController controller;
}

Future<_OfflineController> _open(WidgetTester tester, Size size, Brightness brightness) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final controller = _OfflineController();
  await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: brightness),
      home: MediaQuery(
        data: MediaQueryData(
            size: size, textScaler: const TextScaler.linear(1.3), padding: const EdgeInsets.only(top: 20, bottom: 20)),
        child: _LoginPage(controller),
      )));
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  for (final size in [const Size(640, 280), const Size(240, 520)]) {
    testWidgets('扫码登录 $size 码面完整且确认提示始终可见', (tester) async {
      final controller = await _open(tester, size, size.width > size.height ? Brightness.dark : Brightness.light);
      for (final status in [QRStatus.unscanned, QRStatus.scanned]) {
        controller.qrStatus.value = status;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final code = tester.getRect(find.byType(QrImageView));
        expect(code.width, code.height);
        expect(code.width, greaterThanOrEqualTo(140));
        expect(code.bottom, lessThanOrEqualTo(size.height - 20));
        expect(code.top, greaterThanOrEqualTo(76));
        expect(tester.widget<QrImageView>(find.byType(QrImageView)).backgroundColor, Colors.white);
        final prompt = find.textContaining(status == QRStatus.scanned ? '确认登录' : '扫描二维码登录');
        expect(tester.getBottomLeft(prompt).dy, lessThanOrEqualTo(size.height - 20));
        expect(prompt.hitTestable(), findsOneWidget);
        if (status == QRStatus.scanned) expect(find.textContaining('扫描二维码登录'), findsNothing);
      }
      expect(controller.retries, 0);
    });
  }
  testWidgets('短横屏下加载、失败、过期不显示旧二维码，重试和刷新保留原有行为', (tester) async {
    final controller = await _open(tester, const Size(600, 260), Brightness.dark);
    controller.qrStatus.value = QRStatus.loading;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    for (final status in [QRStatus.failed, QRStatus.expired]) {
      controller.qrStatus.value = status;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.textContaining('扫描二维码登录'), findsNothing);
      final button = find.text(status == QRStatus.failed ? '重试' : '刷新二维码');
      expect(button.hitTestable(), findsOneWidget);
      if (status == QRStatus.expired) controller.timer = Timer(const Duration(seconds: 30), () {});
      await tester.tap(button);
      await tester.pumpAndSettle();
      if (status == QRStatus.expired) expect(controller.timer!.isActive, isFalse);
    }
    expect(controller.retries, 2);
  });
}
