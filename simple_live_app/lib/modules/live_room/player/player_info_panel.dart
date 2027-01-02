import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/widgets/coui/coui_surface.dart';
import 'package:simple_live_app/widgets/settings/settings_action.dart';
import 'package:simple_live_app/widgets/settings/settings_card.dart';
import 'package:simple_live_app/widgets/settings/settings_switch.dart';

/// Keep the displayed values and the copied details from the same player snapshot.
class PlayerInfoPanel extends StatelessWidget {
  const PlayerInfoPanel(
      {super.key, required this.state, required this.osd, required this.toggleOsd, required this.onCopy});
  final PlayerState state;
  final bool osd;
  final VoidCallback toggleOsd;
  final ValueChanged<String> onCopy;

  static String? _rate(double? bits) {
    if (bits == null || !bits.isFinite || bits <= 0) return null;
    if (bits >= 1000000) return '${(bits / 1000000).toStringAsFixed(2)} Mbps';
    return '${(bits / 1000).round()} kbps';
  }

  static String _track(String id) => switch (id) { 'auto' => '自动', 'no' => '已关闭', _ => '轨道 $id' };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final video = state.track.video;
    final audio = state.track.audio;
    final vp = state.videoParams;
    final ap = state.audioParams;
    final width = state.width ?? vp.w;
    final height = state.height ?? vp.h;
    final resolution = width != null && height != null && width > 0 && height > 0 ? '$width × $height' : null;
    final sampleRate = ap.sampleRate ?? audio.samplerate;
    final playlist = state.playlist;
    final media = playlist.index < 0 ? null : playlist.medias.elementAtOrNull(playlist.index);
    final host = media == null ? null : Uri.tryParse(media.uri)?.host;
    String? join(List<String?> values) {
      final text = values.whereType<String>().where((v) => v.isNotEmpty).join(' · ');
      return text.isEmpty ? null : text;
    }

    Widget row(String name, String label, String? value, {Object? detail}) {
      final canCopy = value != null || detail != null;
      return SettingsAction(
        title: label,
        subtitle: value ?? '暂无数据',
        onTap: canCopy ? () => onCopy('$name\n${detail ?? value}') : null,
        trailing: canCopy
            ? Icon(Icons.copy_rounded, size: 18, color: colors.onSurfaceVariant, semanticLabel: '复制$label')
            : const SizedBox.shrink(),
      );
    }

    Widget group(List<Widget> rows) => CouiSurface(
        color: colors.surfaceContainer,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, child) in rows.indexed) ...[
            if (i > 0) const Divider(height: .5, indent: 16, endIndent: 16),
            child,
          ],
        ]));
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
      CouiSurface(
          color: colors.primaryContainer,
          child: InkWell(
            onTap: resolution == null ? null : () => onCopy('Resolution\n${width}x$height'),
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: LayoutBuilder(builder: (context, constraints) {
                  final icon = Icon(Icons.live_tv_rounded, color: colors.primary, size: 30);
                  final copy = resolution == null
                      ? null
                      : Icon(Icons.copy_rounded, size: 18, semanticLabel: '复制分辨率', color: colors.primary);
                  final description = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('画面分辨率', style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                    Text(resolution ?? '暂未获取',
                        style:
                            theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: colors.primary)),
                  ]);
                  // Keep real accessibility sizing. Scaling down the entire
                  // resolution can make it smaller as the system font grows.
                  if (constraints.maxWidth < MediaQuery.textScalerOf(context).scale(24) * 10 + 76) {
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [icon, const Spacer(), if (copy != null) copy]),
                      const SizedBox(height: 8),
                      description,
                    ]);
                  }
                  return Row(children: [
                    icon,
                    const SizedBox(width: 14),
                    Expanded(child: description),
                    if (copy != null) copy,
                  ]);
                })),
          )),
      SettingsSwitch(value: osd, title: '显示播放统计', subtitle: '在画面上叠加实时参数（OSD）', onChanged: (_) => toggleOsd()),
      const SettingsHeading('视频', first: true),
      group([
        row(
            'VideoTrack',
            '视频轨道',
            join([
              _track(video.id),
              video.codec?.toUpperCase(),
              if (video.fps != null) '${video.fps!.toStringAsFixed(2)} fps'
            ]),
            detail: video),
        row('VideoParams', '画面格式', join([vp.pixelformat, vp.colormatrix, vp.primaries]), detail: vp),
        row('VideoBitrate', '视频码率', _rate(state.videoBitrate), detail: state.videoBitrate),
      ]),
      const SettingsHeading('音频'),
      group([
        row('AudioTrack', '音频轨道', join([audio.uri ? '外部音轨' : _track(audio.id), audio.codec?.toUpperCase()]),
            detail: audio),
        row('AudioParams', '音频格式',
            join([ap.format, if (sampleRate != null) '$sampleRate Hz', ap.hrChannels ?? ap.channels]),
            detail: ap),
        row('AudioBitrate', '音频码率', _rate(state.audioBitrate), detail: state.audioBitrate),
        row('Volume', '音量', '${state.volume.round()}%', detail: state.volume),
      ]),
      const SettingsHeading('媒体'),
      group([row('Media', '播放来源', host == null || host.isEmpty ? null : host)]),
    ]);
  }
}
