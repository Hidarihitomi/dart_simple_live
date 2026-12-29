import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';

List<String> scaleLabels(int width, int height) => ['适应', '拉伸', '铺满', '16:9', '4:3', '自定义（$width:$height）'];

/// The same choices are used in the fullscreen side panel and in bottom sheets.
class PlayerOptionList extends StatelessWidget {
  const PlayerOptionList({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.format,
    this.useCheckmark = false,
  });

  PlayerOptionList.scale({
    super.key,
    required int width,
    required int height,
    required this.selected,
    required this.onSelected,
  })  : labels = scaleLabels(width, height),
        format = null,
        useCheckmark = false;

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final String Function(int)? format;
  final bool useCheckmark;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget option(int index) {
      final active = index == selected;
      final badge = format?.call(index);
      final title = Row(
        children: [
          Flexible(child: Text(labels[index])),
          if (badge != null) ...[
            AppStyle.hGap8,
            DecoratedBox(
              decoration: ShapeDecoration(color: colors.surfaceContainerHigh, shape: const StadiumBorder()),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Text(badge, style: Theme.of(context).textTheme.labelSmall),
              ),
            ),
          ],
        ],
      );
      // 侧栏允许重选当前清晰度或线路，底部面板与画面尺寸保留单选组键盘导航。
      if (useCheckmark) {
        return ListTile(
          selected: active,
          selectedTileColor: colors.primary.withAlpha(24),
          title: title,
          trailing: active ? Icon(Icons.check_rounded, color: colors.primary) : null,
          onTap: () => onSelected(index),
        );
      }
      return RadioListTile<int>(
        value: index,
        selected: active,
        title: title,
        controlAffinity: ListTileControlAffinity.trailing,
      );
    }

    final group = CouiSurface(
      child: Column(
        children: [
          for (int index = 0; index < labels.length; index++) ...[
            if (index > 0) AppStyle.divider,
            option(index),
          ],
        ],
      ),
    );
    return ListView(
      padding: AppStyle.edgeInsetsA12,
      children: [
        if (useCheckmark)
          group
        else
          RadioGroup<int>(groupValue: selected, onChanged: (value) => onSelected(value ?? 0), child: group),
      ],
    );
  }
}
