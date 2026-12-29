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
    return Material(
      color: transparent ? Colors.transparent : theme.colorScheme.surface,
      borderRadius: const BorderRadius.horizontal(left: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: width + MediaQuery.paddingOf(context).right,
        child: SafeArea(
          left: false,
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
    );
  }
}
