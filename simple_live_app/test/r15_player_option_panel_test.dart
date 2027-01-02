import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/modules/live_room/player/player_option_list.dart';
import 'package:simple_live_app/widgets/coui/coui_side_panel.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

const _captureKey = Key('option-panel-capture');
const _qualities = ['蓝光15M', '蓝光8M', '蓝光4M', '超清', '流畅'];

Widget _host({
  List<String> labels = _qualities,
  int selected = 0,
  bool checkmark = true,
  Brightness brightness = Brightness.light,
  double scale = 1,
  double width = 320,
  String title = '清晰度',
  String Function(int)? format,
  ValueChanged<int>? onSelected,
  Widget? child,
}) =>
    MaterialApp(
      theme: CouiTheme.build(brightness: brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: RepaintBoundary(
        key: _captureKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Align(
            alignment: Alignment.centerRight,
            child: CouiSidePanel(
              title: title,
              onClose: () {},
              width: width,
              child: child ??
                  PlayerOptionList(
                    labels: labels,
                    selected: selected,
                    useCheckmark: checkmark,
                    format: format,
                    onSelected: onSelected ?? (_) {},
                  ),
            ),
          ),
        ),
      ),
    );

void _window(WidgetTester tester, {Size size = const Size(900, 410), double left = 0, double right = 0}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = FakeViewPadding(left: left, right: right);
  addTearDown(tester.view.reset);
}

Future<ui.Image> _image(WidgetTester tester) => tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_captureKey));
      return boundary.toImage(pixelRatio: 1);
    }).then((image) => image!);

void main() {
  for (final (left, right) in [(0.0, 0.0), (44.0, 0.0), (0.0, 44.0), (44.0, 20.0)]) {
    for (final checkmark in [true, false]) {
      testWidgets('右侧选项不重复避让左侧挖孔 L=$left R=$right checkmark=$checkmark', (tester) async {
        _window(tester, left: left, right: right);
        await tester.pumpWidget(_host(checkmark: checkmark));
        final panel = tester.getRect(find.byType(PlayerOptionList));
        final label = tester.getRect(find.text('蓝光15M'));
        expect(label.left - panel.left, closeTo(28, .01));
        expect(panel.width, 320);
        expect(panel.right, 900 - right);
        final media = MediaQuery.of(tester.element(find.byType(PlayerOptionList)));
        expect(media.padding.left, 0);
        expect(media.padding.right, 0);
        expect(media.size, const Size(900, 410));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('宽侧栏仍先按完整窗口安全区限宽，再移除已避开的左 inset', (tester) async {
    _window(tester, size: const Size(360, 410), left: 44, right: 20);
    await tester.pumpWidget(_host(width: 800));
    final panel = tester.getRect(find.byType(PlayerOptionList));
    expect(panel, const Rect.fromLTRB(44, 57, 340, 410));
    expect(MediaQuery.sizeOf(tester.element(find.byType(PlayerOptionList))), const Size(360, 410));
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    for (final (labels, selected) in [
      (_qualities, 0),
      (_qualities, 2),
      (_qualities, 4),
      (const ['蓝光15M'], 0),
    ]) {
      testWidgets('选中项 $selected/${labels.length} 四角独立圆润且相邻行不受染 $brightness', (tester) async {
        _window(tester);
        await tester.pumpWidget(_host(labels: labels, selected: selected, brightness: brightness));
        await tester.pumpAndSettle();
        final tiles = find.byType(ListTile);
        final rect = tester.getRect(tiles.at(selected));
        final surface = CouiTheme.build(brightness: brightness).colorScheme.surface;
        final image = await _image(tester);
        final pixels = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
        int argb(int x, int y) {
          final i = (y * image.width + x) * 4;
          return (pixels.getUint8(i + 3) << 24) |
              (pixels.getUint8(i) << 16) |
              (pixels.getUint8(i + 1) << 8) |
              pixels.getUint8(i + 2);
        }

        for (final point in [
          rect.topLeft + const Offset(1, 1),
          rect.topRight + const Offset(-2, 1),
          rect.bottomLeft + const Offset(1, -2),
          rect.bottomRight + const Offset(-2, -2),
        ]) {
          expect(argb(point.dx.floor(), point.dy.floor()), surface.toARGB32(), reason: '选中背景的四个角必须露出面板底色');
        }
        expect(argb((rect.left + 5).floor(), rect.center.dy.floor()), isNot(surface.toARGB32()));
        image.dispose();
        expect(find.descendant(of: find.byType(PlayerOptionList), matching: find.byType(Divider)), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('选中状态变化不挤窄标题、格式徽标或导致换行跳动', (tester) async {
    _window(tester);
    final labels = ['较长的线路名字测试蓝光画质选项', '线路2'];
    Future<Rect> labelAt(int selected) async {
      await tester.pumpWidget(_host(labels: labels, selected: selected, format: (_) => 'FLV'));
      await tester.pumpAndSettle();
      return tester.getRect(find.text(labels.first));
    }

    final selected = await labelAt(0);
    final unselected = await labelAt(1);
    expect(selected, unselected);
    expect(tester.takeException(), isNull);
  });

  testWidgets('整行可点击，当前选项可重选，勾选随状态移动且语义正确', (tester) async {
    _window(tester);
    final semantics = tester.ensureSemantics();
    var selected = 0;
    final changes = <int>[];
    await tester.pumpWidget(StatefulBuilder(builder: (context, setState) {
      return _host(
        selected: selected,
        onSelected: (value) {
          changes.add(value);
          setState(() => selected = value);
        },
      );
    }));
    for (final index in [0, 2, 4, 4]) {
      final tile = find.byType(ListTile).at(index);
      await tester.tapAt(tester.getRect(tile).centerLeft + const Offset(4, 0));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(tester.widget<ListTile>(tile).selected, isTrue);
      expect(
          tester.getSemantics(find.text(_qualities[index])),
          matchesSemantics(
            label: _qualities[index],
            isSelected: true,
            isButton: true,
            hasSelectedState: true,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: true,
            hasTapAction: true,
            hasFocusAction: true,
          ));
    }
    expect(changes, [0, 2, 4, 4]);
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0, 3.5]) {
    testWidgets('短窄侧栏 $scale 倍字可滚动至末尾，徽标完整并保留真实字号', (tester) async {
      _window(tester, size: const Size(240, 180), left: 44);
      final changes = <int>[];
      await tester.pumpWidget(_host(
        labels: List.generate(20, (i) => '线路${i + 1}'),
        format: (_) => 'HLS',
        scale: scale,
        onSelected: changes.add,
      ));
      final last = find.text('线路20');
      await tester.scrollUntilVisible(last, 100, maxScrolls: 100);
      await tester.pumpAndSettle();
      // A genuinely scaled title can be taller than this 123dp viewport.
      // Tap the visible portion rather than an offscreen text-box centre.
      final viewport = tester.getRect(find.byType(PlayerOptionList));
      final visible = tester.getRect(last).intersect(viewport);
      expect(visible.height, greaterThan(0));
      await tester.tapAt(visible.center);
      expect(changes, [19]);
      expect(MediaQuery.textScalerOf(tester.element(last)).scale(10), scale * 10);
      expect(tester.renderObject<RenderBox>(last).getTransformTo(null).entry(0, 0), 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('单选按钮模式仍保留分组与方向键导航', (tester) async {
    _window(tester, left: 44);
    final changes = <int>[];
    await tester.pumpWidget(_host(checkmark: false, onSelected: changes.add));
    expect(find.byType(RadioGroup<int>), findsOneWidget);
    expect(find.byType(RadioListTile<int>), findsNWidgets(5));
    expect(find.descendant(of: find.byType(PlayerOptionList), matching: find.byType(Divider)), findsNWidgets(4));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab); // Back button.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab); // Selected radio.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(changes, [1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('侧栏布局预览（可选导出，不含直播画面）', (tester) async {
    _window(tester, left: 44);
    final directory = Platform.environment['R15_CAPTURE_DIR'];
    for (final routes in [true, false]) {
      await tester.pumpWidget(_host(
        title: routes ? '线路' : '清晰度',
        labels: routes ? const ['线路1', '线路2', '线路3'] : _qualities,
        format: routes ? (_) => 'FLV' : null,
      ));
      await tester.pumpAndSettle();
      if (directory != null) {
        final image = await _image(tester);
        final bytes = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png)))!;
        await tester.runAsync(
            () => File('$directory/${routes ? 'routes' : 'qualities'}.png').writeAsBytes(bytes.buffer.asUint8List()));
        image.dispose();
      }
      expect(tester.takeException(), isNull);
    }
  });
}
