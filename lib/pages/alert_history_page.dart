import 'package:flutter/material.dart';

import '../services/firebase_service.dart';

class AlertHistoryPage extends StatelessWidget {
  const AlertHistoryPage({super.key});

  String _formatTime(DateTime? time) {
    if (time == null) {
      return '時間同步中...';
    }

    final DateTime local = time.toLocal();

    final String year = local.year.toString().padLeft(4, '0');
    final String month = local.month.toString().padLeft(2, '0');
    final String day = local.day.toString().padLeft(2, '0');
    final String hour = local.hour.toString().padLeft(2, '0');
    final String minute = local.minute.toString().padLeft(2, '0');
    final String second = local.second.toString().padLeft(2, '0');

    return '$year/$month/$day $hour:$minute:$second';
  }

  String _confidenceText(double confidence) {
    return '${(confidence * 100).toStringAsFixed(1)}%';
  }

  Widget _buildFallIcon() {
    return CircleAvatar(
      radius: 30,
      backgroundColor: Colors.deepOrange,
      foregroundColor: Colors.white,
      child: Transform.rotate(
        angle: 0.55,
        child: const Icon(
          Icons.directions_run_rounded,
          size: 34,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('歷史警報紀錄'),
        centerTitle: true,
      ),
      body: StreamBuilder<List<FallEvent>>(
        stream: FirebaseService.instance.watchFallEvents(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '警報紀錄讀取失敗：\n${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final List<FallEvent> events =
              snapshot.data ?? const <FallEvent>[];

          if (events.isEmpty) {
            return const Center(
              child: Text('目前尚無警報紀錄'),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            itemCount: events.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final FallEvent event = events[index];

              return Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => FallEventPhotoPage(event: event),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        _buildFallIcon(),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                event.status,
                                style: const TextStyle(
                                  color: Colors.deepOrange,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _formatTime(event.detectedAt),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '動作：${event.action}',
                                style: const TextStyle(
                                  fontSize: 16,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _confidenceText(event.confidence),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Icon(
                              Icons.chevron_right,
                              color: Colors.grey,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class FallEventPhotoPage extends StatelessWidget {
  const FallEventPhotoPage({
    super.key,
    required this.event,
  });

  final FallEvent event;

  String _formatTime(DateTime? time) {
    if (time == null) {
      return '時間同步中...';
    }

    final DateTime local = time.toLocal();

    final String year = local.year.toString().padLeft(4, '0');
    final String month = local.month.toString().padLeft(2, '0');
    final String day = local.day.toString().padLeft(2, '0');
    final String hour = local.hour.toString().padLeft(2, '0');
    final String minute = local.minute.toString().padLeft(2, '0');
    final String second = local.second.toString().padLeft(2, '0');

    return '$year/$month/$day $hour:$minute:$second';
  }

  Widget _buildSnapshot(BuildContext context) {
    final String? url = event.snapshotUrl;

    if (url == null || url.trim().isEmpty) {
      return Container(
        width: double.infinity,
        height: 260,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.image_not_supported_outlined,
              size: 52,
              color: Colors.grey,
            ),
            SizedBox(height: 10),
            Text(
              '這筆紀錄沒有跌倒照片',
              style: TextStyle(fontSize: 16),
            ),
          ],
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: InteractiveViewer(
        minScale: 1,
        maxScale: 4,
        child: Image.network(
          url,
          width: double.infinity,
          fit: BoxFit.contain,
          loadingBuilder: (
              context,
              child,
              loadingProgress,
              ) {
            if (loadingProgress == null) {
              return child;
            }

            return Container(
              height: 280,
              alignment: Alignment.center,
              color: Colors.grey.shade100,
              child: const CircularProgressIndicator(),
            );
          },
          errorBuilder: (
              context,
              error,
              stackTrace,
              ) {
            return Container(
              width: double.infinity,
              height: 260,
              alignment: Alignment.center,
              color: Colors.grey.shade100,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.broken_image_outlined,
                    size: 52,
                    color: Colors.grey,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '跌倒照片載入失敗',
                    style: TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      url,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildGptAnalysisCard() {
    final Map<String, dynamic>? analysis = event.geminiAnalysis;

    if (analysis == null || analysis.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.auto_awesome_outlined,
                size: 24,
                color: Colors.grey,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '此筆事件目前尚無 GPT AI 分析結果',
                  style: TextStyle(
                    fontSize: 15,
                    color: Colors.grey.shade700,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    String readValue(
        String key, [
          List<String> aliases = const <String>[],
        ]) {
      final List<String> keys = <String>[
        key,
        ...aliases,
      ];

      for (final String candidate in keys) {
        final dynamic raw = analysis[candidate];

        if (raw == null) {
          continue;
        }

        final String value = raw.toString().trim();

        if (value.isNotEmpty) {
          return value;
        }
      }

      return '';
    }

    final String pose = readValue(
      'pose',
      <String>[
        'person_pose',
        '人物姿勢',
      ],
    );

    final String groundRelation = readValue(
      'ground_relation',
      <String>[
        'groundRelation',
        '地面關係',
      ],
    );

    final String suspectedFall = readValue(
      'suspected_fall',
      <String>[
        'suspectedFall',
        '疑似倒地',
      ],
    );

    final String aiConfidence = readValue(
      'ai_confidence',
      <String>[
        'aiConfidence',
        'AI參考信心度',
        'AI 參考信心度',
      ],
    );

    final String reason = readValue(
      'reason',
      <String>[
        '判斷依據',
      ],
    );

    final String limitation = readValue(
      'limitation',
      <String>[
        'limitations',
        '畫面限制',
      ],
    );

    final String summary = readValue(
      'summary',
      <String>[
        'event_summary',
        '事件摘要',
      ],
    );

    final String model = readValue(
      'model',
      <String>[
        'gpt_model',
        'openai_model',
        '模型',
      ],
    );

    Widget buildSection(
        String title,
        String value, {
          bool boldValue = false,
        }) {
      if (value.isEmpty) {
        return const SizedBox.shrink();
      }

      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: RichText(
          text: TextSpan(
            style: const TextStyle(
              fontSize: 16,
              color: Colors.black87,
              height: 1.5,
            ),
            children: [
              TextSpan(
                text: '$title：',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              TextSpan(
                text: value,
                style: TextStyle(
                  fontWeight:
                  boldValue ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      );
    }

    String confidenceText = aiConfidence;

    if (confidenceText.isNotEmpty &&
        !confidenceText.contains('%')) {
      confidenceText = '$confidenceText%';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.auto_awesome,
                  size: 24,
                  color: Colors.deepPurple,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'GPT AI 影像分析',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            buildSection(
              'AI 模型',
              model,
            ),
            buildSection(
              '人物姿勢',
              pose,
            ),
            buildSection(
              '地面關係',
              groundRelation,
            ),
            buildSection(
              '疑似倒地',
              suspectedFall,
            ),
            buildSection(
              'AI 參考信心度',
              confidenceText,
            ),
            buildSection(
              '判斷依據',
              reason,
            ),
            buildSection(
              '畫面限制',
              limitation,
            ),
            if (summary.isNotEmpty)
              const Divider(height: 28),
            buildSection(
              '事件摘要',
              summary,
              boldValue: true,
            ),
            const SizedBox(height: 2),
            Text(
              '⚠ GPT AI 單張影像分析僅供現場確認參考，不能取代實際現場確認。',
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade700,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('跌倒事件照片'),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: Colors.deepOrange,
                        foregroundColor: Colors.white,
                        child: Transform.rotate(
                          angle: 0.55,
                          child: const Icon(
                            Icons.directions_run_rounded,
                            size: 30,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              event.status,
                              style: const TextStyle(
                                color: Colors.deepOrange,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _formatTime(event.detectedAt),
                              style: const TextStyle(
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '動作：${event.action}',
                              style: const TextStyle(
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    '跌倒現場畫面',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _buildSnapshot(context),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _buildGptAnalysisCard(),
        ],
      ),
    );
  }
}
