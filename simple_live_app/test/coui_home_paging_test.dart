import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/modules/home/home_list_controller.dart';
import 'package:simple_live_app/modules/home/home_list_view.dart';
import 'package:simple_live_app/widgets/coui/coui_theme.dart';
import 'package:simple_live_core/simple_live_core.dart';
// ignore: implementation_imports
import 'package:simple_live_core/src/common/http_client.dart';

class _Feed extends HomeListController {
  _Feed(this.fetch) : super(Sites.allSites['douyu']!);
  final FutureOr<PageData<LiveRoomItem>> Function(int page) fetch;
  final pages = <int>[];
  final failures = <Object>[];

  @override
  void handleError(Object exception, {bool showPageError = false}) {
    failures.add(exception);
  }

  @override
  Future<PageData<LiveRoomItem>> getData(int page, int pageSize) async {
    pages.add(page);
    return fetch(page);
  }
}

PageData<LiveRoomItem> _rooms(int start, {int count = 20, bool more = true}) => PageData(
      List.generate(
          count, (i) => LiveRoomItem(roomId: '${start + i + 1}', title: '房间${start + i}', cover: '', userName: '主播')),
      hasMore: more,
    );

Future<void> _open(WidgetTester tester, _Feed c, {Size size = const Size(360, 720)}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  Get.put<HomeListController>(c, tag: c.site.id);
  await tester.pumpWidget(MaterialApp(
      theme: CouiTheme.build(brightness: Brightness.light),
      home: Scaffold(
        extendBody: true,
        bottomNavigationBar: const SizedBox(height: 92),
        body: HomeListView(c.site.id),
      )));
  await tester.pumpAndSettle();
}

class _Replies implements HttpClientAdapter {
  final replies = <Map>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancel) async =>
      ResponseBody.fromString(jsonEncode(replies.removeAt(0)), 200, headers: {
        'content-type': ['application/json']
      });
  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(() => Get.reset());
  testWidgets('热门直播剩一行时自动翻页，无需越过底部，末页不再请求', (tester) async {
    final c = _Feed((page) => _rooms((page - 1) * 20, more: page < 2));
    await _open(tester, c);
    expect(c.pages, [1]);
    final position = c.scrollController.position;
    position.jumpTo(position.maxScrollExtent - 350);
    await tester.pumpAndSettle();
    expect(c.pages, [1]);
    await tester.timedDragFrom(const Offset(180, 510), const Offset(0, -245), const Duration(milliseconds: 750));
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2]);
    expect(c.list, hasLength(40));
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(160, 520), const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2]);
    expect(find.text('房间39').hitTestable(), findsOneWidget);
  });

  testWidgets('快速滑到底、连续上拉时只发出一次下一页请求', (tester) async {
    final pending = Completer<PageData<LiveRoomItem>>();
    final c = _Feed((page) => page == 1 ? Future.value(_rooms(0)) : pending.future);
    await _open(tester, c);
    await tester.flingFrom(const Offset(160, 530), const Offset(0, -420), 4600);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.pages, [1, 2]);
    await tester.dragFrom(const Offset(160, 510), const Offset(0, -130));
    await tester.pump(const Duration(milliseconds: 150));
    expect(c.pages, [1, 2]);
    pending.complete(_rooms(20, more: false));
    await tester.pumpAndSettle();
    expect(c.list, hasLength(40));
    expect(c.scrollController.offset, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('上拉中预取失败不在松手时重复请求，新手势可重试，页尾只有单个居中圆环', (tester) async {
    final pending = Completer<PageData<LiveRoomItem>>();
    final c = _Feed((page) => page == 1 ? Future.value(_rooms(0)) : pending.future);
    await _open(tester, c);
    final position = c.scrollController.position;
    position.jumpTo(position.maxScrollExtent - 240);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(const Offset(165, 590));
    await gesture.moveBy(const Offset(0, -30));
    await gesture.moveBy(const Offset(0, -265));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -90));
    await tester.pump();
    final ring = find.byType(CircularProgressIndicator);
    void checkRing() {
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(ring, findsOneWidget);
      expect(tester.getCenter(ring).dx, closeTo(180, 1));
      expect(tester.getBottomLeft(ring).dy, lessThan(720 - 92));
      expect(tester.getSize(ring).width, lessThanOrEqualTo(26));
    }

    expect(c.pages, [1, 2]);
    checkRing();
    expect(tester.widget<CircularProgressIndicator>(ring).value, isNull);
    pending.completeError(TimeoutException('timeout'));
    await tester.pump();
    await tester.pump();
    // A second finger touching during this same drag is not a new retry gesture.
    final other = await tester.startGesture(const Offset(230, 320));
    await other.up();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2]);
    expect(find.textContaining('重试').hitTestable(), findsOneWidget);
    final retry = await tester.startGesture(const Offset(165, 510));
    await retry.moveBy(const Offset(0, -30));
    await retry.moveBy(const Offset(0, -100));
    await tester.pump();
    checkRing();
    expect(tester.widget<CircularProgressIndicator>(ring).value, 1);
    await retry.up();
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2, 2]);
    expect(find.textContaining('重试').hitTestable(), findsOneWidget);
  });

  testWidgets('首屏未填满时自动补页，数据到末尾后停下', (tester) async {
    final c = _Feed((page) => page == 1 ? _rooms(0, count: 2) : _rooms(2, more: false));
    await _open(tester, c, size: const Size(880, 720));
    expect(c.pages, [1, 2]);
    expect(c.list, hasLength(22));
    expect(c.canLoadMore.value, isFalse);
  });

  testWidgets('短列表补页失败后重排不自动重试，手动重试返回空页后移除页尾', (tester) async {
    var fail = true;
    final c = _Feed((page) {
      if (page == 1) return _rooms(0, count: 2);
      if (fail) throw TimeoutException('timeout');
      return _rooms(2, count: 0);
    });
    await _open(tester, c, size: const Size(880, 720));
    tester.view.physicalSize = const Size(960, 780);
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2]);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    fail = false;
    await tester.tap(find.textContaining('重试'));
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2, 2]);
    expect(c.canLoadMore.value, isFalse);
    expect(c.list, hasLength(2));
    expect(find.textContaining('重试'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  test('推荐整页重复时跳过这一页，保留后续新房间', () async {
    final c = _Feed((page) => page < 3 ? _rooms(0) : _rooms(18, more: false));
    await c.refreshData();
    await c.loadData();
    expect(c.pages, [1, 2, 3]);
    expect(c.list.map((r) => r.roomId).toSet(), hasLength(38));
    expect(c.list, hasLength(38));
    expect(c.canLoadMore.value, isFalse);
  });

  testWidgets('连续重复暂停自动加载，页尾按钮位于导航上方且能继续找新房间', (tester) async {
    final c = _Feed((page) => page <= 3 ? _rooms(0) : _rooms(20, more: false));
    await _open(tester, c);
    final pos = c.scrollController.position;
    pos.jumpTo(pos.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2, 3]);
    expect(c.list, hasLength(20));
    final button = find.text('继续加载');
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(button).dy, lessThan(720 - 92));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2, 3, 4]);
    expect(c.list, hasLength(40));
    expect(button, findsNothing);
  });

  test('刷新发生在自动跳过重复页时，丢弃过期结果', () async {
    final delayed = Completer<PageData<LiveRoomItem>>();
    final c = _Feed((page) => page == 3 ? delayed.future : Future.value(_rooms(0)));
    await c.refreshData();
    final old = c.loadData();
    await Future<void>.delayed(Duration.zero);
    expect(c.pages, [1, 2, 3]);
    await c.refreshData();
    delayed.complete(_rooms(20, more: false));
    await old;
    expect(c.currentPage, 2);
    expect(c.canLoadMore.value, isTrue);
    expect(c.list, hasLength(20));
  });

  testWidgets('停在底部时轻拉可以恢复重复页后暂停的加载', (tester) async {
    final c = _Feed((page) => page <= 3 ? _rooms(0) : _rooms(20, more: false));
    await _open(tester, c);
    final position = c.scrollController.position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2, 3]);
    await tester.timedDragFrom(const Offset(155, 510), const Offset(0, -80), const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2, 3, 4]);
    expect(c.list, hasLength(40));
    expect(c.canLoadMore.value, isFalse);
  });

  testWidgets('翻页出错保留旧卡片，点按重试只重试出错页', (tester) async {
    bool fail = true;
    final c = _Feed((page) {
      if (page == 2 && fail) throw TimeoutException('timeout');
      return _rooms((page - 1) * 20, more: page < 2);
    });
    await _open(tester, c);
    final position = c.scrollController.position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2]);
    expect(c.failures.single, isA<TimeoutException>());
    expect(c.list, hasLength(20));
    expect(c.pageError.value, isFalse);
    final retry = find.textContaining('重试');
    expect(retry.hitTestable(), findsOneWidget);
    fail = false;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2, 2]);
    expect(c.list, hasLength(40));
    expect(retry, findsNothing);
  });

  testWidgets('连续滑过两页后，下拉刷新重新允许自动翻页', (tester) async {
    final c = _Feed((page) => _rooms(20 * (page - 1), more: page < 3));
    await _open(tester, c);
    final position = c.scrollController.position;
    Future<void> end() async {
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
    }

    await end();
    await end();
    expect(c.pages, [1, 2, 3]);
    expect(c.canLoadMore.value, isFalse);
    position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(180, 120), const Offset(0, 365));
    await tester.pumpAndSettle();
    expect(c.pages, [1, 2, 3, 1]);
    expect(c.list, hasLength(20));
    await end();
    expect(c.pages, [1, 2, 3, 1, 2]);
  });

  test('到达服务器空页停止，不触发重复页重试', () async {
    final c = _Feed((page) => page == 1 ? _rooms(0) : _rooms(0, count: 0));
    await c.refreshData();
    await c.loadData();
    await c.loadData();
    expect(c.pages, [1, 2]);
    expect(c.canLoadMore.value, isFalse);
    expect(c.list, hasLength(20));
  });

  group('平台热门直播', () {
    late _Replies adapter;
    setUp(() {
      final dio = HttpClient.instance.dio;
      final old = dio.httpClientAdapter;
      adapter = _Replies();
      dio.httpClientAdapter = adapter;
      addTearDown(() => dio.httpClientAdapter = old);
    });
    test('斗鱼总页数为0时仍能翻页，正数末页或空页停止', () async {
      final site = DouyuSite();
      for (final (int page, Object total, bool empty, bool more) in [
        (1, 0, false, true),
        (2, '3', false, true),
        (3, 3, false, false),
        (4, 0, true, false)
      ]) {
        adapter.replies.add({
          'error': 0,
          'data': {
            'pgcnt': total,
            'rl': [
              if (!empty) {'type': 1, 'rid': page, 'rn': '直播', 'rs16': '', 'ol': 3, 'nn': '主播'}
            ]
          }
        });
        expect((await site.getRecommendRooms(page: page)).hasMore, more);
      }
    });
    test('抖音优先使用接口的继续推荐标志，少于15条也可以翻页', () async {
      final site = DouyinSite()..headers['cookie'] = 'ttwid=test';
      for (final more in [true, false]) {
        adapter.replies.add({
          'status_code': 0,
          'extra': {'has_more': more},
          'data': List.generate(
              more ? 1 : 20,
              (i) => {
                    'data': {
                      'owner': {'web_rid': '$i', 'nickname': '主播'},
                      'title': '直播',
                      'cover': {
                        'url_list': ['']
                      },
                      'room_view_stats': {'display_value': '23'}
                    }
                  })
        });
        expect((await site.getRecommendRooms()).hasMore, more);
      }
    });
  });
}
