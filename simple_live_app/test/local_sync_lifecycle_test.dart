import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/models/sync_client_info_model.dart';
import 'package:simple_live_app/modules/sync/local_sync/local_sync_controller.dart';
import 'package:simple_live_app/requests/sync_client_request.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/sync_service.dart';

class _Requests extends SyncClientRequest {
  final pending = <Completer<SyncClientInfoModel>>[];
  @override
  Future<SyncClientInfoModel> getClientInfo(SyncClinet client) {
    final result = Completer<SyncClientInfoModel>();
    pending.add(result);
    return result.future;
  }
}

class _Service extends SyncService {
  // Avoid opening real UDP/HTTP sockets in lifecycle widget tests.
  @override
  // ignore: must_call_super
  void onInit() {}
  @override
  void onClose() {}
  @override
  void refreshClients() {}
}

SyncClinet _client(String name) => SyncClinet(id: name, name: name, address: '127.0.0.1', port: 1234, type: 'test');
SyncClientInfoModel _info() =>
    SyncClientInfoModel(name: 'test', version: '1', address: '127.0.0.1', port: 1234, type: 'test');

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

Future<void> _host(WidgetTester tester, List<String> navigated) async {
  await tester.pumpWidget(GetMaterialApp(
    navigatorObservers: [FlutterSmartDialog.observer],
    builder: FlutterSmartDialog.init(),
    home: const Scaffold(body: Text('home')),
    getPages: [
      GetPage(
          name: RoutePath.kLocalSyncDevice,
          page: () {
            navigated.add((Get.arguments['client'] as SyncClinet).name);
            return const Scaffold(body: Text('device'));
          }),
      GetPage(name: RoutePath.kSyncScan, page: () => const Scaffold(body: Text('scan'))),
    ],
  ));
  await _pump(tester);
  addTearDown(() async {
    SmartDialog.dismiss(status: SmartStatus.allDialog);
    SmartDialog.dismiss(status: SmartStatus.allToast);
    await _pump(tester);
    await tester.pump(const Duration(seconds: 4));
  });
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  for (final failure in [false, true]) {
    testWidgets('closed controller ignores late ${failure ? 'failure' : 'success'} and preserves foreign dialog',
        (tester) async {
      final routes = <String>[];
      await _host(tester, routes);
      final requests = _Requests();
      final controller = LocalSyncController(null)..request = requests;
      controller.connectClient(_client('closed'));
      await _pump(tester);
      controller.onClose();
      await _pump(tester);
      SmartDialog.show(
          tag: 'foreign', animationTime: Duration.zero, builder: (_) => const Card(child: Text('foreign')));
      await _pump(tester);
      if (failure) {
        requests.pending.single.completeError(StateError('late failure'));
      } else {
        requests.pending.single.complete(_info());
      }
      await _pump(tester);
      expect(routes, isEmpty);
      expect(find.textContaining('连接失败'), findsNothing);
      expect(SmartDialog.checkExist(tag: 'foreign'), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('latest request alone navigates and its dialog closes before route returns', (tester) async {
    final routes = <String>[];
    await _host(tester, routes);
    final requests = _Requests();
    final controller = LocalSyncController(null)..request = requests;
    controller.connectClient(_client('old'));
    await _pump(tester);
    controller.connectClient(_client('new'));
    await _pump(tester);
    requests.pending[1].complete(_info());
    await _pump(tester);
    expect(routes, ['new']);
    expect(find.text('连接中...'), findsNothing);
    SmartDialog.show(tag: 'foreign', animationTime: Duration.zero, builder: (_) => const Card(child: Text('foreign')));
    await _pump(tester);
    requests.pending[0].complete(_info());
    await _pump(tester);
    expect(routes, ['new']);
    expect(SmartDialog.checkExist(tag: 'foreign'), isTrue);
    controller.onClose();
  });

  testWidgets('stale failure cannot toast or dismiss the newer pending request', (tester) async {
    final routes = <String>[];
    await _host(tester, routes);
    final requests = _Requests();
    final controller = LocalSyncController(null)..request = requests;
    controller.connectClient(_client('old'));
    await _pump(tester);
    controller.connectClient(_client('new'));
    await _pump(tester);
    requests.pending[0].completeError(StateError('stale'));
    await _pump(tester);
    expect(find.textContaining('连接失败'), findsNothing);
    expect(find.text('连接中...'), findsOneWidget);
    requests.pending[1].completeError(StateError('active'));
    await _pump(tester);
    expect(find.textContaining('连接失败:'), findsOneWidget);
    expect(find.text('连接中...'), findsNothing);
    expect(routes, isEmpty);
    controller.onClose();
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('stale success while latest is pending cannot navigate or close its dialog', (tester) async {
    final routes = <String>[];
    await _host(tester, routes);
    final requests = _Requests();
    final controller = LocalSyncController(null)..request = requests;
    controller.connectClient(_client('old'));
    await _pump(tester);
    controller.connectClient(_client('new'));
    await _pump(tester);
    requests.pending[0].complete(_info());
    await _pump(tester);
    expect(routes, isEmpty);
    expect(find.text('连接中...'), findsOneWidget);
    requests.pending[1].complete(_info());
    await _pump(tester);
    expect(routes, ['new']);
    expect(find.text('连接中...'), findsNothing);
    controller.onClose();
  });

  testWidgets('closing one controller preserves another instance loading dialog', (tester) async {
    await _host(tester, []);
    final firstRequests = _Requests();
    final secondRequests = _Requests();
    final first = LocalSyncController(null)..request = firstRequests;
    final second = LocalSyncController(null)..request = secondRequests;
    first.connectClient(_client('first'));
    await _pump(tester);
    second.connectClient(_client('second'));
    await _pump(tester);
    first.onClose();
    await _pump(tester);
    expect(find.text('连接中...'), findsOneWidget);
    second.onClose();
    firstRequests.pending.single.complete(_info());
    secondRequests.pending.single.complete(_info());
    await _pump(tester);
    expect(find.text('连接中...'), findsNothing);
  });

  testWidgets('deferred init is cancelled on close and input controller is disposed', (tester) async {
    await _host(tester, []);
    Get.put<SyncService>(_Service());
    final requests = _Requests();
    final controller = LocalSyncController('127.0.0.1')..request = requests;
    controller.onInit();
    final input = controller.addressController;
    controller.onClose();
    await _pump(tester);
    controller.initConnect();
    controller.connect();
    expect(requests.pending, isEmpty);
    expect(() => input.addListener(() {}), throwsFlutterError);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scanner result arriving after close cannot update disposed input or show picker', (tester) async {
    final routes = <String>[];
    await _host(tester, routes);
    final controller = LocalSyncController(null);
    controller.toScanQr();
    await _pump(tester);
    controller.onClose();
    Get.back(result: '127.0.0.1;127.0.0.2');
    await _pump(tester);
    expect(find.text('请选择地址'), findsNothing);
    expect(find.text('扫描到多个地址，请选择一个连接'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
