import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';
// ignore: implementation_imports
import 'package:simple_live_core/src/common/http_client.dart';

class _Responses implements HttpClientAdapter {
  final bodies = <Map>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancel) async =>
      ResponseBody.fromString(jsonEncode(bodies.removeAt(0)), 200, headers: {
        'content-type': ['application/json']
      });
  @override
  void close({bool force = false}) {}
}

void main() {
  late _Responses replies;
  setUp(() {
    final dio = HttpClient.instance.dio;
    final old = dio.httpClientAdapter;
    replies = _Responses();
    dio.httpClientAdapter = replies;
    addTearDown(() => dio.httpClientAdapter = old);
  });

  test('B站主播搜索使用总页数，数字直播状态和完整头像链接可直接识别', () async {
    final site = BiliBiliSite()..buvid3 = 'test';
    for (final page in [1, 2]) {
      replies.bodies.add({
        'code': 0,
        'data': {
          'numPages': '2',
          'pagesize': 30,
          'result': [
            {'roomid': 42, 'uname': '主播', 'uface': 'https://example.invalid/user.jpg', 'is_live': page == 1 ? 1 : 0}
          ]
        }
      });
      final result = await site.searchAnchors('测试', page: page);
      expect(result.hasMore, page == 1);
      expect(result.items.single.liveStatus, page == 1);
      expect(result.items.single.avatar, 'https://example.invalid/user.jpg@400w.jpg');
    }
  });

  test('B站房间不足40条仍可翻页，最后一页即使有40条也会停止', () async {
    final site = BiliBiliSite()..buvid3 = 'test';
    for (final page in [1, 2]) {
      replies.bodies.add({
        'code': 0,
        'data': {
          'numPages': 2,
          'result': {
            'live_room': List.generate(page == 1 ? 18 : 40,
                (i) => {'roomid': i + 1, 'uname': '主播', 'title': '直播', 'cover': '//example.invalid/cover.jpg'})
          }
        }
      });
      final result = await site.searchRooms('测试', page: page);
      expect(result.hasMore, page == 1);
      expect(result.items.first.cover, 'https://example.invalid/cover.jpg@400w.jpg');
    }
  });

  test('斗鱼按服务端总数判断末页，过滤后的条数不影响翻页', () async {
    final site = DouyuSite();
    for (final page in [1, 2]) {
      final data = {
        'pageSize': 20,
        'total': '32',
        'relateShow': [
          {'rid': 42, 'roomName': '测试', 'roomSrc': '', 'nickName': '主播', 'hot': 10}
        ],
        'relateUser': [
          {
            'anchorInfo': {'rid': 42, 'nickName': '主播', 'isLive': 1, 'roomType': 0, 'avatar': ''}
          }
        ]
      };
      replies.bodies.addAll([
        {'error': 0, 'data': data},
        {'error': 0, 'data': data}
      ]);
      expect((await site.searchRooms('测试', page: page)).hasMore, page == 1);
      expect((await site.searchAnchors('测试', page: page)).hasMore, page == 1);
    }
  });

  test('虎牙可处理已解码的搜索结果与字符串计数', () async {
    final site = HuyaSite();
    replies.bodies.add({
      'response': {
        '1': {
          'start': 20,
          'numFound': '22',
          'docs': [
            {'room_id': 42, 'game_nick': '主播', 'gameLiveOn': 1, 'game_avatarUrl180': ''},
            {'room_id': 43, 'game_nick': '主播2', 'gameLiveOn': false, 'game_avatarUrl180': ''}
          ]
        }
      }
    });
    final result = await site.searchAnchors('测试', page: 2);
    expect(result.items.map((a) => a.liveStatus), [true, false]);
    expect(result.hasMore, isFalse);
  });

  test('抖音明确返回搜索错误时显示可读的错误，成功的空列表仍然是空列表', () async {
    final site = DouyinSite()..headers['cookie'] = 'ttwid=test';
    replies.bodies.addAll([
      {'status_code': 2483},
      {'status_code': 0, 'data': []}
    ]);
    await expectLater(
        site.searchRooms('测试'), throwsA(isA<CoreError>().having((e) => e.message, '提示', contains('2483'))));
    expect((await site.searchRooms('测试')).items, isEmpty);
  });
}
