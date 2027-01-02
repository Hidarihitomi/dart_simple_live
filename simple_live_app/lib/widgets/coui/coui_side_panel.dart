import 'package:material_ui/material_ui.dart';

class CouiSidePanel extends StatelessWidget {
  const CouiSidePanel({
    super.key,
    required this.title,
    required this.onClose,
    required this.width,
    required this.child,
    this.transparent = false,
  });

  final String? title;
  final VoidCallback onClose;
  final double width;
  final Widget child;
  final bool transparent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Width describes usable content, excluding the right cutout. Cap it using
    // both ORIGINAL window insets before removing the already-avoided left one.
    final contentWidth = width.clamp(
      0.0,
      (MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal).clamp(0.0, double.infinity),
    );
    return Material(
      color: transparent ? Colors.transparent : theme.colorScheme.surface,
      borderRadius: const BorderRadius.horizontal(left: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      // This right-aligned content starts to the right of the left safe inset.
      // Nested ListTiles must not avoid that distant cutout again. Preserve the
      // real window size and let SafeArea consume the right/top/bottom as usual.
      child: MediaQuery.removePadding(
        context: context,
        removeLeft: true,
        child: SafeArea(
          left: false,
          child: SizedBox(
            width: contentWidth,
            child: Column(
              children: [
                if (title != null) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
                    child: Row(
                      children: [
                        BackButton(onPressed: onClose),
                        Expanded(
                            child: Text(title!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600))),
                      ],
                    ),
                  ),
                  const Divider(indent: 16, endIndent: 16),
                ],
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
