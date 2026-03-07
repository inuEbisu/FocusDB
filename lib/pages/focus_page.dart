import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/timer_provider.dart';
import '../utils/formatters.dart';

class FocusPage extends ConsumerWidget {
  const FocusPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(timerNotifierProvider);

    return Scaffold(
      body: SafeArea(
        child: switch (state.status) {
          TimerStatus.idle => _IdleView(state: state),
          TimerStatus.running => _RunningView(state: state),
          TimerStatus.backgroundWarning => _WarningView(state: state),
          TimerStatus.done => _DoneView(state: state),
          TimerStatus.failed => _FailedView(state: state),
        },
      ),
    );
  }
}

// Idle

class _IdleView extends ConsumerStatefulWidget {
  const _IdleView({required this.state});
  final TimerState state;

  @override
  ConsumerState<_IdleView> createState() => _IdleViewState();
}

class _IdleViewState extends ConsumerState<_IdleView> {
  late TimerMode _selectedMode;
  int _hours = 0;
  int _minutes = 25;

  @override
  void initState() {
    super.initState();
    _selectedMode = widget.state.mode;
  }

  int get _totalSeconds => _hours * 3600 + _minutes * 60;

  @override
  Widget build(BuildContext context) {
    final notifier = ref.read(timerNotifierProvider.notifier);
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Mode toggle
            SegmentedButton<TimerMode>(
              segments: const [
                ButtonSegment(value: TimerMode.countdown, label: Text('倒计时')),
                ButtonSegment(value: TimerMode.countup, label: Text('正计时')),
              ],
              selected: {_selectedMode},
              onSelectionChanged: (v) {
                setState(() => _selectedMode = v.first);
                notifier.setMode(v.first);
              },
            ),
            const SizedBox(height: 48),

            // Duration picker (always present; faded + disabled in countup mode)
            Opacity(
              opacity: _selectedMode == TimerMode.countdown ? 1.0 : 0.4,
              child: IgnorePointer(
                ignoring: _selectedMode != TimerMode.countdown,
                child: Column(
                  children: [
                    Text('设定时长', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _NumberPicker(
                          value: _hours,
                          max: 23,
                          label: '时',
                          onChanged: (v) {
                            setState(() => _hours = v);
                            notifier.setDuration(_totalSeconds);
                          },
                        ),
                        const SizedBox(width: 24),
                        _NumberPicker(
                          value: _minutes,
                          max: 59,
                          label: '分',
                          onChanged: (v) {
                            setState(() => _minutes = v);
                            notifier.setDuration(_totalSeconds);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 48),
                  ],
                ),
              ),
            ),

            // Start button
            FilledButton(
              onPressed:
                  (_selectedMode == TimerMode.countdown && _totalSeconds == 0)
                  ? null
                  : () {
                      if (_selectedMode == TimerMode.countdown) {
                        notifier.setDuration(_totalSeconds);
                      }
                      notifier.start();
                    },
              style: FilledButton.styleFrom(
                minimumSize: const Size(160, 56),
                shape: const StadiumBorder(),
              ),
              child: const Text('开始专注', style: TextStyle(fontSize: 18)),
            ),
          ],
        ),
      ),
    );
  }
}

class _NumberPicker extends StatelessWidget {
  const _NumberPicker({
    required this.value,
    required this.max,
    required this.label,
    required this.onChanged,
  });

  final int value;
  final int max;
  final String label;
  final ValueChanged<int> onChanged;

  Future<void> _showEditDialog(BuildContext context) async {
    final controller = TextEditingController(text: value.toString());
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('输入$label'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(hintText: '0 – $max'),
          onSubmitted: (_) => _submit(ctx, controller),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => _submit(ctx, controller),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (result != null) onChanged(result);
  }

  void _submit(BuildContext ctx, TextEditingController controller) {
    final parsed = int.tryParse(controller.text);
    if (parsed != null && parsed >= 0 && parsed <= max) {
      Navigator.pop(ctx, parsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        IconButton(
          icon: const Icon(Icons.arrow_drop_up),
          iconSize: 36,
          onPressed: value < max ? () => onChanged(value + 1) : null,
        ),
        GestureDetector(
          onTap: () => _showEditDialog(context),
          child: Text(
            value.toString().padLeft(2, '0'),
            style: theme.textTheme.displaySmall,
          ),
        ),
        IconButton(
          icon: const Icon(Icons.arrow_drop_down),
          iconSize: 36,
          onPressed: value > 0 ? () => onChanged(value - 1) : null,
        ),
        Text(label, style: theme.textTheme.labelLarge),
      ],
    );
  }
}

// Running

class _RunningView extends ConsumerWidget {
  const _RunningView({required this.state});
  final TimerState state;

  Future<void> _confirmAbandon(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(timerNotifierProvider.notifier);
    final mode = state.mode;
    final elapsed = state.elapsedSeconds;
    final willSucceed = mode == TimerMode.countup && elapsed >= 5 * 60;

    final String message;
    if (mode == TimerMode.countdown) {
      message = '放弃后将记录一次失败，确定要放弃吗？';
    } else if (willSucceed) {
      message = '已专注超过 5 分钟，放弃后将记录一次成功，确定要放弃吗？';
    } else {
      message = '专注未满 5 分钟，放弃后将记录一次失败，确定要放弃吗？';
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('放弃专注'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续专注'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      notifier.abandon();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    final displaySeconds = state.mode == TimerMode.countdown
        ? state.remainingSeconds
        : state.elapsedSeconds;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            formatSeconds(displaySeconds),
            style: theme.textTheme.displayLarge?.copyWith(
              fontSize: 80,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            state.mode == TimerMode.countdown ? '保持专注' : '专注中',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 64),
          OutlinedButton(
            onPressed: () => _confirmAbandon(context, ref),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(120, 44),
              shape: const StadiumBorder(),
            ),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
  }
}

// Background Warning

class _WarningView extends ConsumerWidget {
  const _WarningView({required this.state});
  final TimerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            state.warningSecondsLeft.toString(),
            style: theme.textTheme.displayLarge?.copyWith(
              fontSize: 120,
              color: theme.colorScheme.error,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '请立即返回应用',
            style: theme.textTheme.titleLarge?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ),
    );
  }
}

// Done

class _DoneView extends ConsumerWidget {
  const _DoneView({required this.state});
  final TimerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(timerNotifierProvider.notifier);
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 80,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 24),
          Text('专注完成', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 8),
          Text(
            '共专注 ${formatSeconds(state.elapsedSeconds)}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 48),
          FilledButton(
            onPressed: notifier.reset,
            style: FilledButton.styleFrom(
              minimumSize: const Size(120, 44),
              shape: const StadiumBorder(),
            ),
            child: const Text('完成'),
          ),
        ],
      ),
    );
  }
}

// Failed

class _FailedView extends ConsumerWidget {
  const _FailedView({required this.state});
  final TimerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(timerNotifierProvider.notifier);
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.cancel_outlined, size: 80, color: theme.colorScheme.error),
          const SizedBox(height: 24),
          Text('专注失败', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 8),
          Text(
            '已专注 ${formatSeconds(state.elapsedSeconds)}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 48),
          FilledButton(
            onPressed: notifier.reset,
            style: FilledButton.styleFrom(
              minimumSize: const Size(120, 44),
              shape: const StadiumBorder(),
            ),
            child: const Text('返回'),
          ),
        ],
      ),
    );
  }
}
