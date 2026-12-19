import 'dart:io' show Platform;

import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/slider_dialog.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/yubagu/filter_config.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_cloud.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_filter_runtime.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_model_store.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicator;

List<SettingsModel> get replySettings => [
  const SwitchModel(
    title: '显示视频评论',
    leading: Icon(MdiIcons.commentTextOutline),
    setKey: SettingBoxKey.showVideoReply,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '显示番剧评论',
    leading: Icon(MdiIcons.commentTextOutline),
    setKey: SettingBoxKey.showBangumiReply,
    defaultVal: true,
  ),
  NormalModel(
    title: '评论折叠行数',
    subtitle: '0行为不折叠',
    leading: const Icon(Icons.compress),
    getTrailing: (theme) => Text(
      '${ReplyItemGrpc.replyLengthLimit}行',
      style: theme.textTheme.titleSmall,
    ),
    onTap: _showReplyLengthDialog,
  ),
  const SwitchModel(
    title: '记录评论',
    leading: Icon(Icons.message_outlined),
    setKey: SettingBoxKey.saveReply,
    defaultVal: true,
    needReboot: true,
  ),
  const SwitchModel(
    title: '发评反诈',
    subtitle: '发送评论后检查评论是否可见',
    leading: Icon(CustomIcons.shield_reply),
    setKey: SettingBoxKey.enableCommAntifraud,
    defaultVal: false,
  ),
  if (Platform.isAndroid)
    const SwitchModel(
      title: '使用「哔哩发评反诈」检查评论',
      leading: Icon(
        FontAwesomeIcons.b,
        size: 22,
      ),
      setKey: SettingBoxKey.biliSendCommAntifraud,
      defaultVal: false,
    ),
  SwitchModel(
    title: '屏蔽带货评论',
    leading: const Icon(CustomIcons.shopping_bag_not_interested),
    setKey: SettingBoxKey.antiGoodsReply,
    defaultVal: false,
    onChanged: (value) => ReplyGrpc.antiGoodsReply = value,
  ),
  const NormalModel(
    title: '屏蔽评论@数量',
    getSubtitle: _replyAtBlockSubtitle,
    leading: Icon(Icons.pin_outlined),
    onTap: _showReplyAtBlockDialog,
  ),
  const SwitchModel(
    title: '屏蔽只包含@的评论',
    leading: Icon(Icons.alternate_email),
    setKey: SettingBoxKey.blockAtOnlyReply,
    onChanged: _onBlockAtOnlyReplyChanged,
  ),
  const SwitchModel(
    title: '屏蔽复制简介评论',
    leading: Icon(Icons.summarize),
    setKey: SettingBoxKey.filterIntro,
    defaultVal: false,
  ),
  getBanWordModel(
    title: '评论关键词过滤',
    key: SettingBoxKey.banWordForReply,
    onChanged: (value) {
      ReplyGrpc.replyRegExp = value;
      ReplyGrpc.enableFilter = value.pattern.isNotEmpty;
    },
  ),
  SwitchModel(
    title: '过滤AI评论',
    subtitle: '按句式、排版和账号特征过滤，检测方式可在下方选择',
    leading: const Icon(Icons.filter_alt_outlined),
    setKey: SettingBoxKey.enableYubaguFilter,
    defaultVal: false,
    onChanged: (_) => YubaguFilterRuntime.reload(),
  ),
  if (Pref.enableYubaguFilter)
    PopupModel(
      title: 'AI评论检测方式',
      leading: const Icon(Icons.psychology_outlined),
      value: () => Pref.yubaguAiMode,
      items: YubaguAiMode.available,
      onSelected: (value, setState) => GStorage.setting
          .put(SettingBoxKey.yubaguAiMode, value.index)
          .whenComplete(() async {
            YubaguFilterRuntime.reload();
            setState();
            if (value == YubaguAiMode.downloadedModel) {
              YubaguModelStore.refreshFromDisk();
              if (!YubaguModelStore.isReady) {
                SmartDialog.showToast('使用内置模型前需要先下载模型和运行库');
              }
              await YubaguModelStore.ensureDownloaded(onProgress: setState);
              setState();
            }
          }),
    ),
  if (Pref.enableYubaguFilter && Pref.yubaguAiMode == YubaguAiMode.rulesOnly)
    PopupModel(
      title: 'AI评论过滤强度',
      leading: const Icon(Icons.tune),
      value: () => Pref.yubaguPreset,
      items: YubaguPreset.values,
      onSelected: (value, setState) => GStorage.setting
          .put(SettingBoxKey.yubaguPreset, value.index)
          .whenComplete(() {
            YubaguFilterRuntime.reload();
            setState();
          }),
    ),
  if (Pref.enableYubaguFilter &&
      Pref.yubaguAiMode == YubaguAiMode.downloadedModel)
    NormalModel(
      title: 'AI评论拦截阈值',
      getSubtitle: () => '当前 ${Pref.yubaguStrength}%，阈值越低拦截越严格',
      leading: const Icon(Icons.tune),
      onTap: (context, setState) async {
        final value = await showDialog<double>(
          context: context,
          builder: (context) => SliderDialog(
            title: const Text('AI评论拦截阈值'),
            value: Pref.yubaguStrength.toDouble(),
            min: 0,
            max: 100,
            divisions: 100,
            suffix: '%',
            precise: 0,
          ),
        );
        if (value == null) return;
        await GStorage.setting.put(SettingBoxKey.yubaguStrength, value.round());
        YubaguFilterRuntime.reload();
        setState();
      },
    ),
  if (Pref.enableYubaguFilter &&
      Pref.yubaguAiMode != YubaguAiMode.companionApp)
    PopupModel(
      title: 'AI评论处理方式',
      leading: const Icon(Icons.visibility_off_outlined),
      value: () => Pref.yubaguHandleMode,
      items: YubaguHandleMode.values,
      onSelected: (value, setState) => GStorage.setting
          .put(SettingBoxKey.yubaguHandleMode, value.index)
          .whenComplete(() {
            YubaguFilterRuntime.reload();
            setState();
          }),
    ),
  if (Pref.enableYubaguFilter &&
      Pref.yubaguAiMode == YubaguAiMode.downloadedModel)
    PopupModel(
      title: '模型下载镜像',
      leading: const Icon(Icons.cloud_download_outlined),
      value: () => Pref.yubaguModelMirror,
      items: YubaguModelMirror.values,
      onSelected: (value, setState) => GStorage.setting
          .put(SettingBoxKey.yubaguModelMirror, value.index)
          .whenComplete(setState),
    ),
  if (Pref.enableYubaguFilter &&
      Pref.yubaguAiMode == YubaguAiMode.downloadedModel)
    NormalModel(
      title: '内置模型和运行库',
      getSubtitle: () => YubaguModelStore.statusText,
      leading: const Icon(Icons.download_outlined),
      onTap: (context, setState) async {
        YubaguModelStore.refreshFromDisk();
        if (!YubaguModelStore.isReady) {
          SmartDialog.showToast('使用内置模型前需要先下载模型和运行库');
        }
        setState();
        await YubaguModelStore.ensureDownloaded(onProgress: setState);
        setState();
      },
    ),
  if (Pref.enableYubaguFilter &&
      Pref.yubaguAiMode != YubaguAiMode.companionApp)
    SwitchModel(
      title: '同步共享屏蔽名单',
      subtitle: '从服务器同步审核通过的共同屏蔽名单',
      leading: const Icon(Icons.cloud_sync_outlined),
      setKey: SettingBoxKey.yubaguCloudSync,
      defaultVal: true,
      onChanged: (_) async {
        await YubaguCloud.syncAndFlush();
        YubaguFilterRuntime.reload();
      },
    ),
  if (Pref.enableYubaguFilter &&
      Pref.yubaguAiMode != YubaguAiMode.companionApp)
    SwitchModel(
      title: '上报我标记的用户',
      subtitle: '标记后上传 UID、昵称和评论，待审核后进入共同屏蔽名单',
      leading: const Icon(Icons.cloud_upload_outlined),
      setKey: SettingBoxKey.yubaguCloudUpload,
      defaultVal: false,
      onChanged: (_) => YubaguCloud.syncAndFlush(),
    ),
  if (Pref.enableYubaguFilter &&
      Pref.yubaguAiMode != YubaguAiMode.companionApp)
    NormalModel(
      title: '已标记 AI 用户',
      getSubtitle: () =>
          '本机 ${Pref.yubaguMarkedMids.length} 人，共享 ${YubaguCloud.sharedOnlyUids().length} 人',
      leading: const Icon(Icons.person_off_outlined),
      onTap: (context, setState) =>
          Get.toNamed('/yubaguMarkedPage')?.whenComplete(setState),
    ),
  if (Pref.enableYubaguFilter &&
      Pref.yubaguAiMode != YubaguAiMode.companionApp)
    NormalModel(
      title: '立即同步共享名单',
      subtitle: '使用与独立应用相同的同步接口',
      leading: const Icon(Icons.sync),
      onTap: (context, setState) async {
        await YubaguCloud.syncPublicList();
        YubaguFilterRuntime.reload();
        setState();
        SmartDialog.showToast('共享名单已同步');
      },
    ),
  NormalModel(
    title: '线程式评论折叠阈值',
    getSubtitle: () => '当前：「${Pref.foldDepth}」，0为不折叠',
    leading: const Icon(Icons.compress),
    onTap: _showReplyDepthDialog,
  ),
  SwitchModel(
    title: '评论区搜索关键词',
    subtitle: '展示评论区搜索关键词',
    leading: const Icon(Icons.search_outlined),
    setKey: SettingBoxKey.enableWordRe,
    defaultVal: false,
    onChanged: (value) => ReplyItemGrpc.enableWordRe = value,
  ),
  const SwitchModel(
    title: '默认展示评论区',
    subtitle: '在视频详情页默认切换至评论区页（仅Tab型布局）',
    leading: Icon(Icons.mode_comment_outlined),
    setKey: SettingBoxKey.defaultShowComment,
    defaultVal: false,
  ),
  PopupModel(
    title: '评论展示',
    leading: const Icon(Icons.whatshot_outlined),
    value: () => Pref.replySortType,
    items: ReplySortType.values.take(2),
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.replySortType, value.index)
        .whenComplete(setState),
  ),
  PopupModel(
    title: '楼中楼评论展示',
    leading: const Icon(Icons.subdirectory_arrow_right_outlined),
    value: () => Pref.reply2SortType,
    items: ReplySortType.values.take(2),
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.reply2SortType, value.index)
        .whenComplete(setState),
  ),
];

void _showReplyLengthDialog(BuildContext context, VoidCallback setState) {
  String replyLengthLimit = ReplyItemGrpc.replyLengthLimit.toString();
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('评论折叠行数'),
      content: TextFormField(
        autofocus: true,
        initialValue: replyLengthLimit,
        keyboardType: TextInputType.number,
        onChanged: (value) => replyLengthLimit = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(suffixText: '行'),
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            try {
              final val = int.parse(replyLengthLimit);
              Get.back();
              ReplyItemGrpc.replyLengthLimit = val == 0 ? null : val;
              await GStorage.setting.put(SettingBoxKey.replyLengthLimit, val);
              setState();
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

String _replyAtBlockSubtitle() {
  final blockReplyAtCount = Pref.blockReplyAtCount;
  if (blockReplyAtCount == null) {
    return '禁用';
  }
  return '屏蔽$blockReplyAtCount个@及以上的评论';
}

Future<void> _showReplyAtBlockDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  void onChanged([int? value]) {
    Get.back();
    ReplyGrpc.blockReplyAtCount = value;
    GStorage.setting
        .put(SettingBoxKey.blockReplyAtCount, value)
        .whenComplete(setState);
  }

  var countStr = Pref.blockReplyAtCount?.toString();
  await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('屏蔽@的数量'),
      content: TextFormField(
        autofocus: true,
        keyboardType: .number,
        initialValue: countStr,
        onChanged: (value) => countStr = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      ),
      actions: [
        TextButton(
          onPressed: onChanged,
          child: const Text('禁用'),
        ),
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () {
            try {
              final count = int.parse(countStr!);
              onChanged(count > 0 ? count : null);
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: const Text('确认'),
        ),
      ],
    ),
  );
}

void _onBlockAtOnlyReplyChanged(bool value) =>
    ReplyGrpc.blockAtOnlyReply = value;

Future<void> _showReplyDepthDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: const Text('线程式评论折叠阈值'),
      min: 0,
      max: 18,
      divisions: 19,
      precise: 0,
      value: Pref.foldDepth.toDouble(),
    ),
  );
  if (res != null) {
    GStorage.setting.put(SettingBoxKey.foldDepth, res.toInt());
    setState();
  }
}
