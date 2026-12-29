import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';

class SettingsMenu<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Map<T, String> valueMap;
  final T value;
  final Widget? trailing;

  final Function(T)? onChanged;
  const SettingsMenu({
    required this.title,
    required this.value,
    required this.valueMap,
    this.subtitle,
    this.onChanged,
    this.trailing,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return SettingsAction(
      title: title,
      subtitle: subtitle,
      value: valueMap[value]?.tr,
      trailing: trailing,
      onTap: () => openMenu(context),
    );
  }

  void openMenu(BuildContext context) {
    final entries = valueMap.entries.toList();
    showCouiBottomSheet<void>(
      context,
      title: title,
      shrinkWrap: true,
      child: Builder(
          builder: (sheetContext) => RadioGroup<T>(
                groupValue: value,
                onChanged: (e) {
                  Navigator.pop(sheetContext);
                  onChanged?.call(e as T);
                },
                child: ListView.builder(
                  padding: const EdgeInsets.only(bottom: 12),
                  shrinkWrap: true,
                  itemCount: entries.length,
                  itemBuilder: (_, index) {
                    final entry = entries[index];
                    return RadioListTile<T>(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                      controlAffinity: ListTileControlAffinity.trailing,
                      value: entry.key,
                      selected: value == entry.key,
                      title: Text(entry.value.tr),
                    );
                  },
                ),
              )),
    );
  }
}
