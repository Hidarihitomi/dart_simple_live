import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simple_live_core/simple_live_core.dart';
// ignore: implementation_imports
import 'package:simple_live_core/src/common/http_client.dart';

class _Reply implements HttpClientAdapter {
  late Map<String, dynamic> body;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream, Future<void>? cancel) async =>
      ResponseBody.fromString(jsonEncode(body), 200, headers: {
        'content-type': ['application/json']
      });

  @override
  void close({bool force = false}) {}
}

class _DouyinFeed extends DouyinSite {
  @override
  Future<Map<String, dynamic>> getRequestHeaders() async => {};
}

void main() {
  late _Reply reply;
  setUp(() {
    final dio = HttpClient.instance.dio;
    final original = dio.httpClientAdapter;
    reply = _Reply();
    dio.httpClientAdapter = reply;
    addTearDown(() => dio.httpClientAdapter = original);
  });

  for (final recommended in [true, false]) {
    test('斗鱼${recommended ? '推荐' : '分区'}人气缺失或为字符串不影响整页，保留房间过滤和翻页', () async {
      final site = DouyuSite();
      reply.body = {
        'error': 0,
        'data': {
          'pgcnt': 2,
          'rl': [
            {'type': 1, 'rid': 11, 'nn': '主播甲', 'ol': recommended ? '321' : null},
            {'type': 2, 'rid': 12},
            {'type': 1, 'rid': 13, 'nn': '主播乙', 'ol': '1.2万'},
            {'type': 1, 'rid': 14, 'nn': '主播丙', 'ol': '--'},
            {'type': 1, 'rid': 15, 'nn': '主播丁', 'rn': '直播', 'ol': 19},
          ]
        }
      };
      final page = recommended
          ? await site.getRecommendRooms()
          : await site.getCategoryRooms(LiveSubCategory(id: '1', parentId: '2', name: '测试'));
      expect(page.items.map((item) => item.roomId), ['11', '13', '14', '15']);
      expect(page.items.map((item) => item.online), [recommended ? 321 : 0, 12000, 0, 19]);
      expect(page.items.first.title, isEmpty);
      expect(page.items.first.cover, isEmpty);
      expect(page.items.last.title, '直播');
      expect(page.hasMore, isTrue);
    });
  }

  test('斗鱼搜索人气无效时不展示负数，保留万单位', () async {
    reply.body = {
      'error': 0,
      'data': {
        'relateShow': [
          for (final hot in [null, 'NaN', 'Infinity', '-5', '2.6万']) {'rid': 11, 'hot': hot}
        ]
      }
    };
    final page = await DouyuSite().searchRooms('直播');
    expect(page.items.map((item) => item.online), [0, 0, 0, 0, 26000]);
  });

  test('抖音推荐空封面和缺失人气不阻断后续房间，数字房号转为字符串', () async {
    reply.body = {
      'status_code': 0,
      'has_more': false,
      'data': [
        {
          'data': {
            'owner': {'web_rid': '101', 'nickname': '甲'},
            'cover': {'url_list': []}
          }
        },
        {
          'data': {
            'owner': {'web_rid': 102, 'nickname': '乙'},
            'title': '直播',
            'cover': {
              'url_list': [null, 'https://example.invalid/cover.jpg']
            },
            'room_view_stats': {'display_value': '456'}
          }
        }
      ]
    };
    final page = await _DouyinFeed().getRecommendRooms();
    expect(page.items.map((item) => item.roomId), ['101', '102']);
    expect(page.items.first.cover, isEmpty);
    expect(page.items.first.title, isEmpty);
    expect(page.items.first.userName, '甲');
    expect(page.items.first.online, 0);
    expect(page.items.last.cover, 'https://example.invalid/cover.jpg');
    expect(page.items.last.online, 456);
    expect(page.hasMore, isFalse);
  });

  test('抖音分区采用外层房号，统计字段异常时仍能显示房间', () async {
    reply.body = {
      'status_code': 0,
      'data': {
        'data': [
          {
            'web_rid': 201,
            'room': {
              'owner': {'nickname': '分区主播'},
              'room_view_stats': [],
            }
          }
        ]
      }
    };
    final category = LiveSubCategory(id: '1,2', parentId: '2', name: '测试');
    final page = await _DouyinFeed().getCategoryRooms(category);
    expect(page.items.single.roomId, '201');
    expect(page.items.single.online, 0);
    expect(page.items.single.cover, isEmpty);
    expect(page.hasMore, isFalse);
  });

  test('抖音推荐缺失必需的房号仍报错，不生成伪房间', () async {
    reply.body = {
      'status_code': 0,
      'data': [
        {
          'data': {
            'owner': {'nickname': '主播'}
          }
        }
      ]
    };
    await expectLater(_DouyinFeed().getRecommendRooms(), throwsA(isA<CoreError>()));
  });

  test('抖音搜索允许缺少统计对象，存在时仍读取 total_user，错误状态仍然抛出', () async {
    final site = _DouyinFeed();
    reply.body = {
      'status_code': 0,
      'data': [
        for (final id in [301, 302])
          {
            'lives': {
              'rawdata': jsonEncode({
                'owner': {'web_rid': id, 'nickname': '主播'},
                'cover': {
                  'url_list': ['https://example.invalid/cover.jpg']
                },
                if (id == 302) 'stats': {'total_user': 78},
              })
            }
          }
      ],
    };
    final page = await site.searchRooms('直播');
    expect(page.items.map((item) => item.online), [0, 78]);
    expect(page.items.first.title, isEmpty);
    reply.body = {'status_code': 2483, 'data': []};
    await expectLater(site.searchRooms('直播'), throwsA(isA<CoreError>()));
  });
}
