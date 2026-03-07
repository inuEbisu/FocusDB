import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// Status of a focus session.
enum FocusStatus { success, failed }

/// Mode of a focus session.
enum FocusMode { countdown, countup }

class FocusSessions extends Table {
  TextColumn get id => text()();
  DateTimeColumn get startTime => dateTime()();
  DateTimeColumn get endTime => dateTime().nullable()();
  IntColumn get durationSeconds => integer()();
  TextColumn get mode => textEnum<FocusMode>()();
  TextColumn get status => textEnum<FocusStatus>()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [FocusSessions])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 1;

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'focusdb');
  }

  // Queries

  Future<List<FocusSession>> getAllSessions() => (select(
    focusSessions,
  )..orderBy([(t) => OrderingTerm.desc(t.startTime)])).get();

  Stream<List<FocusSession>> watchAllSessions() => (select(
    focusSessions,
  )..orderBy([(t) => OrderingTerm.desc(t.startTime)])).watch();

  Future<void> insertSession(FocusSessionsCompanion session) =>
      into(focusSessions).insert(session);

  Future<void> deleteAllSessions() => delete(focusSessions).go();

  Future<void> insertSessions(List<FocusSessionsCompanion> sessions) =>
      batch((b) => b.insertAll(focusSessions, sessions));

  /// Returns all sessions grouped by date (local).
  Stream<Map<DateTime, List<FocusSession>>> watchSessionsByDate() {
    return watchAllSessions().map((sessions) {
      final map = <DateTime, List<FocusSession>>{};
      for (final s in sessions) {
        final day = DateTime(
          s.startTime.toLocal().year,
          s.startTime.toLocal().month,
          s.startTime.toLocal().day,
        );
        map.putIfAbsent(day, () => []).add(s);
      }
      return map;
    });
  }

  /// Returns aggregate stats per day.
  Stream<Map<DateTime, DailyStats>> watchDailyStats() {
    return watchSessionsByDate().map((byDate) {
      return byDate.map((day, sessions) {
        final successSessions = sessions.where(
          (s) => s.status == FocusStatus.success,
        );
        final failedSessions = sessions.where(
          (s) => s.status == FocusStatus.failed,
        );
        return MapEntry(
          day,
          DailyStats(
            date: day,
            totalDuration: successSessions.fold(
              0,
              (sum, s) => sum + s.durationSeconds,
            ),
            successCount: successSessions.length,
            failureCount: failedSessions.length,
            sessions: sessions.toList(),
          ),
        );
      });
    });
  }
}

class DailyStats {
  const DailyStats({
    required this.date,
    required this.totalDuration,
    required this.successCount,
    required this.failureCount,
    required this.sessions,
  });

  final DateTime date;
  final int totalDuration; // seconds, success only
  final int successCount;
  final int failureCount;
  final List<FocusSession> sessions;
}
