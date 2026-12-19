// Ported from 屏蔽鱼八股 (`io.github.yubagublocker.core`) under GPL-3.0.

class CommentMeta {
  const CommentMeta({
    required this.authorName,
    required this.message,
    this.authorLevel = -1,
    this.likeCount = 0,
    this.isSenior = false,
    this.authorMid = 0,
  });

  final String authorName;
  final String message;
  final int authorLevel;
  final int likeCount;
  final bool isSenior;
  final int authorMid;
}

class ScoreHit {
  const ScoreHit(this.label, this.delta);

  final String label;
  final double delta;
}

class HeuristicScoreResult {
  const HeuristicScoreResult({
    required this.totalScore,
    required this.textOnlyScore,
    required this.hits,
  });

  final double totalScore;
  final double textOnlyScore;
  final List<ScoreHit> hits;
}

enum MatchReason {
  none,
  markedAiUser,
  heuristicScore,
  localAiModel,
}

class EvaluationResult {
  const EvaluationResult({
    required this.blocked,
    required this.reason,
    this.heuristicScore = 0,
    this.scoreHits = const [],
    this.inAiGrayZone = false,
    this.aiProbability,
  });

  final bool blocked;
  final MatchReason reason;
  final double heuristicScore;
  final List<ScoreHit> scoreHits;
  final bool inAiGrayZone;
  final double? aiProbability;

  EvaluationResult copyWith({
    bool? blocked,
    MatchReason? reason,
    double? heuristicScore,
    List<ScoreHit>? scoreHits,
    bool? inAiGrayZone,
    double? aiProbability,
  }) {
    return EvaluationResult(
      blocked: blocked ?? this.blocked,
      reason: reason ?? this.reason,
      heuristicScore: heuristicScore ?? this.heuristicScore,
      scoreHits: scoreHits ?? this.scoreHits,
      inAiGrayZone: inAiGrayZone ?? this.inAiGrayZone,
      aiProbability: aiProbability ?? this.aiProbability,
    );
  }
}

class AccountRiskResult {
  const AccountRiskResult({
    required this.nameTier,
    required this.logOddsDelta,
    required this.isPriorityReview,
    required this.hits,
  });

  final AuthorNameTier nameTier;
  final double logOddsDelta;
  final bool isPriorityReview;
  final List<ScoreHit> hits;
}

enum AuthorNameTier { normal, mildFish, defaultBili, strongFish }
