import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Keep the code on white in both themes, with space around all four edges.
class SyncQrInfo extends StatelessWidget {
  const SyncQrInfo({super.key, required this.data, required this.label, this.onTap});
  final String data;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.sizeOf(context).height;
    return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: LayoutBuilder(builder: (context, c) {
          final inline = c.maxWidth >= 392 && height < 500;
          final side = (height - 118).clamp(140.0, 200.0).clamp(0.0, c.maxWidth);
          final qr = Semantics(
              label: '同步二维码',
              button: onTap != null,
              child: GestureDetector(
                onTap: onTap,
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: QrImageView(
                      data: data,
                      version: QrVersions.auto,
                      backgroundColor: Colors.white,
                      padding: const EdgeInsets.all(14),
                      size: side,
                    )),
              ));
          final details = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: inline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                Text(label,
                    textAlign: inline ? TextAlign.start : TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text('请用另一台设备上的 Slive 扫描二维码，连接后选择要同步的数据。',
                    textAlign: inline ? TextAlign.start : TextAlign.center,
                    style:
                        theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.5)),
              ]);
          if (inline) return Row(children: [qr, const SizedBox(width: 24), Expanded(child: details)]);
          return Column(mainAxisSize: MainAxisSize.min, children: [qr, const SizedBox(height: 16), details]);
        }));
  }
}
