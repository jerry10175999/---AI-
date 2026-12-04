import 'package:flutter/material.dart';

class StatusCard extends StatelessWidget {
  final bool backendOnline;
  final bool monitoring;
  final int fallCount;

  const StatusCard({
    super.key,
    required this.backendOnline,
    required this.monitoring,
    required this.fallCount,
  });

  @override
  Widget build(BuildContext context) {
    late final IconData mainIcon;
    late final Color mainColor;
    late final String title;
    late final String connectionText;
    late final Color connectionColor;

    if (!backendOnline) {
      mainIcon = Icons.cloud_off_rounded;
      mainColor = Colors.red;
      title = '系統連線異常';
      connectionText = 'YOLO 後端離線';
      connectionColor = Colors.red;
    } else if (monitoring) {
      mainIcon = Icons.check_circle;
      mainColor = Colors.green;
      title = '系統運作正常';
      connectionText = 'YOLO 後端已連線・監控中';
      connectionColor = Colors.green;
    } else {
      mainIcon = Icons.pause_circle_filled_rounded;
      mainColor = Colors.orange;
      title = '系統待命中';
      connectionText = 'YOLO 後端已連線・監控已關閉';
      connectionColor = Colors.orange;
    }

    final String eventText = fallCount == 0
        ? '今日尚未偵測到跌倒事件'
        : '今日已偵測 $fallCount 起跌倒事件';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              mainIcon,
              size: 68,
              color: mainColor,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              eventText,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.circle,
                  size: 12,
                  color: connectionColor,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connectionText,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
