import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/yubagu/ai_reviewer.dart';
import 'package:PiliPlus/utils/yubagu/comment_filter_engine.dart';
import 'package:PiliPlus/utils/yubagu/filter_config.dart';
import 'package:PiliPlus/utils/yubagu/pinned_comment_registry.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_android_ai_reviewer.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_cloud.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_companion_settings.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_local_ai_reviewer.dart';
import 'package:flutter/foundation.dart';

/// Runtime cache for compiled filters, pinned ids, and folded reply ids.
abstract final class YubaguFilterRuntime {
  static final pinnedRegistry = PinnedCommentRegistry();
  static final foldedIds = <int>{};
  static final revision = ValueNotifier<int>(0);

  static CompiledFilter? _compiled;
  static bool enabled = Pref.enableYubaguFilter;
  static YubaguHandleMode handleMode = Pref.yubaguHandleMode;
  static YubaguAiMode aiMode = Pref.yubaguAiMode;
  static YubaguCompanionSettings? companionSettings;

  static YubaguAiReviewer get reviewer => switch (aiMode) {
    YubaguAiMode.rulesOnly => const YubaguUnavailableAiReviewer(),
    YubaguAiMode.companionApp => YubaguAndroidAiReviewer.instance,
    YubaguAiMode.downloadedModel => YubaguLocalAiReviewer.instance,
  };

  static CompiledFilter compiled() {
    return _compiled ??= CommentFilterEngine.compile(_configFromPref());
  }

  static FilterConfig _configFromPref() {
    if (aiMode == YubaguAiMode.companionApp) {
      final synced = companionSettings?.toFilterConfig();
      if (synced != null) {
        return synced.copyWith(enabled: Pref.enableYubaguFilter);
      }
      return FilterConfig(
        enabled: Pref.enableYubaguFilter,
        detectionMode: YubaguDetectionMode.hybrid,
        accountRiskEnabled: true,
        blockedUserIds: YubaguCloud.effectiveBlockedMids(),
      );
    }
    if (aiMode == YubaguAiMode.downloadedModel) {
      return FilterConfig.fromStrength(
        Pref.yubaguStrength,
        blockedUserIds: YubaguCloud.effectiveBlockedMids(),
        subReplyMode: SubReplyMode.only,
      );
    }
    return FilterConfig(
      enabled: Pref.enableYubaguFilter,
      detectionMode: YubaguDetectionMode.heuristicOnly,
      heuristicThreshold: Pref.yubaguPreset.threshold,
      blockedUserIds: YubaguCloud.effectiveBlockedMids(),
    );
  }

  static Future<void> syncCompanionSettings() async {
    if (aiMode != YubaguAiMode.companionApp) return;
    final next = await YubaguCompanionSettings.fetch();
    if (next == null) return;
    companionSettings = next;
    YubaguCompanionSettings.last = next;
    _compiled = CommentFilterEngine.compile(_configFromPref());
  }

  static void reload() {
    YubaguCloud.onChanged = reload;
    enabled = Pref.enableYubaguFilter;
    aiMode = Pref.yubaguAiMode;
    handleMode = aiMode == YubaguAiMode.companionApp
        ? YubaguHandleMode.hide
        : Pref.yubaguHandleMode;
    if (aiMode != YubaguAiMode.companionApp) {
      companionSettings = null;
    }
    _compiled = CommentFilterEngine.compile(_configFromPref());
    if (!enabled) {
      foldedIds.clear();
    }
    revision.value++;
  }

  static bool isFolded(int rpid) =>
      enabled && handleMode == YubaguHandleMode.fold && foldedIds.contains(rpid);

  static void markFolded(Iterable<int> ids) {
    foldedIds.addAll(ids);
    revision.value++;
  }

  static void unmarkFolded(int rpid) {
    if (foldedIds.remove(rpid)) {
      revision.value++;
    }
  }

  static bool get hideMode => handleMode == YubaguHandleMode.hide;
}
