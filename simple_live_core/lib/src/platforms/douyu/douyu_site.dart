import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_login.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_playback.dart';
import 'package:simple_live_core/src/platforms/douyu/douyu_utils.dart';

export 'douyu_playback.dart' show DouyuPlayData;

class DouyuSite implements LiveSite {
  @override
  String id = "douyu";

  @override
  String name = "斗鱼直播";

  String _cookie = '';
  String? _device;
  int _generation = 0;

  DouyuSite({HttpClientAdapter? loginAdapter}) : _login = DouyuLogin(loginAdapter);

  final DouyuLogin _login;
  String? get accountUid => DouyuCredential.fromCookie(_cookie)?.uid;

  static bool isLoginCookieReady(String cookie) => DouyuCredential.fromCookie(cookie) != null;

  @override
  LiveDanmaku getDanmaku() => DouyuDanmaku();

  @override
  Future<List<LiveCategory>> getCategories() async {
    List<LiveCategory> categories = [];
    var result = await HttpClient.instance.getJson("https://m.douyu.com/api/cate/list");
    var subCateList = result["data"]["cate2Info"] as List;
    for (var item in result["data"]["cate1Info"]) {
      var cate1Id = item["cate1Id"];
      var cate1Name = item["cate1Name"];
      List<LiveSubCategory> subCategories = [];
      subCateList.where((x) => x["cate1Id"] == cate1Id).forEach((element) {
        subCategories.add(LiveSubCategory(
          pic: element["icon"],
          id: element["cate2Id"].toString(),
          parentId: cate1Id.toString(),
          name: element["cate2Name"].toString(),
        ));
      });
      categories.add(
        LiveCategory(
          id: cate1Id.toString(),
          name: cate1Name.toString(),
          children: subCategories,
        ),
      );
    }
    // 根据ID排序
    categories.sort((a, b) => int.parse(a.id).compareTo(int.parse(b.id)));

    return categories;
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(LiveSubCategory category, {int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/gapi/rkc/directory/mixList/2_${category.id}/$page",
      queryParameters: {},
    );

    var items = <LiveRoomItem>[];
    for (var item in result['data']['rl']) {
      if (item["type"] != 1) {
        continue;
      }
      var roomItem = LiveRoomItem(
        cover: item['rs16'].toString(),
        online: item['ol'],
        roomId: item['rid'].toString(),
        title: item['rn'].toString(),
        userName: item['nn'].toString(),
      );
      items.add(roomItem);
    }
    var hasMore = page < result['data']['pgcnt'];
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  Future<DouyuPlayback> _playback(String roomId, int generation, {int rate = 0, String cdn = ''}) async {
    if (!RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(roomId)) throw CoreError('无效的斗鱼房间号');
    if (generation != _generation) throw CoreError('斗鱼登录状态已变化');
    if (rate < 0 || rate > 0xffffffff || !RegExp(r'^[a-zA-Z0-9_-]{0,64}$').hasMatch(cdn)) {
      throw CoreError('无效的斗鱼画质或线路');
    }
    final cookie = _cookie;
    final String form;
    try {
      form = await DouyuUtils.sign(roomId, rate: rate, cdn: cdn, cookie: cookie);
    } catch (_) {
      throw CoreError('无法获取斗鱼播放参数');
    }
    if (generation != _generation) throw CoreError('斗鱼登录状态已变化');
    final Response response;
    try {
      response = await HttpClient.instance.dio.post(
        'https://www.douyu.com/lapi/live/getH5PlayV1/$roomId',
        data: form,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.json,
          contentType: Headers.formUrlEncodedContentType,
          headers: DouyuUtils.requestHeader(roomId: roomId, cookie: cookie),
        ),
      );
    } on DioException catch (e) {
      throw CoreError('斗鱼线路请求失败', statusCode: e.response?.statusCode ?? 503);
    }
    if (generation != _generation) throw CoreError('斗鱼登录状态已变化');
    final doc = response.data;
    if (doc is! Map || (doc['error'] ?? doc['code']).toString() != '0' || douyuLocked(doc) || doc['data'] is! Map) {
      throw CoreError('斗鱼暂未提供播放权限', statusCode: 403);
    }
    return DouyuPlayback(doc['data'], roomId);
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async {
    if (!detail.status || detail.isRecord) return [];
    final generation = _generation;
    final response = await _playback(detail.roomId, generation);
    return response.menu(generation);
  }

  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async {
    final data = quality.data as DouyuPlayData;
    final generation = _generation;
    if ((data.roomId != null && data.roomId != detail.roomId) ||
        (data.generation != null && data.generation != generation)) {
      throw CoreError('请重新读取斗鱼画质');
    }
    final first = await _playback(detail.roomId, generation, rate: data.rate);
    final urls = <String>{};
    final primary = first.address(data.rate);
    if (primary != null) urls.add(primary);
    // 所有备用线路共用一个时间预算，限流或平台拒绝时不继续尝试。
    final watch = Stopwatch()..start();
    for (final cdn in first.alternatives) {
      final remaining = const Duration(milliseconds: 1500) - watch.elapsed;
      if (remaining <= Duration.zero || generation != _generation) break;
      try {
        final response = await _playback(detail.roomId, generation, rate: data.rate, cdn: cdn).timeout(remaining);
        final url = response.address(data.rate);
        if (url != null) urls.add(url);
      } on TimeoutException {
        break;
      } on CoreError catch (error) {
        if (error.statusCode < 500 || error.statusCode > 599) break;
      }
    }
    if (generation != _generation) throw CoreError('斗鱼登录状态已变化');
    return LivePlayUrl(urls: urls.toList(), headers: {
      'User-Agent': DouyuUtils.requestHeader()['user-agent']!,
      'Referer': 'https://www.douyu.com/',
    });
  }

  Future<String> getPlayUrl(String roomId, int rate, String cdn) async {
    final response = await _playback(roomId, _generation, rate: rate, cdn: cdn);
    return response.address(rate) ?? '';
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/weblist/apinc/allpage/6/$page",
      queryParameters: {},
    );

    var items = <LiveRoomItem>[];
    for (var item in result['data']['rl']) {
      if (item["type"] != 1) {
        continue;
      }
      var roomItem = LiveRoomItem(
        cover: item['rs16'].toString(),
        online: item['ol'],
        roomId: item['rid'].toString(),
        title: item['rn'].toString(),
        userName: item['nn'].toString(),
      );
      items.add(roomItem);
    }
    // The allpage feed can report pgcnt=0 even while later pages have rooms.
    final pages = int.tryParse(result['data']['pgcnt'].toString());
    final hasMore = items.isNotEmpty && (pages == null || pages <= 0 || page < pages);
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    Map roomInfo = await _getRoomInfo(roomId);

    return LiveRoomDetail(
      cover: roomInfo["room_pic"].toString(),
      online: int.tryParse((roomInfo["room_biz_all"]?["hot"] ?? 0).toString()) ?? 0,
      roomId: roomInfo["room_id"].toString(),
      title: roomInfo["room_name"].toString(),
      userName: roomInfo["owner_name"].toString(),
      userAvatar: roomInfo["owner_avatar"].toString(),
      introduction: roomInfo["show_details"].toString(),
      notice: "",
      status: _live(roomInfo),
      danmakuData: roomInfo["room_id"].toString(),
      data: "",
      url: "https://www.douyu.com/$roomId",
      isRecord: _replay(roomInfo),
    );
  }

  static bool _searchHasMore(Map data, int page, int count) {
    final total = int.tryParse(data['total'].toString());
    final size = int.tryParse(data['pageSize'].toString()) ?? 20;
    return count > 0 && (total == null || page * size < total);
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(String keyword, {int page = 1}) async {
    var did = generateRandomString(32);
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/search/api/searchShow",
      queryParameters: {
        "kw": keyword,
        "page": page,
        "pageSize": 20,
      },
      header: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.51',
        'referer': 'https://www.douyu.com/search/',
        'Cookie': 'dy_did=$did;acf_did=$did'
      },
    );
    if (result['error'] != 0) {
      throw Exception(result['msg']);
    }
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["relateShow"]) {
      var roomItem = LiveRoomItem(
        roomId: item["rid"].toString(),
        title: item["roomName"].toString(),
        cover: item["roomSrc"].toString(),
        userName: item["nickName"].toString(),
        online: parseHotNum(item["hot"].toString()),
      );
      items.add(roomItem);
    }
    final hasMore = _searchHasMore(result["data"], page, items.length);
    return LiveSearchRoomResult(hasMore: hasMore, items: items);
  }

  bool _replay(Map room) => douyuFlag(room['videoLoop']) || douyuFlag(room['room_biz_all']?['videoLoop']);

  bool _live(Map room) =>
      room['show_status'].toString() == '1' && !_replay(room) && !room['room_name'].toString().startsWith('【回放】');

  Future<Map> _getRoomInfo(String roomId) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(roomId)) throw CoreError('无效的斗鱼房间号');
    var result =
        await HttpClient.instance.getJson("https://www.douyu.com/betard/$roomId", queryParameters: {}, header: {
      'referer': 'https://www.douyu.com/$roomId',
      'user-agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.43',
    });
    final doc = result is String ? json.decode(result) : result;
    if (doc is! Map || doc['room'] is! Map || douyuLocked(doc)) throw CoreError('无法读取斗鱼房间信息');
    final roomInfo = doc['room'] as Map;
    final actual = roomInfo['room_id'].toString();
    final business = roomInfo['room_biz_all'];
    if (!RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(actual) || (int.tryParse(roomId) != null && roomId != actual)) {
      throw CoreError('斗鱼房间信息不匹配');
    }
    if (douyuLocked(roomInfo) || (business is Map && douyuLocked(business))) throw CoreError('斗鱼房间受限');
    return roomInfo;
  }

  //生成指定长度的16进制随机字符串
  String generateRandomString(int length) {
    var random = Random.secure();
    var values = List<int>.generate(length, (i) => random.nextInt(16));
    StringBuffer stringBuffer = StringBuffer();
    for (var item in values) {
      stringBuffer.write(item.toRadixString(16));
    }
    return stringBuffer.toString();
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(String keyword, {int page = 1}) async {
    var did = generateRandomString(32);
    var result = await HttpClient.instance.getJson(
      "https://www.douyu.com/japi/search/api/searchUser",
      queryParameters: {
        "kw": keyword,
        "page": page,
        "pageSize": 20,
        "filterType": 1,
      },
      header: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/114.0.0.0 Safari/537.36 Edg/114.0.1823.51',
        'referer': 'https://www.douyu.com/search/',
        'Cookie': 'dy_did=$did;acf_did=$did'
      },
    );

    var items = <LiveAnchorItem>[];
    for (var item in result["data"]["relateUser"]) {
      var liveStatus = (int.tryParse(item["anchorInfo"]["isLive"].toString()) ?? 0) == 1;
      var roomType = (int.tryParse(item["anchorInfo"]["roomType"].toString()) ?? 0);
      var roomItem = LiveAnchorItem(
        roomId: item["anchorInfo"]["rid"].toString(),
        avatar: item["anchorInfo"]["avatar"].toString(),
        userName: item["anchorInfo"]["nickName"].toString(),
        liveStatus: liveStatus && roomType == 0,
      );
      items.add(roomItem);
    }
    final hasMore = _searchHasMore(result["data"], page, items.length);
    return LiveSearchAnchorResult(hasMore: hasMore, items: items);
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    var roomInfo = await _getRoomInfo(roomId);
    return _live(roomInfo);
  }

  int parseHotNum(String hn) {
    try {
      var num = double.parse(hn.replaceAll("万", ""));
      if (hn.contains("万")) {
        num *= 10000;
      }
      return num.round();
    } catch (_) {
      return -999;
    }
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({required String roomId}) {
    //尚不支持
    return Future.value([]);
  }

  Future<String> refreshCookie(String dyDid, String ltp0) async {
    // 与新登录流程一致，候选账号需交由平台服务核验后再启用。
    final generation = _generation;
    final result = await DouyuUtils.refreshCookie(did: dyDid, ltp0: ltp0, cookie: _cookie);
    return generation == _generation ? result : '';
  }

  @override
  void setSiteAttrs(String data) {
    final account = DouyuCredential.parse(data);
    if (account == null) {
      clearAccount();
      return;
    }
    final device = [account.did, account.fields['dy_did'], account.fields['acf_did'], account.fields['m_did']]
        .whereType<String>()
        .where((id) => RegExp(r'^[a-zA-Z0-9]{1,36}$').hasMatch(id))
        .firstOrNull;
    if (_cookie == account.cookie && _device == device) return;
    _generation++;
    _cookie = account.cookie;
    _device = device;
    DouyuUtils.setDyDid(device);
  }

  @override
  Future<AccountInfo> getAccountInfo({required String credential}) => _login.verify(credential);

  @override
  void clearAccount() {
    _generation++;
    _cookie = '';
    _device = null;
    DouyuUtils.setDyDid(null);
  }

  @override
  void cancelQRCode() => _login.cancel();

  @override
  Future<QRCode> getQRCode() => _login.begin();

  @override
  Future<QRPollResult> getQRPollResult({required String qrcodeKey}) => _login.poll(qrcodeKey);
}
