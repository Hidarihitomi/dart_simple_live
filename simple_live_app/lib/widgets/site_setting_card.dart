import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';

class SiteSettingCard extends StatelessWidget {
  final Account account;
  final VoidCallback? onTap;
  final bool locked;
  final bool busy;

  const SiteSettingCard(this.account, {super.key, required this.onTap, this.locked = false, this.busy = false});

  String get _status {
    if (locked) return '已锁定';
    if (busy) return '正在处理…';
    if (!account.isActive) return account.credential.isEmpty ? '未登录' : '需要重新验证';
    final user = account.userName?.trim() ?? '';
    return user.isEmpty ? '已登录' : user;
  }

  @override
  Widget build(BuildContext context) {
    final site = Sites.allSites[account.siteId]!;
    final active = !locked && account.isActive;
    return SettingsAction(
      leading: active && account.avatar?.isNotEmpty == true
          ? NetImage(account.avatar!, width: 36, height: 36, borderRadius: 18)
          : Image.asset(site.logo, width: 36, height: 36),
      title: site.name,
      subtitle: _status,
      trailing: locked
          ? Icon(Icons.lock_outline, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant)
          : busy
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : null,
      onTap: locked || busy ? null : onTap,
    );
  }
}
