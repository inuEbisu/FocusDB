import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'router.dart';

void main() {
  runApp(const ProviderScope(child: FocusDBApp()));
}

class FocusDBApp extends ConsumerWidget {
  const FocusDBApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'FocusDB',
      routerConfig: router,
    );
  }
}
