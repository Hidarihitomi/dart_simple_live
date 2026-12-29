import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/models/db/follow_user_block.dart';
import 'package:simple_live_app/modules/live_room/live_room_page.dart';
import 'package:simple_live_app/modules/live_room/room_block_input.dart';
import 'package:simple_live_app/services/db_service.dart';
import 'package:simple_live_app/services/follow_block_service.dart';
import 'package:simple_live_app/widgets/coui/coui_segmented.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';

class _RoomStore extends DBService {
  FollowUserBlock stored =
      FollowUserBlock(id: 'site_1', siteId: 'site', roomId: '1', blockWords: [], blockAccounts: []);

  @override
  FollowUserBlock getFollowUserBlockOrDefault(String id) => stored;

  @override
  Future<void> setFollowUserBlock(FollowUserBlock block) async {
    stored = block;
  }
}

void main() {
  testWidgets('横竖屏切换保留直播间当前分段，极矮分屏给操作栏留出空间', (tester) async {
    const player = Key('player');
    Future<void> resize(Size size) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Center(
                child: SizedBox.fromSize(
          size: size,
          child: LiveRoomLayout(
            landscape: size.width > size.height,
            player: const SizedBox.expand(key: player),
            profile: const SizedBox(height: 80),
            messages: const DefaultTabController(
              length: 2,
              child: Column(children: [
                CouiSegmented(tabs: [Text('聊天'), Text('设置')]),
                Expanded(child: TabBarView(children: [Text('消息'), Text('聊天设置')])),
              ]),
            ),
          ),
        ))),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await resize(const Size(320, 540));
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    for (final size in [const Size(680, 230), const Size(320, 180), const Size(320, 540)]) {
      await resize(size);
      expect(DefaultTabController.of(tester.element(find.byType(CouiSegmented))).index, 1);
    }
    await resize(const Size(320, 88));
    expect(tester.getSize(find.byType(CouiSegmented)).height, 40);
    expect(tester.getSize(find.byKey(player)).height, 48);
    await resize(const Size(320, 72));
    expect(tester.getSize(find.byKey(player)).height, 72);
  });

  testWidgets('屏蔽用户名与关键词分别提交，忽略空白并重置输入框', (tester) async {
    final words = <String>[];
    final accounts = <String>[];
    Future<void> showInput(bool blockWords) async {
      await tester.pumpWidget(MaterialApp(
        theme: CouiTheme.build(brightness: Brightness.dark),
        home: Scaffold(
            body: SizedBox(
                width: 240,
                child: RoomBlockInput(
                  blockWords: blockWords,
                  onAddWord: words.add,
                  onAddAccount: accounts.add,
                ))),
      ));
    }

    await showInput(false);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(accounts, isEmpty);
    await tester.enterText(find.byType(TextField), '  用户甲 ');
    await tester.pump();
    await tester.tap(find.byTooltip('添加用户'));
    await tester.pump();
    expect(accounts, ['用户甲']);
    expect(words, isEmpty);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await showInput(true);
    await tester.enterText(find.byType(TextField), '  关键词 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(words, ['关键词']);
    expect(accounts, ['用户甲']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手输的不同用户可以分别保存、移除，已知 UID 仍按 UID 去重', (tester) async {
    Get.testMode = true;
    addTearDown(() => Get.reset());
    final store = _RoomStore();
    Get.put<DBService>(store);
    final service = FollowBlockService();
    FollowUserBlock read() => service.getBlock(siteId: 'site', roomId: '1');
    Future<void> add(String name, {String uid = '0'}) async {
      final account = FollowUserBlockAccount(uid: uid, name: name);
      final room = read();
      room.blockAccounts.add(account);
      expect(store.stored.blockAccounts.length, room.blockAccounts.length - 1);
      await service.addBlockAccount(siteId: 'site', roomId: '1', account: account);
    }

    await add('甲');
    await add('乙');
    await add('甲');
    await add('丙', uid: '42');
    await add('丙的新名字', uid: '42');
    expect(read().blockAccounts.map((account) => account.name), ['甲', '乙', '丙']);
    await service.removeBlockAccount(siteId: 'site', roomId: '1', name: '甲');
    expect(read().blockAccounts.map((account) => account.name), ['乙', '丙']);
    expect(read().blockWords, isEmpty);
  });
}
