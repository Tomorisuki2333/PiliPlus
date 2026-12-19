// Ported from 屏蔽鱼八股 (`io.github.yubagublocker.core`) under GPL-3.0.

import 'dart:io' show Platform;

import 'package:PiliPlus/models/common/enum_with_label.dart';

enum YubaguPreset implements EnumWithLabel {
  conservative(4.5, '保守'),
  balanced(3.0, '均衡'),
  strict(2.0, '严格');

  const YubaguPreset(this.threshold, this.label);

  final double threshold;
  @override
  final String label;
}

enum YubaguHandleMode implements EnumWithLabel {
  hide('直接隐藏'),
  fold('折叠显示');

  const YubaguHandleMode(this.label);

  @override
  final String label;
}

enum YubaguAiMode implements EnumWithLabel {
  rulesOnly('仅使用规则引擎'),
  companionApp('使用“屏蔽鱼八股”应用'),
  downloadedModel('使用应用内置模型');

  const YubaguAiMode(this.label);

  @override
  final String label;

  static bool get supportsCompanionApp => Platform.isAndroid;

  static List<YubaguAiMode> get available => [
    for (final mode in values)
      if (supportsCompanionApp || mode != companionApp) mode,
  ];

  static YubaguAiMode get defaultMode =>
      supportsCompanionApp ? companionApp : rulesOnly;

  YubaguAiMode get resolved =>
      !supportsCompanionApp && this == companionApp ? rulesOnly : this;
}

enum YubaguModelMirror implements EnumWithLabel {
  github('GitHub 直连'),
  ghProxy('gh-proxy 镜像');

  const YubaguModelMirror(this.label);

  @override
  final String label;
}

enum SubReplyMode { only, whole, none }

enum YubaguDetectionMode { hybrid, heuristicOnly, aiOnly }

class FilterConfig {
  const FilterConfig({
    this.enabled = true,
    this.detectionMode = YubaguDetectionMode.heuristicOnly,
    this.subReplyMode = SubReplyMode.only,
    this.protectPinned = true,
    this.heuristicThreshold = 3.0,
    this.highLikeProtect = 200,
    this.aiThreshold = 0.75,
    this.aiGrayMinScore = -1.8,
    this.aiMinLength = 6,
    this.accountRiskEnabled = true,
    this.blockedUserIds = const {},
  });

  factory FilterConfig.fromStrength(
    int strength, {
    Set<int> blockedUserIds = const {},
    SubReplyMode subReplyMode = SubReplyMode.only,
  }) {
    final value = strength.clamp(0, 100);
    return FilterConfig(
      detectionMode: YubaguDetectionMode.hybrid,
      subReplyMode: subReplyMode,
      heuristicThreshold: 1.5 + (value / 100) * 6.5,
      aiThreshold: value / 100,
      accountRiskEnabled: true,
      blockedUserIds: blockedUserIds,
    ).normalized();
  }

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

  FilterConfig copyWith({
    bool? enabled,
    YubaguDetectionMode? detectionMode,
    SubReplyMode? subReplyMode,
    bool? protectPinned,
    double? heuristicThreshold,
    int? highLikeProtect,
    double? aiThreshold,
    double? aiGrayMinScore,
    int? aiMinLength,
    bool? accountRiskEnabled,
    Set<int>? blockedUserIds,
  }) {
    return FilterConfig(
      enabled: enabled ?? this.enabled,
      detectionMode: detectionMode ?? this.detectionMode,
      subReplyMode: subReplyMode ?? this.subReplyMode,
      protectPinned: protectPinned ?? this.protectPinned,
      heuristicThreshold: heuristicThreshold ?? this.heuristicThreshold,
      highLikeProtect: highLikeProtect ?? this.highLikeProtect,
      aiThreshold: aiThreshold ?? this.aiThreshold,
      aiGrayMinScore: aiGrayMinScore ?? this.aiGrayMinScore,
      aiMinLength: aiMinLength ?? this.aiMinLength,
      accountRiskEnabled: accountRiskEnabled ?? this.accountRiskEnabled,
      blockedUserIds: blockedUserIds ?? this.blockedUserIds,
    );
  }

  FilterConfig normalized() {
    return copyWith(
      heuristicThreshold: heuristicThreshold.clamp(1.5, 8.0).toDouble(),
      highLikeProtect: highLikeProtect.clamp(0, 100000).toInt(),
      aiThreshold: aiThreshold.clamp(0.45, 0.98).toDouble(),
      aiGrayMinScore: aiGrayMinScore.clamp(-4.0, 6.0).toDouble(),
      aiMinLength: aiMinLength.clamp(4, 120).toInt(),
    );
  }
}
