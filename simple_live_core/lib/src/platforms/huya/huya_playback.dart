part of 'huya_site.dart';

// Mirrors the authenticated room flow in xiaoyaocz/simple_live_app 2e8ec2ff,
// crates/simple_live_sites/src/huya.rs and huya/playback.rs.
class _HuyaRooms {
  _HuyaRooms(HttpClientAdapter? adapter) {
    if (adapter != null) _client.httpClientAdapter = adapter;
  }

  static const _home = HuyaRequestParams.baseUrl;
  static const _deadline = Duration(seconds: 10);
  static final _roomId = RegExp(r'^(?:[a-zA-Z0-9]{1,40}|yy/[0-9]{1,20})$');
  final _client = Dio(
    BaseOptions(
      followRedirects: false,
      validateStatus: (_) => true,
      responseType: ResponseType.plain,
      connectTimeout: _deadline,
      receiveTimeout: _deadline,
      sendTimeout: _deadline,
    ),
  );
  final channels = <String, int>{};
  String? cookie;
  Object _session = Object();

  void updateAccount(String? next) {
    if (cookie == next) return;
    cookie = next;
    _session = Object();
    channels.clear();
  }

  void _check(Object session) {
    if (!identical(session, _session)) throw CoreError('账号已变更，请刷新直播间', statusCode: 410);
  }

  Future<String> _page(String room, {required bool playback}) async {
    if (!_roomId.hasMatch(room)) throw CoreError('无效的虎牙房间号');
    final session = _session;
    final headers = HuyaRequestParams.requestHeaders;
    if (playback && cookie != null) headers['Cookie'] = cookie!;
    var uri = Uri.parse('$_home/$room');
    try {
      // Older saved rooms use yy/<id>. Follow only a same-origin room alias,
      // never an arbitrary redirect from an authenticated request.
      for (var hop = 0; hop <= 1; hop++) {
        final response = await _client.getUri<String>(uri, options: Options(headers: headers));
        if (playback) _check(session);
        final status = response.statusCode ?? 0;
        if ({301, 302, 303, 307, 308}.contains(status)) {
          final target = response.headers.value('location');
          if (hop == 0 && target != null && !RegExp(r'^\d+$').hasMatch(room)) {
            final next = uri.resolve(target);
            if (next.scheme == 'https' &&
                next.host == 'www.huya.com' &&
                next.port == 443 &&
                next.userInfo.isEmpty &&
                !next.hasQuery &&
                !next.hasFragment &&
                RegExp(r'^/[0-9]{1,20}$').hasMatch(next.path)) {
              uri = next;
              continue;
            }
          }
          throw CoreError('请在虎牙确认登录或直播间访问权限', statusCode: 403);
        }
        if (status != 200) throw CoreError('虎牙房间加载失败', statusCode: status == 412 ? 403 : status);
        final body = response.data;
        if (body == null || body.isEmpty || body.length > 2 * 1024 * 1024) throw CoreError('虎牙直播间数据异常');
        return body;
      }
    } on DioException {
      throw CoreError('虎牙房间加载失败，请检查网络');
    } on FormatException {
      throw CoreError('虎牙房间跳转无效');
    }
    throw CoreError('虎牙房间加载失败');
  }

  // Follow-list refreshes only need the public live flag.
  Future<bool> isLive(String room) async {
    final html = await _page(room.trim(), playback: false);
    return _live(_object(html, _status));
  }

  Future<LiveRoomDetail> load(String room) async {
    room = room.trim();
    final session = _session;
    final html = await _page(room, playback: true);
    _check(session);
    final status = _object(html, _status);
    final profile = _object(html, _profile, optional: true);
    final number = _number(status['profileRoom']);
    final requested = int.tryParse(room);
    if (number == null ||
        number <= 0 ||
        (requested != null && requested != number) ||
        (profile.isNotEmpty && _number(profile['profileRoom']) != number)) {
      throw CoreError('虎牙直播间不匹配', statusCode: 404);
    }
    final id = number.toString();
    final live = _live(status);
    var info = <String, dynamic>{};
    _HuyaStream? stream;
    int top = 0, sub = 0;
    if (live) {
      for (final key in ['isPayRoom', 'isSecret', 'isRedirectHuya']) {
        if (!_off(status[key])) {
          throw CoreError('该房间需要在虎牙确认访问权限', statusCode: 403);
        }
      }
      final player = _player.firstMatch(html);
      if (player == null) throw CoreError('虎牙未返回可用播放信息');
      final raw = _object(html, _stream, from: player.end);
      final data = raw['data'];
      final first = data is List && data.isNotEmpty ? data.first : null;
      final details = first is Map ? first['gameLiveInfo'] : null;
      if (details is! Map<String, dynamic> || _number(details['profileRoom']) != number) {
        throw CoreError('虎牙播放信息与当前房间不匹配');
      }
      info = details;
      final lines = first['gameStreamInfoList'];
      final entries = lines is List
          ? lines.take(16).whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
      for (final item in entries) {
        final channel = _number(item['lChannelId']) ?? 0;
        final child = _number(item['lSubChannelId']) ?? 0;
        if (channel > 0 && child > 0) {
          top = channel;
          sub = child;
          break;
        }
      }
      stream = _HuyaStream(session, id, raw['vMultiStreamInfo'], entries);
    }
    channels.remove(id);
    if (top > 0) {
      if (channels.length >= 16) channels.remove(channels.keys.first);
      channels[id] = top;
    }
    final intro = _text(status['introduction'] ?? info['introduction']);
    return LiveRoomDetail(
      roomId: id,
      title: intro.isEmpty ? '直播间 $id' : intro,
      cover: _image(status['screenshot'] ?? info['screenshot']),
      userName: _text(profile['nick'] ?? info['nick']),
      userAvatar: _image(profile['avatar'] ?? info['avatar180']),
      online: _number(status['totalCount'] ?? info['totalCount']) ?? 0,
      status: live,
      url: '$_home/$id',
      introduction: intro,
      notice: _text(info['introduction'] ?? status['introduction']),
      // The live room endpoint has no playable replay when isReplay is set.
      isRecord: false,
      data: stream,
      danmakuData: HuyaDanmakuArgs(ayyuid: _number(profile['yyid'] ?? info['uid']) ?? 0, topSid: top, subSid: sub),
    );
  }

  _HuyaStream _current(LiveRoomDetail detail) {
    final stream = detail.data;
    if (!detail.status || stream is! _HuyaStream || detail.roomId != stream.roomId) throw CoreError('虎牙直播间未开播');
    _check(stream.session);
    return stream;
  }

  Future<List<LivePlayQuality>> qualities(LiveRoomDetail detail) async {
    final stream = _current(detail);
    return [
      for (final e in stream.rates.entries)
        LivePlayQuality(quality: e.value, data: {'bitRate': e.key, 'room': stream.roomId, 'session': stream.session}),
    ];
  }

  Future<LivePlayUrl> sources(LiveRoomDetail detail, LivePlayQuality quality, _FormatLine format) async {
    var stream = _current(detail);
    final data = quality.data;
    if (data is! Map || data['room'] != detail.roomId || data['session'] != stream.session) {
      throw CoreError('请刷新虎牙画质列表', statusCode: 410);
    }
    final rate = data['bitRate'];
    if (rate is! int || stream.rates[rate] != quality.quality) throw CoreError('虎牙未提供该画质');
    // The first play reuses the room page. A later selection needs a new
    // authorized list, since availability and CDN lifetimes can change.
    LiveRoomDetail? refreshedRoom;
    if (stream.used) {
      final next = await load(stream.roomId);
      _check(stream.session);
      if (!next.status) throw CoreError('虎牙直播状态已更新', statusCode: 410);
      stream = _current(next);
      refreshedRoom = next;
      if (stream.rates[rate] != quality.quality) throw CoreError('虎牙画质已更新', statusCode: 410);
    }
    stream.used = true;
    return stream.urls(rate, format, refreshedRoom);
  }

  static final _status = RegExp(r'\bvar\s+TT_ROOM_DATA\s*=\s*');
  static final _profile = RegExp(r'\bvar\s+TT_PROFILE_INFO\s*=\s*');
  static final _player = RegExp(r'\bvar\s+hyPlayerConfig\s*=');
  static final _stream = RegExp(r'''\bstream["']?\s*:\s*''');

  // Read a bounded JSON object embedded in the page, including nested objects,
  // quoted braces and escaped quotes. Never execute the surrounding script.
  static Map<String, dynamic> _object(String html, RegExp marker, {int from = 0, bool optional = false}) {
    final found = marker.allMatches(html, from).firstOrNull;
    if (optional && found == null) return {};
    final start = found?.end ?? -1;
    if (start >= 0 && start < html.length && html.codeUnitAt(start) == 123) {
      var depth = 0;
      var quoted = false;
      for (int i = start; i < html.length; i++) {
        final c = html.codeUnitAt(i);
        if (quoted && c == 92) {
          i++;
        } else if (c == 34) {
          quoted = !quoted;
        } else if (!quoted && (c == 123 || c == 91)) {
          if (++depth > 64) break;
        } else if (!quoted && (c == 125 || c == 93) && --depth == 0) {
          try {
            final obj = jsonDecode(html.substring(start, i + 1));
            if (obj is Map<String, dynamic>) return obj;
          } on FormatException {
            break;
          }
          break;
        }
      }
    }
    throw CoreError('虎牙房间数据不完整，请刷新重试');
  }

  static bool _on(Object? v) => v == true || _number(v) == 1 || (v is String && v.toLowerCase() == 'true');
  static bool _off(Object? v) => v == false || _number(v) == 0 || (v is String && v.toLowerCase() == 'false');
  static bool _live(Map<String, dynamic> status) {
    if (_on(status['isReplay'])) return false;
    final value = status['isOn'];
    if (_on(value)) return true;
    if (_off(value)) return false;
    if (value == null && (status['state'] == 'ON' || status['state'] == 'OFF')) return status['state'] == 'ON';
    throw CoreError('无法判断虎牙开播状态');
  }

  static String _text(Object? value) => value is String ? value.trim() : '';
  static String _image(Object? value) {
    final s = _text(value);
    final uri = Uri.tryParse(s.startsWith('//') ? 'https:$s' : s);
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        !uri.host.endsWith('.msstatic.com') ||
        uri.userInfo.isNotEmpty) {
      return '';
    }
    return uri.replace(scheme: 'https').toString();
  }

  static int? _number(Object? value) {
    if (value is int) return value;
    if (value is double && value.isFinite && value == value.truncate()) return value.toInt();
    return value is String ? int.tryParse(value, radix: 10) : null;
  }
}

typedef _FormatLine = String Function(String, int, String);

class _HuyaStream {
  _HuyaStream(this.session, this.roomId, Object? menu, this.lines) {
    if (menu is List) {
      for (final entry in menu.take(32).whereType<Map>()) {
        if (_HuyaRooms._number(entry['iCodecType']) != 0) continue;
        final name = _HuyaRooms._text(entry['sDisplayName']);
        if (name.isEmpty || name.length > 32 || name.toUpperCase().contains('HDR')) continue;
        if (['isLocked', 'isBlocked'].any((key) => _HuyaRooms._on(entry[key])) ||
            ['isAvailable', 'bEnable', 'canPlay'].any((key) => _HuyaRooms._off(entry[key]))) {
          continue;
        }
        final restricted = ['isVip', 'isVipOnly', 'isPay', 'bIsVip'].any((key) => _HuyaRooms._on(entry[key]));
        if (restricted && !_HuyaRooms._on(entry['isAvailable']) && !_HuyaRooms._on(entry['canPlay'])) {
          continue;
        }
        final rate = _HuyaRooms._number(entry['iBitRate']);
        if (rate == null || rate < 0 || rate > 0x7fffffff) continue;
        rates.putIfAbsent(rate, () => name);
      }
    }
    if (rates.isEmpty) throw CoreError('虎牙未返回可播放的画质');
  }

  final Object session;
  final String roomId;
  final Map<int, String> rates = {};
  final List<Map<String, dynamic>> lines;
  bool used = false;

  static int _rank(Map line) => switch (line['sCdnType']) {
    'HS' => 0,
    'TX' => 1,
    'AL' => 3,
    _ => 2,
  };

  LivePlayUrl urls(int rate, _FormatLine format, LiveRoomDetail? refreshedRoom) {
    final urls = <String>{};
    var expired = false;
    final ordered = lines.indexed.toList()
      ..sort((a, b) {
        final diff = _rank(a.$2) - _rank(b.$2);
        return diff == 0 ? a.$1.compareTo(b.$1) : diff;
      });
    for (final (_, line) in ordered) {
      try {
        final base = Uri.tryParse(_HuyaRooms._text(line['sFlvUrl']));
        final name = _HuyaRooms._text(line['sStreamName']);
        if (base == null ||
            !['http', 'https'].contains(base.scheme) ||
            !base.host.endsWith('.huya.com') ||
            base.userInfo.isNotEmpty ||
            base.hasPort ||
            base.hasQuery ||
            base.hasFragment ||
            line['sFlvUrlSuffix'] != 'flv' ||
            !RegExp(r'^[a-zA-Z0-9_.-]{1,512}$').hasMatch(name)) {
          continue;
        }
        var query = _HuyaRooms._text(line['sFlvAntiCode']).replaceAll('&amp;', '&');
        if (query.isEmpty ||
            query.length > 6144 ||
            query.contains('&amp;') ||
            query.contains(RegExp(r'[?#\x00-\x20\x7f]'))) {
          continue;
        }
        final params = Uri.splitQueryString(query);
        if (params.containsKey('ratio') || (params['wsSecret'] ?? '').isEmpty) continue;
        final expiry = int.tryParse(params['wsTime'] ?? '', radix: 16);
        if (expiry == null) continue;
        if (expiry <= DateTime.now().millisecondsSinceEpoch ~/ 1000) {
          expired = true;
          continue;
        }
        // Use the existing client formatter only for the site's template form.
        // Fully specified URLs stay intact, including the platform expiry.
        if (params.containsKey('fm')) {
          final channel = _HuyaRooms._number(line['lChannelId']);
          if (channel == null || channel <= 0) continue;
          query = format(name, channel, query);
          if (!Uri.splitQueryString(query).containsKey('codec')) query += '&codec=264';
        }
        final prefix = base.replace(scheme: 'https').toString().replaceFirst(RegExp(r'/+$'), '');
        final suffix = rate == 0 ? '' : '&ratio=$rate';
        urls.add('$prefix/$name.flv?$query$suffix');
      } on Object {
        // A broken line must not discard other CDNs from the same response.
        continue;
      }
    }
    if (urls.isEmpty) {
      if (expired) throw CoreError('虎牙播放地址已过期', statusCode: 410);
      throw CoreError('虎牙暂未提供可用线路');
    }
    return LivePlayUrl(urls: urls.toList(), headers: HuyaRequestParams.requestHeaders, refreshedRoom: refreshedRoom);
  }
}
