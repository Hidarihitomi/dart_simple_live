import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/services/platform_service.dart';

import 'login_spec.dart';

/// The platform WebView owns one login attempt. No form fields pass through Dart.
class AccountWebLoginController extends GetxController with WidgetsBindingObserver {
  AccountWebLoginController({WebLoginRequest? request}) : request = request ?? Get.arguments as WebLoginRequest;
  final WebLoginRequest request;
  LoginSpec get spec => request.spec;
  String get siteName => Sites.allSites[spec.id]!.name;
  late final host = Uri.parse(spec.url).host.obs;
  final loading = true.obs;
  final checking = false.obs;
  final problem = ''.obs;
  final unsupported = false.obs;
  final fatal = false.obs;
  late final qrMode = request.qrMode.obs;
  MethodChannel? _channel;
  Future<Map<String, String>> Function()? _read;
  Future<void> Function(String)? _action;
  Timer? _timer;
  bool _left = false, _reading = false, _attempted = false, _qrPage = false, _foreground = true;
  int _generation = 0;
  bool get _active => !_left && !isClosed && !_qrPage && _foreground;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_left || _qrPage) return;
    if (!_foreground) {
      _timer?.cancel();
      unawaited(action('pause'));
    } else {
      unawaited(action('resume'));
      if (qrMode.value && !loading.value && !fatal.value) unawaited(action('focusQr'));
      _schedule();
    }
  }

  Future<void> connect(int id) async {
    if (_left) return;
    final channel = _channel = MethodChannel('slive/login/$id');
    channel.setMethodCallHandler((call) async => event(call.method, call.arguments as String?));
    attach(
      read: () async => (await channel.invokeMapMethod<String, String>('authorization')) ?? {},
      perform: (name) => channel.invokeMethod<void>(name),
    );
    await action('open');
    if (!_active) await action('pause');
  }

  void attach({required Future<Map<String, String>> Function() read, required Future<void> Function(String) perform}) {
    _read = read;
    _action = perform;
  }

  void event(String name, [String? origin]) {
    if (_left || isClosed) return;
    switch (name) {
      case 'loading':
        if (origin == null || !spec.hosts.contains(origin)) return event('blocked');
        host.value = origin;
        loading.value = true;
        fatal.value = false;
        if (!_attempted) problem.value = '';
        _timer?.cancel();
      case 'loaded':
        loading.value = false;
        if (!fatal.value) {
          if (_active && qrMode.value) unawaited(action('focusQr'));
          _schedule();
        }
      case 'blocked':
        _timer?.cancel();
        loading.value = false;
        problem.value = '请在当前平台的官方页面内完成登录';
      case 'failed':
      case 'unsupported':
        _timer?.cancel();
        loading.value = false;
        unsupported.value = name == 'unsupported';
        fatal.value = true;
        problem.value = unsupported.value ? '当前系统 WebView 不支持独立登录，请更新 WebView 或选择其他登录方式' : '登录页暂时无法打开，请刷新重试';
    }
  }

  Future<void> action(String name) async {
    if (_left || isClosed) return;
    try {
      await _action?.call(name);
    } catch (_) {
      if (name != 'pause' && name != 'resume') event('failed');
    }
  }

  void reload() {
    if (!_active || checking.value) return;
    ++_generation;
    _attempted = false;
    unsupported.value = false;
    event('loading', Uri.parse(spec.url).host);
    unawaited(action('reload'));
  }

  void _schedule() {
    _timer?.cancel();
    if (!_active || _attempted || checking.value || loading.value || fatal.value) return;
    _timer = Timer(const Duration(milliseconds: 1200), () => check(manual: false));
  }

  Future<void> check({bool manual = true}) async {
    if (!_active || _reading || checking.value || fatal.value || loading.value || _read == null) return;
    final generation = _generation;
    bool current() => _active && !fatal.value && generation == _generation;
    _timer?.cancel();
    _reading = true;
    try {
      final values = await _read!();
      if (!current()) return;
      final header = spec.authorization(values);
      if (header == null) {
        if (manual) problem.value = '还未完成登录，请先在官方页面完成验证';
        return;
      }
      _attempted = true;
      checking.value = true;
      problem.value = '';
      final success = await PlatformService.instance.accountLogin(
        request.account.copyWith(credential: jsonEncode({'cookie': header})),
        canCommit: current,
      );
      if (!current()) {
        if (!_left) _attempted = false;
        return;
      }
      if (success) {
        leave();
        Get.back(result: true);
      } else {
        problem.value = '暂时无法核验账号，请完成平台验证后重试';
      }
    } catch (_) {
      if (current()) {
        _attempted = true;
        problem.value = '核验未完成，请检查网络后重试';
      }
    } finally {
      _reading = false;
      if (!_left) {
        checking.value = false;
        _schedule();
      }
    }
  }

  Future<void> toggleQr() async {
    if (!_active || checking.value) return;
    if (spec.isDouyin) {
      qrMode.toggle();
      if (!fatal.value) problem.value = '';
      if (!loading.value && !fatal.value) await action(qrMode.value ? 'focusQr' : 'resetZoom');
      return;
    }
    ++_generation;
    _timer?.cancel();
    _qrPage = true;
    await action('pause');
    if (_left) return;
    bool completed;
    try {
      completed = await AppNavigator.toQRCoreLogin(account: request.account);
    } catch (_) {
      completed = false;
      if (!_left) problem.value = '暂时无法打开扫码登录';
    } finally {
      _qrPage = false;
    }
    if (_left || isClosed) return;
    if (completed) {
      leave();
      Get.back(result: true);
    } else if (_foreground) {
      await action('resume');
      _schedule();
    }
  }

  void leave() {
    if (_left) return;
    _left = true;
    ++_generation;
    _timer?.cancel();
    _channel?.setMethodCallHandler(null);
    _read = null;
    _action = null;
  }

  @override
  void onClose() {
    leave();
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }
}
