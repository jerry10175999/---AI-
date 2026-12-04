import 'package:flutter/material.dart';

import '../services/audio_service.dart';
import '../services/firebase_service.dart';
import 'alert_history_page.dart';

class AlertPage extends StatefulWidget {
  const AlertPage({super.key});

  @override
  State<AlertPage> createState() => _AlertPageState();
}

class _AlertPageState extends State<AlertPage> {
  bool _manualPlaying = false;

  Future<void> _toggleManualAlarm() async {
    try {
      if (_manualPlaying) {
        await AudioService.instance.stop();

        if (!mounted) return;
        setState(() => _manualPlaying = false);
        return;
      }

      await AudioService.instance.playLoop();

      if (!mounted) return;
      setState(() => _manualPlaying = true);
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('警報聲操作失敗：$error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  String _formatTime(DateTime? time) {
    if (time == null) return '時間同步中...';

    final local = time.toLocal();
    final year = local.year.toString().padLeft(4, '0');
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    final second = local.second.toString().padLeft(2, '0');

    return '$year/$month/$day $hour:$minute:$second';
  }

  String _confidenceText(double confidence) {
    return '${(confidence * 100).toStringAsFixed(1)}%';
  }

  Widget _buildSnapshot(String? url) {
    if (url == null || url.isEmpty) {
      return Container(
        height: 180,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Text('目前沒有跌倒截圖'),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        url,
        height: 200,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return Container(
            height: 180,
            width: double.infinity,
            alignment: Alignment.center,
            color: Colors.grey.shade100,
            child: const Text('跌倒截圖載入失敗'),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<FallEvent?>(
      stream: FirebaseService.instance.watchLatestFallEvent(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                color: Colors.red.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.cloud_off,
                        size: 60,
                        color: Colors.red,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Firebase 讀取失敗',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SelectableText(
                        '${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final event = snapshot.data;

        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              color: event != null ? Colors.red.shade50 : null,
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    Icon(
                      event != null
                          ? Icons.warning_amber_rounded
                          : Icons.notifications_none,
                      size: 68,
                      color: event != null ? Colors.red : Colors.grey,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      event != null
                          ? '最新跌倒警報'
                          : '目前尚無跌倒警報事件',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor:
                        _manualPlaying ? Colors.grey.shade800 : Colors.red,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _toggleManualAlarm,
                      icon: Icon(
                        _manualPlaying ? Icons.stop : Icons.play_arrow,
                      ),
                      label: Text(
                        _manualPlaying ? '停止測試警報' : '測試警報聲',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (event != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event.status,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(_formatTime(event.detectedAt)),
                      const SizedBox(height: 6),
                      Text(
                        '信心度：${_confidenceText(event.confidence)}',
                      ),
                      const SizedBox(height: 16),
                      _buildSnapshot(event.snapshotUrl),
                      const SizedBox(height: 14),
                      Text('動作：${event.action}'),
                      const SizedBox(height: 4),
                      Text(
                        '通知狀態：'
                            '${event.notificationSent ? '已送出' : '尚未送出'}',
                      ),
                    ],
                  ),
                ),
              )
            else
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(22),
                  child: Text(
                    '正在等待新的跌倒事件。',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const AlertHistoryPage(),
                  ),
                );
              },
              icon: const Icon(Icons.history),
              label: const Text('查看歷史警報紀錄'),
            ),
          ],
        );
      },
    );
  }
}
