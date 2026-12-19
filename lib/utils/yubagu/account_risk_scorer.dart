// Ported from 屏蔽鱼八股 (`io.github.yubagublocker.core.AccountRiskScorer`) under GPL-3.0.
// Nickname + level prior. Signature fields are omitted because gRPC Member/MemberV2
// do not expose a personal sign.

import 'dart:math' as math;

import 'package:PiliPlus/utils/yubagu/comment_meta.dart';

abstract final class AccountRiskScorer {
  static final _reStrongFishName = RegExp(
    r'大肥[鱼魚]|肥[鱼魚]|(?:的|家[的之]?|の|de)[小大]?[肥胖傻蠢笨蓝白]?[鱼魚鲸鯨]|[鲸鯨][鱼魚]娘|哦[鲸鯨]|'
    r'(?:白[米]?饭|干饭|摸鱼|token|dsh|deepseek|bot).{0,6}[鱼魚鲸鯨]|[鱼魚鲸鯨].{0,6}(?:白[米]?饭|干饭|token|dsh|deepseek|bot)|'
    r'[鱼魚][鱼魚]|小[鱼魚]|小[鲸鯨]|本[鱼魚鲸鯨]',
    caseSensitive: false,
  );

  static final _reDefaultBiliName = RegExp(
    r'^bili_\d{6,}$',
    caseSensitive: false,
  );
  static final _reMildFishName = RegExp(r'[鱼魚鲸鯨]');

  static AccountRiskResult evaluate(CommentMeta meta) {
    final name = meta.authorName.trim();
    final level = meta.authorLevel;
    final hits = <ScoreHit>[];
    var delta = 0.0;

    final tier = name.isNotEmpty && _reStrongFishName.hasMatch(name)
        ? AuthorNameTier.strongFish
        : name.isNotEmpty && _reDefaultBiliName.hasMatch(name)
        ? AuthorNameTier.defaultBili
        : name.isNotEmpty && _reMildFishName.hasMatch(name)
        ? AuthorNameTier.mildFish
        : AuthorNameTier.normal;

    switch (tier) {
      case AuthorNameTier.strongFish:
        delta += 2.4;
        hits.add(const ScoreHit('强肥鱼特征昵称(重点审核)', 2.4));
      case AuthorNameTier.defaultBili:
        delta += 0.8;
        hits.add(const ScoreHit('默认随机昵称(bili_*)', 0.8));
      case AuthorNameTier.mildFish:
        delta += 0.6;
        hits.add(const ScoreHit('昵称含单字鱼/鲸', 0.6));
      case AuthorNameTier.normal:
        break;
    }

    final suspectName =
        tier == AuthorNameTier.strongFish || tier == AuthorNameTier.defaultBili;
    if (level >= 0 && level <= 2) {
      final lvDelta = suspectName ? 1.6 : 0.35;
      delta += lvDelta;
      hits.add(
        ScoreHit(
          suspectName ? 'Lv$level小号+可疑昵称' : 'Lv$level低等级',
          lvDelta,
        ),
      );
    } else if (level == 3) {
      final lvDelta = suspectName ? 1.2 : 0.15;
      delta += lvDelta;
      hits.add(ScoreHit(suspectName ? 'Lv3+可疑昵称' : 'Lv3账号', lvDelta));
    } else if (level == 5) {
      if (tier == AuthorNameTier.strongFish) {
        delta += 0.2;
        hits.add(const ScoreHit('Lv5+肥鱼昵称(轻微加权)', 0.2));
      } else {
        delta -= 0.6;
        hits.add(const ScoreHit('Lv5真人可信加权', -0.6));
      }
    } else if (level >= 6) {
      if (tier == AuthorNameTier.strongFish) {
        hits.add(const ScoreHit('Lv6但昵称符合肥鱼(不减分)', 0));
      } else {
        delta -= 1.1;
        hits.add(const ScoreHit('Lv6老用户可信保护', -1.1));
      }
    }

    if (meta.isSenior && tier != AuthorNameTier.strongFish) {
      delta -= 0.5;
      hits.add(const ScoreHit('硬核会员保护', -0.5));
    }

    final isPriority =
        tier == AuthorNameTier.strongFish ||
        (tier == AuthorNameTier.defaultBili && level >= 0 && level <= 3);

    return AccountRiskResult(
      nameTier: tier,
      logOddsDelta: delta,
      isPriorityReview: isPriority,
      hits: hits,
    );
  }

  /// Combines pure-text probability with nickname + level prior in log-odds space.
  static double fuseWithAiProbability(double textProb, AccountRiskResult risk) {
    if (risk.logOddsDelta == 0) return textProb.clamp(0.0, 1.0);
    final p = textProb.clamp(0.001, 0.999);
    final logit = math.log(p / (1.0 - p)) + risk.logOddsDelta;
    final fused = 1.0 / (1.0 + math.exp(-logit));
    return fused.clamp(0.0, 1.0);
  }
}
