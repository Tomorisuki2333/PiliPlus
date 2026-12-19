// Ported from 屏蔽鱼八股 (`io.github.yubagublocker.core.CommentFilterEngine`) under GPL-3.0.
// Built-in keyword/username hard-blocking is omitted so phrases such as
// 「我是大肥鱼」 remain allowed on ordinary accounts. Gray-zone comments can be
// reviewed by an optional companion model on Android.

import 'package:PiliPlus/utils/yubagu/account_risk_scorer.dart';
import 'package:PiliPlus/utils/yubagu/comment_meta.dart';
import 'package:PiliPlus/utils/yubagu/filter_config.dart';
import 'package:PiliPlus/utils/yubagu/heuristic_scorer.dart';
import 'package:PiliPlus/utils/yubagu/reply_text.dart';

abstract final class CommentFilterEngine {
  static String formatAiInput(CommentMeta meta) {
    return stripQuotePrefix(meta.message).trim();
  }

  static CompiledFilter compile(FilterConfig config) {
    return CompiledFilter(config.normalized());
  }
}

class CompiledFilter {
  const CompiledFilter(this.config);

  final FilterConfig config;

  EvaluationResult evaluateDetailed(CommentMeta meta) {
    if (!config.enabled) {
      return const EvaluationResult(blocked: false, reason: MatchReason.none);
    }

    if (meta.authorMid > 0 && config.blockedUserIds.contains(meta.authorMid)) {
      return const EvaluationResult(
        blocked: true,
        reason: MatchReason.markedAiUser,
      );
    }

    final scoreRes = HeuristicScorer.score(meta, config);
    final accountRisk = config.accountRiskEnabled
        ? AccountRiskScorer.evaluate(meta)
        : null;
    final priorityReview = accountRisk?.isPriorityReview == true;
    final hits = [
      ...scoreRes.hits,
      if (accountRisk != null) ...accountRisk.hits,
    ];
    final cleanBodyLen = stripQuotePrefix(meta.message).trim().length;

    switch (config.detectionMode) {
      case YubaguDetectionMode.aiOnly:
        return EvaluationResult(
          blocked: false,
          reason: MatchReason.none,
          heuristicScore: scoreRes.totalScore,
          scoreHits: scoreRes.hits,
          inAiGrayZone: cleanBodyLen >= 4,
        );
      case YubaguDetectionMode.hybrid:
        if (scoreRes.totalScore >= config.heuristicThreshold) {
          return EvaluationResult(
            blocked: true,
            reason: MatchReason.heuristicScore,
            heuristicScore: scoreRes.totalScore,
            scoreHits: scoreRes.hits,
          );
        }
        final inGrayZone =
            (priorityReview && cleanBodyLen >= 4) ||
            (cleanBodyLen >= config.aiMinLength &&
                scoreRes.totalScore >= config.aiGrayMinScore);
        return EvaluationResult(
          blocked: false,
          reason: MatchReason.none,
          heuristicScore: scoreRes.totalScore,
          scoreHits: scoreRes.hits,
          inAiGrayZone: inGrayZone,
        );
      case YubaguDetectionMode.heuristicOnly:
        final effectiveScore =
            scoreRes.totalScore +
            (config.accountRiskEnabled && priorityReview ? 1.5 : 0);
        if (effectiveScore >= config.heuristicThreshold) {
          return EvaluationResult(
            blocked: true,
            reason: MatchReason.heuristicScore,
            heuristicScore: effectiveScore,
            scoreHits: hits,
          );
        }
        return EvaluationResult(
          blocked: false,
          reason: MatchReason.none,
          heuristicScore: effectiveScore,
          scoreHits: hits,
        );
    }
  }

  bool isBlocked(CommentMeta meta) => evaluateDetailed(meta).blocked;
}
