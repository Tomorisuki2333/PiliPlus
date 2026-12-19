import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/utils/yubagu/ai_reviewer.dart';
import 'package:PiliPlus/utils/yubagu/comment_filter_engine.dart';
import 'package:PiliPlus/utils/yubagu/reply_tree_filter.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_filter_runtime.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_reply_adapter.dart';
import 'package:fixnum/fixnum.dart';

abstract final class YubaguGrpcFilter {
  static const _adapter = YubaguReplyAdapter();

  static Future<void> applyMainList(
    MainListReply response, {
    required int oid,
  }) async {
    if (!YubaguFilterRuntime.enabled) return;
    await YubaguFilterRuntime.syncCompanionSettings();

    final pinned = <int>[];
    void collectTop(ReplyInfo? top, bool present) {
      if (!present || top == null) return;
      pinned.add(top.id.toInt());
    }

    collectTop(response.hasUpTop() ? response.upTop : null, response.hasUpTop());
    collectTop(
      response.hasAdminTop() ? response.adminTop : null,
      response.hasAdminTop(),
    );
    collectTop(
      response.hasVoteTop() ? response.voteTop : null,
      response.hasVoteTop(),
    );
    for (final item in response.topReplies) {
      pinned.add(item.id.toInt());
    }
    for (final item in response.replies) {
      if (item.replyControl.isUpTop) {
        pinned.add(item.id.toInt());
      }
    }

    final compiled = YubaguFilterRuntime.compiled();
    final gray = <String>[];
    if (response.hasUpTop()) {
      gray.addAll(
        _collectRootGray(
          response.upTop,
          oid: oid,
          pinned: pinned,
          compiled: compiled,
        ),
      );
    }
    gray.addAll(
      _collectRootListGray(
        response.replies,
        oid: oid,
        pinned: pinned,
        compiled: compiled,
      ),
    );
    final scorer = await _resolveScorer(gray);

    if (response.hasUpTop()) {
      _applyRoot(
        response.upTop,
        oid: oid,
        pinned: pinned,
        compiled: compiled,
        aiScorer: scorer,
        clearTop: () {
          response.clearUpTop();
        },
      );
    }

    _applyRootList(
      response.replies,
      oid: oid,
      pinned: pinned,
      compiled: compiled,
      aiScorer: scorer,
    );
  }

  static Future<void> applyDetailList(
    DetailListReply response, {
    Map<Int64, ReplyInfo>? removed,
  }) async {
    if (!YubaguFilterRuntime.enabled || !response.hasRoot()) return;
    await YubaguFilterRuntime.syncCompanionSettings();
    await _applySubList(response.root.replies, removed: removed);
  }

  static Future<void> applyDialogList(DialogListReply response) async {
    if (!YubaguFilterRuntime.enabled) return;
    await YubaguFilterRuntime.syncCompanionSettings();
    await _applySubList(response.replies);
  }

  static Future<void> applyFoldList(FoldListResp response) async {
    if (!YubaguFilterRuntime.enabled) return;
    await YubaguFilterRuntime.syncCompanionSettings();
    final compiled = YubaguFilterRuntime.compiled();
    final oid = response.replies.isEmpty ? 0 : response.replies.first.oid.toInt();
    final gray = _collectRootListGray(
      response.replies,
      oid: oid,
      pinned: const [],
      compiled: compiled,
    );
    final scorer = await _resolveScorer(gray);
    _applyRootList(
      response.replies,
      oid: oid,
      pinned: const [],
      compiled: compiled,
      aiScorer: scorer,
    );
  }

  static void _applyRoot(
    ReplyInfo root, {
    required int oid,
    required List<int> pinned,
    required CompiledFilter compiled,
    required YubaguAiBatchScorer? aiScorer,
    required void Function() clearTop,
  }) {
    final result = ReplyTreeFilter.filterMainReplies(
      roots: [root],
      pinnedRpidsInBatch: pinned,
      oidHint: oid,
      compiled: compiled,
      pinnedRegistry: YubaguFilterRuntime.pinnedRegistry,
      adapter: _adapter,
      aiScorer: aiScorer,
      mutate: YubaguFilterRuntime.hideMode,
    );
    if (!result.changed) return;
    if (YubaguFilterRuntime.hideMode) {
      if (result.kept.isEmpty) clearTop();
    } else {
      YubaguFilterRuntime.markFolded(result.blockedIds);
    }
  }

  static void _applyRootList(
    List<ReplyInfo> replies, {
    required int oid,
    required List<int> pinned,
    required CompiledFilter compiled,
    required YubaguAiBatchScorer? aiScorer,
  }) {
    if (replies.isEmpty) return;
    final result = ReplyTreeFilter.filterMainReplies(
      roots: replies,
      pinnedRpidsInBatch: pinned,
      oidHint: oid,
      compiled: compiled,
      pinnedRegistry: YubaguFilterRuntime.pinnedRegistry,
      adapter: _adapter,
      aiScorer: aiScorer,
      mutate: YubaguFilterRuntime.hideMode,
    );
    if (!result.changed) return;
    if (YubaguFilterRuntime.hideMode) {
      replies
        ..clear()
        ..addAll(result.kept);
    } else {
      YubaguFilterRuntime.markFolded(result.blockedIds);
    }
  }

  static Future<void> _applySubList(
    List<ReplyInfo> replies, {
    Map<Int64, ReplyInfo>? removed,
  }) async {
    if (replies.isEmpty) return;
    final compiled = YubaguFilterRuntime.compiled();
    final gray = _collectSubGray(replies, compiled: compiled);
    final scorer = await _resolveScorer(gray);
    final result = ReplyTreeFilter.filterSubReplies(
      replies: replies,
      compiled: compiled,
      adapter: _adapter,
      aiScorer: scorer,
      mutate: YubaguFilterRuntime.hideMode,
    );
    if (!result.changed) return;
    if (YubaguFilterRuntime.hideMode) {
      if (removed != null) {
        for (final item in replies) {
          if (result.blockedIds.contains(item.id.toInt())) {
            removed[item.id] = item;
          }
        }
      }
      replies
        ..clear()
        ..addAll(result.kept);
    } else {
      YubaguFilterRuntime.markFolded(result.blockedIds);
    }
  }

  static List<String> _collectRootGray(
    ReplyInfo root, {
    required int oid,
    required List<int> pinned,
    required CompiledFilter compiled,
  }) {
    return _collectRootListGray(
      [root],
      oid: oid,
      pinned: pinned,
      compiled: compiled,
    );
  }

  static List<String> _collectRootListGray(
    List<ReplyInfo> replies, {
    required int oid,
    required List<int> pinned,
    required CompiledFilter compiled,
  }) {
    if (replies.isEmpty) return const [];
    final inputs = <String>[];
    ReplyTreeFilter.filterMainReplies(
      roots: replies,
      pinnedRpidsInBatch: pinned,
      oidHint: oid,
      compiled: compiled,
      pinnedRegistry: YubaguFilterRuntime.pinnedRegistry,
      adapter: _adapter,
      aiScorer: (batch) {
        inputs.addAll(batch);
        return null;
      },
      mutate: false,
    );
    return inputs;
  }

  static List<String> _collectSubGray(
    List<ReplyInfo> replies, {
    required CompiledFilter compiled,
  }) {
    if (replies.isEmpty) return const [];
    final inputs = <String>[];
    ReplyTreeFilter.filterSubReplies(
      replies: replies,
      compiled: compiled,
      adapter: _adapter,
      aiScorer: (batch) {
        inputs.addAll(batch);
        return null;
      },
      mutate: false,
    );
    return inputs;
  }

  static Future<YubaguAiBatchScorer?> _resolveScorer(List<String> gray) async {
    if (gray.isEmpty) return null;
    final probs = await YubaguFilterRuntime.reviewer.scoreBatch(gray);
    if (probs == null || probs.length != gray.length) return null;
    return _GrayScoreCursor(gray, probs).call;
  }
}

final class _GrayScoreCursor {
  _GrayScoreCursor(this.gray, this.probs);

  final List<String> gray;
  final List<double> probs;
  int offset = 0;

  List<double>? call(List<String> inputs) {
    final start = offset;
    final end = start + inputs.length;
    if (end > probs.length) return null;
    for (var i = 0; i < inputs.length; i++) {
      if (inputs[i] != gray[start + i]) return null;
    }
    final slice = probs.sublist(start, end);
    offset = end;
    return slice;
  }
}
