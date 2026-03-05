import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/app_database.dart';
import '../repositories/session_repository.dart';

class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  DateTime? _selectedDay;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDay = DateTime(now.year, now.month, now.day);
  }

  @override
  Widget build(BuildContext context) {
    final statsAsync = ref.watch(_dailyStatsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('统计')),
      body: statsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) => Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SelectableText('加载失败:\n$e\n\n$st'),
          ),
        ),
        data: (statsMap) {
          final totalDuration = statsMap.values.fold(
            0,
            (sum, d) => sum + d.totalDuration,
          );
          final totalFailures = statsMap.values.fold(
            0,
            (sum, d) => sum + d.failureCount,
          );
          final selectedStats = _selectedDay != null
              ? statsMap[_selectedDay]
              : null;

          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              // Global summary
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    Expanded(
                      child: _SummaryCard(
                        label: '历史总时长',
                        value: _formatDuration(totalDuration),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _SummaryCard(
                        label: '历史总失败',
                        value: '$totalFailures 次',
                        valueColor: totalFailures > 0
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Divider(),

              // Heatmap
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: _Heatmap(
                  statsMap: statsMap,
                  selectedDay: _selectedDay,
                  onDayTap: (day) => setState(() => _selectedDay = day),
                ),
              ),

              // Selected day detail
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                child: _DayDetail(stats: selectedStats, day: _selectedDay),
              ),
            ],
          );
        },
      ),
    );
  }
}

// Provider

final _dailyStatsProvider = StreamProvider<Map<DateTime, DailyStats>>((ref) {
  return ref.watch(sessionRepositoryProvider).watchDailyStats();
});

// Summary card

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        child: Column(
          children: [
            Text(
              value,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: valueColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(label, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

// Heatmap

class _Heatmap extends StatelessWidget {
  const _Heatmap({
    required this.statsMap,
    required this.selectedDay,
    required this.onDayTap,
  });

  final Map<DateTime, DailyStats> statsMap;
  final DateTime? selectedDay;
  final ValueChanged<DateTime> onDayTap;

  @override
  Widget build(BuildContext context) {
    // Build a grid of weeks. Show ~26 weeks ending today.
    final today = DateTime.now();
    final todayNorm = DateTime(today.year, today.month, today.day);

    // Align to Sunday as week start.
    final weekday = todayNorm.weekday % 7; // Sun=0
    final gridEnd = todayNorm.add(Duration(days: 6 - weekday));
    const totalWeeks = 26;
    final gridStart = gridEnd.subtract(Duration(days: totalWeeks * 7 - 1));

    // Max duration for color scaling.
    final maxDuration = statsMap.values
        .where((d) => d.failureCount == 0)
        .fold(0, (m, d) => d.totalDuration > m ? d.totalDuration : m);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true, // show latest on right
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(totalWeeks, (wi) {
          final weekStart = gridStart.add(Duration(days: wi * 7));
          return Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Column(
              children: List.generate(7, (di) {
                final day = weekStart.add(Duration(days: di));
                if (day.isAfter(todayNorm)) {
                  return const SizedBox(width: 14, height: 14 + 5);
                }
                final stats = statsMap[day];
                final isSelected = selectedDay == day;
                return GestureDetector(
                  onTap: () => onDayTap(day),
                  child: Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.only(bottom: 5),
                    decoration: BoxDecoration(
                      color: _cellColor(context, stats, maxDuration),
                      borderRadius: BorderRadius.circular(2),
                      border: isSelected
                          ? Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 1.5,
                            )
                          : null,
                    ),
                  ),
                );
              }),
            ),
          );
        }),
      ),
    );
  }

  Color _cellColor(BuildContext context, DailyStats? stats, int maxDuration) {
    if (stats == null) {
      return Theme.of(context).colorScheme.surfaceContainerHighest;
    }
    if (stats.failureCount > 0) {
      return Colors.red.shade700;
    }
    if (stats.successCount == 0) {
      return Theme.of(context).colorScheme.surfaceContainerHighest;
    }
    // Green, scaled by duration.
    final ratio = maxDuration > 0 ? stats.totalDuration / maxDuration : 1.0;
    return Color.lerp(Colors.green.shade200, Colors.green.shade800, ratio)!;
  }
}

// Day detail

class _DayDetail extends StatelessWidget {
  const _DayDetail({required this.stats, required this.day});

  final DailyStats? stats;
  final DateTime? day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = day != null ? _dateLabel(day!) : '请选择日期';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        if (stats == null) ...[
          Text('暂无记录', style: theme.textTheme.bodyMedium),
        ] else ...[
          Text(
            "总时长 ${_formatDuration(stats!.totalDuration)}，失败 ${stats!.failureCount} 次",
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          ...stats!.sessions.map((s) => _SessionTile(session: s)),
        ],
      ],
    );
  }

  String _dateLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (d == today) return '今天';
    final yesterday = today.subtract(const Duration(days: 1));
    if (d == yesterday) return '昨天';
    return '${d.month}月${d.day}日';
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session});

  final FocusSession session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isSuccess = session.status == FocusStatus.success;
    final startLocal = session.startTime.toLocal();
    final endLocal = session.endTime?.toLocal();

    final timeLabel = isSuccess && endLocal != null
        ? '${_hm(startLocal)} – ${_hm(endLocal)}'
        : _hm(startLocal);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            isSuccess ? Icons.check_circle_outline : Icons.cancel_outlined,
            size: 18,
            color: isSuccess
                ? theme.colorScheme.primary
                : theme.colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(timeLabel, style: theme.textTheme.bodyMedium)),
          Text(
            _formatDuration(session.durationSeconds),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  String _hm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

// Helpers

String _formatDuration(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  if (h > 0) return '${h}h ${m}m';
  return '${m}m';
}
