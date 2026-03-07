import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crop_your_image/crop_your_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../providers/settings_provider.dart';
import '../repositories/session_repository.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsNotifierProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) => Center(child: SelectableText('$e\n\n$st')),
        data: (settings) => _SettingsBody(settings: settings),
      ),
    );
  }
}

class _SettingsBody extends ConsumerStatefulWidget {
  const _SettingsBody({required this.settings});
  final AppSettings settings;

  @override
  ConsumerState<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends ConsumerState<_SettingsBody> {
  late final TextEditingController _nicknameCtrl;
  late final TextEditingController _endpointCtrl;
  late final TextEditingController _passwordCtrl;
  bool _connecting = false;
  late bool _tls;

  @override
  void initState() {
    super.initState();
    _nicknameCtrl = TextEditingController(text: widget.settings.nickname);
    _endpointCtrl = TextEditingController(text: widget.settings.serverEndpoint);
    _passwordCtrl = TextEditingController(
      text: widget.settings.serverPassword ?? '',
    );
    _tls = widget.settings.serverTls;
  }

  @override
  void dispose() {
    _nicknameCtrl.dispose();
    _endpointCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  AppSettings get _current => widget.settings;
  SettingsNotifier get _notifier => ref.read(settingsNotifierProvider.notifier);

  Future<void> _pickAvatar() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null) return;

    final imageBytes = await file.readAsBytes();
    if (!mounted) return;

    final cropped = await showDialog<Uint8List>(
      context: context,
      builder: (_) => _CropDialog(imageBytes: imageBytes),
    );
    if (cropped == null) return;

    final compressed = await FlutterImageCompress.compressWithList(
      cropped,
      minWidth: 256,
      minHeight: 256,
      quality: 80,
      format: CompressFormat.jpeg,
    );
    final base64 = base64Encode(compressed);
    await _notifier.save(_current.copyWith(avatarBase64: base64));
  }

  Future<void> _saveNickname() async {
    final name = _nicknameCtrl.text.trim();
    if (name == _current.nickname) return;
    await _notifier.save(_current.copyWith(nickname: name));
  }

  Future<void> _setTheme(ThemeMode mode) async {
    await _notifier.save(_current.copyWith(themeMode: mode));
  }

  Future<void> _exportData() async {
    try {
      final repo = ref.read(sessionRepositoryProvider);
      final file = await repo.exportToFile();
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: 'FocusDB 数据导出'),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导出失败: $e')));
      }
    }
  }

  Future<void> _importData() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (result == null || result.files.single.path == null) return;

    final jsonString = await File(result.files.single.path!).readAsString();

    // Parse first to get count for the confirmation dialog.
    final int count;
    try {
      final root = jsonDecode(jsonString) as Map<String, dynamic>;
      count = (root['sessions'] as List).length;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('文件格式错误')));
      }
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入数据'),
        content: Text('将清空现有数据并导入 $count 条记录，确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final repo = ref.read(sessionRepositoryProvider);
      final imported = await repo.importJson(jsonString);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已导入 $imported 条记录')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导入失败: $e')));
      }
    }
  }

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
    // Re-read settings in case they were updated.
    final settings =
        ref.watch(settingsNotifierProvider).valueOrNull ?? _current;
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        // Profile section
        _SectionHeader(label: '个人信息'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Row(
            children: [
              _AvatarWidget(base64: settings.avatarBase64, onTap: _pickAvatar),
              const SizedBox(width: 20),
              Expanded(
                child: TextField(
                  controller: _nicknameCtrl,
                  decoration: const InputDecoration(
                    labelText: '昵称',
                    border: OutlineInputBorder(),
                  ),
                  onEditingComplete: _saveNickname,
                  onTapOutside: (_) => _saveNickname(),
                ),
              ),
            ],
          ),
        ),

        const Divider(),

        // Theme section
        _SectionHeader(label: '外观'),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.brightness_6_outlined),
          title: const Text('主题'),
          subtitle: Text(_themeModeLabel(settings.themeMode)),
          onTap: () async {
            final result = await showDialog<ThemeMode>(
              context: context,
              builder: (ctx) => SimpleDialog(
                title: const Text('选择主题'),
                children: [
                  RadioGroup<ThemeMode>(
                    groupValue: settings.themeMode,
                    onChanged: (v) => Navigator.pop(ctx, v),
                    child: Column(
                      children: ThemeMode.values
                          .map(
                            (mode) => RadioListTile<ThemeMode>(
                              title: Text(_themeModeLabel(mode)),
                              value: mode,
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
              ),
            );
            if (result != null) _setTheme(result);
          },
        ),

        const Divider(),

        // Server section
        _SectionHeader(label: '服务器'),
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
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              '已连接',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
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

        const Divider(),

        // Data section
        _SectionHeader(label: '数据'),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.upload_file_outlined),
          title: const Text('导出数据'),
          subtitle: const Text('将所有专注记录导出为 JSON 文件'),
          onTap: _exportData,
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.download_outlined),
          title: const Text('导入数据'),
          subtitle: const Text('从 JSON 文件导入（将覆盖现有数据）'),
          onTap: _importData,
        ),

        const Divider(),

        _SectionHeader(label: '其他'),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.info_outline),
          title: const Text('关于'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/settings/about'),
        ),
      ],
    );
  }

  String _themeModeLabel(ThemeMode mode) => switch (mode) {
    ThemeMode.system => '跟随系统',
    ThemeMode.light => '亮色',
    ThemeMode.dark => '暗色',
  };
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class _AvatarWidget extends StatelessWidget {
  const _AvatarWidget({required this.base64, required this.onTap});
  final String? base64;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = base64 != null ? base64Decode(base64!) : null;
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        children: [
          CircleAvatar(
            radius: 36,
            backgroundImage: bytes != null ? MemoryImage(bytes) : null,
            child: bytes == null
                ? const Icon(Icons.person_outline, size: 36)
                : null,
          ),
          Positioned(
            bottom: 0,
            right: 0,
            child: CircleAvatar(
              radius: 12,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Icon(
                Icons.edit,
                size: 14,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CropDialog extends StatefulWidget {
  const _CropDialog({required this.imageBytes});
  final Uint8List imageBytes;

  @override
  State<_CropDialog> createState() => _CropDialogState();
}

class _CropDialogState extends State<_CropDialog> {
  final _controller = CropController();
  bool _cropping = false;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('裁剪头像', style: Theme.of(context).textTheme.titleMedium),
          ),
          SizedBox(
            width: double.infinity,
            height: 320,
            child: Crop(
              image: widget.imageBytes,
              controller: _controller,
              withCircleUi: true,
              onCropped: (data) => Navigator.pop(context, data),
              onStatusChanged: (status) {
                setState(() => _cropping = status == CropStatus.cropping);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _cropping ? null : _controller.cropCircle,
                  child: _cropping
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('确定'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
