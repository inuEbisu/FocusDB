import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'settings_provider.g.dart';

class AppSettings {
  const AppSettings({
    this.nickname = '',
    this.avatarBase64,
    this.themeMode = ThemeMode.system,
    this.serverEndpoint = '',
    this.serverPassword,
  });

  final String nickname;
  final String? avatarBase64; // compressed JPEG, base64-encoded
  final ThemeMode themeMode;
  final String serverEndpoint;
  final String? serverPassword;

  AppSettings copyWith({
    String? nickname,
    String? avatarBase64,
    bool clearAvatar = false,
    ThemeMode? themeMode,
    String? serverEndpoint,
    String? serverPassword,
    bool clearPassword = false,
  }) {
    return AppSettings(
      nickname: nickname ?? this.nickname,
      avatarBase64: clearAvatar ? null : (avatarBase64 ?? this.avatarBase64),
      themeMode: themeMode ?? this.themeMode,
      serverEndpoint: serverEndpoint ?? this.serverEndpoint,
      serverPassword: clearPassword
          ? null
          : (serverPassword ?? this.serverPassword),
    );
  }

  Map<String, dynamic> toJson() => {
    'nickname': nickname,
    'avatarBase64': avatarBase64,
    'themeMode': themeMode.index,
    'serverEndpoint': serverEndpoint,
    'serverPassword': serverPassword,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    nickname: json['nickname'] as String? ?? '',
    avatarBase64: json['avatarBase64'] as String?,
    themeMode: ThemeMode.values[json['themeMode'] as int? ?? 0],
    serverEndpoint: json['serverEndpoint'] as String? ?? '',
    serverPassword: json['serverPassword'] as String? ?? '',
  );
}

@Riverpod(keepAlive: true)
class SettingsNotifier extends _$SettingsNotifier {
  static const _key = 'app_settings';

  @override
  Future<AppSettings> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const AppSettings();
    return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> save(AppSettings settings) async {
    state = AsyncData(settings);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(settings.toJson()));
  }
}
