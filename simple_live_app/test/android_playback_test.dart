import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:simple_live_app/modules/live_room/player/android_playback.dart';

class _Player extends Fake implements Player {
  @override
  PlayerState state = const PlayerState(
    playing: true,
    tracks: Tracks(video: [VideoTrack('2', null, null)], audio: [AudioTrack('1', null, null)]),
    track: Track(video: VideoTrack('2', null, null)),
  );
  final writes = <String>[];
  Completer<void>? pending;
  @override
  Future<void> setVideoTrack(VideoTrack track) async {
    writes.add(track.id);
    await pending?.future;
    state = state.copyWith(track: state.track.copyWith(video: track));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('slive/playback');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Player player;
  late AndroidPlayback playback;
  final calls = <bool>[];
  var accepted = true;
  var paused = 0;
  void sync({bool bg = false, bool allow = true}) => playback.update(background: bg, allow: allow);
  setUp(() {
    player = _Player();
    accepted = true;
    paused = 0;
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expectSync(call.method, 'setActive');
      calls.add(call.arguments as bool);
      return accepted;
    });
    playback = AndroidPlayback(player, () async {
      paused++;
      sync(allow: false);
    })
      ..attach();
  });
  tearDown(() {
    playback.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('普通后台长时间保持原视频轨，返回不切轨，媒体服务不重复启停', (tester) async {
    sync();
    sync(bg: true);
    await tester.pump();
    sync(bg: true);
    await tester.pump(const Duration(minutes: 15));
    expect(player.writes, isEmpty);
    expect(player.state.track.video.id, '2');
    expect(calls, [true]);
    sync();
    await tester.pump();
    expect(player.writes, isEmpty);
    expect(player.state.track.video.id, '2');
    playback.dispose();
    expect(calls, [true, false]);
  });

  testWidgets('快速往返前后台不排队关轨，后台新选择的视频轨不被旧值覆盖', (tester) async {
    player.pending = Completer<void>();
    sync(bg: true);
    sync();
    expect(player.writes, isEmpty);
    // A track chosen by the player/source must not be restored to an old ID.
    player.state = player.state.copyWith(track: player.state.track.copyWith(video: const VideoTrack('7', null, null)));
    for (var i = 0; i < 5; i++) {
      sync(bg: true);
      sync();
    }
    player.pending!.complete();
    await tester.pump();
    expect(player.writes, isEmpty);
    expect(player.state.track.video.id, '7');
  });

  testWidgets('自动暂停、无真实音轨和主动暂停均不启动媒体服务或切轨', (tester) async {
    sync(bg: true, allow: false);
    final initial = player.state;
    player.state = initial.copyWith(tracks: Tracks(video: initial.tracks.video));
    sync();
    sync(bg: true);
    player.state = initial.copyWith(playing: false);
    sync(bg: true);
    await tester.pump();
    expect(player.writes, isEmpty);
    expect(calls, isEmpty);
  });

  testWidgets('后台晚到音轨不切换视频且不在后台拉起新服务', (tester) async {
    final initial = player.state;
    player.state = initial.copyWith(tracks: const Tracks());
    sync(bg: true);
    expect(player.writes, isEmpty);
    player.state = initial;
    sync(bg: true);
    await tester.pump();
    expect(player.writes, isEmpty);
    expect(player.state.track.video.id, '2');
    expect(calls, isEmpty);
  });

  testWidgets('快速重连保留服务，持续停播后停止', (tester) async {
    sync();
    player.state = player.state.copyWith(playing: false);
    sync(bg: true);
    await tester.pump(const Duration(seconds: 2));
    player.state = player.state.copyWith(playing: true);
    sync(bg: true);
    await tester.pump(const Duration(seconds: 5));
    expect(calls, [true]);
    player.state = player.state.copyWith(playing: false);
    sync(bg: true);
    await tester.pump(const Duration(seconds: 4));
    expect(calls, [true, false]);
  });

  testWidgets('服务被拒后回到前台允许重试，全程不操作视频轨', (tester) async {
    accepted = false;
    sync();
    await tester.pump();
    sync(bg: true);
    await tester.pump();
    accepted = true;
    sync();
    await tester.pump();
    expect(calls, [true, true]);
    expect(player.writes, isEmpty);
    expect(player.state.track.video.id, '2');
  });

  testWidgets('通知暂停只交给当前播放器，关闭旧实例不影响新服务', (tester) async {
    sync();
    final old = playback;
    playback = AndroidPlayback(player, () async {
      paused += 2;
      sync(allow: false);
    })
      ..attach();
    sync();
    old.dispose();
    expect(calls, [true, false, true]);
    await messenger.handlePlatformMessage(
        'slive/playback', const StandardMethodCodec().encodeMethodCall(const MethodCall('pause')), (_) {});
    await tester.pump();
    expect(paused, 2);
    expect(calls.last, isFalse);
    expect(player.writes, isEmpty);
  });

  for (final track in ['2', '7', 'auto', 'no']) {
    for (final audio in [true, false]) {
      testWidgets('回退仅音频：原视频选择 $track / 有真实音轨 $audio 前后台往返保持不变', (tester) async {
        final initial = player.state;
        player.state = initial.copyWith(
          track: initial.track.copyWith(video: VideoTrack(track, null, null)),
          tracks: Tracks(video: initial.tracks.video, audio: audio ? initial.tracks.audio : []),
        );
        sync();
        await tester.pump();
        sync(bg: true);
        await tester.pump(const Duration(minutes: 2));
        // Check before returning: a disable + restore pair would still be wrong.
        expect(player.writes, isEmpty);
        expect(player.state.track.video.id, track);
        sync();
        await tester.pump();
        expect(player.writes, isEmpty);
        expect(player.state.track.video.id, track);
        expect(calls, audio ? [true] : isEmpty);
      });
    }
  }
}
