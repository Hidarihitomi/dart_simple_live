import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';

/// The same destinations stay in the user's chosen order on both axes.
class CouiNavigation extends StatelessWidget {
  const CouiNavigation({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.vertical = false,
  });

  final List<HomePageItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 280);
    final position = items.length == 1 ? 0.0 : 2 * selectedIndex / (items.length - 1) - 1;
    // Grow with accessibility text instead of clipping the label or reducing the
    // system text scale. Scaffold measures this height for the body end inset.
    final labelHeight = MediaQuery.textScalerOf(context).scale(11) * 1.25;
    final horizontalHeight = (labelHeight + 34).clamp(62.0, double.infinity);
    Widget bar({bool iconsOnly = false}) => DecoratedBox(
          decoration: ShapeDecoration(
            color: dark ? const Color(0xFF262626) : scheme.surface,
            shape: StadiumBorder(side: BorderSide(color: scheme.onSurface.withAlpha(12), width: .5)),
            shadows: [
              BoxShadow(color: Colors.black.withAlpha(dark ? 70 : 22), blurRadius: 18, offset: const Offset(0, 4))
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedAlign(
                  alignment: vertical ? AlignmentDirectional(0, position) : AlignmentDirectional(position, 0),
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  child: FractionallySizedBox(
                    widthFactor: vertical ? 1 : 1 / items.length,
                    heightFactor: vertical ? 1 / items.length : 1,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                          color: scheme.primary.withAlpha(dark ? 46 : 25), shape: const StadiumBorder()),
                    ),
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: Flex(
                    direction: vertical ? Axis.vertical : Axis.horizontal,
                    children: [
                      for (var i = 0; i < items.length; i++)
                        Expanded(
                          child: Semantics(
                            selected: selectedIndex == i,
                            button: true,
                            label: items[i].title,
                            child: InkWell(
                              customBorder: const StadiumBorder(),
                              onTap: () => onSelected(i),
                              child: ExcludeSemantics(
                                child: _Destination(
                                    item: items[i],
                                    active: selectedIndex == i,
                                    duration: duration,
                                    iconsOnly: iconsOnly),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    if (vertical) {
      return SafeArea(
        right: false,
        minimum: const EdgeInsets.fromLTRB(10, 8, 0, 8),
        child: LayoutBuilder(builder: (context, constraints) {
          final slot = (constraints.maxHeight - 8) / items.length;
          final itemHeight = slot.clamp(40.0, 60.0);
          final height = itemHeight * items.length + 8;
          return Center(
              child: SingleChildScrollView(
            clipBehavior: Clip.none,
            child: SizedBox(
              width: 64,
              height: height,
              child: bar(iconsOnly: slot < 48 || itemHeight < labelHeight + 26),
            ),
          ));
        }),
      );
    }
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 6, 20, 10),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SizedBox(height: horizontalHeight, child: bar()),
        ),
      ),
    );
  }
}

class _Destination extends StatelessWidget {
  const _Destination({required this.item, required this.active, required this.duration, required this.iconsOnly});

  final HomePageItem item;
  final bool active;
  final bool iconsOnly;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = active ? scheme.primary : scheme.onSurfaceVariant;
    final icon = AnimatedScale(
      duration: duration,
      curve: Curves.easeOutBack,
      scale: active ? 1.08 : 1,
      child: Icon(item.iconData, color: color, size: 22),
    );
    if (iconsOnly) return Center(child: Tooltip(message: item.title, child: icon));
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        icon,
        const SizedBox(height: 2),
        Text(item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: color, fontSize: 11, height: 1.25, fontWeight: active ? FontWeight.w600 : FontWeight.w500)),
      ],
    );
  }
}
