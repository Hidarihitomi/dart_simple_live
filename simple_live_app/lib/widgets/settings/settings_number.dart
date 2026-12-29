import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';

class SettingsNumber extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String unit;
  final int value;
  final int step;
  final int min;
  final int max;
  final String? displayValue;
  final String Function(int)? valueFormatter;
  final Function(int)? onChanged;
  const SettingsNumber(
      {required this.title,
      required this.value,
      required this.max,
      this.subtitle,
      this.onChanged,
      this.step = 1,
      this.min = 0,
      this.unit = '',
      this.displayValue,
      this.valueFormatter,
      super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SettingsAction(
      title: title,
      subtitle: subtitle,
      trailing: Material(
        shape: const StadiumBorder(),
        color: theme.colorScheme.surfaceContainerHigh,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: '减小$title',
              iconSize: 19,
              onPressed: value <= min ? null : () => onChanged?.call((value - step).clamp(min, max)),
              icon: const Icon(Icons.remove_rounded),
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 32),
                child: Text(
                  _format(value),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            IconButton(
              tooltip: '增大$title',
              iconSize: 19,
              onPressed: value >= max ? null : () => onChanged?.call((value + step).clamp(min, max)),
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
      ),
      onTap: () => _openSlider(context),
    );
  }

  String _format(int number) =>
      valueFormatter?.call(number) ?? (number == value ? displayValue : null) ?? '$number$unit';

  Future<void> _openSlider(BuildContext context) async {
    final newValue = value.clamp(min, max).obs;
    final theme = Theme.of(context);
    final result = await showCouiBottomSheet<int>(
      context,
      title: title,
      wrapContent: true,
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Builder(
            builder: (sheetContext) => FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(newValue.value),
                  child: const Text('确定'),
                )),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Obx(() => Column(mainAxisSize: MainAxisSize.min, children: [
              Text(_format(newValue.value),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w600)),
              Slider(
                value: newValue.value.toDouble(),
                min: min.toDouble(),
                max: max.toDouble(),
                // 加减按钮按 step 调整，拖动和无障碍操作始终可以精调到整数。
                divisions: max > min ? max - min : null,
                semanticFormatterCallback: (number) => _format(number.round()),
                onChanged: (number) => newValue.value = number.round().clamp(min, max),
              ),
            ])),
      ),
    );
    if (result != null && context.mounted) onChanged?.call(result);
  }
}
