import 'dart:convert';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

void main() {
  test('醒目留言直接输出和嵌入弹幕时，起止时间都可以序列化和还原', () {
    final start = DateTime(2026, 12, 28, 12, 11, 10, 123);
    final end = start.add(const Duration(minutes: 3));
    final sc = LiveSuperChatMessage(
      backgroundBottomColor: '#FFFFFF',
      backgroundColor: '#EEEEEE',
      endTime: end,
      face: '',
      message: '测试',
      price: 30,
      startTime: start,
      userName: '听众',
    );
    final message = LiveMessage(
        type: LiveMessageType.superChat,
        userName: sc.userName,
        message: sc.message,
        data: sc,
        color: LiveMessageColor.white);
    final data = jsonDecode(sc.toString());
    expect(DateTime.parse(data['startTime']).isAtSameMomentAs(start), isTrue);
    expect(DateTime.parse(data['endTime']).isAtSameMomentAs(end), isTrue);
    expect(jsonDecode(jsonDecode(message.toString())['data']), data);
  });
}
