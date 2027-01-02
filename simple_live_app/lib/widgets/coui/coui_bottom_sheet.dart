import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

Future<T?> showCouiBottomSheet<T>(
  BuildContext context, {
  required String title,
  required Widget child,
  double maxWidth = 600,
  double heightFactor = .64,
  bool wrapContent = false,
  bool shrinkWrap = false,
  Widget? footer,
}) {
  return showModalBottomSheet<T>(
    context: context,
    constraints: BoxConstraints(maxWidth: maxWidth),
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => CouiBottomSheet(
      title: title,
      heightFactor: heightFactor,
      wrapContent: wrapContent,
      shrinkWrap: shrinkWrap,
      footer: footer,
      child: child,
    ),
  );
}

/// Scrollable bodies (lists, players and tag managers) need a bounded viewport.
/// Short groups of controls can opt into a scroll view that hugs the content.
class CouiBottomSheet extends StatelessWidget {
  const CouiBottomSheet({
    super.key,
    required this.title,
    this.heightFactor = .64,
    required this.child,
    this.wrapContent = false,
    this.shrinkWrap = false,
    this.footer,
  });
  final String title;
  final double heightFactor;
  final Widget child;
  final bool wrapContent;

  /// Lists with their own viewport can shrink to their contents without nesting scroll views.
  final bool shrinkWrap;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardSpace = keyboard + (keyboard > 0 ? 16 : 0);
    // Follow the platform's current keyboard metrics without a second animation:
    // an AnimatedPadding would lag behind the keyboard while it is opening.
    return Padding(
      padding: EdgeInsets.only(bottom: keyboardSpace),
      child: SafeArea(
          top: false,
          child: LayoutBuilder(builder: (context, constraints) {
            final height = constraints.maxHeight;
            // Apply the preferred fraction before subtracting the keyboard,
            // then clamp to the remaining viewport. Applying it afterwards
            // needlessly shrinks an already tiny body below a text field's height.
            final preferredHeight = (height + keyboardSpace) * heightFactor;
            final preferredMaxHeight = math.min(height, math.min(620.0, math.max(0.0, preferredHeight)));
            final showTitle = preferredMaxHeight >= (footer == null ? 104 : 172);
            // In compact sheets without a footer, use otherwise empty screen
            // space for dismiss instead of taking it from the first list row.
            final maxHeight =
                !showTitle && footer == null ? math.min(height, preferredMaxHeight + 48) : preferredMaxHeight;
            final compactHeaderHeight = math.min(48.0, maxHeight);
            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (maxHeight >= 300)
                  Center(
                      child: Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 2),
                    width: 36,
                    height: 4,
                    decoration:
                        ShapeDecoration(shape: const StadiumBorder(), color: theme.bottomSheetTheme.dragHandleColor),
                  )),
                if (showTitle)
                  Padding(
                      padding: const EdgeInsets.only(left: 20, right: 8),
                      child: Row(children: [
                        Expanded(
                            child: Semantics(
                                header: true,
                                child: Text(title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)))),
                        CloseButton(onPressed: () => Navigator.of(context).pop()),
                      ]))
                else if (footer == null)
                  // Drop the title on tiny viewports, never the dismiss action.
                  SizedBox(
                    height: compactHeaderHeight,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: CloseButton(onPressed: () => Navigator.of(context).pop()),
                      ),
                    ),
                  ),
                Flexible(
                  fit: wrapContent || shrinkWrap ? FlexFit.loose : FlexFit.tight,
                  child: wrapContent
                      ? SingleChildScrollView(padding: const EdgeInsets.only(bottom: 12), child: child)
                      : child,
                ),
                if (footer != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: showTitle ? maxHeight * .55 : math.min(maxHeight, math.max(48.0, maxHeight * .55)),
                    ),
                    // Share one action row instead of spending another 48dp
                    // above the footer. Both dismiss and confirm stay reachable
                    // even after rotating a selected list into a tiny viewport.
                    child: showTitle
                        ? SingleChildScrollView(primary: false, child: footer!)
                        : Row(children: [
                            Expanded(child: SingleChildScrollView(primary: false, child: footer!)),
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: CloseButton(onPressed: () => Navigator.of(context).pop()),
                            ),
                          ]),
                  ),
              ]),
            );
          })),
    );
  }
}
