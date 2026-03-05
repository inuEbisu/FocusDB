import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers/lifecycle_observer.dart';
import 'router.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: FocusDBApp()));
}

class FocusDBApp extends ConsumerStatefulWidget {
  const FocusDBApp({super.key});

  @override
  ConsumerState<FocusDBApp> createState() => _FocusDBAppState();
}

class _FocusDBAppState extends ConsumerState<FocusDBApp> {
  @override
  void initState() {
    super.initState();
    registerLifecycleChannel(ref);
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'FocusDB',
      routerConfig: router,
    );
  }
}
