import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/settings_provider.dart';

class ServerSettingsPage extends ConsumerStatefulWidget {
  const ServerSettingsPage({super.key});

  @override
  ConsumerState<ServerSettingsPage> createState() => _ServerSettingsPageState();
}

class _ServerSettingsPageState extends ConsumerState<ServerSettingsPage> {
  late final TextEditingController _endpointCtrl;
  late final TextEditingController _passwordCtrl;
  bool _connecting = false;
  late bool _tls;

  @override
  void initState() {
    super.initState();
    final settings =
        ref.read(settingsNotifierProvider).valueOrNull ?? const AppSettings();
    _endpointCtrl = TextEditingController(text: settings.serverEndpoint);
    _passwordCtrl = TextEditingController(text: settings.serverPassword ?? '');
    _tls = settings.serverTls;
  }

  @override
  void dispose() {
    _endpointCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  AppSettings get _current =>
      ref.read(settingsNotifierProvider).valueOrNull ?? const AppSettings();
  SettingsNotifier get _notifier => ref.read(settingsNotifierProvider.notifier);

  Future<void> _connect() async {
    final endpoint = _endpointCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (endpoint.isEmpty || password.isEmpty) return;

    setState(() => _connecting = true);
    try {
      await _authenticate(endpoint, password, _tls);
      await _notifier.save(
        _current.copyWith(
          serverEndpoint: endpoint,
          serverPassword: password,
          serverTls: _tls,
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('连接成功')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('连接失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _authenticate(String endpoint, String password, bool tls) async {
    final uri = tls
        ? Uri.https(endpoint, '/rooms', {'password': password})
        : Uri.http(endpoint, '/rooms', {'password': password});

    final client = HttpClient();
    try {
      final request = await client.postUrl(uri);
      request.contentLength = 0;
      final response = await request.close();

      if (response.statusCode == 401) throw Exception('密码错误');
      if (response.statusCode != 201) {
        throw Exception('连接失败 (${response.statusCode})');
      }
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(settingsNotifierProvider).valueOrNull ?? _current;

    return Scaffold(
      appBar: AppBar(title: const Text('服务器')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
            child: TextField(
              controller: _endpointCtrl,
              decoration: const InputDecoration(
                labelText: '服务器地址',
                hintText: '192.168.1.x:8080',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
              autocorrect: false,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: TextField(
              controller: _passwordCtrl,
              decoration: const InputDecoration(
                labelText: '密码',
                border: OutlineInputBorder(),
              ),
              obscureText: true,
            ),
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: const Text('TLS'),
            value: _tls,
            onChanged: (v) => setState(() => _tls = v),
          ),
          if (settings.serverPassword != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
              child: Text(
                '已连接',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: FilledButton(
              onPressed: _connecting ? null : _connect,
              child: _connecting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('连接'),
            ),
          ),
        ],
      ),
    );
  }
}
