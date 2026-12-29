import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/mine/parse/parse_controller.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';

class ParsePage extends GetView<ParseController> {
  const ParsePage({super.key});

  static const _examples = {
    Constant.kBiliBili: 'live.bilibili.com/房间号\nb23.tv/短链接',
    Constant.kHuya: 'www.huya.com/房间号',
    Constant.kDouyu: 'www.douyu.com/房间号\nwww.douyu.com/topic/专题?rid=房间号',
    Constant.kDouyin: 'live.douyin.com/房间号\nv.douyin.com/短链接/\nwebcast.amemv.com/douyin/webcast/reflow/房间号',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('链接解析')),
      body: SettingsListView(children: [
        SettingsCard(
            child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Obx(() {
            final busy = controller.busy.value;
            final error = controller.error.value;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                    child: Text('直播间链接', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600))),
                TextButton.icon(
                    onPressed: busy ? null : controller.paste,
                    icon: const Icon(Icons.content_paste_rounded, size: 17),
                    label: const Text('粘贴')),
              ]),
              TextField(
                controller: controller.input,
                minLines: 3,
                maxLines: 5,
                readOnly: busy,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => controller.submit(),
                onChanged: (_) => controller.error.value = '',
                decoration: InputDecoration(
                  hintText: '粘贴直播链接或分享文字',
                  hintMaxLines: 3,
                  contentPadding: const EdgeInsets.all(14),
                  errorText: error.isEmpty ? null : error,
                  errorMaxLines: 5,
                  suffixIcon: ValueListenableBuilder(
                    valueListenable: controller.input,
                    builder: (context, value, _) => value.text.isEmpty || busy
                        ? const SizedBox.shrink()
                        : IconButton(
                            tooltip: '清空链接',
                            icon: const Icon(Icons.cancel_rounded, size: 19),
                            onPressed: () {
                              controller.input.clear();
                              controller.error.value = '';
                            },
                          ),
                  ),
                ),
              ),
              if (busy)
                const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(semanticsLabel: '正在解析')),
              const SizedBox(height: 12),
              LayoutBuilder(builder: (context, bounds) {
                final buttons = [
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        foregroundColor: theme.colorScheme.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10)),
                    onPressed: busy ? null : () => controller.submit(direct: true),
                    child: const Text('获取直链'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10)),
                    onPressed: busy ? null : () => controller.submit(),
                    child: const Text('打开直播间'),
                  ),
                ];
                if (bounds.maxWidth < 60 + 10 * MediaQuery.textScalerOf(context).scale(16)) {
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: buttons.reversed.toList());
                }
                return Row(spacing: 10, children: [for (final button in buttons) Expanded(child: button)]);
              }),
            ]);
          }),
        )),
        const SettingsHeading('支持的链接格式'),
        SettingsCard(
            child: Column(children: [
          for (final e in _examples.entries) ...[
            if (e.key != _examples.keys.first) const Divider(indent: 62, endIndent: 16),
            _example(context, Sites.allSites[e.key]!, e.value),
          ],
        ])),
      ]),
    );
  }

  Widget _example(BuildContext context, Site site, String examples) {
    final theme = Theme.of(context);
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.asset(site.logo, width: 34, height: 34, excludeFromSemantics: true)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(site.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500)),
            const SizedBox(height: 3),
            SelectableText(examples,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 13, height: 1.5)),
          ])),
        ]));
  }
}
