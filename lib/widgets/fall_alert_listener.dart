import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vibration/vibration.dart';

import '../services/app_settings_service.dart';
import '../services/audio_service.dart';
import '../services/firebase_service.dart';
import '../services/local_notification_service.dart';

class FallAlertListener extends StatefulWidget {
  final Widget child;

  const FallAlertListener({
    super.key,
    required this.child,
  });

  @override
  State<FallAlertListener> createState() => _FallAlertListenerState();
}

class _FallAlertListenerState extends State<FallAlertListener> {
  StreamSubscription<FallEvent?>? _subscription;

  String? _lastEventId;
  bool _dialogShowing = false;

  @override
  void initState() {
    super.initState();
    _startListening();
  }

  void _startListening() {
    debugPrint('[GlobalAlert] 開始監聽 Firestore 最新事件');

    _subscription =
        FirebaseService.instance.watchLatestFallEvent().listen(
              (event) async {
            if (!mounted) return;

            debugPrint('==================================================');
            debugPrint('[GlobalAlert] 收到 Firestore 更新');
            debugPrint('[GlobalAlert] event id = ${event?.id}');
            debugPrint('[GlobalAlert] status = ${event?.status}');
            debugPrint('[GlobalAlert] previous id = $_lastEventId');

            if (event == null) {
              debugPrint('[GlobalAlert] 目前沒有事件');
              return;
            }

            if (_lastEventId == null) {
              _lastEventId = event.id;
              debugPrint(
                '[GlobalAlert] 初次載入，只記住最新事件，不觸發：${event.id}',
              );
              return;
            }

            if (_lastEventId == event.id) {
              debugPrint('[GlobalAlert] 同一筆事件更新，忽略');
              return;
            }

            final String? oldId = _lastEventId;
            _lastEventId = event.id;

            debugPrint(
              '[GlobalAlert] 發現新事件：$oldId → ${event.id}',
            );

            if (event.status.toUpperCase() != 'FALL_CONFIRMED') {
              debugPrint(
                '[GlobalAlert] 不是 FALL_CONFIRMED，不觸發警報',
              );
              return;
            }

            debugPrint(
              '[GlobalAlert] 新 FALL_CONFIRMED，讀取 App 設定',
            );

            await LocalNotificationService.instance.showFallNotification();

            await _showFallAlert(event);
          },
          onError: (Object error, StackTrace stackTrace) {
            debugPrint(
              '[GlobalAlert] Firestore 監聽錯誤：$error',
            );
          },
        );
  }

  Future<void> _startVibration() async {
    try {
      final bool hasVibrator =
      await Vibration.hasVibrator();

      if (!hasVibrator) {
        debugPrint('[GlobalAlert] 此裝置沒有震動功能');
        return;
      }

      await Vibration.vibrate(
        pattern: <int>[
          0,
          600,
          300,
          600,
          300,
          900,
        ],
        repeat: 1,
      );

      debugPrint('[GlobalAlert] 已啟動震動');
    } catch (error) {
      debugPrint(
        '[GlobalAlert] 震動啟動失敗：$error',
      );
    }
  }

  Future<void> _stopAlertEffects() async {
    try {
      await AudioService.instance.stop();
    } catch (_) {}

    try {
      await Vibration.cancel();
    } catch (_) {}
  }

  Future<void> _showFallAlert(FallEvent event) async {
    if (!mounted || _dialogShowing) {
      return;
    }

    final AppAlertSettings settings =
    await AppSettingsService.instance.load();

    debugPrint(
      '[GlobalAlert] 設定：'
          'push=${settings.pushEnabled}, '
          'sound=${settings.soundEnabled}, '
          'vibration=${settings.vibrationEnabled}',
    );

    // 使用者關閉「推播通知」時，
    // App 仍會把事件保留在 Firestore / 歷史紀錄，
    // 但不主動跳出 App 內警報視窗、聲音或震動。
    if (!settings.pushEnabled) {
      debugPrint(
        '[GlobalAlert] App 內跌倒通知已關閉，略過主動警報',
      );
      return;
    }

    _dialogShowing = true;

    try {
      if (settings.soundEnabled) {
        await AudioService.instance.playLoop();
      } else {
        debugPrint('[GlobalAlert] 警報聲音已關閉');
      }

      if (settings.vibrationEnabled) {
        await _startVibration();
      } else {
        debugPrint('[GlobalAlert] 震動已關閉');
      }

      if (!mounted) {
        await _stopAlertEffects();
        return;
      }

      await showGeneralDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: false,
        barrierLabel: 'Fall Alert',
        barrierColor: Colors.black54,
        transitionDuration:
        const Duration(milliseconds: 220),
        pageBuilder: (
            dialogContext,
            animation,
            secondaryAnimation,
            ) {
          return PopScope(
            canPop: false,
            child: SafeArea(
              child: Material(
                type: MaterialType.transparency,
                child: Center(
                  child: Padding(
                    padding:
                    const EdgeInsets.all(20),
                    child: ConstrainedBox(
                      constraints:
                      const BoxConstraints(
                        maxWidth: 430,
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Theme.of(
                            dialogContext,
                          ).colorScheme.surface,
                          borderRadius:
                          BorderRadius.circular(24),
                          boxShadow: const [
                            BoxShadow(
                              blurRadius: 30,
                              spreadRadius: 2,
                              color: Colors.black38,
                            ),
                          ],
                        ),
                        child:
                        SingleChildScrollView(
                          padding:
                          const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize:
                            MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                color: Colors.red,
                                size: 72,
                              ),
                              const SizedBox(
                                height: 12,
                              ),
                              const Text(
                                '偵測到新的跌倒警報',
                                textAlign:
                                TextAlign.center,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight:
                                  FontWeight.bold,
                                ),
                              ),
                              const SizedBox(
                                height: 10,
                              ),
                              Text(
                                event.status,
                                style:
                                const TextStyle(
                                  color: Colors.red,
                                  fontSize: 20,
                                  fontWeight:
                                  FontWeight.bold,
                                ),
                              ),
                              const SizedBox(
                                height: 8,
                              ),
                              Text(
                                '時間：'
                                    '${_formatTime(event.detectedAt)}',
                              ),
                              const SizedBox(
                                height: 16,
                              ),
                              _buildSnapshot(
                                event.snapshotUrl,
                              ),
                              const SizedBox(
                                height: 20,
                              ),
                              SizedBox(
                                width:
                                double.infinity,
                                height: 52,
                                child:
                                FilledButton.icon(
                                  style:
                                  FilledButton
                                      .styleFrom(
                                    backgroundColor:
                                    Colors.red,
                                    foregroundColor:
                                    Colors.white,
                                  ),
                                  onPressed:
                                      () async {
                                    await _stopAlertEffects();

                                    if (dialogContext
                                        .mounted) {
                                      Navigator.of(
                                        dialogContext,
                                        rootNavigator:
                                        true,
                                      ).pop();
                                    }
                                  },
                                  icon: const Icon(
                                    Icons.close,
                                  ),
                                  label:
                                  const Text(
                                    '關閉警報',
                                    style:
                                    TextStyle(
                                      fontSize: 17,
                                      fontWeight:
                                      FontWeight
                                          .bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        transitionBuilder: (
            context,
            animation,
            secondaryAnimation,
            child,
            ) {
          return FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(
                begin: 0.94,
                end: 1.0,
              ).animate(
                CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOut,
                ),
              ),
              child: child,
            ),
          );
        },
      );

      await _stopAlertEffects();
    } catch (error) {
      debugPrint(
        '[GlobalAlert] 警報處理失敗：$error',
      );

      await _stopAlertEffects();
    } finally {
      _dialogShowing = false;
    }
  }

  String _formatTime(DateTime? time) {
    if (time == null) {
      return '時間同步中...';
    }

    final DateTime local = time.toLocal();
    final String year =
    local.year.toString().padLeft(4, '0');
    final String month =
    local.month.toString().padLeft(2, '0');
    final String day =
    local.day.toString().padLeft(2, '0');
    final String hour =
    local.hour.toString().padLeft(2, '0');
    final String minute =
    local.minute.toString().padLeft(2, '0');
    final String second =
    local.second.toString().padLeft(2, '0');

    return '$year/$month/$day '
        '$hour:$minute:$second';
  }


  Widget _buildSnapshot(String? url) {
    if (url == null || url.isEmpty) {
      return Container(
        height: 120,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius:
          BorderRadius.circular(12),
        ),
        child: const Text(
          '此事件目前沒有跌倒截圖',
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image.network(
        url,
        height: 220,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (
            context,
            error,
            stackTrace,
            ) {
          return Container(
            height: 120,
            width: double.infinity,
            alignment: Alignment.center,
            color: Colors.grey.shade100,
            child: const Text(
              '跌倒截圖載入失敗',
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();

    AudioService.instance.stop();

    try {
      Vibration.cancel();
    } catch (_) {}

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
