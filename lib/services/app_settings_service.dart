import 'package:shared_preferences/shared_preferences.dart';

class AppAlertSettings {
  const AppAlertSettings({
    required this.pushEnabled,
    required this.soundEnabled,
    required this.vibrationEnabled,
  });

  final bool pushEnabled;
  final bool soundEnabled;
  final bool vibrationEnabled;

  AppAlertSettings copyWith({
    bool? pushEnabled,
    bool? soundEnabled,
    bool? vibrationEnabled,
  }) {
    return AppAlertSettings(
      pushEnabled: pushEnabled ?? this.pushEnabled,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
    );
  }
}

class AppSettingsService {
  AppSettingsService._();

  static final AppSettingsService instance = AppSettingsService._();

  static const String _pushKey = 'alert_push_enabled';
  static const String _soundKey = 'alert_sound_enabled';
  static const String _vibrationKey = 'alert_vibration_enabled';

  Future<AppAlertSettings> load() async {
    final SharedPreferences prefs =
    await SharedPreferences.getInstance();

    return AppAlertSettings(
      pushEnabled: prefs.getBool(_pushKey) ?? true,
      soundEnabled: prefs.getBool(_soundKey) ?? true,
      vibrationEnabled: prefs.getBool(_vibrationKey) ?? true,
    );
  }

  Future<void> save(AppAlertSettings settings) async {
    final SharedPreferences prefs =
    await SharedPreferences.getInstance();

    await prefs.setBool(_pushKey, settings.pushEnabled);
    await prefs.setBool(_soundKey, settings.soundEnabled);
    await prefs.setBool(_vibrationKey, settings.vibrationEnabled);
  }

  Future<void> setPushEnabled(bool value) async {
    final SharedPreferences prefs =
    await SharedPreferences.getInstance();
    await prefs.setBool(_pushKey, value);
  }

  Future<void> setSoundEnabled(bool value) async {
    final SharedPreferences prefs =
    await SharedPreferences.getInstance();
    await prefs.setBool(_soundKey, value);
  }

  Future<void> setVibrationEnabled(bool value) async {
    final SharedPreferences prefs =
    await SharedPreferences.getInstance();
    await prefs.setBool(_vibrationKey, value);
  }
}
