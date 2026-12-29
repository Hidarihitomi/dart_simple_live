import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/net_image.dart';
import 'package:simple_live_core/simple_live_core.dart';

class SuperChatCard extends StatelessWidget {
  const SuperChatCard(this.message, {super.key});

  final LiveSuperChatMessage message;

  // 直播平台提供这两种底色。按合成后的亮度分别选择正文和标题颜色，
  // 避免深色主题或浅色 SC 卡片出现白底白字。
  Color _foreground(Color background) => background.computeLuminance() > .179 ? Colors.black : Colors.white;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final header = Color.alphaBlend(Utils.convertHexColor(message.backgroundColor), theme.colorScheme.surface);
    final body = Color.alphaBlend(Utils.convertHexColor(message.backgroundBottomColor), header);
    final foreground = _foreground(header);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final end = message.endTime.millisecondsSinceEpoch ~/ 1000;
    final remain = (end - now).clamp(0, 7200);
    final avatar = ClipOval(child: NetImage(message.face, width: 40, height: 40));
    final name = Text(
      message.userName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(color: foreground),
    );
    final price = Text('￥${message.price}', style: theme.textTheme.labelMedium?.copyWith(color: foreground));
    final countdown = DecoratedBox(
      decoration: ShapeDecoration(color: foreground.withAlpha(20), shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text('$remain 秒', style: theme.textTheme.labelSmall?.copyWith(color: foreground)),
      ),
    );
    return CouiSurface(
      color: header,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: AppStyle.edgeInsetsA12,
            child: LayoutBuilder(builder: (context, constraints) {
              // 侧栏和大字号下让金额与倒计时另起一行，避免挤掉昵称。
              if (constraints.maxWidth < 76 + MediaQuery.textScalerOf(context).scale(126)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [avatar, AppStyle.hGap12, Expanded(child: name)]),
                    AppStyle.vGap8,
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [price, countdown],
                    ),
                  ],
                );
              }
              return Row(children: [
                avatar,
                AppStyle.hGap12,
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, price])),
                AppStyle.hGap8,
                countdown,
              ]);
            }),
          ),
          ColoredBox(
            color: body,
            child: Padding(
              padding: AppStyle.edgeInsetsA12,
              child: SelectableText(message.message,
                  style: theme.textTheme.bodyMedium?.copyWith(color: _foreground(body))),
            ),
          ),
        ],
      ),
    );
  }
}
