import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';

class AppLoaddingWidget extends StatelessWidget {
  const AppLoaddingWidget({super.key, this.message = ''});
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = message.trim();
    final spinner = CupertinoActivityIndicator(radius: 11, color: theme.colorScheme.primary);
    return Center(
      child: Semantics(
        liveRegion: true,
        label: text.isEmpty ? '正在加载' : null,
        child: CouiSurface(
          radius: text.isEmpty ? 16 : 24,
          padding: const EdgeInsets.all(14),
          child: text.isEmpty
              ? spinner
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    spinner,
                    const SizedBox(width: 12),
                    Flexible(
                        child: Text(text,
                            maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium)),
                    const SizedBox(width: 4),
                  ]),
                ),
        ),
      ),
    );
  }
}
