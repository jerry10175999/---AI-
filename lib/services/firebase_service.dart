import 'package:cloud_firestore/cloud_firestore.dart';

class FallEvent {
  final String id;
  final String action;
  final String status;
  final double confidence;
  final DateTime? detectedAt;
  final String? snapshotUrl;
  final bool notificationSent;

  // AI 影像分析資料（優先讀 GPT；保留 Gemini 相容）
  final Map<String, dynamic>? geminiAnalysis;

  const FallEvent({
    required this.id,
    required this.action,
    required this.status,
    required this.confidence,
    required this.detectedAt,
    required this.snapshotUrl,
    required this.notificationSent,
    required this.geminiAnalysis,
  });

  factory FallEvent.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> document,
      ) {
    final data = document.data() ?? <String, dynamic>{};

    // confidence
    final rawConfidence = data['confidence'];

    double confidence = 0.0;

    if (rawConfidence is num) {
      confidence = rawConfidence.toDouble();
    } else if (rawConfidence is String) {
      confidence = double.tryParse(rawConfidence) ?? 0.0;
    }

    // detected_at
    final rawDetectedAt = data['detected_at'];

    DateTime? detectedAt;

    if (rawDetectedAt is Timestamp) {
      detectedAt = rawDetectedAt.toDate();
    } else if (rawDetectedAt is DateTime) {
      detectedAt = rawDetectedAt;
    } else if (rawDetectedAt is String) {
      detectedAt = DateTime.tryParse(rawDetectedAt);
    }

    // snapshot_url
    final rawSnapshotUrl = data['snapshot_url'];

    String? snapshotUrl;

    if (rawSnapshotUrl != null) {
      final value = rawSnapshotUrl.toString().trim();

      if (value.isNotEmpty) {
        snapshotUrl = value;
      }
    }

    // =========================================================
    // GPT / AI 影像分析
    //
    // 優先順序：
    // 1. gpt_analysis / openai_analysis / ai_analysis Map
    // 2. gpt_* 平面欄位
    // 3. openai_* 平面欄位
    // 4. 舊 gemini_* 欄位（保留舊資料可讀）
    // =========================================================

    Map<String, dynamic>? geminiAnalysis;

    Map<String, dynamic>? _asStringDynamicMap(dynamic raw) {
      if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
      return null;
    }

    String _firstValue(List<dynamic> values) {
      for (final dynamic raw in values) {
        if (raw == null) continue;
        final String value = raw.toString().trim();
        if (value.isNotEmpty) return value;
      }
      return '';
    }

    geminiAnalysis =
        _asStringDynamicMap(data['gpt_analysis']) ??
            _asStringDynamicMap(data['openai_analysis']) ??
            _asStringDynamicMap(data['ai_analysis']);

    final bool hasGptData =
        data['gpt_status'] == 'completed' ||
            data['gpt_posture'] != null ||
            data['gpt_summary'] != null ||
            data['openai_status'] == 'completed' ||
            data['openai_posture'] != null ||
            data['openai_summary'] != null;

    if (geminiAnalysis == null && hasGptData) {
      geminiAnalysis = <String, dynamic>{
        'pose': _firstValue([data['gpt_posture'], data['openai_posture'], data['posture']]),
        'ground_relation': _firstValue([data['gpt_ground_relation'], data['openai_ground_relation'], data['ground_relation']]),
        'suspected_fall': _firstValue([data['gpt_fall_support'], data['openai_fall_support'], data['fall_support']]),
        'ai_confidence': _firstValue([data['gpt_confidence'], data['openai_confidence'], data['ai_confidence']]),
        'reason': _firstValue([data['gpt_confidence_reason'], data['openai_confidence_reason'], data['confidence_reason'], data['reason']]),
        'limitation': _firstValue([data['gpt_limitations'], data['openai_limitations'], data['limitations'], data['limitation']]),
        'summary': _firstValue([data['gpt_summary'], data['openai_summary'], data['summary']]),
        'model': _firstValue([data['gpt_model'], data['openai_model'], data['model']]),
      };
    }

    if (geminiAnalysis == null) {
      geminiAnalysis = _asStringDynamicMap(data['gemini_analysis']);

      final bool hasGeminiData =
          data['gemini_status'] == 'completed' ||
              data['gemini_posture'] != null ||
              data['gemini_summary'] != null;

      if (geminiAnalysis == null && hasGeminiData) {
        geminiAnalysis = <String, dynamic>{
          'pose': data['gemini_posture'] ?? '',
          'ground_relation': data['gemini_ground_relation'] ?? '',
          'suspected_fall': data['gemini_fall_support'] ?? '',
          'ai_confidence': data['gemini_confidence'] ?? '',
          'reason': data['gemini_confidence_reason'] ?? '',
          'limitation': data['gemini_limitations'] ?? '',
          'summary': data['gemini_summary'] ?? '',
          'model': data['gemini_model'] ?? '',
        };
      }
    }


    return FallEvent(
      id: document.id,
      action: (data['action'] ?? 'falling').toString(),
      status: (data['status'] ?? 'FALL_CONFIRMED').toString(),
      confidence: confidence,
      detectedAt: detectedAt,
      snapshotUrl: snapshotUrl,
      notificationSent: data['notification_sent'] == true,
      geminiAnalysis: geminiAnalysis,
    );
  }
}

class FirebaseService {
  FirebaseService._();

  static final FirebaseService instance = FirebaseService._();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _detectionEvents {
    return _firestore.collection('detection_events');
  }

  /// 即時監聽 Firestore 裡的跌倒事件
  Stream<List<FallEvent>> watchFallEvents({
    int limit = 50,
  }) {
    return _detectionEvents
        .orderBy(
      'detected_at',
      descending: true,
    )
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map(
            (document) => FallEvent.fromFirestore(document),
      )
          .toList();
    });
  }

  /// 取得最新一筆跌倒事件
  Stream<FallEvent?> watchLatestFallEvent() {
    return _detectionEvents
        .orderBy(
      'detected_at',
      descending: true,
    )
        .limit(1)
        .snapshots()
        .map((snapshot) {
      if (snapshot.docs.isEmpty) {
        return null;
      }

      return FallEvent.fromFirestore(
        snapshot.docs.first,
      );
    });
  }

  /// Flutter 測試用：
  /// 手動建立一筆 FALL_CONFIRMED
  Future<void> createTestFallEvent() async {
    await _detectionEvents.add({
      'action': 'falling',
      'status': 'FALL_CONFIRMED',
      'confidence': 0.95,
      'detected_at': FieldValue.serverTimestamp(),
      'snapshot_url': null,
      'notification_sent': false,
      'source': 'flutter_test',
      'model': 'TEST',
    });
  }
}
