import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'douyin_playback.dart';

/// 只读同一房间页内的静态 JSON。网页可能把较长的 stream_data 替换成文本记录的编号。
class DouyinRoomPage {
  static final _frame = RegExp(r'self\.__pace_f\.push\(\[1,\s*');
  static final _end = RegExp(r'\s*\]\s*\)');
  static final _header = RegExp(r'([a-fA-F0-9]{1,8}):T([a-fA-F0-9]{1,8}),');

  static Map parse(String html) {
    if (html.length > 8 * 1024 * 1024) throw const FormatException();
    final frames = StringBuffer();
    for (final match in _frame.allMatches(html)) {
      final start = match.end;
      if (!html.startsWith('"', start)) throw const FormatException();
      var i = start + 1;
      while (i < html.length && html.codeUnitAt(i) != 0x22) {
        i += html.codeUnitAt(i) == 0x5c ? 2 : 1;
      }
      if (i >= html.length || _end.matchAsPrefix(html, i + 1) == null) throw const FormatException();
      frames.write(jsonDecode(html.substring(start, i + 1)) as String);
    }
    if (frames.isEmpty) {
      // 旧版页面内嵌转义过的 state，不含分块标记。
      final match = RegExp(r'(\{\\"state\\":\{\\"appStore.*?)\]\\n').firstMatch(html);
      if (match == null) throw const FormatException();
      final value = jsonDecode(jsonDecode('"${match[1]}"') as String);
      return _state(value) ?? (throw const FormatException());
    }
    return _records(utf8.encode(frames.toString()));
  }

  static Map _records(Uint8List bytes) {
    Map? state;
    final texts = <String, String>{};
    var offset = 0;
    // 普通记录以换行分隔。T 记录以十六进制标注 UTF-8 字节数，正文可以含换行。
    while (offset < bytes.length) {
      final prefix = String.fromCharCodes(bytes, offset, min(offset + 19, bytes.length));
      final header = _header.matchAsPrefix(prefix);
      if (header != null) {
        final key = r'$' + header[1]!;
        final size = int.parse(header[2]!, radix: 16);
        offset += header.end;
        if (size > 512 * 1024 || size > bytes.length - offset || texts.containsKey(key)) {
          throw const FormatException();
        }
        texts[key] = utf8.decode(Uint8List.sublistView(bytes, offset, offset + size));
        offset += size;
        continue;
      }
      final end = bytes.indexOf(10, offset);
      final line = utf8.decode(Uint8List.sublistView(bytes, offset, end < 0 ? bytes.length : end));
      offset = end < 0 ? bytes.length : end + 1;
      if (state != null || !line.contains('"state"') || !line.contains('"roomStore"')) continue;
      final payload = line.substring(line.indexOf(':') + 1).trimLeft();
      if (!payload.startsWith('[') && !payload.startsWith('{')) continue;
      final record = jsonDecode(payload);
      if (record is List) {
        for (final item in record) {
          state ??= _state(item);
        }
      } else {
        state = _state(record);
      }
    }
    if (state == null) throw const FormatException();
    final info = state['roomStore']['roomInfo'] as Map;
    final room = info['room'] as Map;
    if (room['status'].toString() == '2') {
      final stream = DouyinPlayback.stream(room, info);
      final sdk = stream['live_core_sdk_data'];
      final pull = sdk is Map ? sdk['pull_data'] : null;
      final ref = pull is Map ? pull['stream_data'] : null;
      if (ref is String && ref.startsWith(r'$')) {
        pull['stream_data'] = texts[ref] ?? (throw const FormatException());
      }
    }
    return state;
  }

  static Map? _state(Object? value) {
    final state = value is Map ? value['state'] : null;
    final store = state is Map ? state['roomStore'] : null;
    final info = store is Map ? store['roomInfo'] : null;
    final room = info is Map ? info['room'] : null;
    for (final scope in [state, store, info, room]) {
      DouyinPlayback.check(scope);
    }
    return room is Map && room['status'] != null ? state as Map : null;
  }
}
