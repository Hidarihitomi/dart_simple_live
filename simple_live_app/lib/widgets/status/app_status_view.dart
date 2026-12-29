import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

class AppStatusView extends StatelessWidget {
  const AppStatusView({super.key, required this.message, required this.asset, this.onRefresh});

  final String message;
  final String asset;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: GestureDetector(
            excludeFromSemantics: true,
            onTap: onRefresh,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: LottieBuilder.asset(asset,
                      width: 160, height: 108, repeat: false, animate: !MediaQuery.disableAnimationsOf(context)),
                ),
                const SizedBox(height: 8),
                Text(message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                if (onRefresh != null) ...[
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                      onPressed: onRefresh, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('刷新')),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
