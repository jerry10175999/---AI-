import 'package:flutter/material.dart';

class GeminiAnalysisCard extends StatelessWidget {
  final Map<String, dynamic>? analysis;

  const GeminiAnalysisCard({
    super.key,
    required this.analysis,
  });

  @override
  Widget build(BuildContext context) {
    if (analysis == null || analysis!.isEmpty) {
      return const SizedBox.shrink();
    }

    final data = analysis!;

    final pose = data['pose']?.toString() ?? '';
    final groundRelation =
        data['ground_relation']?.toString() ?? '';
    final suspectedFall =
        data['suspected_fall']?.toString() ?? '';
    final aiConfidence =
        data['ai_confidence']?.toString() ?? '';
    final reason =
        data['reason']?.toString() ?? '';
    final limitation =
        data['limitation']?.toString() ?? '';
    final summary =
        data['summary']?.toString() ?? '';

    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 10,
      ),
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
                ),
                SizedBox(width: 8),
                Text(
                  'Gemini AI 影像分析',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),

            _buildSection(
              '人物姿勢',
              pose,
            ),

            _buildSection(
              '地面關係',
              groundRelation,
            ),

            if (suspectedFall.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(
                  bottom: 14,
                ),
                child: Text(
                  '疑似倒地：$suspectedFall',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

            if (aiConfidence.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(
                  bottom: 14,
                ),
                child: Text(
                  'AI 參考信心度：$aiConfidence%',
                  style: const TextStyle(
                    fontSize: 16,
                  ),
                ),
              ),

            _buildSection(
              '判斷依據',
              reason,
            ),

            _buildSection(
              '畫面限制',
              limitation,
            ),

            const Divider(),

            _buildSection(
              '事件摘要',
              summary,
              bold: true,
            ),

            const SizedBox(height: 6),

            const Text(
              '⚠ AI 單張影像分析僅供現場確認參考，不能證明實際跌倒過程或人員健康狀況。',
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _buildSection(
      String title,
      String text, {
        bool bold = false,
      }) {
    if (text.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(
        bottom: 14,
      ),
      child: Text.rich(
        TextSpan(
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
              text: text,
              style: TextStyle(
                fontWeight: bold
                    ? FontWeight.bold
                    : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}