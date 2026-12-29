import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/models/db/history.dart';
import 'package:simple_live_app/modules/mine/history/history_controller.dart';
import 'package:simple_live_app/modules/mine/history/history_page.dart';
import 'package:simple_live_app/services/history_service.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _History extends HistoryService {
  final write = Completer<void>();
  final entries = [
    History(id: 'old_1', roomId: '1', siteId: 'old', userName: '旧平台主播', face: '', updateTime: DateTime(2022, 1, 1))
  ];
  int attempts = 0;
  @override
  List<History> getHistories() => entries.toList();
  @override
  Future<void> delHistory(String id) async {
    attempts++;
    await write.future;
    entries.removeWhere((item) => item.id == id);
  }
}

class _Controller extends HistoryController {
  Object? error;
  @override
  void handleError(Object exception, {bool showPageError = false}) {
    error = exception;
  }
}

void main() {
  for (final fail in [true, false]) {
    testWidgets('不支持的平台仍能显示，侧滑删除等待写入，${fail ? '失败时恢复' : '成功后移除'}', (tester) async {
      Get.testMode = true;
      addTearDown(() => Get.reset());
      final service = _History();
      Get.put<HistoryService>(service);
      final controller = _Controller();
      Get.put<HistoryController>(controller);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(280, 500);
      addTearDown(tester.view.reset);
      await tester
          .pumpWidget(GetMaterialApp(home: const HistoryPage(), theme: CouiTheme.build(brightness: Brightness.light)));
      await tester.pumpAndSettle();
      expect(find.text('平台已不可用'), findsOneWidget);
      expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNull);
      await tester.longPress(find.text('旧平台主播'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(service.attempts, 0);
      await tester.drag(find.byType(Dismissible), const Offset(-240, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(service.attempts, 1);
      expect(controller.list, hasLength(1));
      if (fail) {
        service.write.completeError(StateError('write failed'));
      } else {
        service.write.complete();
      }
      await tester.pumpAndSettle();
      expect(controller.pageEmpty.value, !fail);
      expect(controller.list, hasLength(fail ? 1 : 0));
      expect(find.text('旧平台主播').hitTestable(), fail ? findsOneWidget : findsNothing);
      expect(controller.error, fail ? isA<StateError>() : isNull);
      expect(tester.takeException(), isNull);
    });
  }
}
