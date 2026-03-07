import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/room_provider.dart';
import '../utils/formatters.dart';
import '../providers/settings_provider.dart';

class RoomPage extends ConsumerStatefulWidget {
  const RoomPage({super.key});

  @override
  ConsumerState<RoomPage> createState() => _RoomPageState();
}

class _RoomPageState extends ConsumerState<RoomPage> {
  final _codeCtrl = TextEditingController();

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final roomState = ref.watch(roomNotifierProvider);
    final settings = ref.watch(settingsNotifierProvider).valueOrNull;
    final notifier = ref.read(roomNotifierProvider.notifier);
    final connected =
        roomState.connectionStatus == RoomConnectionStatus.connected;
    final connecting =
        roomState.connectionStatus == RoomConnectionStatus.connecting;
    final hasServer = settings != null && settings.serverEndpoint.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: connected
            ? GestureDetector(
                onLongPress: () {
                  Clipboard.setData(
                    ClipboardData(text: roomState.roomCode ?? ''),
                  );
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('已复制房间码')));
                },
                child: Text('房间 ${roomState.roomCode}'),
              )
            : const Text('联机'),
        actions: [
          if (connected)
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: '退出房间',
              onPressed: notifier.leave,
            ),
        ],
      ),
      body: switch (roomState.connectionStatus) {
        RoomConnectionStatus.connected => _MemberList(
          members: roomState.members,
          selfId: ref.read(roomNotifierProvider.notifier).memberId,
        ),
        RoomConnectionStatus.connecting => const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('正在连接…'),
            ],
          ),
        ),
        _ => _LobbyView(
          codeCtrl: _codeCtrl,
          errorMessage: roomState.errorCode != null
              ? switch (roomState.errorCode!) {
                  RoomErrorCode.roomNotFound => '房间不存在',
                  RoomErrorCode.wrongPassword => '密码错误',
                  RoomErrorCode.serverError => '服务器错误',
                }
              : roomState.exception?.toString(),
          hasServer: hasServer,
          connecting: connecting,
          onCreateRoom: notifier.createAndJoin,
          onJoinRoom: () => notifier.join(_codeCtrl.text),
        ),
      },
    );
  }
}

// Lobby (not connected)

class _LobbyView extends StatelessWidget {
  const _LobbyView({
    required this.codeCtrl,
    required this.errorMessage,
    required this.hasServer,
    required this.connecting,
    required this.onCreateRoom,
    required this.onJoinRoom,
  });

  final TextEditingController codeCtrl;
  final String? errorMessage;
  final bool hasServer;
  final bool connecting;
  final VoidCallback onCreateRoom;
  final VoidCallback onJoinRoom;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!hasServer) ...[
              const Icon(Icons.wifi_off, size: 48, color: Colors.grey),
              const SizedBox(height: 16),
              Text(
                '请先在设置页面配置服务器地址',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: Colors.grey),
              ),
            ] else ...[
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('创建房间'),
                onPressed: connecting ? null : onCreateRoom,
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 16),
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(
                  labelText: '输入房间码',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                maxLength: 4,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, letterSpacing: 8),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.login),
                label: const Text('加入房间'),
                onPressed: connecting ? null : onJoinRoom,
              ),
              if (errorMessage != null) ...[
                const SizedBox(height: 16),
                SelectableText(
                  errorMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

// Member list (connected)

class _MemberList extends StatelessWidget {
  const _MemberList({required this.members, required this.selfId});

  final List<RoomMember> members;
  final String selfId;

  @override
  Widget build(BuildContext context) {
    if (members.isEmpty) {
      return const Center(child: Text('等待其他人加入…'));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: members.length,
      itemBuilder: (context, index) {
        final m = members[index];
        final isSelf = m.memberId == selfId;
        return _MemberTile(member: m, isSelf: isSelf);
      },
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({required this.member, required this.isSelf});

  final RoomMember member;
  final bool isSelf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Uint8List? avatarBytes = member.avatar.isNotEmpty
        ? base64Decode(member.avatar)
        : null;

    return ListTile(
      leading: CircleAvatar(
        backgroundImage: avatarBytes != null ? MemoryImage(avatarBytes) : null,
        child: avatarBytes == null ? const Icon(Icons.person_outline) : null,
      ),
      title: Row(
        children: [
          Text(member.nickname.isNotEmpty ? member.nickname : '匿名'),
          if (isSelf) ...[
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '我',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontSize: 10,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(formatSeconds(member.elapsed)),
      trailing: _StatusBadge(status: member.status),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'focusing' => ('专注中', Colors.green),
      'done' => ('完成', Colors.blue),
      'failed' => ('失败', Colors.red),
      _ => ('空闲', Colors.grey),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        border: Border.all(color: color.withAlpha(100)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 12)),
    );
  }
}
