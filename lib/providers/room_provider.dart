import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'settings_provider.dart';
import 'timer_provider.dart';

part 'room_provider.g.dart';

// Data models

class RoomMember {
  const RoomMember({
    required this.memberId,
    required this.nickname,
    required this.avatar,
    required this.status,
    required this.elapsed,
  });

  final String memberId;
  final String nickname;
  final String avatar;
  final String status; // idle | focusing | done | failed
  final int elapsed;

  factory RoomMember.fromJson(Map<String, dynamic> json) => RoomMember(
    memberId: json['member_id'] as String,
    nickname: json['nickname'] as String,
    avatar: json['avatar'] as String? ?? '',
    status: json['status'] as String,
    elapsed: json['elapsed'] as int,
  );

  RoomMember copyWith({String? status, int? elapsed}) => RoomMember(
    memberId: memberId,
    nickname: nickname,
    avatar: avatar,
    status: status ?? this.status,
    elapsed: elapsed ?? this.elapsed,
  );
}

enum RoomConnectionStatus { disconnected, connecting, connected, error }

/// Known business errors returned by the server.
enum RoomErrorCode { roomNotFound, wrongPassword, serverError }

class RoomState {
  const RoomState({
    this.connectionStatus = RoomConnectionStatus.disconnected,
    this.roomCode,
    this.members = const [],
    this.errorCode,
    this.exception,
  });

  final RoomConnectionStatus connectionStatus;
  final String? roomCode;
  final List<RoomMember> members;

  /// Set when the server returns a known business error (4xx).
  final RoomErrorCode? errorCode;

  /// Set when an unexpected exception occurs (network failure, etc.).
  final Object? exception;

  RoomState copyWith({
    RoomConnectionStatus? connectionStatus,
    String? roomCode,
    List<RoomMember>? members,
    RoomErrorCode? errorCode,
    Object? exception,
    bool clearError = false,
    bool clearCode = false,
  }) {
    return RoomState(
      connectionStatus: connectionStatus ?? this.connectionStatus,
      roomCode: clearCode ? null : (roomCode ?? this.roomCode),
      members: members ?? this.members,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      exception: clearError ? null : (exception ?? this.exception),
    );
  }
}

// Provider

@Riverpod(keepAlive: true)
class RoomNotifier extends _$RoomNotifier {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  final _memberId = const Uuid().v4();
  String get memberId => _memberId;
  String? _lastSentStatus;
  int? _lastSentElapsed;

  @override
  RoomState build() {
    ref.listen(timerNotifierProvider, _onTimerStateChanged);
    return const RoomState();
  }

  // Public API

  Future<void> createAndJoin() async {
    final settings = ref.read(settingsNotifierProvider).valueOrNull;
    if (settings == null) return;

    state = state.copyWith(
      connectionStatus: RoomConnectionStatus.connecting,
      clearError: true,
    );

    try {
      final code = await _createRoom(
        settings.serverEndpoint,
        settings.serverPassword ?? '',
        settings.serverTls,
      );
      await _connectWs(
        settings.serverEndpoint,
        code,
        settings.serverPassword ?? '',
        settings.serverTls,
      );
    } on _HttpStatusException catch (e) {
      state = state.copyWith(
        connectionStatus: RoomConnectionStatus.error,
        errorCode: e.statusCode == 401
            ? RoomErrorCode.wrongPassword
            : RoomErrorCode.serverError,
      );
    } catch (e) {
      state = state.copyWith(
        connectionStatus: RoomConnectionStatus.error,
        exception: e,
      );
    }
  }

  Future<void> join(String code) async {
    final settings = ref.read(settingsNotifierProvider).valueOrNull;
    if (settings == null) return;

    state = state.copyWith(
      connectionStatus: RoomConnectionStatus.connecting,
      clearError: true,
    );

    final trimmedCode = code.trim();

    try {
      final checkError = await _checkRoomExists(
        settings.serverEndpoint,
        trimmedCode,
        settings.serverPassword ?? '',
        settings.serverTls,
      );
      if (checkError != null) {
        state = state.copyWith(
          connectionStatus: RoomConnectionStatus.error,
          errorCode: checkError,
        );
        return;
      }

      await _connectWs(
        settings.serverEndpoint,
        trimmedCode,
        settings.serverPassword ?? '',
        settings.serverTls,
      );
    } catch (e) {
      state = state.copyWith(
        connectionStatus: RoomConnectionStatus.error,
        exception: e,
      );
    }
  }

  Future<void> leave() async {
    _send({'type': 'leave'});
    await _closeWs();
  }

  // Private

  Future<String> _createRoom(String endpoint, String password, bool tls) async {
    final uri = tls
        ? Uri.https(
            endpoint,
            '/rooms',
            password.isNotEmpty ? {'password': password} : null,
          )
        : Uri.http(
            endpoint,
            '/rooms',
            password.isNotEmpty ? {'password': password} : null,
          );

    final client = HttpClient();
    try {
      final request = await client.postUrl(uri);
      request.contentLength = 0;
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 201) {
        throw _HttpStatusException(response.statusCode);
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      final code = json['code'] as String?;
      if (code == null) throw Exception('服务器未返回房间码');
      return code;
    } finally {
      client.close();
    }
  }

  /// Returns a [RoomErrorCode] for known business errors, null on success.
  /// Throws on unexpected errors (network failure, etc.).
  Future<RoomErrorCode?> _checkRoomExists(
    String endpoint,
    String code,
    String password,
    bool tls,
  ) async {
    final uri = tls
        ? Uri.https(
            endpoint,
            '/rooms/$code',
            password.isNotEmpty ? {'password': password} : null,
          )
        : Uri.http(
            endpoint,
            '/rooms/$code',
            password.isNotEmpty ? {'password': password} : null,
          );

    final client = HttpClient();
    try {
      final request = await client.getUrl(uri);
      final response = await request.close();
      await response.drain<void>();
      return switch (response.statusCode) {
        200 => null,
        401 => RoomErrorCode.wrongPassword,
        404 => RoomErrorCode.roomNotFound,
        _ => RoomErrorCode.serverError,
      };
    } finally {
      client.close();
    }
  }

  Future<void> _connectWs(
    String endpoint,
    String code,
    String password,
    bool tls,
  ) async {
    await _closeWs();

    final params = password.isNotEmpty ? {'password': password} : null;
    final uri = tls
        ? Uri.https(endpoint, '/ws/rooms/$code', params).replace(scheme: 'wss')
        : Uri.http(endpoint, '/ws/rooms/$code', params).replace(scheme: 'ws');

    _channel = IOWebSocketChannel.connect(uri);
    await _channel!.ready;

    _sub = _channel!.stream.listen(
      _onMessage,
      onError: (e) {
        state = state.copyWith(
          connectionStatus: RoomConnectionStatus.error,
          exception: e,
          members: const [],
          clearCode: true,
        );
      },
      onDone: () {
        if (state.connectionStatus != RoomConnectionStatus.disconnected) {
          state = state.copyWith(
            connectionStatus: RoomConnectionStatus.disconnected,
            members: const [],
            clearCode: true,
          );
        }
      },
    );

    final settings = ref.read(settingsNotifierProvider).valueOrNull;
    final timerState = ref.read(timerNotifierProvider);
    _lastSentStatus = _toServerStatus(timerState.status);
    _lastSentElapsed = timerState.elapsedSeconds;

    _send({
      'type': 'join',
      'member_id': _memberId,
      'nickname': settings?.nickname ?? '',
      'avatar': settings?.avatarBase64 ?? '',
      'status': _lastSentStatus,
      'elapsed': _lastSentElapsed,
    });

    state = state.copyWith(
      connectionStatus: RoomConnectionStatus.connected,
      roomCode: code,
    );
  }

  Future<void> _closeWs() async {
    _lastSentStatus = null;
    _lastSentElapsed = null;
    await _sub?.cancel();
    _sub = null;
    await _channel?.sink.close();
    _channel = null;
    state = state.copyWith(
      connectionStatus: RoomConnectionStatus.disconnected,
      members: const [],
      clearCode: true,
      clearError: true,
    );
  }

  void _onMessage(dynamic raw) {
    final data = jsonDecode(raw as String) as Map<String, dynamic>;
    switch (data['type'] as String?) {
      case 'room_state':
        final list = (data['members'] as List<dynamic>)
            .map((m) => RoomMember.fromJson(m as Map<String, dynamic>))
            .toList();
        state = state.copyWith(members: list);
      case 'member_joined':
        final member = RoomMember.fromJson(
          data['member'] as Map<String, dynamic>,
        );
        state = state.copyWith(members: [...state.members, member]);
      case 'member_left':
        final id = data['member_id'] as String;
        state = state.copyWith(
          members: state.members.where((m) => m.memberId != id).toList(),
        );
    }
  }

  void _send(Map<String, dynamic> message) {
    _channel?.sink.add(jsonEncode(message));
  }

  void _onTimerStateChanged(TimerState? prev, TimerState next) {
    if (state.connectionStatus != RoomConnectionStatus.connected) return;

    final serverStatus = _toServerStatus(next.status);
    final elapsed = next.elapsedSeconds;
    if (serverStatus == _lastSentStatus && elapsed == _lastSentElapsed) return;

    _lastSentStatus = serverStatus;
    _lastSentElapsed = elapsed;
    _send({
      'type': 'status_update',
      'status': serverStatus,
      'elapsed': elapsed,
    });
  }

  String _toServerStatus(TimerStatus status) => switch (status) {
    TimerStatus.idle => 'idle',
    TimerStatus.running => 'focusing',
    TimerStatus.backgroundWarning => 'focusing',
    TimerStatus.done => 'done',
    TimerStatus.failed => 'failed',
  };
}

class _HttpStatusException implements Exception {
  const _HttpStatusException(this.statusCode);
  final int statusCode;
}
