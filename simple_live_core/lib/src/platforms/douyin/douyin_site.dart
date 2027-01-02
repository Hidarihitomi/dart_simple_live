import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/convert_helper.dart';
import 'package:simple_live_core/src/common/http_client.dart';
import 'package:simple_live_core/src/platforms/douyin/douyin_utils.dart';
import 'douyin_playback.dart';
import 'douyin_request_params.dart';
import 'douyin_room_page.dart';

class DouyinSite implements LiveSite {
  @override
  String id = "douyin";

  @override
  String name = "抖音直播";

  @override
  LiveDanmaku getDanmaku() => DouyinDanmaku(client: _platform);

  bool hlsFirst = false;

  String _cookie = '';

  static const String kDefaultReferer = "https://live.douyin.com";

  static const String kDefaultAuthority = "live.douyin.com";

  Map<String, dynamic> headers = {
    "Authority": kDefaultAuthority,
    "Referer": kDefaultReferer,
    "User-Agent": DouyinRequestParams.kDefaultUserAgent,
  };

  int _accountVersion = 0;
  final _versions = Expando<int>();

  void _checkVersion(int? version) {
    if (version != null && version != _accountVersion) throw CoreError('账号已切换，请刷新直播间');
  }

  static Map<String, String> _visitorFields(Headers response) {
    final fields = <String, String>{};
    for (final item in response['set-cookie'] ?? const <String>[]) {
      final pair = item.split(';').first;
      final index = pair.indexOf('=');
      if (index <= 0 || index == pair.length - 1) continue;
      final key = pair.substring(0, index).trim();
      if (const {'ttwid', '__ac_nonce', 'msToken'}.contains(key)) fields[key] = pair;
    }
    return fields;
  }

  Future<Map<String, dynamic>> getRequestHeaders() async {
    final version = _accountVersion;
    final current = Map<String, dynamic>.of(headers);
    if (RegExp(r'(?:^|;)\s*ttwid=[^;\s]+').hasMatch(current['cookie'] ?? '')) return current;
    try {
      final head = await _platform.head<String>(kDefaultReferer, options: Options(headers: current));
      _checkVersion(version);
      final visitor = _visitorFields(head.headers)['ttwid'];
      if (visitor != null) {
        current['cookie'] = [visitor, if (_cookie.isNotEmpty) _cookie].join('; ');
        headers['cookie'] = current['cookie'];
      }
    } on DioException {
      _checkVersion(version);
      // 访客标识为辅助字段，获取失败仍可使用本次账号请求房间。
    }
    return current;
  }

  @override
  Future<List<LiveCategory>> getCategories() async {
    List<LiveCategory> categories = [];
    var result = await HttpClient.instance.getText(
      "https://live.douyin.com/",
      queryParameters: {},
      header: await getRequestHeaders(),
    );

    var renderData = RegExp(r'\{\\"pathname\\":\\"\/\\",\\"categoryData.*?\],').firstMatch(result)?.group(0) ?? "";
    var renderDataJson =
        json.decode(renderData.trim().replaceAll('\\"', '"').replaceAll(r"\\", r"\").replaceAll('],', ""));

    for (var item in renderDataJson["categoryData"]) {
      List<LiveSubCategory> subs = [];
      var id = '${item["partition"]["id_str"]},${item["partition"]["type"]}';
      for (var subItem in item["sub_partition"]) {
        var subCategory = LiveSubCategory(
          id: '${subItem["partition"]["id_str"]},${subItem["partition"]["type"]}',
          name: asT<String?>(subItem["partition"]["title"]) ?? "",
          parentId: id,
          pic: "",
        );
        subs.add(subCategory);
      }

      var category = LiveCategory(
        children: subs,
        id: id,
        name: asT<String?>(item["partition"]["title"]) ?? "",
      );
      subs.insert(
          0,
          LiveSubCategory(
            id: category.id,
            name: category.name,
            parentId: category.id,
            pic: "",
          ));
      categories.add(category);
    }
    return categories;
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(LiveSubCategory category, {int page = 1}) async {
    var ids = category.id.split(',');
    var partitionId = ids[0];
    var partitionType = ids[1];
    var queryParameters = {
      "aid": '6383',
      "app_name": "douyin_web",
      "live_id": '1',
      "device_platform": "web",
      "language": "zh-CN",
      "enter_from": "link_share",
      "cookie_enabled": "true",
      "screen_width": "1980",
      "screen_height": "1080",
      "browser_language": "zh-CN",
      "browser_platform": "Win32",
      "browser_name": "Edge",
      "browser_version": "125.0.0.0",
      "browser_online": "true",
      "count": '15',
      "offset": ((page - 1) * 15).toString(),
      "partition": partitionId,
      "partition_type": partitionType,
      "req_from": '2'
    };
    var categoryRoomUrl = "https://live.douyin.com/webcast/web/partition/detail/room/v2/";
    var targetUrl = DouyinUtils.buildRequestUrl(categoryRoomUrl, queryParameters);
    var result = await HttpClient.instance.getJson(
      targetUrl,
      header: await getRequestHeaders(),
    );

    var hasMore = (result["data"]["data"] as List).length >= 15;
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["data"]) {
      items.add(_feedRoom(item['room'], webRid: item['web_rid']));
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://live.douyin.com/webcast/feed/",
      queryParameters: {
        "aid": "6383",
        "app_name": "douyin_web",
        "need_map": "1",
        "is_draw": "1",
        "inner_from_drawer": "0",
        "enter_source": "web_homepage_hot_web_live_card",
        "source_key": "web_homepage_hot_web_live_card"
      },
      header: await getRequestHeaders(),
    );

    final extra = result['extra'];
    final more = result['has_more'] ?? (extra is Map ? extra['has_more'] : null);
    final hasMore = (result['data'] as List).isNotEmpty &&
        (more == null || more == true || more.toString() == '1' || more.toString() == 'true');
    var items = <LiveRoomItem>[];
    for (var i in result["data"]) {
      items.add(_feedRoom(i['data']));
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  static String _picture(Object? image) {
    final list = image is Map ? image['url_list'] : null;
    return list is List ? list.whereType<String>().firstOrNull ?? '' : '';
  }

  static LiveRoomItem _feedRoom(Map room, {Object? webRid, bool search = false}) {
    final owner = room['owner'];
    final id = webRid ?? (owner is Map ? owner['web_rid'] : null);
    if (id is! int && (id is! String || id.trim().isEmpty)) throw CoreError('抖音直播列表缺少房间号');
    final stats = room[search ? 'stats' : 'room_view_stats'];
    final count = stats is Map ? stats[search ? 'total_user' : 'display_value'] : null;
    return LiveRoomItem(
      roomId: id.toString(),
      title: room['title']?.toString() ?? '',
      cover: _picture(room['cover']),
      userName: owner is Map ? owner['nickname']?.toString() ?? '' : '',
      online: int.tryParse(count.toString()) ?? 0,
    );
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    return roomId.length > 16 ? getRoomDetailByRoomId(roomId) : getRoomDetailByWebRid(roomId);
  }

  /// 长房间号仅用于查询主播主页。跨域请求不携带站点登录信息。
  Future<LiveRoomDetail> getRoomDetailByRoomId(String roomId) async {
    final version = _accountVersion;
    final result = await _getRoomDataByRoomId(roomId);
    _checkVersion(version);
    final info = result['data'];
    final room = info is Map ? info['room'] : null;
    if (result['status_code'].toString() != '0' || room is! Map || room['id_str'].toString() != roomId) {
      throw CoreError('抖音直播间信息不可用');
    }
    DouyinPlayback.check(result);
    DouyinPlayback.check(info);
    DouyinPlayback.check(room);
    final ids = [info['web_rid'], room['owner']?['web_rid'], info['anchor']?['web_rid']]
        .map((id) => id?.toString() ?? '')
        .where((id) => id.isNotEmpty && id != '0')
        .toSet();
    if (ids.length != 1 || !RegExp(r'^[1-9][0-9]{0,15}$').hasMatch(ids.single)) {
      throw CoreError('无法确定抖音直播间主页');
    }
    return getRoomDetailByWebRid(ids.single);
  }

  /// 通过WebRid获取直播间信息
  /// - [webRid] 直播间RID
  /// - 返回直播间信息
  Future<LiveRoomDetail> getRoomDetailByWebRid(String webRid) async {
    if (!RegExp(r'^[1-9][0-9]{0,15}$').hasMatch(webRid)) throw CoreError('无效的抖音直播间号');
    final version = _accountVersion;
    late final LiveRoomDetail detail;
    try {
      detail = await _getRoomDetailByWebRidApi(webRid);
    } on CoreError {
      rethrow;
    } catch (_) {
      _checkVersion(version);
      try {
        detail = await _getRoomDetailByWebRidHtml(webRid);
      } on FormatException {
        throw CoreError('抖音直播间网页信息异常');
      }
    }
    _checkVersion(version);
    _versions[detail] = version;
    return detail;
  }

  /// 通过WebRid访问直播间API，从API中获取直播间信息
  /// - [webRid] 直播间RID
  /// - 返回直播间信息
  Future<LiveRoomDetail> _getRoomDetailByWebRidApi(String webRid) async {
    final data = await _getRoomDataByApi(webRid);
    final room = data['data'][0] as Map;
    return _buildRoomDetail(webRid, room, data, data['user']);
  }

  Future<LiveRoomDetail> _getRoomDetailByWebRidHtml(String webRid, {CancelToken? cancelToken}) async {
    final page = await _getRoomDataByHtml(webRid, cancelToken: cancelToken);
    final info = page.data['roomStore']['roomInfo'] as Map;
    final userId = page.data['userStore']?['odin']?['user_unique_id']?.toString();
    return _buildRoomDetail(webRid, info['room'], info, info['anchor'], userId: userId, visitor: page.visitor);
  }

  bool _chatAllowed(Map info, Map room, String roomId) {
    if (room['id'] != null && room['id'].toString() != roomId) return false;
    for (final scope in [info, room, info['im_info'], room['im_info']].whereType<Map>()) {
      try {
        DouyinPlayback.check(scope);
      } on CoreError {
        return false;
      }
      if (scope['room_id'] != null && scope['room_id'].toString() != roomId) return false;
    }
    return true;
  }

  LiveRoomDetail _buildRoomDetail(String webRid, Map room, Map info, Object? anchor, {String? userId, String? visitor}) {
    final version = _accountVersion;
    final roomId = (room['id_str'] ?? room['id'] ?? '').toString();
    final live = room['status'].toString() == '2';
    final owner = (live ? room['owner'] : anchor) ?? room['owner'] ?? anchor ?? const {};

    return LiveRoomDetail(
      roomId: webRid,
      title: room['title']?.toString() ?? '',
      cover: live ? _picture(room['cover']) : '',
      userName: owner['nickname']?.toString() ?? '',
      userAvatar: _picture(owner['avatar_thumb']),
      online: live ? int.tryParse(room['room_view_stats']?['display_value'].toString() ?? '') ?? 0 : 0,
      status: live,
      url: '$kDefaultReferer/$webRid',
      introduction: owner['signature']?.toString() ?? '',
      notice: '',
      danmakuData: DouyinDanmakuArgs(
        webRid: webRid,
        roomId: roomId,
        userId: userId ?? '',
        cookie: visitor ?? '',
        allowed: live && _chatAllowed(info, room, roomId),
        isCurrent: () => version == _accountVersion,
        loadPage: visitor != null
            ? null
            : (token) async {
                _checkVersion(version);
                final page = await _getRoomDetailByWebRidHtml(webRid, cancelToken: token);
                _checkVersion(version);
                return page.danmakuData as DouyinDanmakuArgs;
              },
      ),
      data: live ? DouyinPlayback.stream(room, info) : {},
    );
  }

  static bool _transientRoomFailure(DioException error) {
    final reply = error.response;
    if (reply != null) {
      if (reply.headers['retry-after'] != null) return false;
      return const {408, 500, 502, 503, 504}.contains(reply.statusCode);
    }
    return const {
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.sendTimeout,
    }.contains(error.type);
  }

  // 只保留阶段和错误分类，不把请求地址、登录信息或响应正文带到错误详情中。
  static CoreError _roomFailure(DioException error, String stage) {
    final code = error.response?.statusCode;
    final reason = switch (code) {
      401 || 403 => '需要平台验证或授权',
      429 => '请求过于频繁，请稍后再试',
      404 || 410 => '暂不可用，请核对房间号',
      int n when n >= 300 && n < 400 => '发生跳转，请在抖音确认房间状态',
      int n when n >= 500 => '服务暂时异常，请稍后刷新',
      408 => '请求超时，请稍后刷新',
      null => switch (error.type) {
          DioExceptionType.connectionTimeout || DioExceptionType.sendTimeout || DioExceptionType.receiveTimeout =>
            '连接超时，请检查网络后刷新',
          DioExceptionType.badCertificate => '安全连接验证失败',
          DioExceptionType.connectionError => '连接失败，请检查网络后刷新',
          DioExceptionType.cancel => '请求已取消',
          _ => '读取失败，请稍后刷新',
        },
      _ => '请求失败，请稍后刷新',
    };
    return CoreError('抖音直播间$stage$reason${code == null ? '' : '（HTTP $code）'}');
  }

  // 网页回退只补齐本次页面下发的访客字段，不替换已登录账号。
  Future<({Map data, String visitor})> _getRoomDataByHtml(String webRid, {CancelToken? cancelToken}) async {
    final version = _accountVersion;
    final url = '$kDefaultReferer/$webRid';
    final current = Map<String, dynamic>.of(headers);
    final cookies = <String, String>{};
    for (final pair in (current['cookie'] as String? ?? '').split(';')) {
      if (pair.contains('=')) cookies[pair.split('=').first.trim()] = pair.trim();
    }
    // HEAD 只补齐访客字段；网页不支持预检或预检短暂失败时，仍允许正常 GET。
    try {
      final head = await _platform.head<String>(url, options: Options(headers: current), cancelToken: cancelToken);
      _visitorFields(head.headers).forEach((key, pair) => cookies.putIfAbsent(key, () => pair));
    } on DioException catch (error) {
      _checkVersion(version);
      if (CancelToken.isCancel(error)) rethrow;
      if (error.response?.headers['retry-after'] != null ||
          (!const {404, 405, 501}.contains(error.response?.statusCode) && !_transientRoomFailure(error))) {
        throw _roomFailure(error, '网页预检');
      }
    }
    if (cookies.isNotEmpty) current['cookie'] = cookies.values.join('; ');
    final elapsed = Stopwatch()..start();
    for (var attempt = 0; ; attempt++) {
      _checkVersion(version);
      if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
      try {
        final reply = await _platform.get<String>(url, options: Options(headers: current), cancelToken: cancelToken);
        _checkVersion(version);
        // 保留同一页面的访客标识，不向弹幕接口发送账号 Cookie。
        final fields = _visitorFields(reply.headers);
        cookies.putIfAbsent('ttwid', () => fields['ttwid'] ?? '');
        return (data: DouyinRoomPage.parse(reply.data ?? ''), visitor: cookies['ttwid'] ?? '');
      } on DioException catch (error) {
        _checkVersion(version);
        if (CancelToken.isCancel(error)) rethrow;
        // 仅重试一次快速失败的幂等请求，避免完整超时后再等一轮。
        if (attempt > 0 || elapsed.elapsed >= const Duration(seconds: 5) || !_transientRoomFailure(error)) {
          throw _roomFailure(error, '网页');
        }
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
    }
  }

  /// 通过webRid获取直播间Web信息
  /// - [webRid] 直播间RID
  Future<Map> _getRoomDataByApi(String webRid) async {
    var requestHeader = await getRequestHeaders();
    var queryParams = {
      'app_name': 'douyin_web',
      'enter_from': 'web_live',
      'live_id': '1',
      'web_rid': webRid,
      'is_need_double_stream': "false"
    };
    var targetUrl = DouyinUtils.buildRequestUrl("https://live.douyin.com/webcast/room/web/enter/", queryParams);
    try {
      final response = await _platform.get<String>(targetUrl, options: Options(headers: requestHeader));
      final result = jsonDecode(response.data ?? '');
      if (result is! Map) throw const FormatException();
      DouyinPlayback.check(result);
      final data = result['data'];
      DouyinPlayback.check(data);
      if (result['status_code'] != null && result['status_code'].toString() != '0') {
        throw CoreError('抖音直播间暂不可访问，请检查登录和平台授权');
      }
      if (data is! Map) throw const FormatException();
      return data;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (CancelToken.isCancel(error) || error.type == DioExceptionType.badCertificate ||
          error.response?.headers['retry-after'] != null || (status != null && status >= 300 && status < 500)) {
        throw _roomFailure(error, '接口');
      }
      rethrow;
    }
  }

  /// 通过roomId获取直播间信息
  /// - [roomId] 直播间ID
  Future<Map> _getRoomDataByRoomId(String roomId) async {
    try {
      final reply = await _platform.get<String>(
        'https://webcast.amemv.com/webcast/room/reflow/info/',
        queryParameters: {
          'type_id': 0,
          'live_id': 1,
          'room_id': roomId,
          'version_code': '99.99.99',
          'app_id': 6383,
        },
        options: Options(headers: const {'User-Agent': DouyinRequestParams.kDefaultUserAgent, 'Referer': kDefaultReferer}),
      );
      final result = jsonDecode(reply.data ?? '');
      if (result is Map) return result;
    } on DioException {
      throw CoreError('暂时无法读取抖音直播间');
    } on FormatException {
      throw CoreError('抖音房间信息格式异常');
    }
    throw CoreError('无法获取抖音房间信息');
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async {
    _checkVersion(_versions[detail]);
    final data = detail.data;
    if (!detail.status || data is! Map) return [];
    final qualities = DouyinPlayback.qualities(data, hlsFirst: hlsFirst);
    for (final item in qualities) {
      _versions[item] = _accountVersion;
    }
    return qualities;
  }

  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async {
    _checkVersion(_versions[detail]);
    _checkVersion(_versions[quality]);
    return LivePlayUrl(
      urls: List<String>.of(quality.data),
      headers: const {'referer': '$kDefaultReferer/', 'user-agent': DouyinRequestParams.kDefaultUserAgent},
    );
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(String keyword, {int page = 1}) async {
    String serverUrl = "https://www.douyin.com/aweme/v1/web/live/search/";
    var uri = Uri.parse(serverUrl).replace(scheme: "https", port: 443, queryParameters: {
      "device_platform": "webapp",
      "aid": "6383",
      "channel": "channel_pc_web",
      "search_channel": "aweme_live",
      "keyword": keyword,
      "search_source": "switch_tab",
      "query_correct_type": "1",
      "is_filter_search": "0",
      "from_group_id": "",
      "offset": ((page - 1) * 10).toString(),
      "count": "10",
      "pc_client_type": "1",
      "version_code": "170400",
      "version_name": "17.4.0",
      "cookie_enabled": "true",
      "screen_width": "1980",
      "screen_height": "1080",
      "browser_language": "zh-CN",
      "browser_platform": "Win32",
      "browser_name": "Edge",
      "browser_version": "125.0.0.0",
      "browser_online": "true",
      "engine_name": "Blink",
      "engine_version": "125.0.0.0",
      "os_name": "Windows",
      "os_version": "10",
      "cpu_core_num": "12",
      "device_memory": "8",
      "platform": "PC",
      "downlink": "10",
      "effective_type": "4g",
      "round_trip_time": "100",
      "webid": "7382872326016435738",
    });
    var requlestUrl = uri.toString();
    var headResp = await getRequestHeaders();
    var dyCookie = headResp['cookie'];
    var result = await HttpClient.instance.getJson(
      requlestUrl,
      queryParameters: {},
      header: {
        "Authority": 'www.douyin.com',
        'accept': 'application/json, text/plain, */*',
        'accept-language': 'zh-CN,zh;q=0.9,en;q=0.8',
        'cookie': dyCookie,
        'priority': 'u=1, i',
        'referer': 'https://www.douyin.com/search/${Uri.encodeComponent(keyword)}?type=live',
        'sec-ch-ua': '"Microsoft Edge";v="125", "Chromium";v="125", "Not.A/Brand";v="24"',
        'sec-ch-ua-mobile': '?0',
        'sec-ch-ua-platform': '"Windows"',
        'sec-fetch-dest': 'empty',
        'sec-fetch-mode': 'cors',
        'sec-fetch-site': 'same-origin',
        'user-agent': DouyinRequestParams.kDefaultUserAgent,
      },
    );
    if (result is! Map) throw CoreError('抖音直播搜索暂不可用，请稍后再试');
    final code = int.tryParse(result['status_code'].toString());
    if (code != null && code != 0) {
      throw CoreError('抖音直播搜索暂不可用（$code），请稍后再试');
    }
    var items = <LiveRoomItem>[];
    for (var item in result["data"] ?? []) {
      var itemData = json.decode(item["lives"]["rawdata"].toString());
      items.add(_feedRoom(itemData, search: true));
    }
    final more = result['has_more'];
    final hasMore = more == null ? items.length >= 10 : more == true || more.toString() == '1';
    return LiveSearchRoomResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(String keyword, {int page = 1}) async {
    throw Exception("抖音暂不支持搜索主播，请直接搜索直播间");
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    var result = await getRoomDetail(roomId: roomId);
    return result.status;
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({required String roomId}) {
    return Future.value(<LiveSuperChatMessage>[]);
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

  // 生成随机的数字
  int generateRandomNumber(int length) {
    var random = Random.secure();
    var values = List<int>.generate(length, (i) => random.nextInt(10));
    StringBuffer stringBuffer = StringBuffer();
    for (var item in values) {
      stringBuffer.write(item);
    }
    return int.tryParse(stringBuffer.toString()) ?? Random().nextInt(1000000000);
  }

  /// 读取A-Bogus签名后的URL
  /// - [url] 原始URL
  /// - 返回签名后的URL
  ///
  /// 服务端代码：https://github.com/dengmin/a-bogus，请自行部署后使用
  Future<String> getAbogusUrl(String url) async {
    try {
      var signResult = await HttpClient.instance.postJson(
        "https://dy.nsapps.cn/abogus",
        queryParameters: {},
        header: {"Content-Type": "application/json"},
        data: {"url": url, "userAgent": DouyinRequestParams.kDefaultUserAgent},
      );
      return signResult["data"]["url"];
    } catch (e) {
      CoreLog.error(e);
      return url;
    }
  }

  // 更新 douyin._cookie 参数
  void _updateDouyinCookie(String cookie) {
    if (_cookie != cookie || cookie.isEmpty) _accountVersion++;
    if (cookie.isEmpty) {
      _cookie = '';
      headers.remove('cookie');
    } else {
      _cookie = cookie;
      headers['cookie'] = cookie;
    }
  }

  @override
  void setSiteAttrs(String data) {
    final Map<String, dynamic> map;
    try {
      map = jsonDecode(data) as Map<String, dynamic>;
    } catch (e) {
      return;
    }
    if (map.containsKey('cookie')) {
      _updateDouyinCookie(map['cookie'] as String);
    }
    if (map.containsKey('hlsFirst')) {
      hlsFirst = map['hlsFirst'] as bool;
    }
  }

  final _platform = Dio(BaseOptions(
    followRedirects: false,
    responseType: ResponseType.plain,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 15),
  ));

  DouyinSite({HttpClientAdapter? loginAdapter}) {
    if (loginAdapter != null) _platform.httpClientAdapter = loginAdapter;
  }

  static String? _accountUid(Map data) {
    for (final key in ['id_str', 'sec_uid', 'id']) {
      final value = data[key];
      if (value is int && value > 0) return value.toString();
      if (value is! String) continue;
      final id = value.trim();
      if (id.isEmpty || RegExp(r'^(-[0-9]+|0+)$').hasMatch(id)) continue;
      return id;
    }
    return null;
  }

  static String? _accountAvatar(Map data) {
    for (final key in ['avatar_thumb', 'avatar_medium', 'avatar_large']) {
      final image = data[key];
      if (image is! Map || image['url_list'] is! List) continue;
      for (final url in image['url_list']) {
        if (url is String && url.trim().isNotEmpty) return url.trim();
      }
    }
    return null;
  }

  @override
  Future<AccountInfo> getAccountInfo({required String credential}) async {
    final dynamic map;
    try {
      map = jsonDecode(credential);
    } on FormatException {
      return AccountInfo();
    }
    if (map is! Map) return AccountInfo();
    final cookie = map['cookie'];
    if (cookie is! String ||
        cookie.contains(RegExp(r'[\x00-\x1f\x7f]')) ||
        !RegExp(r'(?:^|;)\s*(?:sessionid|sessionid_ss)=[^;\s]+').hasMatch(cookie)) {
      return AccountInfo();
    }
    final dynamic result;
    try {
      final response = await _platform.get<String>(
        'https://live.douyin.com/webcast/user/me/',
        queryParameters: {
          'aid': DouyinRequestParams.aidValue,
          'app_name': 'douyin_web',
          'device_platform': 'web',
        },
        options: Options(headers: {
          'User-Agent': DouyinRequestParams.kDefaultUserAgent,
          'Referer': '$kDefaultReferer/',
          'Cookie': cookie,
        }),
      );
      if (response.statusCode != 200) throw CoreError('暂时无法核验抖音账号');
      result = jsonDecode(response.data ?? '');
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) return AccountInfo();
      throw CoreError('抖音登录请求失败');
    } on FormatException {
      throw CoreError('抖音登录响应异常');
    }
    if (result is! Map) throw CoreError('抖音登录响应异常');
    final code = result['status_code'];
    if (code == 20003 || code == 401 || code == 8) return AccountInfo();
    final data = result['data'];
    if (code != 0 || data is! Map) throw CoreError('暂时无法核验抖音账号');
    final uid = _accountUid(data);
    if (uid == null) throw CoreError('抖音账号信息异常');
    final nickname = data['nickname'];
    return AccountInfo(
      name: nickname is String && nickname.trim().isNotEmpty ? nickname.trim() : '抖音用户 $uid',
      uid: uid,
      avatar: _accountAvatar(data),
      credential: jsonEncode({'cookie': cookie}),
      isValid: true,
    );
  }

  @override
  void clearAccount() {
    _updateDouyinCookie('');
  }

  @override
  void cancelQRCode() {}

  @override
  Future<QRCode> getQRCode() {
    // TODO: implement getQRCode
    throw UnimplementedError();
  }

  @override
  Future<QRPollResult> getQRPollResult({required String qrcodeKey}) {
    // TODO: implement getQRPollResult
    throw UnimplementedError();
  }
}
