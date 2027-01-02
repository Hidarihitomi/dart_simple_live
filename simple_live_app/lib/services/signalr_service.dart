import 'dart:async';
import 'dart:io';

import 'package:signalr_netcore/signalr_client.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/app/utils.dart';

enum SignalRConnectionState {
  connecting,
  connected,
  disconnected,
}

class SignalRService {
  SignalRService({HubConnection Function()? connectionFactory})
      : _connectionFactory = connectionFactory ?? (() => HubConnectionBuilder().withUrl(kUrl).build());

  final HubConnection Function() _connectionFactory;
  bool _disposed = false;
  Future<void>? _connectFuture;
  Future<void>? _disposeFuture;

  static const String kUrl = "https://sync1.nsapps.cn/sync";

  SignalRConnectionState state = SignalRConnectionState.connecting;

  final _stateStreamController = StreamController<SignalRConnectionState>.broadcast();
  Stream<SignalRConnectionState> get stateStream => _stateStreamController.stream;

  final _onFavoriteStreamController = StreamController<(bool, String)>.broadcast();
  Stream<(bool, String)> get onFavoriteStream => _onFavoriteStreamController.stream;

  final _onHistoryStreamController = StreamController<(bool, String)>.broadcast();
  Stream<(bool, String)> get onHistoryStream => _onHistoryStreamController.stream;

  final _onShieldWordStreamController = StreamController<(bool, String)>.broadcast();
  Stream<(bool, String)> get onShieldWordStream => _onShieldWordStreamController.stream;

  final _onBiliAccountStreamController = StreamController<(bool, String)>.broadcast();
  Stream<(bool, String)> get onBiliAccountStream => _onBiliAccountStreamController.stream;

  final _onRoomDestroyedStreamController = StreamController<String>.broadcast();
  Stream<String> get onRoomDestroyedStream => _onRoomDestroyedStreamController.stream;

  final _onRoomUserUpdatedStreamController = StreamController<List<RoomUser>>.broadcast();
  Stream<List<RoomUser>> get onRoomUserUpdatedStream => _onRoomUserUpdatedStreamController.stream;

  HubConnection? hubConnection;
  bool _isCurrent(HubConnection connection) => !_disposed && identical(hubConnection, connection);

  Future<void> connect() {
    if (_disposed) return Future.value();
    return _connectFuture ??= _connect();
  }

  Future<void> _connect() async {
    final connection = _connectionFactory();
    hubConnection = connection;
    connection.onclose(({Exception? error}) {
      if (!_isCurrent(connection)) return;
      _connectFuture = null;
      state = SignalRConnectionState.disconnected;
      _stateStreamController.add(state);
    });
    connection.onreconnected(({String? connectionId}) {
      if (!_isCurrent(connection)) return;
      Log.d("reconnected: $connectionId");
      state = SignalRConnectionState.connected;
      _stateStreamController.add(state);
    });
    _listen(connection);
    try {
      await connection.start();
    } catch (_) {
      if (!_isCurrent(connection)) {
        await _safeStop(connection);
        return;
      }
      _connectFuture = null;
      state = SignalRConnectionState.disconnected;
      _stateStreamController.add(state);
      rethrow;
    }
    if (!_isCurrent(connection)) {
      // stop() can finish before an in-flight start(); stop again afterwards.
      await _safeStop(connection);
      return;
    }
    state = SignalRConnectionState.connected;
    _stateStreamController.add(state);
  }

  void _listen(HubConnection connection) {
    void listenPair(String name, void Function(bool, String) emit) {
      connection.on(name, (args) {
        if (!_isCurrent(connection)) return;
        if (args == null || args.length < 2 || args[0] is! bool || args[1] is! String) return;
        emit(args[0] as bool, args[1] as String);
      });
    }

    listenPair('onFavoriteReceived', (ok, value) => _onFavoriteStreamController.add((ok, value)));
    listenPair('onHistoryReceived', (ok, value) => _onHistoryStreamController.add((ok, value)));
    listenPair('onShieldWordReceived', (ok, value) => _onShieldWordStreamController.add((ok, value)));
    listenPair('onBiliAccountReceived', (ok, value) => _onBiliAccountStreamController.add((ok, value)));
    connection.on("onRoomDestroyed", (args) {
      if (!_isCurrent(connection) || args == null || args.isEmpty) return;
      _onRoomDestroyedStreamController.add(args.first.toString());
    });
    connection.on("onUserUpdated", (args) {
      if (!_isCurrent(connection) || args == null || args.isEmpty || args.first is! List) return;
      final list = (args.first as List).map((e) => RoomUser.fromObject(e)).toList();
      _onRoomUserUpdatedStreamController.add(list);
    });
  }

  Future<void> _safeStop(HubConnection? connection) async {
    try {
      await connection?.stop();
    } catch (e) {
      Log.logPrint(e);
    }
  }

  Future<void> disconnect() async {
    final connection = hubConnection;
    hubConnection = null;
    _connectFuture = null;
    state = SignalRConnectionState.disconnected;
    if (!_disposed) _stateStreamController.add(state);
    await _safeStop(connection);
  }

  Future<Resp<String>> createRoom() async {
    if (_disposed || state != SignalRConnectionState.connected || hubConnection == null) {
      throw Exception("not connected");
    }
    String app = "Slive";
    String platform = Platform.operatingSystem;
    String version = Utils.packageInfo.version;
    var resp = await hubConnection?.invoke("CreateRoom", args: [app, platform, version]);
    return Resp<String>.fromObject(resp);
  }

  Future<Resp> joinRoom(String roomId) async {
    if (_disposed || state != SignalRConnectionState.connected || hubConnection == null) {
      throw Exception("not connected");
    }
    String app = "Simple Live";
    String platform = Platform.operatingSystem;
    String version = Utils.packageInfo.version;
    var resp = await hubConnection?.invoke("JoinRoom", args: [roomId, app, platform, version]);
    return Resp.fromObject(resp);
  }

  Future<Resp> sendContent({
    required String roomName,
    required String action,
    required bool overlay,
    required String content,
  }) async {
    if (_disposed || state != SignalRConnectionState.connected || hubConnection == null) {
      throw Exception("not connected");
    }
    var resp = await hubConnection?.invoke(action, args: [roomName, overlay, content]);
    return Resp.fromObject(resp);
  }

  Future<void> dispose() {
    if (_disposeFuture != null) return _disposeFuture!;
    // Invalidate callbacks synchronously, before stop() can invoke onclose.
    _disposed = true;
    final connection = hubConnection;
    hubConnection = null;
    state = SignalRConnectionState.disconnected;
    final connecting = _connectFuture;
    _disposeFuture = _release(connection, connecting);
    return _disposeFuture!;
  }

  Future<void> _release(HubConnection? connection, Future<void>? connecting) async {
    // Do not await broadcast close: a paused subscriber must not block cleanup.
    unawaited(_stateStreamController.close());
    unawaited(_onFavoriteStreamController.close());
    unawaited(_onHistoryStreamController.close());
    unawaited(_onShieldWordStreamController.close());
    unawaited(_onBiliAccountStreamController.close());
    unawaited(_onRoomDestroyedStreamController.close());
    unawaited(_onRoomUserUpdatedStreamController.close());
    await _safeStop(connection);
    try {
      await connecting;
    } catch (e) {
      Log.logPrint(e);
    }
  }
}

class Resp<T> {
  final bool isSuccess;
  final String message;
  final T? data;
  Resp(this.isSuccess, this.message, this.data);

  factory Resp.fromJson(Map<String, dynamic> json) {
    return Resp(
      json['isSuccess'],
      json['message'] ?? "",
      json['data'],
    );
  }

  factory Resp.fromObject(Object? obj) {
    if (obj is Map<String, dynamic>) {
      return Resp.fromJson(obj);
    }
    return Resp(false, "unknown", null);
  }
}

class RoomUser {
  final String connectionId;
  final String shortId;
  final String platform;
  final String version;
  final String app;
  final bool? isCreator;

  RoomUser({
    required this.connectionId,
    required this.shortId,
    required this.platform,
    required this.version,
    required this.app,
    this.isCreator = false,
  });

  factory RoomUser.fromJson(Map<String, dynamic> json) {
    return RoomUser(
      connectionId: json['connectionId'],
      shortId: json['shortId'],
      platform: json['platform'],
      version: json['version'],
      app: json['app'],
      isCreator: json['isCreator'],
    );
  }

  factory RoomUser.fromObject(Object? obj) {
    if (obj is Map<String, dynamic>) {
      return RoomUser.fromJson(obj);
    }
    return RoomUser(
      connectionId: "",
      shortId: "",
      platform: "",
      version: "",
      app: "",
    );
  }
}
