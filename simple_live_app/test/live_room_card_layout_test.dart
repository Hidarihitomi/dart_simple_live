import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/widgets/live_room_card.dart';
import 'package:simple_live_core/simple_live_core.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('直播卡片窄列长标题与人气标识保持在卡片内 $scale', (tester) async {
      const title = '华境第三次直播专场带你了解全新功能';
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
            body: Center(
                child: SizedBox(
                    width: 156,
                    child: LiveRoomCard(
                      Sites.allSites['douyu']!,
                      LiveRoomItem(roomId: '1', title: title, userName: '主播', cover: '', online: 15000),
                      tag: '全部',
                    )))),
      ));
      final card = tester.getRect(find.byType(LiveRoomCard));
      final count = tester.getRect(find.text('1.5万'));
      expect(count.right, closeTo(card.right - 16, .1));
      expect(count.bottom, lessThan(tester.getTopLeft(find.text(title)).dy));
      expect(find.text('全部'), findsNothing);
      expect(tester.widget<Text>(find.text(title)).maxLines, 2);
      expect(find.text('主播').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
