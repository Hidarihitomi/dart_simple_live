import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:signalr_netcore/signalr_client.dart';
import 'package:simple_live_app/app/custom_throttle.dart';
import 'package:simple_live_app/modules/live_room/player/player_controller.dart';
import 'package:simple_live_app/modules/sync/remote_sync/room/remote_sync_room_controller.dart';
import 'package:simple_live_app/services/signalr_service.dart';
import 'package:volume_controller/volume_controller.dart';

class _Volume extends Fake implements VolumeController {
  final firstWrite = Completer<void>();
  final writes = <double>[];

  @override
  Future<void> setVolume(double volume) {
    writes.add(volume);
    return writes.length == 1 ? firstWrite.future : Future.value();
  }
}

class _Player extends PlayerController {
  final volume = _Volume();
  @override
  VolumeController get volumeController => volume;
}

class _Hub extends Fake implements HubConnection {
  final starting = Completer<void>();
  final handlers = <String, MethodInvocationFunc>{};
  late ClosedCallback closed;
  late ReconnectedCallback reconnected;
  int stops = 0;
  bool failStop = false;

  @override
  Future<void> start() => starting.future;
  @override
  Future<void> stop() async {
    stops++;
    closed();
    if (failStop) throw StateError('stop failed');
  }

  @override
  void onclose(ClosedCallback callback) => closed = callback;
  @override
  void onreconnected(ReconnectedCallback callback) => reconnected = callback;
  @override
  void on(String methodName, MethodInvocationFunc newMethod) => handlers[methodName] = newMethod;

  void lateEvents() {
    closed();
    reconnected(connectionId: 'stale');
    for (final name in ['onFavoriteReceived', 'onHistoryReceived', 'onShieldWordReceived', 'onBiliAccountReceived']) {
      handlers[name]!([true, 'payload']);
    }
    handlers['onRoomDestroyed']!(['room']);
    handlers['onUserUpdated']!([<Object>[]]);
  }
}

class _RoomService extends SignalRService {
  final creation = Completer<Resp<String>>();
  final joining = Completer<Resp>();
  final connecting = Completer<void>();
  int creates = 0;
  int joins = 0;

  @override
  Future<void> connect() => connecting.future;
  @override
  Future<Resp<String>> createRoom() {
    creates++;
    return creation.future;
  }

  @override
  Future<Resp> joinRoom(String roomId) {
    joins++;
    return joining.future;
  }
}

void main() {
  testWidgets('normal gesture end flushes the latest volume after the real active platform Future', (tester) async {
    final player = _Player();
    player.throttle = DelayedThrottle(200);
    player.verStartPosition = 0;
    player.verticalDragging = true;
    player.showGestureTip.value = true;
    player.setGestureVolume(-0.25);
    player.setGestureVolume(-0.50);
    player.setGestureVolume(-0.75);
    expect(player.volume.writes, [0.25]);
    final ending = player.onVerticalDragEnd(DragEndDetails());
    expect(player.verticalDragging, isFalse);
    expect(player.throttle, isNull);
    await tester.pump(const Duration(milliseconds: 250));
    expect(player.volume.writes, [0.25], reason: 'tail must not race the active platform write');
    player.volume.firstWrite.complete();
    await tester.pump();
    await ending;
    expect(player.volume.writes, [0.25, 0.75]);
    await tester.pump(const Duration(seconds: 1));
    expect(player.volume.writes, [0.25, 0.75]);
  });

  testWidgets('音量首次写入失败后仍提交最后一次拖动值', (tester) async {
    final player = _Player()..throttle = DelayedThrottle(200);
    player.setGestureVolume(-0.25);
    player.setGestureVolume(-0.75);
    player.volume.firstWrite.completeError(StateError('volume unavailable'));
    await tester.pump();
    await player.onVerticalDragEnd(DragEndDetails());
    expect(player.volume.writes, [0.25, 0.75]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gesture cancel discards queued volume even when a platform call completes late', (tester) async {
    final player = _Player();
    player.throttle = DelayedThrottle(200);
    player.setGestureVolume(-0.25);
    player.setGestureVolume(-0.75);
    player.cancelVerticalDrag();
    player.volume.firstWrite.complete();
    await tester.pump(const Duration(seconds: 1));
    expect(player.volume.writes, [0.25]);
  });

  testWidgets('controller cleanup also discards a tail already waiting in normal-end flush', (tester) async {
    final player = _Player();
    player.throttle = DelayedThrottle(200);
    player.setGestureVolume(-0.25);
    player.setGestureVolume(-0.75);
    final ending = player.onVerticalDragEnd(DragEndDetails());
    player.cancelVerticalDrag();
    player.volume.firstWrite.complete();
    await tester.pump();
    await ending;
    await tester.pump(const Duration(seconds: 1));
    expect(player.volume.writes, [0.25]);
  });

  testWidgets('throttle retains only the latest tail and flush cancels the cooldown timer', (tester) async {
    final values = <int>[];
    final throttle = DelayedThrottle(200);
    throttle.invoke(() async => values.add(1));
    await tester.pump();
    throttle.invoke(() async => values.add(2));
    throttle.invoke(() async => values.add(3));
    await throttle.flush();
    expect(values, [1, 3]);
    throttle.invoke(() async => values.add(4));
    await tester.pump(const Duration(seconds: 1));
    expect(values, [1, 3]);
  });

  testWidgets('disposed throttle cannot flush a pending tail', (tester) async {
    final pending = Completer<void>();
    final values = <int>[];
    final throttle = DelayedThrottle(200);
    throttle.invoke(() => pending.future);
    throttle.invoke(() async => values.add(1));
    final flushing = throttle.flush();
    throttle.dispose();
    pending.complete();
    await tester.pump();
    await flushing;
    expect(values, isEmpty);
  });

  test('SignalR dispose ignores close, reconnect and all business callbacks after closure', () async {
    final hub = _Hub()..starting.complete();
    final service = SignalRService(connectionFactory: () => hub);
    final states = <SignalRConnectionState>[];
    final business = <Object>[];
    service.stateStream.listen(states.add);
    service.onFavoriteStream.listen(business.add);
    service.onHistoryStream.listen(business.add);
    service.onShieldWordStream.listen(business.add);
    service.onBiliAccountStream.listen(business.add);
    service.onRoomDestroyedStream.listen(business.add);
    service.onRoomUserUpdatedStream.listen(business.add);
    await service.connect();
    await Future<void>.delayed(Duration.zero);
    expect(states, [SignalRConnectionState.connected]);
    final disposal = service.dispose();
    expect(identical(disposal, service.dispose()), isTrue);
    await disposal;
    hub.lateEvents();
    await service.disconnect();
    await service.connect();
    await Future<void>.delayed(Duration.zero);
    expect(states, [SignalRConnectionState.connected]);
    expect(business, isEmpty);
    expect(hub.stops, 1);
    expect(service.state, SignalRConnectionState.disconnected);
    await expectLater(service.joinRoom('room'), throwsException);
  });

  for (final failStart in [false, true]) {
    test('SignalR safely stops a late ${failStart ? 'failed' : 'successful'} start after disposal', () async {
      final hub = _Hub()..failStop = true;
      final service = SignalRService(connectionFactory: () => hub);
      final events = <SignalRConnectionState>[];
      service.stateStream.listen(events.add);
      final connecting = service.connect();
      final disposing = service.dispose();
      hub.lateEvents();
      if (failStart) {
        hub.starting.completeError(StateError('late start failure'));
      } else {
        hub.starting.complete();
      }
      await connecting;
      await disposing;
      expect(events, isEmpty);
      expect(hub.stops, 2, reason: 'a late start must also be stopped');
      expect(service.hubConnection, isNull);
    });
  }

  for (final create in [true, false]) {
    for (final outcome in ['success', 'failure', 'exception']) {
      testWidgets('closed room ignores late ${create ? 'create' : 'join'} $outcome without popping another route',
          (tester) async {
        Get.testMode = true;
        addTearDown(() => Get.reset());
        await tester.pumpWidget(const GetMaterialApp(home: Scaffold(body: Text('home'))));
        unawaited(Get.to<void>(() => const Scaffold(body: Text('new page')), routeName: '/new'));
        await tester.pumpAndSettle();
        final service = _RoomService();
        final room = RemoteSyncRoomController(create ? '' : 'old', signalR: service);
        final request = create ? room.createRoom() : room.joinRoom('old');
        room.onClose();
        if (create) {
          if (outcome == 'exception') {
            service.creation.completeError(StateError('late create error'));
          } else {
            service.creation.complete(Resp(outcome == 'success', 'failed', 'late-id'));
          }
        } else {
          if (outcome == 'exception') {
            service.joining.completeError(StateError('late join error'));
          } else {
            service.joining.complete(Resp(outcome == 'success', 'failed', null));
          }
        }
        await request;
        await tester.pump(const Duration(seconds: 601));
        expect(room.currentRoomId.value, create ? '--' : 'old');
        expect(room.countDown.value, 600);
        expect(Get.currentRoute, '/new');
        expect(find.text('new page'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final fail in [false, true]) {
    test('closed room ignores late ${fail ? 'failed' : 'successful'} connection', () async {
      final service = _RoomService();
      final room = RemoteSyncRoomController('', signalR: service);
      final connecting = room.connect();
      room.onClose();
      if (fail) {
        service.connecting.completeError(StateError('late connect failure'));
      } else {
        service.state = SignalRConnectionState.connected;
        service.connecting.complete();
      }
      await connecting;
      expect(service.creates, 0);
      expect(service.joins, 0);
    });
  }
}
