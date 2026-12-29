import 'package:material_ui/material_ui.dart';

class FilterButton extends StatelessWidget {
  final bool selected;
  final String text;
  final VoidCallback? onTap;
  const FilterButton({this.selected = false, required this.text, this.onTap, super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.primary : colors.surface,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        animationDuration: const Duration(milliseconds: 200),
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 52, maxWidth: 224, minHeight: 32),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w500, color: selected ? colors.onPrimary : colors.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}
