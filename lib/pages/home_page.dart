import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../services/audio_service.dart';
import '../widgets/status_card.dart' as status_widget;
import 'emergency_contact_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const String baseUrl =
      'https://width-pretense-outdated.ngrok-free.dev';

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _fallSubscription;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _notificationSubscription;

  Timer? _cameraStatusTimer;
  Timer? _midnightResetTimer;

  int _fallCount = 0;
  int _notificationCount = 0;
  int _connectedCameraCount = 0;

  bool _backendOnline = false;
  bool _monitoring = false;

  @override
  void initState() {
    super.initState();

    _listenFallEvents();
    _listenNotificationEvents();
    _scheduleMidnightReset();

    _checkCameraStatus();

    _cameraStatusTimer = Timer.periodic(
      const Duration(seconds: 10),
          (_) => _checkCameraStatus(),
    );
  }

  @override
  void dispose() {
    _fallSubscription?.cancel();
    _notificationSubscription?.cancel();
    _cameraStatusTimer?.cancel();
    _midnightResetTimer?.cancel();

    super.dispose();
  }

  // =========================================================
  // Firestore：今日統計
  // =========================================================

  bool _isTodayEvent(dynamic rawDetectedAt) {
    DateTime? detectedAt;

    if (rawDetectedAt is Timestamp) {
      detectedAt = rawDetectedAt.toDate();
    } else if (rawDetectedAt is DateTime) {
      detectedAt = rawDetectedAt;
    } else if (rawDetectedAt is String) {
      detectedAt = DateTime.tryParse(rawDetectedAt);
    }

    if (detectedAt == null) {
      return false;
    }

    final DateTime now = DateTime.now();
    final DateTime localTime = detectedAt.toLocal();

    return localTime.year == now.year &&
        localTime.month == now.month &&
        localTime.day == now.day;
  }

  void _listenFallEvents() {
    _fallSubscription?.cancel();

    _fallSubscription = FirebaseFirestore.instance
        .collection('detection_events')
        .where(
      'status',
      isEqualTo: 'FALL_CONFIRMED',
    )
        .snapshots()
        .listen(
          (snapshot) {
        if (!mounted) return;

        final int todayCount = snapshot.docs.where((doc) {
          final Map<String, dynamic> data = doc.data();

          return _isTodayEvent(
            data['detected_at'],
          );
        }).length;

        setState(() {
          _fallCount = todayCount;
        });

        debugPrint(
          '[HOME] 今日跌倒事件：$todayCount',
        );
      },
      onError: (Object error) {
        debugPrint(
          '[HOME] 今日跌倒事件監聽失敗：$error',
        );
      },
    );
  }

  void _listenNotificationEvents() {
    _notificationSubscription?.cancel();

    _notificationSubscription = FirebaseFirestore.instance
        .collection('detection_events')
        .where(
      'notification_sent',
      isEqualTo: true,
    )
        .snapshots()
        .listen(
          (snapshot) {
        if (!mounted) return;

        final int todayCount = snapshot.docs.where((doc) {
          final Map<String, dynamic> data = doc.data();

          return _isTodayEvent(
            data['detected_at'],
          );
        }).length;

        setState(() {
          _notificationCount = todayCount;
        });

        debugPrint(
          '[HOME] 今日警報通知：$todayCount',
        );
      },
      onError: (Object error) {
        debugPrint(
          '[HOME] 今日警報通知監聽失敗：$error',
        );
      },
    );
  }

  // 每天 00:00 自動重新統計，不刪除 Firestore 歷史資料。
  void _scheduleMidnightReset() {
    _midnightResetTimer?.cancel();

    final DateTime now = DateTime.now();
    final DateTime nextMidnight = DateTime(
      now.year,
      now.month,
      now.day + 1,
    );

    final Duration delay =
        nextMidnight.difference(now) +
            const Duration(seconds: 1);

    _midnightResetTimer = Timer(
      delay,
          () {
        if (!mounted) return;

        setState(() {
          _fallCount = 0;
          _notificationCount = 0;
        });

        _listenFallEvents();
        _listenNotificationEvents();
        _scheduleMidnightReset();
      },
    );
  }

  // =========================================================
  // YOLO 後端：監控 / 攝影機狀態
  // =========================================================
  Future<void> _checkCameraStatus() async {
    try {
      debugPrint(
        '[HOME] 正在連線：$baseUrl/monitor/status',
      );

      final response = await http
          .get(
        Uri.parse('$baseUrl/monitor/status'),
      )
          .timeout(
        const Duration(seconds: 10),
      );

      if (response.statusCode != 200) {
        throw Exception(
          'HTTP ${response.statusCode}',
        );
      }

      final dynamic decoded =
      jsonDecode(response.body);

      if (decoded is! Map) {
        throw const FormatException(
          'Invalid monitor status response',
        );
      }

      final Map<String, dynamic> data =
      Map<String, dynamic>.from(decoded);

      final bool monitoring =
          data['monitoring'] == true;

      if (!mounted) return;

      setState(() {
        _backendOnline = true;
        _monitoring = monitoring;

        // 目前只有一支攝影機。
        // 後端正常且監控啟動時顯示 1。
        _connectedCameraCount =
        monitoring ? 1 : 0;
      });

      debugPrint(
        '[HOME] YOLO 後端連線成功：$data',
      );
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _backendOnline = false;
        _monitoring = false;
        _connectedCameraCount = 0;
      });

      debugPrint(
        '[HOME] YOLO 後端狀態讀取失敗：$error',
      );
    }
  }

  // =========================================================
  // 測試警報
  // =========================================================
  Future<void> _showAlarmDialog(
      BuildContext context,
      ) async {
    await AudioService.instance.playLoop();

    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(
            Icons.warning_amber_rounded,
            color: Colors.red,
            size: 52,
          ),
          title: const Text(
            '測試警報已啟動',
          ),
          content: const Text(
            '正在循環播放跌倒警報聲。\n'
                '按下「停止警報」即可結束。',
          ),
          actions: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                await AudioService.instance.stop();

                if (dialogContext.mounted) {
                  Navigator.pop(
                    dialogContext,
                  );
                }
              },
              icon: const Icon(
                Icons.stop,
              ),
              label: const Text(
                '停止警報',
              ),
            ),
          ],
        );
      },
    );
  }

  // =========================================================
  // 開啟手機撥號器
  // =========================================================
  Future<void> _openDialer(
      BuildContext context,
      String phone,
      ) async {
    final String normalizedPhone =
    phone.replaceAll(
      RegExp(r'[\s\-()]'),
      '',
    );

    final Uri phoneUri = Uri(
      scheme: 'tel',
      path: normalizedPhone,
    );

    try {
      final bool launched = await launchUrl(
        phoneUri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched &&
          context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(
          const SnackBar(
            content: Text(
              '無法開啟手機撥號器',
            ),
            backgroundColor:
            Colors.red,
          ),
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        '======================================',
      );
      debugPrint(
        '[DIALER] 撥號功能發生錯誤',
      );
      debugPrint(
        '[DIALER] Error = $error',
      );
      debugPrint(
        '[DIALER] StackTrace = $stackTrace',
      );
      debugPrint(
        '======================================',
      );

      if (!context.mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            '開啟撥號器失敗：$error',
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // =========================================================
  // 119 確認視窗
  // =========================================================
  Future<void> _showCall119Dialog(
      BuildContext context,
      ) async {
    final bool? confirmed =
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(
            Icons.emergency,
            color: Colors.red,
            size: 52,
          ),
          title: const Text(
            '緊急撥打 119',
            style: TextStyle(
              fontWeight:
              FontWeight.bold,
            ),
          ),
          content: const Text(
            '確認現場有人受傷並需要緊急救護後，'
                '再使用撥打 119 功能。',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(
                  dialogContext,
                  false,
                );
              },
              child: const Text(
                '取消',
              ),
            ),
            FilledButton.icon(
              style:
              FilledButton.styleFrom(
                backgroundColor:
                Colors.red,
                foregroundColor:
                Colors.white,
              ),
              onPressed: () {
                Navigator.pop(
                  dialogContext,
                  true,
                );
              },
              icon: const Icon(
                Icons.call,
              ),
              label: const Text(
                '確認撥打',
              ),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      if (!context.mounted) return;

      await _openDialer(
        context,
        '119',
      );
    }
  }

  // =========================================================
  // UI
  // =========================================================
  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _checkCameraStatus,
      child: ListView(
        physics:
        const AlwaysScrollableScrollPhysics(),
        padding:
        const EdgeInsets.all(20),
        children: [
          status_widget.StatusCard(
            backendOnline: _backendOnline,
            monitoring: _monitoring,
            fallCount: _fallCount,
          ),

          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: _MiniStatCard(
                  icon:
                  Icons.personal_injury_outlined,
                  value:
                  '$_fallCount',
                  label:
                  '今日跌倒事件',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniStatCard(
                  icon:
                  Icons.notifications_active_outlined,
                  value:
                  '$_notificationCount',
                  label:
                  '今日警報通知',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiniStatCard(
                  icon:
                  Icons.videocam_outlined,
                  value:
                  '$_connectedCameraCount',
                  label:
                  '連線相機',
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // =====================================================
          // 首頁快速功能
          // =====================================================
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(
                    Icons
                        .notifications_active,
                  ),
                  title: const Text(
                    '測試警報通知',
                  ),
                  subtitle: const Text(
                    '播放警報聲並顯示警報視窗',
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                  ),
                  onTap: () {
                    _showAlarmDialog(
                      context,
                    );
                  },
                ),

                const Divider(
                  height: 1,
                ),

                ListTile(
                  leading: const Icon(
                    Icons
                        .contact_phone_outlined,
                  ),
                  title: const Text(
                    '緊急聯絡人',
                    style: TextStyle(
                      fontWeight:
                      FontWeight.bold,
                    ),
                  ),
                  subtitle: const Text(
                    '查看聯絡人、管理電話與快速撥號',
                  ),
                  trailing: const Icon(
                    Icons.chevron_right,
                  ),
                  onTap: () {
                    Navigator.of(context)
                        .push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                        const EmergencyContactPage(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // =====================================================
          // 緊急撥打 119
          // =====================================================
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor:
              Colors.red,
              foregroundColor:
              Colors.white,
              padding:
              const EdgeInsets.symmetric(
                vertical: 18,
              ),
            ),
            onPressed: () {
              _showCall119Dialog(
                context,
              );
            },
            icon: const Icon(
              Icons.call,
            ),
            label: const Text(
              '緊急撥打 119',
              style: TextStyle(
                fontSize: 18,
                fontWeight:
                FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStatCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;

  const _MiniStatCard({
    required this.icon,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 30,
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

