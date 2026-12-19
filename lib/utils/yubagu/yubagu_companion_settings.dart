import 'package:PiliPlus/utils/yubagu/filter_config.dart';
import 'package:flutter/services.dart';

class YubaguCompanionSettings {
  const YubaguCompanionSettings({
    required this.enabled,
    required this.detectionMode,
    required this.subReplyMode,
    required this.protectPinned,
    required this.heuristicThreshold,
    required this.highLikeProtect,
    required this.aiThreshold,
    required this.aiGrayMinScore,
    required this.aiMinLength,
    required this.accountRiskEnabled,
    required this.blockedUserIds,
  });

  final bool enabled;
  final YubaguDetectionMode detectionMode;
  final SubReplyMode subReplyMode;
  final bool protectPinned;
  final double heuristicThreshold;
  final int highLikeProtect;
  final double aiThreshold;
  final double aiGrayMinScore;
  final int aiMinLength;
  final bool accountRiskEnabled;
  final Set<int> blockedUserIds;

  FilterConfig toFilterConfig() {
    return FilterConfig(
      enabled: enabled,
      detectionMode: detectionMode,
      subReplyMode: subReplyMode,
      protectPinned: protectPinned,
      heuristicThreshold: heuristicThreshold,
      highLikeProtect: highLikeProtect,
      aiThreshold: aiThreshold,
      aiGrayMinScore: aiGrayMinScore,
      aiMinLength: aiMinLength,
      accountRiskEnabled: accountRiskEnabled,
      blockedUserIds: blockedUserIds,
    );
  }

  static YubaguCompanionSettings? fromMap(Map<dynamic, dynamic>? raw) {
    if (raw == null || raw['ready'] != true) return null;
    return YubaguCompanionSettings(
      enabled: raw['enabled'] == true,
      detectionMode: switch (raw['detection_mode']) {
        'heuristic' => YubaguDetectionMode.heuristicOnly,
        'ai' => YubaguDetectionMode.aiOnly,
        _ => YubaguDetectionMode.hybrid,
      },
      subReplyMode: switch (raw['sub_reply_mode']) {
        'whole' => SubReplyMode.whole,
        'none' => SubReplyMode.none,
        _ => SubReplyMode.only,
      },
      protectPinned: raw['protect_pinned'] != false,
      heuristicThreshold: (raw['heuristic_threshold'] as num?)?.toDouble() ?? 3.0,
      highLikeProtect: (raw['high_like_protect'] as num?)?.toInt() ?? 200,
      aiThreshold: (raw['ai_threshold'] as num?)?.toDouble() ?? 0.75,
      aiGrayMinScore: (raw['ai_gray_min_score'] as num?)?.toDouble() ?? -1.8,
      aiMinLength: (raw['ai_min_length'] as num?)?.toInt() ?? 6,
      accountRiskEnabled: raw['account_risk_enabled'] != false,
      blockedUserIds: {
        for (final item in (raw['blocked_uids'] as List<dynamic>? ?? const []))
          if (item is num && item.toInt() > 0) item.toInt(),
      },
    );
  }

  static const _channel = MethodChannel('com.example.piliplus/yubagu_ai');
  static YubaguCompanionSettings? last;

  static Future<YubaguCompanionSettings?> fetch() async {
    try {
      final raw = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('getSettings')
          .timeout(const Duration(seconds: 3));
      return last = fromMap(raw);
    } catch (_) {
      return null;
    }
  }
}
