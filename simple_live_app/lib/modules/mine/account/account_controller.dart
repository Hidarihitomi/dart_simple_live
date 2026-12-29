import 'dart:convert';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/routes/app_navigation.dart';
import 'package:simple_live_app/services/platform_service.dart';
import 'package:simple_live_app/services/safe_service.dart';

enum AccountAction { web, scan, manual, verify, clear }

class AccountController extends GetxController {
  final accountList = PlatformService.instance.accountList;
  final busySite = RxnString();
  bool _handling = false;
  bool _left = false;
  bool get locked => SafeService.instance.accountsLocked;
  bool get _available => !_left && !isClosed && !locked;

  void leave() => _left = true;

  // 打开面板或等待用户确认期间，后台校验或同步可能已替换账号。
  bool _stillCurrent(Account account) {
    if (!_available) return false;
    final same = accountList.any((ac) =>
        ac.id == account.id &&
        ac.siteId == account.siteId &&
        ac.credential == account.credential &&
        ac.isActive == account.isActive);
    if (!same) SmartDialog.showToast('账号状态已更新，请重新选择');
    return same;
  }

  Future<void> tap(Account account, Future<AccountAction?> Function() choose) async {
    if (_handling || !_available) return;
    _handling = true;
    try {
      final action = await choose();
      if (action == null || !_stillCurrent(account)) return;
      final name = Sites.allSites[account.siteId]!.name;
      switch (action) {
        case AccountAction.web:
        case AccountAction.scan:
          final success = action == AccountAction.web
              ? await AppNavigator.toAccountWebLogin(account: account)
              : await AppNavigator.toQRCoreLogin(account: account);
          if (_available && success) SmartDialog.showToast('$name登录成功');
        case AccountAction.manual:
          await _manual(account, name);
        case AccountAction.verify:
          busySite.value = account.siteId;
          final valid = await PlatformService.instance.verifyAccount(account);
          if (_available) SmartDialog.showToast(valid ? '账号信息已更新' : '登录已失效，请重新登录');
        case AccountAction.clear:
          final active = account.isActive;
          final confirmed = await Utils.showAlertDialog(
            active ? '确定退出$name账号吗？' : '确定清除本机保存的$name登录信息吗？',
            title: active ? '退出登录' : '清除登录信息',
            confirm: active ? '退出' : '清除',
            destructive: true,
          );
          if (!confirmed || !_stillCurrent(account)) return;
          busySite.value = account.siteId;
          await PlatformService.instance.accountLogout(account);
          if (_available) SmartDialog.showToast(active ? '已退出登录' : '已清除登录信息');
      }
    } catch (_) {
      if (_available) SmartDialog.showToast('操作失败，请稍后重试');
    } finally {
      _handling = false;
      if (!isClosed) busySite.value = null;
    }
  }

  static bool _singleLine(String value) => !value.contains(RegExp(r'[\x00-\x1f\x7f]'));

  static bool _validCookie(String value) {
    if (!_singleLine(value)) return false;
    var hasValue = false;
    for (final part in value.split(';')) {
      final field = part.trim();
      if (field.isEmpty) continue;
      final separator = field.indexOf('=');
      if (separator <= 0 || field.substring(0, separator).contains(RegExp(r'\s'))) return false;
      if (field.substring(separator + 1).trim().isNotEmpty) hasValue = true;
    }
    return hasValue;
  }

  Future<void> _manual(Account account, String name) async {
    // 仅在本次编辑期间保留失败输入，取消即丢弃；不预填已保存的账号数据。
    var draft = '';
    while (_available) {
      final input = await Utils.showEditTextsDialog([
        TextEditItem(
          key: 'cookie',
          label: 'Cookie',
          hintText: '请输入本人的 Cookie',
          value: draft,
          obscureText: true,
          keyboardType: TextInputType.visiblePassword,
          validate: _validCookie,
        ),
      ], title: draft.isEmpty ? '$name手动登录' : '登录失败，请检查后重试', confirm: draft.isEmpty ? '登录' : '重试');
      if (input == null || !_stillCurrent(account)) return;
      draft = input['cookie']!.trim();
      busySite.value = account.siteId;
      final success = await PlatformService.instance.accountLogin(
        account.copyWith(credential: jsonEncode({'cookie': draft})),
        canCommit: () => _available,
      );
      if (!_available) return;
      busySite.value = null;
      if (success) {
        SmartDialog.showToast('$name登录成功');
        return;
      }
    }
  }
}
