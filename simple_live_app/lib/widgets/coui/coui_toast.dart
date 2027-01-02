import 'package:material_ui/material_ui.dart';

class CouiToast extends StatelessWidget {
  const CouiToast(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final compact = MediaQuery.sizeOf(context).height < 480;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // SmartDialog's ToastHelper already applies the keyboard inset outside
    // this builder. Only add the visual gap here, not the inset a second time.
    final offset = keyboard > 0
        ? 12.0
        : compact
            ? 24.0
            : 80.0;
    return IgnorePointer(
        child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, offset),
              child: Semantics(
                  liveRegion: true,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Material(
                        color: colors.inverseSurface,
                        shadowColor: Colors.black26,
                        elevation: 4,
                        shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          child: Text(message,
                              textAlign: TextAlign.center,
                              maxLines: compact ? 3 : 5,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(color: colors.onInverseSurface, fontSize: 14, height: 1.4)),
                        )),
                  )),
            )));
  }
}
