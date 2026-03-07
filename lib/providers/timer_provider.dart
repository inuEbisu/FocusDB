import 'dart:async';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../database/app_database.dart';
import '../repositories/session_repository.dart';

part 'timer_provider.g.dart';

enum TimerMode { countdown, countup }

enum TimerStatus { idle, running, backgroundWarning, done, failed }

class TimerState {
  const TimerState({
    this.mode = TimerMode.countdown,
    this.status = TimerStatus.idle,
    this.totalSeconds = 25 * 60,
    this.elapsedSeconds = 0,
    this.warningSecondsLeft = 5,
    this.sessionStartTime,
  });

  final TimerMode mode;
  final TimerStatus status;

  /// For countdown: the initial duration set by user (seconds).
  final int totalSeconds;

  /// Seconds elapsed since the session started (excluding background time).
  final int elapsedSeconds;

  /// Counts down from 5 when app goes to background.
  final int warningSecondsLeft;

  final DateTime? sessionStartTime;

  /// Seconds remaining (countdown only).
  int get remainingSeconds =>
      (totalSeconds - elapsedSeconds).clamp(0, totalSeconds);

  TimerState copyWith({
    TimerMode? mode,
    TimerStatus? status,
    int? totalSeconds,
    int? elapsedSeconds,
    int? warningSecondsLeft,
    DateTime? sessionStartTime,
    bool clearSessionStartTime = false,
  }) {
    return TimerState(
      mode: mode ?? this.mode,
      status: status ?? this.status,
      totalSeconds: totalSeconds ?? this.totalSeconds,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      warningSecondsLeft: warningSecondsLeft ?? this.warningSecondsLeft,
      sessionStartTime: clearSessionStartTime
          ? null
          : (sessionStartTime ?? this.sessionStartTime),
    );
  }
}

@riverpod
class TimerNotifier extends _$TimerNotifier {
  Timer? _ticker;
  Timer? _warningTicker;

  /// Elapsed seconds frozen at the moment the app went to background.
  int _pausedElapsed = 0;

  /// Wall-clock time when the app went to background.
  DateTime? _backgroundTime;

  /// Total seconds the session has been paused (background) so far.
  int _totalPausedSeconds = 0;

  @override
  TimerState build() => const TimerState();

  // Public API

  void setMode(TimerMode mode) {
    assert(state.status == TimerStatus.idle);
    state = state.copyWith(mode: mode);
  }

  void setDuration(int seconds) {
    assert(state.status == TimerStatus.idle);
    assert(state.mode == TimerMode.countdown);
    state = state.copyWith(totalSeconds: seconds);
  }

  void start() {
    assert(state.status == TimerStatus.idle);
    _totalPausedSeconds = 0;
    _backgroundTime = null;
    state = state.copyWith(
      status: TimerStatus.running,
      elapsedSeconds: 0,
      warningSecondsLeft: 5,
      sessionStartTime: DateTime.now(),
    );
    _startTicker();
  }

  void reset() {
    _cancelAll();
    _totalPausedSeconds = 0;
    _backgroundTime = null;
    state = state.copyWith(
      status: TimerStatus.idle,
      elapsedSeconds: 0,
      warningSecondsLeft: 5,
      clearSessionStartTime: true,
    );
  }

  void abandon() {
    assert(state.status == TimerStatus.running);
    _cancelAll();
    final elapsed = state.elapsedSeconds;
    final isSuccess = state.mode == TimerMode.countup && elapsed >= 5 * 60;
    _saveSession(
      startTime: state.sessionStartTime ?? DateTime.now(),
      durationSeconds: elapsed,
      mode: state.mode,
      status: isSuccess ? FocusStatus.success : FocusStatus.failed,
    );
    if (isSuccess) {
      state = state.copyWith(status: TimerStatus.done, elapsedSeconds: elapsed);
    } else {
      state = state.copyWith(
        status: TimerStatus.failed,
        elapsedSeconds: elapsed,
        warningSecondsLeft: 0,
      );
    }
  }

  /// Called when app goes to background.
  void onBackground() {
    if (state.status != TimerStatus.running) return;
    _cancelTicker();
    _pausedElapsed = state.elapsedSeconds;
    _backgroundTime = DateTime.now();
    state = state.copyWith(
      status: TimerStatus.backgroundWarning,
      warningSecondsLeft: 5,
    );
    _startWarningTicker();
  }

  /// Called when app returns to foreground.
  void onForeground() {
    if (state.status != TimerStatus.backgroundWarning) return;
    _cancelWarningTicker();

    final bgTime = _backgroundTime;
    if (bgTime != null) {
      final secondsInBackground = DateTime.now().difference(bgTime).inSeconds;
      if (secondsInBackground > 5) {
        _fail(elapsedSeconds: _pausedElapsed);
        _backgroundTime = null;
        return;
      }
      _totalPausedSeconds += secondsInBackground;
    }
    _backgroundTime = null;
    state = state.copyWith(status: TimerStatus.running);
    _startTicker();
  }

  // Private helpers

  void _startTicker() {
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final start = state.sessionStartTime;
      if (start == null) return;

      final elapsed =
          DateTime.now().difference(start).inSeconds - _totalPausedSeconds;
      final next = elapsed.clamp(0, state.totalSeconds + 1);

      if (state.mode == TimerMode.countdown && next >= state.totalSeconds) {
        _cancelAll();
        _saveSession(
          startTime: state.sessionStartTime!,
          durationSeconds: state.totalSeconds,
          mode: state.mode,
          status: FocusStatus.success,
        );
        state = state.copyWith(
          elapsedSeconds: state.totalSeconds,
          status: TimerStatus.done,
        );
      } else {
        state = state.copyWith(elapsedSeconds: next);
      }
    });
  }

  void _startWarningTicker() {
    _warningTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      final left = state.warningSecondsLeft - 1;
      if (left <= 0) {
        _cancelAll();
        _fail(elapsedSeconds: _pausedElapsed);
      } else {
        state = state.copyWith(warningSecondsLeft: left);
      }
    });
  }

  void _fail({required int elapsedSeconds}) {
    _saveSession(
      startTime: state.sessionStartTime ?? DateTime.now(),
      durationSeconds: elapsedSeconds,
      mode: state.mode,
      status: FocusStatus.failed,
    );
    state = state.copyWith(
      status: TimerStatus.failed,
      warningSecondsLeft: 0,
      elapsedSeconds: elapsedSeconds,
    );
  }

  void _saveSession({
    required DateTime startTime,
    required int durationSeconds,
    required TimerMode mode,
    required FocusStatus status,
  }) {
    final repo = ref.read(sessionRepositoryProvider);
    final dbMode = mode == TimerMode.countdown
        ? FocusMode.countdown
        : FocusMode.countup;
    if (status == FocusStatus.success) {
      repo.saveSuccess(
        startTime: startTime,
        durationSeconds: durationSeconds,
        mode: dbMode,
      );
    } else {
      repo.saveFailure(
        startTime: startTime,
        durationSeconds: durationSeconds,
        mode: dbMode,
      );
    }
  }

  void _cancelTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  void _cancelWarningTicker() {
    _warningTicker?.cancel();
    _warningTicker = null;
  }

  void _cancelAll() {
    _cancelTicker();
    _cancelWarningTicker();
  }
}
