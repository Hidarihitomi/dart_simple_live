import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';

import 'douyin_request_params.dart';
import 'proto/douyin.pb.dart' as pb;

class DouyinDanmakuArgs {
  final String webRid;
  final String roomId;
  final String userId;
  final String cookie;
  final bool allowed;
  final bool Function()? isCurrent;
  final Future<DouyinDanmakuArgs> Function(CancelToken)? loadPage;

  DouyinDanmakuArgs({
    required this.webRid,
    required this.roomId,
    required this.userId,
    required this.cookie,
    this.allowed = true,
    this.isCurrent,
    this.loadPage,
  });

  @override
  String toString() => 'DouyinDanmakuArgs(room: $roomId)';
}

/// 使用公开房间页提供的访客信息，只接收当前场次的弹幕。
class DouyinDanmaku extends LiveDanmaku {
  DouyinDanmaku({Dio? client}) : _client = client ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 12)));

  final Dio _client;
  CancelToken? _token;
  Timer? _timer;
  static final _id = RegExp(r'^[1-9][0-9]{0,19}$');
  static final _visitor = RegExp(r'^ttwid=(?!.*[";,\\])[!-~]{1,1024}$');
  static const _unavailable = '抖音弹幕暂不可用，请刷新直播间';

  @override
  Future<void> start(dynamic args) async {
    _cancel();
    if (args is! DouyinDanmakuArgs || !args.allowed || !_id.hasMatch(args.roomId) || args.isCurrent?.call() == false) {
      onClose?.call(_unavailable);
      return;
    }
    final token = _token = CancelToken();
    try {
      // 房间 API 只提供视频信息时，等到需要弹幕再读取对应的房间网页。
      final page = args.loadPage == null ? args : await args.loadPage!(token);
      if (token.isCancelled || args.isCurrent?.call() == false) return;
      if (!page.allowed ||
          page.roomId != args.roomId ||
          page.webRid != args.webRid ||
          !_id.hasMatch(page.userId) ||
          !_visitor.hasMatch(page.cookie)) {
        onClose?.call(_unavailable);
        return;
      }
      await _poll(page, token, _Batches());
    } catch (_) {
      if (!token.isCancelled) onClose?.call(_unavailable);
    }
  }

  Future<void> _poll(DouyinDanmakuArgs room, CancelToken token, _Batches state) async {
    bool active() => !token.isCancelled && room.isCurrent?.call() != false;
    if (!active()) return;
    Duration delay;
    try {
      final batch = await _fetch(room, token, state);
      if (!active()) return;
      delay = state.accept(batch, (message) {
        if (active()) onMessage?.call(message);
      }, () {
        if (active()) onReady?.call();
      });
    } on DioException catch (error) {
      if (!active()) return;
      final status = error.response?.statusCode;
      if (status == 429) {
        onClose?.call('抖音弹幕请求过于频繁，请稍后刷新');
        return;
      }
      if (status == 401 || status == 403) {
        onClose?.call('抖音弹幕需要平台验证或授权');
        return;
      }
      final transient = status == null
          ? const {
              DioExceptionType.connectionError,
              DioExceptionType.connectionTimeout,
              DioExceptionType.receiveTimeout,
              DioExceptionType.sendTimeout,
            }.contains(error.type)
          : status >= 500;
      if (!transient || state.failures >= 3) {
        onClose?.call(_unavailable);
        return;
      }
      if (state.failures == 0) onClose?.call('抖音弹幕连接中断，正在重试');
      delay = Duration(seconds: 2 << state.failures++);
    } catch (_) {
      if (active()) {
        token.cancel();
        onClose?.call(_unavailable);
      }
      return;
    }
    if (!active()) return;
    // 每次只保留一个请求，独立的取消标记避免长时间观看时累积旧请求的回调。
    _timer = Timer(delay, () {
      if (!active()) return;
      final next = _token = CancelToken();
      unawaited(_poll(room, next, state));
    });
  }

  Future<pb.Response> _fetch(DouyinDanmakuArgs room, CancelToken token, _Batches state) async {
    final reply = await _client.get<ResponseBody>(
      'https://live.douyin.com/webcast/im/fetch/',
      cancelToken: token,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: false,
        receiveDataWhenStatusError: false,
        receiveTimeout: const Duration(seconds: 12),
        headers: {
          'User-Agent': DouyinRequestParams.kDefaultUserAgent,
          'Referer': 'https://live.douyin.com/',
          'Accept': 'application/protobuffer, application/protobuf, application/octet-stream',
          'Cookie': room.cookie,
        },
      ),
      queryParameters: {
        'aid': DouyinRequestParams.aidValue,
        'app_name': 'douyin_web',
        'live_id': '1',
        'device_platform': 'web',
        'language': 'zh-CN',
        'browser_language': 'zh-CN',
        'browser_platform': 'Win32',
        'browser_name': 'simple_live',
        'browser_version': '1.8.15',
        'room_id': room.roomId,
        'resp_content_type': 'protobuf',
        'did_rule': '3',
        'fetch_rule': '1',
        'endpoint': 'live_pc',
        'support_wrds': '1',
        'user_unique_id': room.userId,
        'im_path': '/webcast/im/fetch/',
        'cursor': state.cursor,
        'internal_ext': state.extension,
        'last_rtt': '0',
        'version_code': DouyinRequestParams.versionCodeValue,
      },
    );
    final body = reply.data!;
    final mime = reply.headers.value(Headers.contentTypeHeader)?.split(';').first.trim().toLowerCase();
    if (reply.statusCode != 200 ||
        !const {'application/protobuffer', 'application/protobuf', 'application/octet-stream'}.contains(mime)) {
      // 错误页不必等待响应流清理才通知房间。取消本次请求可一并停止接收超时计时器。
      unawaited(body.stream.listen(null).cancel());
      throw const FormatException();
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in body.stream) {
      if (bytes.length + chunk.length > 2 * 1024 * 1024) throw const FormatException();
      bytes.add(chunk);
    }
    return pb.Response.fromBuffer(bytes.takeBytes());
  }

  void _cancel() {
    _token?.cancel();
    _token = null;
    _timer?.cancel();
    _timer = null;
  }

  @override
  Future<void> stop() async {
    _cancel();
    onReady = null;
    onMessage = null;
    onClose = null;
  }
}

class _Batches {
  final _recent = <int>{};
  String cursor = '';
  String extension = '';
  int failures = 0;

  Duration accept(pb.Response batch, void Function(LiveMessage) emit, void Function() ready) {
    final interval = batch.fetchInterval.toInt();
    if (batch.cursor.isEmpty || batch.messagesList.length > 2048 || interval < 0 || interval > 60000) {
      throw const FormatException();
    }
    for (final field in [batch.cursor, batch.internalExt]) {
      if (utf8.encode(field).length > 4096 || field.contains(RegExp(r'[\x00-\x1f\x7f]'))) throw const FormatException();
    }
    if (cursor.isEmpty || failures != 0) ready();
    failures = 0;
    extension = batch.internalExt;
    if (cursor != batch.cursor) {
      cursor = batch.cursor;
      for (final entry in batch.messagesList) {
        final id = entry.msgId.toInt();
        if (id != 0 && _recent.contains(id)) continue;
        final message = _decode(entry);
        if (message == null) continue;
        if (id != 0) _recent.add(id);
        if (_recent.length > 1024) _recent.remove(_recent.first);
        emit(message);
      }
    }
    return Duration(milliseconds: interval < 1000 ? 1000 : interval);
  }

  LiveMessage? _decode(pb.Message entry) {
    try {
      if (entry.method == 'WebcastChatMessage') {
        final chat = pb.ChatMessage.fromBuffer(entry.payload);
        if (chat.content.trim().isEmpty) return null;
        return LiveMessage(
            type: LiveMessageType.chat,
            color: LiveMessageColor.white,
            message: chat.content,
            userName: chat.user.nickName);
      }
      if (entry.method == 'WebcastRoomUserSeqMessage') {
        final users = pb.RoomUserSeqMessage.fromBuffer(entry.payload);
        if (!users.hasTotal() && !users.hasTotalUser()) return null;
        return LiveMessage(
            type: LiveMessageType.online,
            color: LiveMessageColor.white,
            data: (users.hasTotal() ? users.total : users.totalUser).toInt(),
            message: '',
            userName: '');
      }
    } catch (_) {
      // 单条消息损坏时继续处理同批次的其他弹幕。
    }
    return null;
  }
}
