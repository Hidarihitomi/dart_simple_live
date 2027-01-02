import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPicker;
import 'package:flutter/rendering.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/coui/coui_duration_picker.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_app/widgets/coui/coui_toast.dart';

Future<void> _screen(WidgetTester tester, Size size, double scale) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  tearDown(() => Get.reset());

  for (final size in [const Size(180, 320), const Size(240, 200), const Size(320, 320)]) {
    for (final scale in [2.0, 3.5]) {
      testWidgets('duration presets and confirmation remain reachable at $size x$scale', (tester) async {
        Get.testMode = true;
        await _screen(tester, size, scale);
        await tester.pumpWidget(GetMaterialApp(
          theme: CouiTheme.build(brightness: Brightness.dark),
          home: const Scaffold(),
        ));
        final result = pickDuration(title: '倒计时时长', minutes: 0);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '确定')).onPressed, isNull);
        await tester.ensureVisible(find.text('90分钟'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('90分钟'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('请至少选择 1 分钟'), findsNothing);
        final wheels = tester.widgetList<CupertinoPicker>(find.byType(CupertinoPicker)).toList();
        expect(wheels[0].scrollController!.selectedItem, 1);
        expect(wheels[1].scrollController!.selectedItem, 30);
        await tester.ensureVisible(find.text('确定'));
        await tester.pumpAndSettle();
        expect(find.text('确定').hitTestable(), findsOneWidget);
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();
        expect(await result, 90);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('duration wheel state survives keyboard/landscape and cancellation does not commit', (tester) async {
    Get.testMode = true;
    await _screen(tester, const Size(320, 640), 2);
    await tester.pumpWidget(GetMaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: const Scaffold(),
    ));
    final result = pickDuration(title: '自动刷新间隔', minutes: 5, refresh: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('15分钟'));
    await tester.pumpAndSettle();
    final initialWheels = tester.widgetList<CupertinoPicker>(find.byType(CupertinoPicker)).toList();
    initialWheels[1].scrollController!.jumpToItem(42);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(640, 200);
    tester.view.viewInsets = const FakeViewPadding(bottom: 80);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final wheels = tester.widgetList<CupertinoPicker>(find.byType(CupertinoPicker)).toList();
    expect(wheels[1].scrollController!.selectedItem, 42);
    await tester.ensureVisible(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('取消')).dy, lessThanOrEqualTo(120));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
  });

  for (final keyboard in [0.0, 120.0]) {
    for (final scale in [2.0, 3.5]) {
      testWidgets('toast fits real x$scale text with keyboard $keyboard', (tester) async {
        await _screen(tester, const Size(320, 320), scale);
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pumpWidget(MaterialApp(
          theme: CouiTheme.build(brightness: Brightness.dark),
          builder: FlutterSmartDialog.init(toastBuilder: CouiToast.new),
          home: const Scaffold(),
        ));
        await tester.pumpAndSettle();
        // Dismissal waits for an animation timer AND a post-frame callback.
        // Pump both before awaiting it, including when an assertion fails.
        Future<void> dismissToasts() async {
          final dismissed = SmartDialog.dismiss(status: SmartStatus.allToast);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await tester.pump();
          await dismissed;
          await tester.pumpAndSettle();
        }

        try {
          expect(SmartDialog.config.toast.isExist, isFalse);
          SmartDialog.showToast('保存成功', displayTime: const Duration(seconds: 30));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final text = find.text('保存成功');
          expect(text, findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(text);
          expect(paragraph.textScaler.scale(14), closeTo(14 * scale, .001));
          expect(tester.widget<Text>(text).style!.fontSize, 14);
          expect(paragraph.didExceedMaxLines, isFalse);
          final natural = TextPainter(
            text: paragraph.text,
            textDirection: TextDirection.ltr,
            textScaler: paragraph.textScaler,
            maxLines: paragraph.maxLines,
          )..layout(maxWidth: paragraph.size.width);
          expect(paragraph.size.height, greaterThanOrEqualTo(natural.height),
              reason: 'The visible toast must fit its scaled text');
          natural.dispose();
          final rect = tester.getRect(text);
          expect(rect.top, greaterThanOrEqualTo(0));
          expect(rect.bottom, lessThanOrEqualTo(320 - keyboard));
          final panel = tester.getRect(find.descendant(of: find.byType(CouiToast), matching: find.byType(Material)));
          expect(panel.contains(rect.topLeft), isTrue);
          expect(panel.contains(rect.bottomRight - const Offset(.01, .01)), isTrue);
          expect(panel.bottom, closeTo(320 - keyboard - (keyboard > 0 ? 12 : 24), .01),
              reason: 'The keyboard inset must only be applied once');
        } finally {
          await dismissToasts();
        }
        expect(find.byType(CouiToast), findsNothing);
        expect(SmartDialog.config.toast.isExist, isFalse);
      });
    }
  }

  testWidgets('surface keeps its contour, padding and descendant interaction', (tester) async {
    await _screen(tester, const Size(180, 200), 3.5);
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: Scaffold(
        body: SingleChildScrollView(
          child: CouiSurface(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 12, 4),
            radius: 28,
            child: InkWell(onTap: () => taps++, child: const Text('设置')),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    final material =
        tester.widget<Material>(find.descendant(of: find.byType(CouiSurface), matching: find.byType(Material)));
    expect(material.clipBehavior, Clip.antiAlias);
    expect((material.shape! as RoundedSuperellipseBorder).borderRadius, BorderRadius.circular(28));
    await tester.tap(find.text('设置'));
    expect(taps, 1);
  });

  testWidgets('short sheet retains a labelled dismiss control at 200dp height', (tester) async {
    await _screen(tester, const Size(240, 200), 3.5);
    await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: const Scaffold(),
    ));
    final context = tester.element(find.byType(Scaffold));
    final result = showCouiBottomSheet<void>(context, title: '登录选项', wrapContent: true, child: const Text('手动登录'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(CloseButton).hitTestable(), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await result;
    expect(find.byType(CouiBottomSheet), findsNothing);
  });

  for (final (size, scale) in [(const Size(240, 200), 3.5), (const Size(480, 110), 1.5)]) {
    testWidgets('short sheet footer can confirm and dismiss at $size x$scale', (tester) async {
      await _screen(tester, size, scale);
      await tester.pumpWidget(MaterialApp(
        theme: CouiTheme.build(brightness: Brightness.light),
        home: const Scaffold(),
      ));
      final context = tester.element(find.byType(Scaffold));
      Future<bool?> open() => showCouiBottomSheet<bool>(
            context,
            title: '登录选项',
            wrapContent: true,
            footer: Builder(
              builder: (sheetContext) => FilledButton(
                onPressed: () => Navigator.of(sheetContext).pop(true),
                child: const Text('确定'),
              ),
            ),
            child: const Text('手动登录'),
          );
      final confirmed = open();
      await tester.pumpAndSettle();
      expect(find.text('确定').hitTestable(), findsOneWidget);
      expect(find.byType(CloseButton).hitTestable(), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(await confirmed, isTrue);

      final dismissed = open();
      await tester.pumpAndSettle();
      final close = find.byType(CloseButton);
      expect(close.hitTestable(), findsOneWidget);
      final closeContext = tester.element(close);
      expect(find.byTooltip(MaterialLocalizations.of(closeContext).closeButtonTooltip), findsOneWidget);
      final rect = tester.getRect(close);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(size.height));
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(await dismissed, isNull);
      expect(find.byType(CouiBottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
