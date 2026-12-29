import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPicker;
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/widgets/coui/coui_dialog.dart';

String durationLabel(int minutes) {
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (hours == 0) return '$rest分钟';
  return rest == 0 ? '$hours小时' : '$hours小时$rest分钟';
}

Future<int?> pickDuration({required String title, required int minutes, bool refresh = false}) {
  return showCouiDialog<int>(CouiDurationPicker(
    title: title,
    minutes: minutes,
    presets: refresh ? const [5, 10, 15, 30] : const [15, 30, 60, 90],
  ));
}

class CouiDurationPicker extends StatefulWidget {
  const CouiDurationPicker({super.key, required this.title, required this.minutes, required this.presets});
  final String title;
  final int minutes;
  final List<int> presets;

  @override
  State<CouiDurationPicker> createState() => _CouiDurationPickerState();
}

class _CouiDurationPickerState extends State<CouiDurationPicker> {
  late final int _initial = widget.minutes.clamp(0, 23 * 60 + 59);
  late final _hours = FixedExtentScrollController(initialItem: _initial ~/ 60);
  late final _minutes = FixedExtentScrollController(initialItem: _initial % 60);
  late int _value = _initial;

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  void _select(int value) {
    _hours.jumpToItem(value ~/ 60);
    _minutes.jumpToItem(value % 60);
    setState(() => _value = value);
  }

  void _update(int _) {
    final next = _hours.selectedItem * 60 + _minutes.selectedItem;
    if (_value != next) setState(() => _value = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final compact = MediaQuery.sizeOf(context).height < 500;
    final extent = (MediaQuery.textScalerOf(context).scale(23) + 17).clamp(36.0, 58.0);
    Widget wheel(FixedExtentScrollController scroll, int limit, String unit, int selected) {
      return Expanded(
          child: Semantics(
        label: unit,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Flexible(
              child: SizedBox(
                  width: 76,
                  child: CupertinoPicker.builder(
                    scrollController: scroll,
                    onSelectedItemChanged: _update,
                    selectionOverlay: null,
                    squeeze: 1,
                    diameterRatio: 2.5,
                    itemExtent: extent,
                    childCount: limit,
                    itemBuilder: (context, index) => Center(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              index.toString().padLeft(2, '0'),
                              style: theme.textTheme.titleLarge?.copyWith(
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                  fontSize: 23,
                                  fontWeight: index == selected ? FontWeight.w600 : FontWeight.w400,
                                  color: index == selected ? colors.primary : colors.onSurface),
                            ))),
                  ))),
          Flexible(
              child: FittedBox(
                  fit: BoxFit.scaleDown, child: Text(unit, style: TextStyle(fontSize: 14, color: colors.onSurface)))),
          const SizedBox(width: 8),
        ]),
      ));
    }

    return CouiDialog(
      title: Text(widget.title),
      onCancel: () => Navigator.pop(context),
      confirmEnabled: _value > 0,
      onConfirm: () => Navigator.pop(context, _value),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
            height: extent * (compact ? 3 : 5),
            child: Stack(alignment: Alignment.center, children: [
              Container(
                  height: extent,
                  decoration: BoxDecoration(color: colors.surfaceContainer, borderRadius: BorderRadius.circular(14))),
              Row(children: [
                wheel(_hours, 24, '小时', _value ~/ 60),
                SizedBox(height: extent * .45, child: const VerticalDivider(width: 1)),
                wheel(_minutes, 60, '分钟', _value % 60),
              ]),
            ])),
        if (_value == 0)
          Semantics(liveRegion: true, child: Text('请至少选择 1 分钟', style: TextStyle(fontSize: 13, color: colors.error))),
        SizedBox(height: compact ? 4 : 12),
        Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 2, children: [
          for (final value in widget.presets)
            Semantics(
                selected: value == _value,
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(64, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: theme.textTheme.labelMedium?.copyWith(fontSize: 13),
                    backgroundColor: value == _value ? colors.primaryContainer : colors.surfaceContainer,
                    foregroundColor: value == _value ? colors.primary : colors.onSurface,
                  ),
                  onPressed: () => _select(value),
                  child: Text(value == 60 ? '1小时' : '$value分钟'),
                )),
        ]),
      ]),
    );
  }
}
