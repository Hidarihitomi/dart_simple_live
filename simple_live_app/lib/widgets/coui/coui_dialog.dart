import 'dart:math' as math;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

Future<T?> showCouiDialog<T>(Widget dialog, {bool dismissible = true}) {
  final dark = Get.context == null ? false : Theme.of(Get.context!).brightness == Brightness.dark;
  return Get.dialog<T>(
    dismissible ? dialog : PopScope(canPop: false, child: dialog),
    barrierDismissible: dismissible,
    useSafeArea: false,
    transitionDuration: const Duration(milliseconds: 250),
    transitionCurve: const Cubic(.3, 0, .1, 1),
    barrierColor: Colors.black.withValues(alpha: dark ? .6 : .2),
  );
}

/// Phone dialogs sit above the gesture area. Large windows use a centered panel.
class CouiDialog extends StatelessWidget {
  const CouiDialog(
      {super.key,
      this.title,
      required this.child,
      this.onConfirm,
      this.confirmEnabled = true,
      this.confirm = '',
      this.cancel = '',
      this.onCancel,
      this.destructive = false,
      this.actions});

  final Widget? title;
  final Widget child;
  final String confirm;
  final String cancel;
  final bool destructive;
  final VoidCallback? onConfirm;
  final bool confirmEnabled;
  final VoidCallback? onCancel;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    final phone = size.width < 600 && size.height > size.width;
    final short = size.height < 480 && size.width > size.height;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    // Dialog already adds MediaQuery.viewInsets to insetPadding. Only add
    // the design margin and system gesture area here, not the keyboard again.
    final insets = MediaQuery.paddingOf(context);
    final bottom = phone && !keyboard ? math.max(32.0, insets.bottom + 10) : insets.bottom + 10;
    return Dialog(
      alignment: phone ? Alignment.bottomCenter : Alignment.center,
      insetPadding: EdgeInsets.fromLTRB(16 + insets.left, 10 + insets.top, 16 + insets.right, bottom),
      constraints: BoxConstraints(maxWidth: 392, maxHeight: short ? 306 : 632),
      clipBehavior: Clip.antiAlias,
      shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(short || size.width < 320 || keyboard ? 28 : 45)),
      child: LayoutBuilder(builder: (context, bounds) {
        final side = bounds.maxWidth < 280 ? 16.0 : 24.0;
        final body = Padding(
          padding: EdgeInsets.fromLTRB(side, short ? 16 : 24, side, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null) ...[
              Semantics(
                  namesRoute: true,
                  header: true,
                  child: DefaultTextStyle.merge(
                      style: theme.dialogTheme.titleTextStyle ?? theme.textTheme.titleLarge,
                      textAlign: TextAlign.center,
                      child: title!)),
              const SizedBox(height: 12),
            ],
            DefaultTextStyle.merge(
                style: theme.dialogTheme.contentTextStyle ?? theme.textTheme.bodyMedium, child: child),
          ]),
        );
        final hasExtra = actions?.isNotEmpty ?? false;
        final scale = MediaQuery.textScalerOf(context).scale(16);
        final label = confirm.isEmpty ? '确定' : confirm;
        final backLabel = cancel.isEmpty ? '取消' : cancel;
        final stacked = onCancel != null &&
            onConfirm != null &&
            math.max(label.runes.length, backLabel.runes.length) * scale + 24 > (bounds.maxWidth - 40) / 2;
        final buttons = <Widget>[
          if (onCancel != null)
            FilledButton.tonal(
                style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.surfaceContainerHigh,
                    foregroundColor: theme.colorScheme.onSurface,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                onPressed: onCancel,
                child: Text(backLabel, textAlign: TextAlign.center)),
          if (onConfirm != null)
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: destructive ? theme.colorScheme.error : null,
                    foregroundColor: destructive ? theme.colorScheme.onError : null,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                onPressed: confirmEnabled ? onConfirm : null,
                child: Text(label, textAlign: TextAlign.center)),
        ];
        final footer = Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (hasExtra) Wrap(alignment: WrapAlignment.center, spacing: 6, children: actions!),
                if (stacked)
                  ...buttons
                else if (buttons.isNotEmpty)
                  Row(spacing: 8, children: [for (final button in buttons) Expanded(child: button)]),
              ],
            ));
        // Move only the footer when space runs out. Replacing the body's
        // scroll view on keyboard or window resize loses focus and wheel state.
        final scrollFooter = hasExtra || bounds.maxHeight < (stacked ? 260 : 176) || scale > 32;
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [body, if (scrollFooter) footer],
              ),
            ),
          ),
          if (!scrollFooter) footer,
        ]);
      }),
    );
  }
}
