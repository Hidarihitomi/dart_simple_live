import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/modules/follow_user/follow_text_dialog.dart';
import 'package:simple_live_app/widgets/coui/coui_dialog.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

Future<void> _app(WidgetTester tester, Size size, Future<Object?> Function(MethodCall) handler) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  await tester.pumpWidget(GetMaterialApp(
    theme: CouiTheme.build(brightness: Brightness.dark),
    builder: (context, child) =>
        MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)), child: child!),
    home: const Scaffold(body: Text('关注设置')),
  ));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => Get.reset());

  testWidgets('小横屏导出可选择且只读，复制保持原文', (tester) async {
    String? copied;
    await _app(tester, const Size(480, 212), (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'] as String;
      return null;
    });
    final content = jsonEncode(['测试内容' * 80]);
    final result = showCouiDialog<bool>(FollowTextDialog.exportText(content));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.readOnly, isTrue);
    expect(field.enableInteractiveSelection, isTrue);
    expect(field.controller!.text, content);
    await tester.ensureVisible(find.text('复制'));
    await tester.tap(find.text('复制'));
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(copied, content);
    expect(tester.takeException(), isNull);
  });

  testWidgets('键盘弹出时可滚动导入，失败保留内容，重复确认只提交一次', (tester) async {
    await _app(
        tester, const Size(280, 440), (call) async => call.method == 'Clipboard.getData' ? {'text': 'bad'} : null);
    final saved = Completer<void>();
    final received = <String>[];
    final result = showCouiDialog<bool>(FollowTextDialog.importText(onImport: (input) async {
      received.add(input);
      if (input == 'bad') throw const FormatException();
      await saved.future;
    }));
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    await tester.enterText(input, '  ');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('导入'));
    expect(received, isEmpty);
    expect(find.text('内容为空'), findsOneWidget);
    await tap(find.byTooltip('粘贴'));
    await tap(find.text('导入'));
    expect(received, ['bad']);
    expect(find.textContaining('导入失败'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, 'bad');
    await tester.enterText(input, '[]');
    await tester.ensureVisible(find.text('导入'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(received, ['bad', '[]']);
    saved.complete();
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(find.text('关注设置'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('关闭面板后才返回的剪贴板结果不影响下一页面', (tester) async {
    final clipboard = Completer<Object?>();
    await _app(
        tester, const Size(360, 640), (call) async => call.method == 'Clipboard.getData' ? clipboard.future : null);
    final result = showCouiDialog<bool>(FollowTextDialog.importText(onImport: (_) async => fail('意外导入')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('粘贴'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    clipboard.complete({'text': '[]'});
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(find.text('关注设置'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
