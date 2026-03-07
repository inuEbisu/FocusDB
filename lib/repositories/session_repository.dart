import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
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

  Stream<Map<DateTime, DailyStats>> watchDailyStats() => _db.watchDailyStats();

  Future<String> exportJson() async {
    final sessions = await _db.getAllSessions();
    final list = sessions
        .map(
          (s) => {
            'id': s.id,
            'startTime': s.startTime.toUtc().toIso8601String(),
            'endTime': s.endTime?.toUtc().toIso8601String(),
            'durationSeconds': s.durationSeconds,
            'mode': s.mode.name,
            'status': s.status.name,
          },
        )
        .toList();
    return const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'sessions': list,
    });
  }

  Future<File> exportToFile() async {
    final json = await exportJson();
    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().toUtc();
    final name =
        'focusdb_${ts.year}${_p(ts.month)}${_p(ts.day)}_${_p(ts.hour)}${_p(ts.minute)}${_p(ts.second)}.json';
    final file = File('${dir.path}/$name');
    await file.writeAsString(json);
    return file;
  }

  Future<int> importJson(String jsonString) async {
    final Map<String, dynamic> root =
        jsonDecode(jsonString) as Map<String, dynamic>;
    final List<dynamic> list = root['sessions'] as List<dynamic>;
    final companions = list.map((raw) {
      final m = raw as Map<String, dynamic>;
      final modeStr = m['mode'] as String;
      final statusStr = m['status'] as String;
      return FocusSessionsCompanion.insert(
        id: (m['id'] as String?) ?? const Uuid().v4(),
        startTime: DateTime.parse(m['startTime'] as String),
        endTime: m['endTime'] != null
            ? Value(DateTime.parse(m['endTime'] as String))
            : const Value.absent(),
        durationSeconds: m['durationSeconds'] as int,
        mode: FocusMode.values.byName(modeStr),
        status: FocusStatus.values.byName(statusStr),
      );
    }).toList();
    await _db.deleteAllSessions();
    await _db.insertSessions(companions);
    return companions.length;
  }

  String _p(int n) => n.toString().padLeft(2, '0');
}
