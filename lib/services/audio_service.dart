import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

class AudioService {
  AudioService._();

  static final AudioService instance = AudioService._();

  final AudioPlayer _player = AudioPlayer();

  Future<void> playLoop() async {
    try {
      debugPrint('開始播放 alarm.mp3');

      await _player.stop();
      await _player.setVolume(1.0);
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.play(
        AssetSource('sounds/alarm.mp3'),
      );

      debugPrint('alarm.mp3 播放指令成功');
    } catch (error, stackTrace) {
      debugPrint('警報聲播放失敗：$error');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  Future<void> stop() async {
    await _player.stop();
    debugPrint('警報聲已停止');
  }
}