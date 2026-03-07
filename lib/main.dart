import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers/settings_provider.dart';
import 'utils/lifecycle_observer.dart';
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
    final themeMode =
        ref.watch(settingsNotifierProvider).valueOrNull?.themeMode ??
        ThemeMode.system;
    return MaterialApp.router(
      title: 'FocusDB',
      routerConfig: router,
      themeMode: themeMode,
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
    );
  }
}
