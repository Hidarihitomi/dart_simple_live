import 'dart:async';

class DelayedThrottle {
  bool isInvoking = false;
  final int eachDelayMilli;
  Future Function()? storeFunc;
  Timer? _timer;
  Future<void>? _running;
  bool _disposed = false;
  bool _flushing = false;

  DelayedThrottle(this.eachDelayMilli);

  void invoke(Future Function() longCostFunc) {
    if (_disposed || _flushing) return;
    if (isInvoking) {
      storeFunc = longCostFunc;
      return;
    }
    storeFunc = null;
    isInvoking = true;
    _running = _run(longCostFunc);
  }

  Future<void> _run(Future Function() action) async {
    try {
      await action();
    } finally {
      if (!_disposed && !_flushing) {
        _timer?.cancel();
        _timer = Timer(Duration(milliseconds: eachDelayMilli), () {
          isInvoking = false;
          final next = storeFunc;
          storeFunc = null;
          if (next != null) invoke(next);
        });
      }
    }
  }

  /// Finish a successful gesture without dropping its latest queued value.
  /// Wait for the active platform call before applying the tail value.
  Future<void> flush() async {
    if (_disposed || _flushing) return;
    _flushing = true;
    _timer?.cancel();
    _timer = null;
    try {
      await _running;
      if (_disposed) return;
      final next = storeFunc;
      storeFunc = null;
      if (next != null) await next();
    } finally {
      dispose();
    }
  }

  /// Cancellation/destruction deliberately discards queued work.
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    storeFunc = null;
    isInvoking = false;
  }
}
