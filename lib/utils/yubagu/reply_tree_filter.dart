// Ported from 屏蔽鱼八股 (`io.github.yubagublocker.core.ReplyTreeFilter`) under GPL-3.0.

import 'package:PiliPlus/utils/yubagu/account_risk_scorer.dart';
import 'package:PiliPlus/utils/yubagu/ai_reviewer.dart';
import 'package:PiliPlus/utils/yubagu/comment_filter_engine.dart';
import 'package:PiliPlus/utils/yubagu/comment_meta.dart';
import 'package:PiliPlus/utils/yubagu/filter_config.dart';
import 'package:PiliPlus/utils/yubagu/pinned_comment_registry.dart';

abstract interface class ReplyNodeAdapter<T> {
  int idOf(T node);
  int oidOf(T node);
  String authorNameOf(T node);
  String messageOf(T node);
  List<T> subRepliesOf(T node);
  int countOf(T node);
  void updateSubReplies(T node, List<T> kept, int newCount);

  int authorMidOf(T node) => 0;
  int authorLevelOf(T node) => -1;
  int likeCountOf(T node) => 0;
  bool isSeniorOf(T node) => false;

  CommentMeta metaOf(T node) => CommentMeta(
    authorName: authorNameOf(node),
    message: messageOf(node),
    authorLevel: authorLevelOf(node),
    likeCount: likeCountOf(node),
    isSenior: isSeniorOf(node),
    authorMid: authorMidOf(node),
  );
}

class FilterStats {
  const FilterStats({
    required this.removedRoots,
    required this.removedSubs,
    this.aiEvaluated = 0,
    this.aiBlocked = 0,
  });

  final int removedRoots;
  final int removedSubs;
  final int aiEvaluated;
  final int aiBlocked;

  int get totalRemoved => removedRoots + removedSubs;
}

class FilterResult<T> {
  const FilterResult({
    required this.kept,
    required this.changed,
    required this.stats,
    this.blockedIds = const {},
  });

  final List<T> kept;
  final bool changed;
  final FilterStats stats;
  final Set<int> blockedIds;
}

abstract final class ReplyTreeFilter {
  static FilterResult<T> filterMainReplies<T>({
    required List<T> roots,
    required Iterable<int> pinnedRpidsInBatch,
    required int oidHint,
    required CompiledFilter compiled,
    required PinnedCommentRegistry pinnedRegistry,
    required ReplyNodeAdapter<T> adapter,
    YubaguAiBatchScorer? aiScorer,
    Set<int> blockedUids = const {},
    bool mutate = true,
  }) {
    final effectiveOid = oidHint > 0
        ? oidHint
        : (roots.isEmpty ? 0 : adapter.oidOf(roots.first));

    if (pinnedRpidsInBatch.isNotEmpty && effectiveOid > 0) {
      pinnedRegistry.recordPinned(effectiveOid, pinnedRpidsInBatch);
    }

    if (!compiled.config.enabled || roots.isEmpty) {
      return FilterResult(
        kept: roots,
        changed: false,
        stats: const FilterStats(removedRoots: 0, removedSubs: 0),
      );
    }

    final subMode = compiled.config.subReplyMode;
    final protectPinned = compiled.config.protectPinned;
    final hasUidBlocklist =
        blockedUids.isNotEmpty || compiled.config.blockedUserIds.isNotEmpty;

    bool isUidBlocked(T node) {
      if (!hasUidBlocklist) return false;
      final mid = adapter.authorMidOf(node);
      return mid > 0 &&
          (blockedUids.contains(mid) ||
              compiled.config.blockedUserIds.contains(mid));
    }

    final evalMap = Map<T, EvaluationResult>.identity();
    final grayNodes = <T>[];
    final grayInputs = <String>[];
    final blockedIds = <int>{};

    void stage1(T node) {
      if (isUidBlocked(node)) {
        evalMap[node] = const EvaluationResult(
          blocked: true,
          reason: MatchReason.markedAiUser,
        );
        return;
      }
      final meta = adapter.metaOf(node);
      final res = compiled.evaluateDetailed(meta);
      evalMap[node] = res;
      if (!res.blocked && res.inAiGrayZone && aiScorer != null) {
        grayNodes.add(node);
        grayInputs.add(CommentFilterEngine.formatAiInput(meta));
      }
    }

    for (final root in roots) {
      if (isUidBlocked(root)) {
        evalMap[root] = const EvaluationResult(
          blocked: true,
          reason: MatchReason.markedAiUser,
        );
        continue;
      }
      final rpid = adapter.idOf(root);
      final nodeOid = adapter.oidOf(root) > 0 ? adapter.oidOf(root) : effectiveOid;
      if (protectPinned && pinnedRegistry.isPinned(nodeOid, rpid)) {
        if (hasUidBlocklist) {
          for (final sub in adapter.subRepliesOf(root)) {
            if (isUidBlocked(sub)) {
              evalMap[sub] = const EvaluationResult(
                blocked: true,
                reason: MatchReason.markedAiUser,
              );
            }
          }
        }
        continue;
      }
      stage1(root);
      if (evalMap[root]?.blocked == true) continue;
      if (subMode != SubReplyMode.none) {
        for (final sub in adapter.subRepliesOf(root)) {
          stage1(sub);
        }
      } else if (hasUidBlocklist) {
        for (final sub in adapter.subRepliesOf(root)) {
          if (isUidBlocked(sub)) {
            evalMap[sub] = const EvaluationResult(
              blocked: true,
              reason: MatchReason.markedAiUser,
            );
          }
        }
      }
    }

    var aiEvaluated = 0;
    var aiBlocked = 0;
    if (grayInputs.isNotEmpty && aiScorer != null) {
      List<double>? probs;
      try {
        probs = aiScorer(grayInputs);
      } catch (_) {
        probs = null;
      }
      if (probs != null && probs.length == grayNodes.length) {
        aiEvaluated = probs.length;
        final threshold = compiled.config.aiThreshold;
        final useAccountRisk = compiled.config.accountRiskEnabled;
        for (var i = 0; i < grayNodes.length; i++) {
          final textProb = probs[i];
          final finalProb = useAccountRisk
              ? AccountRiskScorer.fuseWithAiProbability(
                  textProb,
                  AccountRiskScorer.evaluate(adapter.metaOf(grayNodes[i])),
                )
              : textProb;
          if (finalProb >= threshold) {
            final prev = evalMap[grayNodes[i]];
            evalMap[grayNodes[i]] =
                (prev ??
                        const EvaluationResult(
                          blocked: false,
                          reason: MatchReason.none,
                        ))
                    .copyWith(
                      blocked: true,
                      reason: MatchReason.localAiModel,
                      aiProbability: finalProb,
                    );
            aiBlocked++;
          }
        }
      }
    }

    final kept = <T>[];
    var removedRoots = 0;
    var removedSubs = 0;
    var changed = false;

    for (final root in roots) {
      final rootUidBlocked = isUidBlocked(root);
      final rpid = adapter.idOf(root);
      final nodeOid = adapter.oidOf(root) > 0 ? adapter.oidOf(root) : effectiveOid;
      final isPinnedProtected =
          !rootUidBlocked &&
          protectPinned &&
          pinnedRegistry.isPinned(nodeOid, rpid);

      final rootHit =
          rootUidBlocked ||
          (!isPinnedProtected && evalMap[root]?.blocked == true);
      final subs = adapter.subRepliesOf(root);
      if (rootHit) {
        blockedIds.add(rpid);
        for (final sub in subs) {
          blockedIds.add(adapter.idOf(sub));
        }
        removedRoots++;
        removedSubs += adapter.countOf(root) > subs.length
            ? adapter.countOf(root)
            : subs.length;
        changed = true;
        if (mutate) continue;
        kept.add(root);
        continue;
      }

      if (subs.isEmpty || (subMode == SubReplyMode.none && !hasUidBlocklist)) {
        kept.add(root);
        continue;
      }

      final keptSubs = <T>[];
      var hitSubCount = 0;
      for (final sub in subs) {
        if (evalMap[sub]?.blocked == true) {
          hitSubCount++;
          blockedIds.add(adapter.idOf(sub));
        } else {
          keptSubs.add(sub);
        }
      }

      if (hitSubCount == 0) {
        kept.add(root);
        continue;
      }

      if (!isPinnedProtected && subMode == SubReplyMode.whole) {
        blockedIds.add(rpid);
        for (final sub in subs) {
          blockedIds.add(adapter.idOf(sub));
        }
        removedRoots++;
        removedSubs += adapter.countOf(root) > subs.length
            ? adapter.countOf(root)
            : subs.length;
        changed = true;
        if (mutate) continue;
        kept.add(root);
        continue;
      }

      if (mutate) {
        final oldCount = adapter.countOf(root);
        final newCount = oldCount - hitSubCount < 0 ? 0 : oldCount - hitSubCount;
        adapter.updateSubReplies(root, keptSubs, newCount);
      }
      removedSubs += hitSubCount;
      changed = true;
      kept.add(root);
    }

    return FilterResult(
      kept: mutate ? (changed ? kept : roots) : roots,
      changed: changed,
      stats: FilterStats(
        removedRoots: removedRoots,
        removedSubs: removedSubs,
        aiEvaluated: aiEvaluated,
        aiBlocked: aiBlocked,
      ),
      blockedIds: blockedIds,
    );
  }

  static FilterResult<T> filterSubReplies<T>({
    required List<T> replies,
    required CompiledFilter compiled,
    required ReplyNodeAdapter<T> adapter,
    YubaguAiBatchScorer? aiScorer,
    Set<int> blockedUids = const {},
    bool mutate = true,
  }) {
    final hasUidBlocklist =
        blockedUids.isNotEmpty || compiled.config.blockedUserIds.isNotEmpty;
    if (!compiled.config.enabled || replies.isEmpty) {
      return FilterResult(
        kept: replies,
        changed: false,
        stats: const FilterStats(removedRoots: 0, removedSubs: 0),
      );
    }
    final subNone = compiled.config.subReplyMode == SubReplyMode.none;
    if (subNone && !hasUidBlocklist) {
      return FilterResult(
        kept: replies,
        changed: false,
        stats: const FilterStats(removedRoots: 0, removedSubs: 0),
      );
    }

    final blockedFlags = List<bool>.filled(replies.length, false);
    final grayIndices = <int>[];
    final grayInputs = <String>[];
    final blockedIds = <int>{};

    for (var i = 0; i < replies.length; i++) {
      final mid = adapter.authorMidOf(replies[i]);
      if (hasUidBlocklist &&
          mid > 0 &&
          (blockedUids.contains(mid) ||
              compiled.config.blockedUserIds.contains(mid))) {
        blockedFlags[i] = true;
        continue;
      }
      if (subNone) continue;
      final meta = adapter.metaOf(replies[i]);
      final res = compiled.evaluateDetailed(meta);
      if (res.blocked) {
        blockedFlags[i] = true;
      } else if (res.inAiGrayZone && aiScorer != null) {
        grayIndices.add(i);
        grayInputs.add(CommentFilterEngine.formatAiInput(meta));
      }
    }

    var aiEvaluated = 0;
    var aiBlocked = 0;
    if (grayInputs.isNotEmpty && aiScorer != null) {
      List<double>? probs;
      try {
        probs = aiScorer(grayInputs);
      } catch (_) {
        probs = null;
      }
      if (probs != null && probs.length == grayIndices.length) {
        aiEvaluated = probs.length;
        final threshold = compiled.config.aiThreshold;
        final useAccountRisk = compiled.config.accountRiskEnabled;
        for (var j = 0; j < grayIndices.length; j++) {
          final idx = grayIndices[j];
          final textProb = probs[j];
          final finalProb = useAccountRisk
              ? AccountRiskScorer.fuseWithAiProbability(
                  textProb,
                  AccountRiskScorer.evaluate(adapter.metaOf(replies[idx])),
                )
              : textProb;
          if (finalProb >= threshold) {
            blockedFlags[idx] = true;
            aiBlocked++;
          }
        }
      }
    }

    final kept = <T>[];
    var removed = 0;
    for (var i = 0; i < replies.length; i++) {
      if (blockedFlags[i]) {
        removed++;
        blockedIds.add(adapter.idOf(replies[i]));
        if (!mutate) kept.add(replies[i]);
      } else {
        kept.add(replies[i]);
      }
    }

    final changed = removed > 0;
    return FilterResult(
      kept: mutate ? (changed ? kept : replies) : replies,
      changed: changed,
      stats: FilterStats(
        removedRoots: 0,
        removedSubs: removed,
        aiEvaluated: aiEvaluated,
        aiBlocked: aiBlocked,
      ),
      blockedIds: blockedIds,
    );
  }
}
