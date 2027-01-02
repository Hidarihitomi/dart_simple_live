import 'package:material_ui/material_ui.dart';

/// Keeps the indicator in sync with a swipable TabBarView.
class CouiSegmented extends StatelessWidget implements PreferredSizeWidget {
  const CouiSegmented({super.key, this.controller, required this.tabs, this.onTap});

  final TabController? controller;
  final List<Widget> tabs;
  final ValueChanged<int>? onTap;

  @override
  Size get preferredSize => const Size.fromHeight(40);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    return Container(
      height: preferredSize.height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Color(dark ? 0x1FFFFFFF : 0x0F000000),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: TabBar(
          controller: controller,
          onTap: onTap,
          labelColor: colors.onSurface,
          unselectedLabelColor: colors.onSurfaceVariant,
          labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          labelPadding: const EdgeInsets.symmetric(horizontal: 8),
          // A segmented control divides its available width, even with four
          // segments. Scrolling would give labels unbounded widths (breaking
          // Row/Flexible platform labels) and hide room controls offscreen.
          isScrollable: false,
          indicatorSize: TabBarIndicatorSize.tab,
          dividerHeight: 0,
          splashBorderRadius: BorderRadius.circular(12),
          indicator: BoxDecoration(
            color: Color(dark ? 0x33FFFFFF : 0xB2FFFFFF),
            borderRadius: BorderRadius.circular(12),
          ),
          tabs: tabs,
        ),
      ),
    );
  }
}
