/// Formats seconds into a string representation.
/// If hours > 0: HH:mm:ss
/// If hours == 0: mm:ss
String formatSeconds(int total) {
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) {
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

/// Formats a duration into a string representation for statistics (Short format).
/// If hours > 0: Xh Ym
/// If hours == 0: Ym
String formatDurationShort(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  if (h > 0) return '${h}h ${m}m';
  return '${m}m';
}

/// Formats a DateTime as HH:mm.
String formatHm(DateTime dt) =>
    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

/// Returns a human-readable date label relative to today.
String formatDateLabel(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  if (d == today) return '今天';
  final yesterday = today.subtract(const Duration(days: 1));
  if (d == yesterday) return '昨天';
  if (d.year == today.year) return '${d.month} 月 ${d.day} 日';
  return '${d.year} 年 ${d.month} 月 ${d.day} 日';
}
