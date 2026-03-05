import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';
import '../database/app_database.dart';
import '../providers/database_provider.dart';

part 'session_repository.g.dart';

@Riverpod(keepAlive: true)
SessionRepository sessionRepository(Ref ref) {
  return SessionRepository(ref.watch(appDatabaseProvider));
}

class SessionRepository {
  SessionRepository(this._db);

  final AppDatabase _db;

  Future<void> saveSuccess({
    required DateTime startTime,
    required int durationSeconds,
    required FocusMode mode,
  }) {
    return _db.insertSession(
      FocusSessionsCompanion.insert(
        id: const Uuid().v4(),
        startTime: startTime,
        endTime: Value(DateTime.now()),
        durationSeconds: durationSeconds,
        mode: mode,
        status: FocusStatus.success,
      ),
    );
  }

  Future<void> saveFailure({
    required DateTime startTime,
    required int durationSeconds,
    required FocusMode mode,
  }) {
    return _db.insertSession(
      FocusSessionsCompanion.insert(
        id: const Uuid().v4(),
        startTime: startTime,
        endTime: Value(DateTime.now()),
        durationSeconds: durationSeconds,
        mode: mode,
        status: FocusStatus.failed,
      ),
    );
  }

  Stream<Map<DateTime, DailyStats>> watchDailyStats() =>
      _db.watchDailyStats();
}