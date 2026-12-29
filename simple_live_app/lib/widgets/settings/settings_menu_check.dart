import 'package:material_ui/material_ui.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/widgets/coui/coui_bottom_sheet.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';

class SettingsMenuCheck<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<T> items;
  final List<T> initialSelection;
  final Future<List<T>> Function()? itemsProvider;
  final List<T> Function(List<T> providedItems)? initialSelectionProvider;

  final String Function(T item) itemToString;
  final Function(List<T> selectedItems)? onConfirm;
  final String? confirmText;
  final String? modalTitle;

  const SettingsMenuCheck({
    required this.title,
    required this.itemToString,
    this.items = const [],
    this.initialSelection = const [],
    this.itemsProvider,
    this.initialSelectionProvider,
    this.subtitle,
    this.onConfirm,
    this.confirmText,
    this.modalTitle,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return SettingsAction(
      title: title,
      subtitle: subtitle,
      value: itemsProvider == null ? '${initialSelection.length}/${items.length}' : null,
      onTap: () => _handleTap(context),
    );
  }

  Future<void> _handleTap(BuildContext context) async {
    List<T> menuItems;
    List<T> menuInitialSelection;
    if (itemsProvider != null) {
      SmartDialog.showLoading(msg: "");
      try {
        menuItems = await itemsProvider!();
        if (initialSelectionProvider != null) {
          menuInitialSelection = initialSelectionProvider!(menuItems);
        } else {
          menuInitialSelection = menuItems.toList();
        }
      } catch (_) {
        if (context.mounted) SmartDialog.showToast('加载选项失败，请稍后重试');
        return;
      } finally {
        await SmartDialog.dismiss(status: SmartStatus.loading);
      }
    } else {
      menuItems = items;
      menuInitialSelection = initialSelection;
    }

    if (!context.mounted || menuItems.isEmpty) {
      return;
    }

    final selection = RxList<T>.from(menuInitialSelection);
    final result = await showCouiBottomSheet<List<T>>(
      context,
      title: modalTitle?.tr ?? title.tr,
      shrinkWrap: true,
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Builder(
            builder: (sheetContext) => Obx(() => FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(selection.toList()),
                  child: Text("${confirmText ?? '确定'} (${selection.length})", textAlign: TextAlign.center),
                ))),
      ),
      child: ListView.builder(
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        itemCount: menuItems.length,
        itemBuilder: (_, index) {
          final item = menuItems[index];
          return Obx(() => CheckboxListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                value: selection.contains(item),
                controlAffinity: ListTileControlAffinity.trailing,
                title: Text(itemToString(item)),
                onChanged: (checked) {
                  if (checked == true) {
                    selection.add(item);
                  } else {
                    selection.remove(item);
                  }
                },
              ));
        },
      ),
    );
    if (result != null && context.mounted) onConfirm?.call(result);
  }
}
