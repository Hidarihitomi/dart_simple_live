import 'dart:math' as math;

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/modules/mine/account/qr_login/qr_login_controller.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_core/simple_live_core.dart';

class QRLoginPage extends GetView<QRLoginController> {
  const QRLoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    final login = controller;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) login.leave();
      },
      child: Obx(() => QRLoginView(
            siteName: login.site.name,
            status: login.qrStatus.value,
            data: login.qrcodeUrl.value,
            cancelled: login.site.id == Constant.kHuya && login.cancelled,
            onRetry: () {
              if (login.qrStatus.value == QRStatus.expired) login.timer?.cancel();
              login.loadQRCode();
            },
          )),
    );
  }
}

class QRLoginView extends StatelessWidget {
  const QRLoginView(
      {super.key,
      required this.siteName,
      required this.status,
      required this.data,
      required this.onRetry,
      this.cancelled = false});

  final String siteName;
  final QRStatus status;
  final String data;
  final VoidCallback onRetry;
  final bool cancelled;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('$siteName账号登录', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final hasCode = status == QRStatus.unscanned || status == QRStatus.scanned;
          final short = constraints.maxHeight < 350;
          final inline = hasCode && short && constraints.maxWidth >= 320;
          final inset = short ? 8.0 : 16.0;
          final padding = short ? 12.0 : 16.0;
          return Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(inset),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: inline ? 540 : 400),
                child: CouiSurface(
                  padding: EdgeInsets.all(padding),
                  radius: 24,
                  child: LayoutBuilder(builder: (context, card) {
                    if (!hasCode) return _status(context);
                    // 按安全区内剩余空间定边长，避免仅宽度受限时二维码被压成长方形。
                    final height = (constraints.maxHeight - 2 * (inset + padding)).clamp(112.0, 200.0);
                    final side = math.min(height, inline ? card.maxWidth * .52 : card.maxWidth);
                    final code = ClipRRect(
                      borderRadius: AppStyle.radius12,
                      child: QrImageView(
                        data: data,
                        version: QrVersions.auto,
                        semanticsLabel: '$siteName登录二维码',
                        backgroundColor: Colors.white,
                        size: side,
                        padding: AppStyle.edgeInsetsA12,
                      ),
                    );
                    final details = _details(context, inline);
                    if (inline) return Row(children: [code, const SizedBox(width: 16), Expanded(child: details)]);
                    return Column(mainAxisSize: MainAxisSize.min, children: [code, AppStyle.vGap12, details]);
                  }),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _details(BuildContext context, bool inline) {
    final scanned = status == QRStatus.scanned;
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: inline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Text(scanned ? '已扫描' : '扫码登录',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: scanned ? theme.colorScheme.primary : theme.colorScheme.onSurface,
              )),
          AppStyle.vGap8,
          Text(scanned ? '请在手机上确认登录' : '请使用$siteName手机客户端扫描二维码登录',
              textAlign: inline ? TextAlign.start : TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _status(BuildContext context) {
    final theme = Theme.of(context);
    final loading = status == QRStatus.loading;
    final expired = status == QRStatus.expired;
    final title = switch (status) {
      QRStatus.loading => '正在加载二维码',
      QRStatus.expired => '二维码已失效',
      _ => cancelled ? '已取消登录' : '扫码登录未完成',
    };
    return Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading)
            const CircularProgressIndicator()
          else
            Icon(expired ? Icons.timer_off_outlined : Icons.error_outline_rounded,
                color: theme.colorScheme.onSurfaceVariant),
          AppStyle.vGap8,
          Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
          if (!loading) ...[
            AppStyle.vGap8,
            FilledButton.tonal(onPressed: onRetry, child: Text(expired ? '刷新二维码' : '重试')),
          ],
        ],
      ),
    );
  }
}
