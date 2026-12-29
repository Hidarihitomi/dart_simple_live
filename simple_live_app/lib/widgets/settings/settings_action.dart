import 'package:material_ui/material_ui.dart';

/// The value gets a limited share of the row so a long tag or remark cannot
/// push the label offscreen. Buttons and steppers can wrap below the label.
class SettingsAction extends StatelessWidget {
  const SettingsAction({
    required this.title,
    this.subtitle,
    this.leading,
    this.value,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.destructive = false,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: destructive ? colors.error : colors.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            )),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontSize: 13,
                height: 1.4,
              )),
        ],
      ],
    );
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: trailing == null ? 10 : 6),
        alignment: AlignmentDirectional.centerStart,
        child: LayoutBuilder(builder: (context, constraints) {
          // Leave room for a few characters alongside the stepper or font buttons.
          if (trailing != null &&
              leading == null &&
              constraints.maxWidth < 144 + MediaQuery.textScalerOf(context).scale(16) * 6) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                label,
                const SizedBox(height: 8),
                Align(alignment: AlignmentDirectional.centerEnd, child: trailing)
              ],
            );
          }
          return Row(
            children: [
              if (leading != null) ...[
                IconTheme.merge(data: IconThemeData(color: colors.primary, size: 24), child: leading!),
                const SizedBox(width: 16),
              ],
              Expanded(child: label),
              const SizedBox(width: 8),
              if (trailing != null)
                trailing!
              else ...[
                if (value != null && value!.isNotEmpty)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: (constraints.maxWidth * .42).clamp(0.0, 162.0)),
                    child: Text(
                      value!,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 2,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded,
                      size: 20,
                      color: colors.onSurface.withValues(alpha: theme.brightness == Brightness.dark ? .30 : .26)),
                ],
              ],
            ],
          );
        }),
      ),
    );
  }
}
