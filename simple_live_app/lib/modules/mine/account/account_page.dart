import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/modules/mine/account/account_controller.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/site_setting_card.dart';

class AccountPage extends GetView<AccountController> {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) {
    final accounts = controller;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) accounts.leave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('直播账号')),
        body: Obx(() {
          final locked = accounts.locked;
          final busy = accounts.busySite.value;
          return SettingsListView(
            children: [
              SettingsCard(
                child: Column(
                  children: [
                    for (final (index, account) in accounts.accountList.indexed) ...[
                      if (index > 0) const Divider(height: .5, indent: 68, endIndent: 16),
                      SiteSettingCard(
                        account,
                        locked: locked,
                        busy: busy == account.siteId,
                        onTap: locked || busy != null
                            ? null
                            : () => accounts.tap(account, () => _choose(context, account)),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: AppStyle.edgeInsetsH16.copyWith(top: 8),
                child: Text(
                  locked ? '账号已锁定，请在“数据安全设置”中输入密钥。' : '登录后将使用当前账号获取直播画质，可用档位以平台返回为准。请勿向他人分享 Cookie。',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  Future<AccountAction?> _choose(BuildContext context, Account account) {
    final site = Sites.allSites[account.siteId]!;
    final web = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            (defaultTargetPlatform == TargetPlatform.iOS && site.id == Constant.kBiliBili));
    final scan = site.id != Constant.kDouyin || web;
    final saved = account.credential.isNotEmpty;
    final active = account.isActive;
    return showCouiBottomSheet<AccountAction>(
      context,
      title: active || saved ? site.name : '登录${site.name}',
      wrapContent: true,
      child: Builder(builder: (context) {
        Widget option(AccountAction action, IconData icon, String title, {String? subtitle}) {
          final destructive = action == AccountAction.clear;
          return SettingsAction(
            leading: Icon(icon, color: destructive ? Theme.of(context).colorScheme.error : null),
            title: title,
            subtitle: subtitle,
            destructive: destructive,
            onTap: () {
              if (ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop(action);
            },
          );
        }

        return Column(mainAxisSize: MainAxisSize.min, children: [
          if (active || saved)
            option(AccountAction.verify, Icons.refresh_rounded, active ? '刷新账号信息' : '重新验证', subtitle: '检查当前登录状态'),
          if (!active) ...[
            if (web) option(AccountAction.web, Icons.language_rounded, '网页登录', subtitle: '在平台官方页面登录'),
            if (scan) option(AccountAction.scan, Icons.qr_code_rounded, '扫码登录', subtitle: '使用${site.name}客户端扫码'),
            option(AccountAction.manual, Icons.edit_outlined, '手动 Cookie 登录'),
          ],
          if (active || saved) option(AccountAction.clear, Icons.logout_rounded, active ? '退出登录' : '清除登录信息'),
        ]);
      }),
    );
  }
}
