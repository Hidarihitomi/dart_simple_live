import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/modules/live_room/player/player_info_panel.dart';
import 'package:simple_live_app/modules/live_room/player/player_option_list.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

Widget _host(Widget child, double scale) => MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.dark),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: child),
    );

void main() {
  for (final (size, scale) in [
    (const Size(180, 320), 2.0),
    (const Size(180, 320), 3.5),
    (const Size(240, 320), 3.5),
    (const Size(320, 180), 2.0),
    (const Size(320, 180), 3.5),
  ]) {
    for (final checkmark in [false, true]) {
      testWidgets('线路菜单在 $size / $scale 字号 / checkmark=$checkmark 可完整换行并重选', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        final selected = <int>[];
        await tester.pumpWidget(_host(
          PlayerOptionList(
            labels: const ['线路1', '线路2'],
            selected: 0,
            useCheckmark: checkmark,
            format: (index) => index == 0 ? 'FLV' : 'HLS',
            onSelected: selected.add,
          ),
          scale,
        ));
        expect(tester.takeException(), isNull);
        expect(MediaQuery.textScalerOf(tester.element(find.text('FLV'))).scale(10), scale * 10);
        final last = find.text('线路2');
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        await tester.tap(last);
        expect(selected, [1]);
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets('播放信息在 $size / $scale 字号保留可读分辨率并可滚动复制', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final copied = <String>[];
      var toggles = 0;
      await tester.pumpWidget(_host(
        PlayerInfoPanel(
          state: PlayerState(
            width: 1920,
            height: 1080,
            playlist: Playlist([Media('https://example.invalid/live.flv')]),
          ),
          osd: false,
          toggleOsd: () => toggles++,
          onCopy: copied.add,
        ),
        scale,
      ));
      expect(tester.takeException(), isNull);
      final resolution = find.text('1920 × 1080');
      final render = tester.renderObject<RenderBox>(resolution);
      // Accessibility must not be implemented by visually shrinking scaled text.
      final transform = render.getTransformTo(null);
      expect(transform.entry(0, 0).abs(), closeTo(1, 0.001));
      await tester.ensureVisible(find.byIcon(Icons.copy_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.copy_rounded).first);
      expect(copied, ['Resolution\n1920x1080']);
      await tester.scrollUntilVisible(find.text('显示播放统计'), size.height / 2);
      await tester.pumpAndSettle();
      await tester.tap(find.text('显示播放统计'));
      expect(toggles, 1);
      await tester.scrollUntilVisible(find.text('播放来源'), size.height / 2, maxScrolls: 100);
      await tester.pumpAndSettle();
      await tester.tap(find.text('播放来源'));
      expect(copied.last, 'Media\nexample.invalid');
      expect(tester.takeException(), isNull);
    });
  }
}
