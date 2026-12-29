import 'package:material_ui/material_ui.dart';

/// A grouped surface that clips ink, images and dividers to the same contour.
class CouiSurface extends StatelessWidget {
  const CouiSurface({
    super.key,
    required this.child,
    this.margin,
    this.padding,
    this.radius = 20,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final surface = Material(
      color: color ?? Theme.of(context).colorScheme.surface,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius)),
      clipBehavior: Clip.antiAlias,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    return margin == null ? surface : Padding(padding: margin!, child: surface);
  }
}
