import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_core/simple_live_core.dart';

class _Offline implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancel) async {
    final status = options.extra['status'] as int?;
    if (status == null) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'private-message',
        error: StateError('private-cause'),
        stackTrace: StackTrace.fromString('#0 private-stack (private-source:1:2)'),
      );
    }
    return ResponseBody.fromString('private-response', status, headers: {
      'set-cookie': ['session=private-session'],
      'location': ['https://example.invalid/?code=private-redirect'],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _MemoryLog extends LogOutput {
  final events = <LogEvent>[];

  @override
  void output(OutputEvent event) => events.add(event.origin);
}

void main() {
  late Dio dio;
  final messages = <String>[];

  setUp(() {
    final enabled = CoreLog.enableLog;
    final mode = CoreLog.requestLogType;
    final onPrint = CoreLog.onPrintLog;
    final logger = CoreLog.logger;
    addTearDown(() {
      CoreLog.enableLog = enabled;
      CoreLog.requestLogType = mode;
      CoreLog.onPrintLog = onPrint;
      CoreLog.logger = logger;
      dio.close(force: true);
    });
    dio = Dio()..httpClientAdapter = _Offline();
    dio.interceptors.add(CustomInterceptor());
    messages.clear();
    CoreLog.enableLog = true;
    CoreLog.onPrintLog = (_, message) => messages.add(message);
  });

  Future<Response<String>> request(int? status) => dio.post<String>(
        'https://example.invalid/private-path?raw=private-query',
        queryParameters: {'code': 'private-code'},
        data: {'password': 'private-body'},
        options: Options(
          extra: {'status': status},
          headers: {
            'Cookie': 'session=private-cookie',
            'Authorization': 'Bearer private-bearer',
            'X-Other': 'private-custom',
          },
          responseType: ResponseType.plain,
          followRedirects: false,
        ),
      );

  for (final (enabled, mode) in [
    (false, RequestLogType.all),
    (true, RequestLogType.none),
    (true, RequestLogType.short),
    (true, RequestLogType.all),
  ]) {
    test('HTTP 日志开关 $enabled，$mode 只记录允许的摘要', () async {
      CoreLog.enableLog = enabled;
      CoreLog.requestLogType = mode;
      for (final status in [200, 403, null]) {
        messages.clear();
        if (status == 200) {
          final reply = await request(status);
          expect(reply.data, 'private-response');
          expect(reply.headers.value('set-cookie'), contains('private-session'));
        } else {
          await expectLater(
              request(status), throwsA(isA<DioException>().having((e) => e.response?.statusCode, 'status', status)));
        }
        if (!enabled || mode == RequestLogType.none) {
          expect(messages, isEmpty);
          continue;
        }
        expect(messages.join('\n'), isNot(contains('private-')));
        expect(messages, hasLength(mode == RequestLogType.all ? 2 : 1));
        if (mode == RequestLogType.all) expect(messages.first, '[HTTP] POST example.invalid');
        expect(messages.last,
            matches(RegExp(r'^\[HTTP[^\]]*\] POST example\.invalid ' + (status?.toString() ?? '-') + r' \d+ms$')));
      }
    });
  }

  test('核心日志未注册应用回调时也不传递异常原文或外部堆栈', () async {
    final sink = _MemoryLog();
    final logger = Logger(output: sink, printer: SimplePrinter(), filter: ProductionFilter());
    addTearDown(logger.close);
    CoreLog.logger = logger;
    CoreLog.requestLogType = RequestLogType.short;
    CoreLog.onPrintLog = null;
    await expectLater(
        request(null), throwsA(isA<DioException>().having((e) => e.message, 'message', 'private-message')));
    final event = sink.events.singleWhere((entry) => entry.level == Level.error);
    expect([event.message, event.error, event.stackTrace].join('\n'), isNot(contains('private-')));
  });

  test('账号和扫码结果的字符串表示不包含登录凭据或平台原文', () {
    final account = Account(id: '1', siteId: 'douyu', credential: 'private-credential', createdAt: 0, updatedAt: 0);
    final info = AccountInfo(
        uid: 'private-uid', name: 'private-name', avatar: 'private-avatar', credential: 'private-credential');
    final code = QRCode(key: 'private-key', url: 'private-url');
    final poll = QRPollResult(status: QRStatus.scanned, credential: 'private-credential', message: 'private-message');
    for (final model in [account, info, code, poll]) {
      expect(model.toString(), isNot(contains('private-')));
    }
  });
}
