import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/timer_provider.dart';

const _channel = MethodChannel('io.github.inuebisu.focusdb/lifecycle');

void registerLifecycleChannel(WidgetRef ref) {
  _channel.setMethodCallHandler((call) async {
    final notifier = ref.read(timerNotifierProvider.notifier);
    switch (call.method) {
      case 'focus_lost':
        notifier.onBackground();
      case 'focus_gained':
        notifier.onForeground();
    }
  });
}
