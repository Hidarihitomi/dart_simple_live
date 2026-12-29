import 'package:logger/logger.dart';

enum RequestLogType {
  /// 记录请求开始和结果，仅含方法、主机、状态和耗时
  all,

  /// 仅记录结果摘要
  short,

  /// 不输出请求信息
  none,
}

class CoreLog {
  /// 是否启用日志
  static bool enableLog = true;

  /// 请求日志模式
  static RequestLogType requestLogType = RequestLogType.all;

  static Function(Level, String)? onPrintLog;
  static Logger logger = Logger(
    printer: PrettyPrinter(
      methodCount: 0,
      errorMethodCount: 8,
      lineLength: 120,
      colors: true,
      printEmojis: true,
    ),
  );

  static void d(String message) {
    if (!enableLog) {
      return;
    }
    onPrintLog?.call(Level.debug, message);
    if (onPrintLog == null) {
      logger.d("${DateTime.now().toString()}\n$message");
    }
  }

  static void i(String message) {
    if (!enableLog) {
      return;
    }
    onPrintLog?.call(Level.info, message);
    if (onPrintLog == null) {
      logger.i("${DateTime.now().toString()}\n$message");
    }
  }

  static void e(String message, StackTrace stackTrace) {
    if (!enableLog) {
      return;
    }
    onPrintLog?.call(Level.error, message);
    if (onPrintLog == null) {
      logger.e("${DateTime.now().toString()}\n$message",
          stackTrace: stackTrace);
    }
  }

  static void error(Object e) {
    if (!enableLog) {
      return;
    }
    onPrintLog?.call(Level.error, e.toString());
    if (onPrintLog == null) {
      logger.e(
        "${DateTime.now().toString()}\n${e.toString()}",
        error: e,
        stackTrace: (e is Error) ? e.stackTrace : StackTrace.current,
      );
    }
  }

  static void w(String message) {
    if (!enableLog) {
      return;
    }
    onPrintLog?.call(Level.warning, message);
    if (onPrintLog == null) {
      logger.w("${DateTime.now().toString()}\n$message");
    }
  }
}
