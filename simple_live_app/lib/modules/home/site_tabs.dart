import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/widgets/coui/coui_segmented.dart';

/// Keep the logo, label and tab view in the user's platform order.
class SiteTabs extends StatelessWidget implements PreferredSizeWidget {
  final TabController controller;
  final bool inline;

  const SiteTabs({required this.controller, this.inline = false, super.key});

  @override
  Size get preferredSize => Size.fromHeight(inline ? 40 : 48);

  @override
  Widget build(BuildContext context) {
    final sites = Sites.supportSites;
    return Padding(
      padding: inline ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final slot = constraints.maxWidth / sites.length;
              final fontSize = MediaQuery.textScalerOf(context).scale(14);
              final showName = slot >= 64;
              final showLogo = !showName || slot >= fontSize * 2 + 32;
              final fullName = slot >= 98 && slot >= fontSize * 4 + 32;
              return CouiSegmented(
                controller: controller,
                tabs: [
                  for (final site in sites)
                    Semantics(
                      label: site.name,
                      excludeSemantics: true,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (showLogo)
                            if (slot < 32)
                              Flexible(child: Image.asset(site.logo, width: 18, height: 18))
                            else
                              Image.asset(site.logo, width: 18, height: 18),
                          if (showLogo && showName) const SizedBox(width: 5),
                          if (showName)
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  fullName
                                      ? site.name
                                      : site.name == '哔哩哔哩'
                                          ? 'B站'
                                          : site.name.replaceFirst('直播', ''),
                                  maxLines: 1,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// In landscape keep the platform switcher in the toolbar for more room below.
class SitePage extends StatelessWidget {
  final TabController controller;
  final String title;
  final Widget Function(String id) pageBuilder;
  final VoidCallback? onSearch;

  const SitePage({required this.controller, required this.title, required this.pageBuilder, this.onSearch, super.key});

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height <= 460;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: compact ? SiteTabs(controller: controller, inline: true) : Text(title),
        actions: [
          if (onSearch != null && compact && MediaQuery.sizeOf(context).width < 440)
            IconButton(onPressed: onSearch, tooltip: '搜索', icon: const Icon(Icons.search_rounded))
          else if (onSearch != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 16),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: colors.onSurfaceVariant,
                  backgroundColor: colors.surfaceContainerHigh,
                  minimumSize: const Size(40, 40),
                  shape: const StadiumBorder(),
                ),
                onPressed: onSearch,
                icon: const Icon(Icons.search_rounded, size: 20),
                label: const Text('搜索'),
              ),
            ),
        ],
        bottom: compact ? null : SiteTabs(controller: controller),
      ),
      body: TabBarView(
        controller: controller,
        children: [for (final site in Sites.supportSites) pageBuilder(site.id)],
      ),
    );
  }
}
