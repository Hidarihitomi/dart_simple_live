import 'package:dio/dio.dart';

import 'core_log.dart';

/// Login redirects, media requests and errors can all include account data.
/// Keep diagnostics limited to method, host, response status and elapsed time.
class CustomInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra['ts'] = DateTime.now().millisecondsSinceEpoch;
    if (CoreLog.requestLogType == RequestLogType.all) {
      CoreLog.i('[HTTP] ${options.method} ${options.uri.host}');
    }
    super.onRequest(options, handler);
  }

  String _summary(RequestOptions options, int? status) {
    final start = options.extra['ts'];
    final elapsed = start is int ? DateTime.now().millisecondsSinceEpoch - start : 0;
    return '${options.method} ${options.uri.host} ${status ?? '-'} ${elapsed}ms';
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (CoreLog.requestLogType != RequestLogType.none) {
      CoreLog.e('[HTTP ${err.type}] ${_summary(err.requestOptions, err.response?.statusCode)}', StackTrace.empty);
    }
    super.onError(err, handler);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (CoreLog.requestLogType != RequestLogType.none) {
      CoreLog.i('[HTTP] ${_summary(response.requestOptions, response.statusCode)}');
    }
    super.onResponse(response, handler);
  }
}
