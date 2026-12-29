import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/common/convert_helper.dart';
import 'package:simple_live_core/src/common/http_client.dart';

class BiliBiliSite implements LiveSite {
  @override
  String id = "bilibili";

  @override
  String name = "哔哩哔哩直播";

  String cookie = "";
  int userId = 0;

  @override
  LiveDanmaku getDanmaku() => BiliBiliDanmaku();

  static const String kDefaultUserAgent =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36 Edg/126.0.0.0";
  static const String kDefaultReferer = "https://live.bilibili.com/";

  String buvid3 = "";
  String buvid4 = "";
  String accessId = "";

  Future<Map<String, String>> getHeader() async {
    if (buvid3.isEmpty) {
      final account = cookie;
      var buvidInfo = await getBuvid();
      if (account != cookie) throw CoreError('账号已切换，请刷新直播间');
      buvid3 = buvidInfo["b_3"] ?? "";
      buvid4 = buvidInfo["b_4"] ?? "";
    }
    return cookie.isEmpty
        ? {
            "user-agent": kDefaultUserAgent,
            "referer": kDefaultReferer,
            "cookie": 'buvid3=$buvid3;buvid4=$buvid4;',
          }
        : {
            "cookie": cookie.contains("buvid3") ? cookie : "$cookie;buvid3=$buvid3;buvid4=$buvid4;",
            "user-agent": kDefaultUserAgent,
            "referer": kDefaultReferer,
          };
  }

  @override
  Future<List<LiveCategory>> getCategories() async {
    List<LiveCategory> categories = [];
    var result = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/room/v1/Area/getList",
      queryParameters: {
        "need_entrance": 1,
        "parent_id": 0,
      },
      header: await getHeader(),
    );
    for (var item in result["data"]) {
      List<LiveSubCategory> subs = [];
      for (var subItem in item["list"]) {
        var subCategory = LiveSubCategory(
          id: subItem["id"].toString(),
          name: asT<String?>(subItem["name"]) ?? "",
          parentId: asT<String?>(subItem["parent_id"]) ?? "",
          pic: "${asT<String?>(subItem["pic"]) ?? ""}@100w.png",
        );
        subs.add(subCategory);
      }
      var category = LiveCategory(
        children: subs,
        id: item["id"].toString(),
        name: asT<String?>(item["name"]) ?? "",
      );
      categories.add(category);
    }
    return categories;
  }

  @override
  Future<LiveCategoryResult> getCategoryRooms(LiveSubCategory category, {int page = 1}) async {
    const baseUrl = "https://api.live.bilibili.com/xlive/web-interface/v1/second/getList";

    var url =
        "$baseUrl?platform=web&parent_area_id=${category.parentId}&area_id=${category.id}&sort_type=&page=$page&w_webid=${await getAccessId()}";

    var queryParams = await getWbiSign(url);

    var result = await HttpClient.instance.getJson(
      baseUrl,
      queryParameters: queryParams,
      header: await getHeader(),
    );

    var hasMore = _flag(result["data"]["has_more"]);
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["list"]) {
      var roomItem = LiveRoomItem(
        roomId: item["roomid"].toString(),
        title: item["title"].toString(),
        cover: "${item["cover"]}@400w.jpg",
        userName: item["uname"].toString(),
        online: int.tryParse(item["online"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  static bool _flag(Object? value) => value == true || (int.tryParse('$value') ?? 0) != 0;

  /// 画质菜单和切换线路使用相同的协议、编码范围，仅发送播放所需的站点字段。
  Future<Map> _playInfo(String roomId, int qn) async {
    final account = cookie;
    final fields = _loginFields(account) ?? const <String, String>{};
    final playbackCookie = [
      for (final key in ['SESSDATA', 'buvid3', 'buvid4'])
        if (fields.containsKey(key)) '$key=${fields[key]}',
    ].join('; ');
    try {
      final reply = await _platform.get<String>(
        'https://api.live.bilibili.com/xlive/web-room/v2/index/getRoomPlayInfo',
        queryParameters: {
          'room_id': roomId,
          'protocol': '0,1',
          'format': '0,1,2',
          'codec': '0,1',
          'platform': 'web',
          'qn': qn,
        },
        options: Options(headers: {
          'Referer': kDefaultReferer,
          if (playbackCookie.isNotEmpty) 'Cookie': playbackCookie,
        }),
      );
      if (account != cookie) throw CoreError('账号已切换，请刷新直播间');
      final result = jsonDecode(reply.data ?? '');
      final info = result is Map && result['code'] == 0 ? result['data'] : null;
      if (info is! Map || (info['room_id'] != null && info['room_id'].toString() != roomId)) {
        throw CoreError('无法获取哔哩哔哩直播信息');
      }
      if ((info['live_status'] != null && info['live_status'].toString() != '1') ||
          _flag(info['is_hidden']) ||
          _flag(info['is_locked']) ||
          (_flag(info['encrypted']) && !_flag(info['pwd_verified']))) {
        throw CoreError('当前直播间暂不可播放');
      }
      final source = info['playurl_info'];
      if (source is Map && source['playurl'] is Map) return source['playurl'];
    } on DioException {
      throw CoreError('暂时无法连接哔哩哔哩直播');
    } on FormatException {
      throw CoreError('哔哩哔哩直播信息异常');
    }
    throw CoreError('哔哩哔哩未提供可播放的线路');
  }

  static Iterable<Map> _items(Object? value) => value is List ? value.whereType<Map>() : const <Map>[];

  static Iterable<({int qn, Map codec, String url, int priority})> _lines(Map play) sync* {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final stream in _items(play['stream'])) {
      final protocol = stream['protocol_name'];
      if (protocol != 'http_stream' && protocol != 'http_hls') continue;
      final hls = protocol == 'http_hls';
      for (final format in _items(stream['format'])) {
        final type = format['format_name'];
        if (hls ? type != 'ts' && type != 'fmp4' : type != 'flv') continue;
        for (final codec in _items(format['codec'])) {
          final name = codec['codec_name'];
          if ((name != 'avc' && name != 'hevc') || _flag(codec['drm'])) continue;
          final qn = int.tryParse(codec['current_qn'].toString()) ?? 0;
          final path = codec['base_url'];
          if (qn <= 0 || path is! String || !path.startsWith('/')) continue;
          for (final line in _items(codec['url_info'])) {
            final host = line['host'];
            final extra = line['extra'] ?? '';
            if (host is! String || extra is! String) continue;
            final url = '$host$path$extra';
            final uri = Uri.tryParse(url);
            if (uri == null || uri.scheme != 'https' || uri.port != 443 || uri.hasFragment || uri.userInfo.isNotEmpty ||
                !(uri.host.endsWith('.bilivideo.com') || uri.host.endsWith('.bilivideo.cn')) ||
                !uri.path.endsWith(hls ? '.m3u8' : '.flv')) {
              continue;
            }
            if (['expires', 'deadline'].any((key) =>
                (uri.queryParametersAll[key] ?? const <String>[]).any((value) => (int.tryParse(value) ?? 0) <= now))) {
              continue;
            }
            final priority = (uri.host.contains('mcdn') ? 4 : 0) + (hls ? 2 : 0) + (name == 'hevc' ? 1 : 0);
            yield (qn: qn, codec: codec, url: url, priority: priority);
          }
        }
      }
    }
  }

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoomDetail detail}) async {
    final play = await _playInfo(detail.roomId, 10000);
    final labels = <String, String>{
      for (final item in _items(play['g_qn_desc']))
        if (item['desc'] is String && item['desc'].trim().isNotEmpty) item['qn'].toString(): item['desc'],
    };
    final available = <int>{};
    for (final line in _lines(play)) {
      available.add(line.qn);
      final accepted = line.codec['accept_qn'];
      if (accepted is! List) continue;
      for (final value in accepted) {
        final qn = int.tryParse('$value') ?? 0;
        if (qn > 0 && qn < line.qn) available.add(qn);
      }
    }
    final levels = available.toList()..sort((a, b) => b.compareTo(a));
    return [for (final qn in levels) LivePlayQuality(quality: labels['$qn'] ?? '清晰度 $qn', data: qn, sort: qn)];
  }

  @override
  Future<LivePlayUrl> getPlayUrls({required LiveRoomDetail detail, required LivePlayQuality quality}) async {
    final requested = int.tryParse(quality.data.toString());
    if (requested == null || requested <= 0) throw CoreError('无效的哔哩哔哩画质');
    final play = await _playInfo(detail.roomId, requested);
    // 同一优先级保持官方返回的顺序。不能将服务器降档后的线路标为原画。
    final groups = List.generate(8, (_) => <String>[]);
    for (final line in _lines(play)) {
      if (line.qn == requested) groups[line.priority].add(line.url);
    }
    return LivePlayUrl(
      urls: groups.expand((group) => group).toSet().toList(),
      headers: const {'referer': kDefaultReferer, 'user-agent': kDefaultUserAgent},
    );
  }

  @override
  Future<LiveCategoryResult> getRecommendRooms({int page = 1}) async {
    const baseUrl = "https://api.live.bilibili.com/xlive/web-interface/v1/second/getListByArea";
    var url = "$baseUrl?platform=web&sort=online&page_size=30&page=$page";

    var queryParams = await getWbiSign(url);

    var result = await HttpClient.instance.getJson(
      baseUrl,
      queryParameters: queryParams,
      header: await getHeader(),
    );

    var hasMore = (result["data"]["list"] as List).isNotEmpty;
    var items = <LiveRoomItem>[];
    for (var item in result["data"]["list"]) {
      var roomItem = LiveRoomItem(
        roomId: item["roomid"].toString(),
        title: item["title"].toString(),
        cover: "${item["cover"]}@400w.jpg",
        userName: item["uname"].toString(),
        online: int.tryParse(item["online"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveCategoryResult(hasMore: hasMore, items: items);
  }

  @override
  Future<LiveRoomDetail> getRoomDetail({required String roomId}) async {
    final account = cookie;
    var roomInfo = await getRoomInfo(roomId: roomId);
    var realRoomId = roomInfo["room_info"]["room_id"].toString();
    final danmaku = await _danmaku(realRoomId);
    if (account != cookie) throw CoreError('账号已切换，请刷新直播间');
    return LiveRoomDetail(
      roomId: realRoomId,
      title: roomInfo["room_info"]["title"].toString(),
      cover: roomInfo["room_info"]["cover"].toString(),
      userName: roomInfo["anchor_info"]["base_info"]["uname"].toString(),
      userAvatar: "${roomInfo["anchor_info"]["base_info"]["face"]}@100w.jpg",
      online: asT<int?>(roomInfo["room_info"]["online"]) ?? 0,
      status: (asT<int?>(roomInfo["room_info"]["live_status"]) ?? 0) == 1,
      url: "https://live.bilibili.com/$roomId",
      introduction: roomInfo["room_info"]["description"].toString(),
      notice: "",
      danmakuData: danmaku,
    );
  }

  // 直播画质由独立的播放接口决定，弹幕服务短暂故障不应阻断视频。
  Future<BiliBiliDanmakuArgs?> _danmaku(String roomId) async {
    const url = 'https://api.live.bilibili.com/xlive/web-room/v1/index/getDanmuInfo';
    try {
      final query = await getWbiSign('$url?id=$roomId');
      final reply = await _platform.get<String>(url, queryParameters: query, options: Options(headers: await getHeader()));
      final result = jsonDecode(reply.data ?? '');
      final info = result is Map && result['code'] == 0 ? result['data'] : null;
      if (info is! Map || info['token'] is! String || info['token'].isEmpty) return null;
      final serverHosts = _items(info['host_list'])
          .map((entry) => entry['host'])
          .whereType<String>()
          .where((host) => RegExp(r'^[A-Za-z0-9.-]+\.bilibili\.com$').hasMatch(host));
      return BiliBiliDanmakuArgs(
        roomId: int.tryParse(roomId) ?? 0,
        uid: userId,
        token: info['token'],
        serverHost: serverHosts.firstOrNull ?? 'broadcastlv.chat.bilibili.com',
        buvid: buvid3,
        cookie: cookie,
      );
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> getRoomInfo({required String roomId}) async {
    var url = "https://api.live.bilibili.com/xlive/web-room/v1/index/getInfoByRoom?room_id=$roomId";
    var queryParams = await getWbiSign(url);
    try {
      final reply = await _platform.get<String>(
        'https://api.live.bilibili.com/xlive/web-room/v1/index/getInfoByRoom',
        queryParameters: queryParams,
        options: Options(headers: await getHeader()),
      );
      final result = jsonDecode(reply.data ?? '');
      if (result is Map && result['code'] == 0 && result['data'] is Map<String, dynamic>) return result['data'];
    } on DioException {
      throw CoreError('暂时无法连接哔哩哔哩直播');
    } on FormatException {
      throw CoreError('哔哩哔哩房间信息异常');
    }
    throw CoreError('无法获取哔哩哔哩房间信息');
  }

  static bool _searchHasMore(Map data, int page, int count) {
    final pages = int.tryParse(data['numPages'].toString());
    return count > 0 && (pages == null || page < pages);
  }

  static String _searchImage(Object? value) {
    final path = value?.toString() ?? '';
    if (path.isEmpty) return '';
    final url = path.startsWith('//') ? 'https:$path' : path;
    return url.contains('?') ? url : '$url@400w.jpg';
  }

  @override
  Future<LiveSearchRoomResult> searchRooms(String keyword, {int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://api.bilibili.com/x/web-interface/search/type?context=&search_type=live&cover_type=user_cover",
      queryParameters: {
        "order": "",
        "keyword": keyword,
        "category_id": "",
        "__refresh__": "",
        "_extra": "",
        "highlight": 0,
        "single_column": 0,
        "page": page
      },
      header: await getHeader(),
    );

    var items = <LiveRoomItem>[];
    for (var item in result["data"]["result"]["live_room"] ?? []) {
      var title = item["title"].toString();
      //移除title中的<em></em>标签
      title = title.replaceAll(RegExp(r"<.*?em.*?>"), "");
      var roomItem = LiveRoomItem(
        roomId: item["roomid"].toString(),
        title: title,
        cover: _searchImage(item["cover"]),
        userName: item["uname"].toString(),
        online: int.tryParse(item["online"].toString()) ?? 0,
      );
      items.add(roomItem);
    }
    return LiveSearchRoomResult(hasMore: _searchHasMore(result["data"], page, items.length), items: items);
  }

  @override
  Future<LiveSearchAnchorResult> searchAnchors(String keyword, {int page = 1}) async {
    var result = await HttpClient.instance.getJson(
      "https://api.bilibili.com/x/web-interface/search/type?context=&search_type=live_user&cover_type=user_cover",
      queryParameters: {
        "order": "",
        "keyword": keyword,
        "category_id": "",
        "__refresh__": "",
        "_extra": "",
        "highlight": 0,
        "single_column": 0,
        "page": page
      },
      header: await getHeader(),
    );

    var items = <LiveAnchorItem>[];
    for (var item in result["data"]["result"] ?? []) {
      var uname = item["uname"].toString();
      //移除title中的<em></em>标签
      uname = uname.replaceAll(RegExp(r"<.*?em.*?>"), "");
      var anchorItem = LiveAnchorItem(
        roomId: item["roomid"].toString(),
        avatar: _searchImage(item["uface"]),
        userName: uname,
        liveStatus: _flag(item["is_live"]),
      );
      items.add(anchorItem);
    }
    return LiveSearchAnchorResult(hasMore: _searchHasMore(result["data"], page, items.length), items: items);
  }

  @override
  Future<bool> getLiveStatus({required String roomId}) async {
    var result = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/room/v1/Room/get_info",
      queryParameters: {
        "room_id": roomId,
      },
      header: await getHeader(),
    );
    return (asT<int?>(result["data"]["live_status"]) ?? 0) == 1;
  }

  @override
  Future<List<LiveSuperChatMessage>> getSuperChatMessage({required String roomId}) async {
    var result = await HttpClient.instance.getJson(
      "https://api.live.bilibili.com/av/v1/SuperChat/getMessageList",
      queryParameters: {
        "room_id": roomId,
      },
      header: await getHeader(),
    );
    List<LiveSuperChatMessage> ls = [];
    for (var item in result["data"]?["list"] ?? []) {
      var message = LiveSuperChatMessage(
        backgroundBottomColor: item["background_bottom_color"].toString(),
        backgroundColor: item["background_color"].toString(),
        endTime: DateTime.fromMillisecondsSinceEpoch(
          item["end_time"] * 1000,
        ),
        face: "${item["user_info"]["face"]}@200w.jpg",
        message: item["message"].toString(),
        price: item["price"],
        startTime: DateTime.fromMillisecondsSinceEpoch(
          item["start_time"] * 1000,
        ),
        userName: item["user_info"]["uname"].toString(),
      );
      ls.add(message);
    }
    return ls;
  }

  /// 获取 buvid3 和 buvid4
  /// 返回buvid3和buvid4
  /// ``` json
  /// {
  ///   "b_3": "buvid3",
  ///   "b_4": "buvid4",
  /// }
  /// ```
  Future<Map> getBuvid() async {
    try {
      final fields = _loginFields(cookie);
      if (fields != null && fields.containsKey('buvid3')) {
        return {'b_3': fields['buvid3'], 'b_4': fields['buvid4'] ?? ''};
      }

      var result = await HttpClient.instance.getJson(
        "https://api.bilibili.com/x/frontend/finger/spi",
        queryParameters: {},
        header: {
          "user-agent": kDefaultUserAgent,
          "referer": kDefaultReferer,
        },
      );
      return result["data"];
    } catch (e) {
      return {
        "b_3": "",
        "b_4": "",
      };
    }
  }

  static String kImgKey = '';
  static String kSubKey = '';
  static const List<int> mixinKeyEncTab = [
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
    37,
    48,
    7,
    16,
    24,
    55,
    40,
    61,
    26,
    17,
    0,
    1,
    60,
    51,
    30,
    4,
    22,
    25,
    54,
    21,
    56,
    59,
    6,
    63,
    57,
    62,
    11,
    36,
    20,
    34,
    44,
    52
  ];

  Future<(String, String)> getWbiKeys() async {
    if (kImgKey.isNotEmpty && kSubKey.isNotEmpty) {
      return (kImgKey, kSubKey);
    }
    // 获取最新的 img_key 和 sub_key
    var resp = await HttpClient.instance.getJson(
      'https://api.bilibili.com/x/web-interface/nav',
      header: await getHeader(),
    );

    var imgUrl = resp["data"]["wbi_img"]["img_url"].toString();
    var subUrl = resp["data"]["wbi_img"]["sub_url"].toString();
    var imgKey = imgUrl.substring(imgUrl.lastIndexOf('/') + 1).split('.').first;
    var subKey = subUrl.substring(subUrl.lastIndexOf('/') + 1).split('.').first;

    kImgKey = imgKey;
    kSubKey = subKey;

    return (imgKey, subKey);
  }

  String getMixinKey(String origin) {
    // 对 imgKey 和 subKey 进行字符顺序打乱编码
    return mixinKeyEncTab.fold("", (s, i) => s + origin[i]).substring(0, 32);
  }

  Future<Map<String, String>> getWbiSign(String url) async {
    var (imgKey, subKey) = await getWbiKeys();

    // 为请求参数进行 wbi 签名
    var mixinKey = getMixinKey(imgKey + subKey);
    var currentTime = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    var queryParams = Map<String, String>.from(Uri.parse(url).queryParameters);

    queryParams["wts"] = currentTime.toString(); // 添加 wts 字段

    //按照 key 重排参数
    Map<String, String> map = {};
    var sortedKeys = queryParams.keys.toList()..sort();
    for (var key in sortedKeys) {
      var value = queryParams[key]!;
      // 过滤 value 中的 "!'()*" 字符
      map[key] = value.toString().split('').where((c) => "!'()*".contains(c) == false).join('');
    }

    var query = map.keys.map((key) => "$key=${Uri.encodeQueryComponent(map[key]!)}").join("&");
    var wbiSign = md5.convert(utf8.encode("$query$mixinKey")).toString();
    queryParams["w_rid"] = wbiSign;
    return queryParams;
  }

  Future<String> getAccessId() async {
    if (accessId.isNotEmpty) {
      return accessId;
    }

    // 获取 access_id
    final account = cookie;
    var resp = await HttpClient.instance.getText(
      "https://live.bilibili.com/lol",
      queryParameters: {},
      header: await getHeader(),
    );
    var id = RegExp(r'"access_id":"(.*?)"').firstMatch(resp)?.group(1)?.replaceAll("\\", "");
    if (account != cookie) throw CoreError('账号已切换，请刷新直播间');
    accessId = id ?? "";
    return accessId;
  }

  static const _qrBase = 'https://passport.bilibili.com/x/passport-login/web/qrcode';
  static const _fields = {'SESSDATA', 'DedeUserID', 'buvid3', 'buvid4', 'bili_jct'};
  CancelToken? _scan;
  String? _scanKey;

  // 登录和播放请求不经过常规请求日志，也不允许跟随重定向。
  final _platform = Dio(BaseOptions(
    followRedirects: false,
    responseType: ResponseType.plain,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 15),
    headers: {'User-Agent': kDefaultUserAgent},
  ));

  BiliBiliSite({HttpClientAdapter? loginAdapter}) {
    if (loginAdapter != null) _platform.httpClientAdapter = loginAdapter;
  }

  static Map<String, String>? _loginFields(Object? input) {
    if (input is! String || input.length > 16384 || input.contains(RegExp(r'[\x00-\x1f\x7f]'))) return null;
    final result = <String, String>{};
    for (final pair in input.split(';')) {
      final split = pair.indexOf('=');
      if (split <= 0) continue;
      final key = pair.substring(0, split).trim();
      if (!_fields.contains(key)) continue;
      final value = pair.substring(split + 1).trim();
      if (value.isEmpty || value.length > 2048 || value.contains(RegExp(r'[^\x21-\x7e]'))) return null;
      if (result.containsKey(key) && result[key] != value) return null;
      result[key] = value;
    }
    if (result.containsKey('DedeUserID') && _mid(result['DedeUserID']) == null) return null;
    return result.containsKey('SESSDATA') ? result : null;
  }

  static int? _mid(Object? input) {
    final mid = input is int ? input : input is String ? int.tryParse(input, radix: 10) : null;
    return mid != null && mid > 0 ? mid : null;
  }

  static String _credential(Map<String, String> fields, {int? mid}) {
    final cookie = fields.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');
    final data = <String, Object>{'cookie': cookie};
    if (mid != null) data['mid'] = mid;
    return jsonEncode(data);
  }

  @override
  void setSiteAttrs(String data) {
    try {
      final map = jsonDecode(data);
      if (map is! Map || map['cookie'] is! String) return;
      final fields = _loginFields(map['cookie']);
      if (fields == null) return;
      // 账号保存成功后才更新弹幕所用的用户 ID。旧版仅保存 cookie。
      final id = _mid(map['mid']) ?? _mid(fields['DedeUserID']) ?? 0;
      if (id != userId || cookie != map['cookie']) {
        accessId = '';
        buvid3 = fields['buvid3'] ?? '';
        buvid4 = fields['buvid4'] ?? '';
      }
      cookie = map['cookie'];
      userId = id;
    } on FormatException {
      return;
    }
  }

  @override
  void clearAccount() {
    cookie = '';
    userId = 0;
    accessId = '';
    buvid3 = '';
    buvid4 = '';
  }

  @override
  void cancelQRCode() {
    _scan?.cancel();
    _scan = null;
    _scanKey = null;
  }

  Future<(Map<String, dynamic>, Headers)> _loginGet(
    String url, {
    CancelToken? cancel,
    String? key,
    String? ticket,
  }) async {
    try {
      final response = await _platform.get<String>(
        url,
        queryParameters: key == null ? null : {'qrcode_key': key},
        options: ticket == null ? null : Options(headers: {'Cookie': 'SESSDATA=$ticket'}),
        cancelToken: cancel,
      );
      final result = jsonDecode(response.data ?? '');
      if (response.statusCode == 200 && result is Map<String, dynamic>) return (result, response.headers);
    } on DioException {
      throw CoreError('哔哩哔哩登录请求失败');
    } on FormatException {
      // 避免原始响应出现在异常中。
    }
    throw CoreError('哔哩哔哩登录响应异常');
  }

  static bool _validScanUrl(String url, String key) {
    if (url.length > 2048 || url.contains(RegExp(r'[\s\x00-\x1f\x7f\\]'))) return false;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.port != 443 || uri.userInfo.isNotEmpty || uri.hasFragment) {
      return false;
    }
    final keys = uri.queryParametersAll['qrcode_key'];
    if (keys == null || keys.length != 1 || keys.single != key) return false;
    return (uri.host == 'passport.bilibili.com' && uri.path == '/h5-app/passport/login/scan') ||
        (uri.host == 'account.bilibili.com' && uri.path == '/h5/account-h5/auth/scan-web');
  }

  @override
  Future<QRCode> getQRCode() async {
    cancelQRCode();
    final scan = _scan = CancelToken();
    final (result, _) = await _loginGet('$_qrBase/generate', cancel: scan);
    final data = result['data'];
    if (!scan.isCancelled && result['code'] == 0 && data is Map) {
      final key = data['qrcode_key'];
      final url = data['url'];
      if (key is String && RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(key) && url is String && _validScanUrl(url, key)) {
        _scanKey = key;
        return QRCode(key: key, url: url);
      }
    }
    throw CoreError('哔哩哔哩二维码不可用');
  }

  @override
  Future<QRPollResult> getQRPollResult({required String qrcodeKey}) async {
    final scan = _scan;
    if (scan == null || _scanKey != qrcodeKey) return QRPollResult(status: QRStatus.expired);
    try {
      final (result, headers) = await _loginGet('$_qrBase/poll', key: qrcodeKey, cancel: scan);
      if (scan.isCancelled) return QRPollResult(status: QRStatus.expired);
      final data = result['data'];
      final code = result['code'] == 0 && data is Map ? data['code'] : null;
      if (code == 86101) return QRPollResult(status: QRStatus.unscanned);
      if (code == 86090) return QRPollResult(status: QRStatus.scanned);
      cancelQRCode();
      if (code == 86038) return QRPollResult(status: QRStatus.expired);
      if (code == 0) {
        final cookies = headers['set-cookie'] ?? const <String>[];
        final fields = _loginFields(cookies.map((item) => item.split(';').first).join('; '));
        if (fields != null) return QRPollResult(status: QRStatus.scanned, credential: _credential(fields));
      }
      return QRPollResult(status: QRStatus.failed);
    } on CoreError {
      if (scan.isCancelled) return QRPollResult(status: QRStatus.expired);
      rethrow;
    }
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
    final fields = _loginFields(map['cookie']);
    if (fields == null) return AccountInfo();
    final (result, _) = await _loginGet(
      'https://api.bilibili.com/x/member/web/account',
      ticket: fields['SESSDATA'],
    );
    final code = result['code'];
    if (code == -101 || code == -102) return AccountInfo();
    final data = result['data'];
    if (code != 0 || data is! Map) throw CoreError('暂时无法核验哔哩哔哩账号');
    final mid = _mid(data['mid']);
    final name = data['uname'];
    if (mid == null ||
        name is! String ||
        name.trim().isEmpty ||
        (fields.containsKey('DedeUserID') && _mid(fields['DedeUserID']) != mid) ||
        (map.containsKey('mid') && _mid(map['mid']) != mid)) {
      throw CoreError('哔哩哔哩账号信息异常');
    }
    return AccountInfo(
      name: name.trim(),
      avatar: data['face'] is String ? data['face'] : null,
      uid: mid.toString(),
      credential: _credential(fields, mid: mid),
      isValid: true,
    );
  }
}
