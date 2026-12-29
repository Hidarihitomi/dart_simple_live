import 'live_room_detail.dart';

class LivePlayUrl {
  /// 播放地址
  final List<String> urls;

  /// 请求头
  final Map<String, String>? headers;

  /// 切档时如重新获取了房间，用同一次响应更新菜单和线路。
  final LiveRoomDetail? refreshedRoom;

  LivePlayUrl({required this.urls, this.headers, this.refreshedRoom});

  @override
  String toString() => 'LivePlayUrl(lines: ${urls.length})';
}
