import 'package:flutter/material.dart';

import '../services/app_settings_service.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _loading = true;
  bool _pushEnabled = true;
  bool _soundEnabled = true;
  bool _vibrationEnabled = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final AppAlertSettings settings =
    await AppSettingsService.instance.load();

    if (!mounted) return;

    setState(() {
      _pushEnabled = settings.pushEnabled;
      _soundEnabled = settings.soundEnabled;
      _vibrationEnabled = settings.vibrationEnabled;
      _loading = false;
    });
  }

  Future<void> _setPushEnabled(bool value) async {
    setState(() {
      _pushEnabled = value;
    });

    await AppSettingsService.instance
        .setPushEnabled(value);
  }

  Future<void> _setSoundEnabled(bool value) async {
    setState(() {
      _soundEnabled = value;
    });

    await AppSettingsService.instance
        .setSoundEnabled(value);
  }

  Future<void> _setVibrationEnabled(bool value) async {
    setState(() {
      _vibrationEnabled = value;
    });

    await AppSettingsService.instance
        .setVibrationEnabled(value);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Column(
            children: [
              SwitchListTile(
                value: _pushEnabled,
                onChanged: _setPushEnabled,
                title: const Text('推播通知'),
                subtitle: const Text(
                  '控制 App 內跌倒警報視窗與測試警報',
                ),
                secondary: const Icon(
                  Icons.notifications,
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                value: _soundEnabled,
                onChanged: _setSoundEnabled,
                title: const Text('警報聲音'),
                subtitle: const Text(
                  '關閉後 App 內警報不播放 alarm.mp3',
                ),
                secondary: const Icon(
                  Icons.volume_up,
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                value: _vibrationEnabled,
                onChanged: _setVibrationEnabled,
                title: const Text('震動'),
                subtitle: const Text(
                  '關閉後 App 內警報不啟用手機震動',
                ),
                secondary: const Icon(
                  Icons.vibration,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Card(
          child: Column(
            children: [
              ListTile(
                leading: Icon(Icons.router),
                title: Text('樹莓派狀態'),
                subtitle: Text('請到監控頁測試連線'),
              ),
              Divider(height: 1),
              ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('App 版本'),
                trailing: Text('1.0.0'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
