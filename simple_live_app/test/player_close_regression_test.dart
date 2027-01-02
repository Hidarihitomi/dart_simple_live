import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';

class _Player extends Fake implements Player {
  int disposals = 0;
  bool fail = false;

  @override
  Future<void> dispose() async {
    disposals++;
    if (fail) throw StateError('dispose failed');
  }
}

class _Controller extends PlayerController {
  final _player = _Player();
  @override
  _Player get player => _player;
  final reset = Completer<void>();

  @override
  Future<void> resetSystem() => reset.future;
}

void main() {
  testWidgets('退出时系统设置恢复未完成也应释放播放器', (tester) async {
    final controller = _Controller();
    controller.onClose();
    await tester.pump();
    final earlyDisposals = controller.player.disposals;
    controller.reset.complete();
    await tester.pump();
    expect(earlyDisposals, 1);
    expect(controller.player.disposals, 1);
  });

  testWidgets('系统恢复失败不能跳过播放器释放或抛出未处理异常', (tester) async {
    final controller = _Controller();
    controller.onClose();
    controller.reset.completeError(StateError('reset failed'));
    await tester.pump();
    expect(controller.player.disposals, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('播放器异步释放失败不会泄漏异常', (tester) async {
    final controller = _Controller();
    controller.player.fail = true;
    controller.onClose();
    controller.reset.complete();
    await tester.pump();
    expect(controller.player.disposals, 1);
    expect(tester.takeException(), isNull);
  });
}
