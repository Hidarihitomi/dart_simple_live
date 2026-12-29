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
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
          top: false,
          child: LayoutBuilder(builder: (context, constraints) {
            final height = constraints.maxHeight;
            final maxHeight = math.min(620.0, math.max(400.0, height * heightFactor));
            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (height >= 300)
                  Center(
                      child: Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 2),
                    width: 36,
                    height: 4,
                    decoration:
                        ShapeDecoration(shape: const StadiumBorder(), color: theme.bottomSheetTheme.dragHandleColor),
                  )),
                if (height >= (footer == null ? 104 : 172))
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
                      ])),
                Flexible(
                  fit: wrapContent || shrinkWrap ? FlexFit.loose : FlexFit.tight,
                  child: wrapContent
                      ? SingleChildScrollView(padding: const EdgeInsets.only(bottom: 12), child: child)
                      : child,
                ),
                if (footer != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: math.min(height, maxHeight) * .55),
                    child: SingleChildScrollView(primary: false, child: footer!),
                  ),
              ]),
            );
          })),
    );
  }
}
