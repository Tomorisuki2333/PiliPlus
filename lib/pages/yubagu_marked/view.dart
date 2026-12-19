import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_cloud.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_filter_runtime.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class YubaguMarkedPage extends StatefulWidget {
  const YubaguMarkedPage({super.key});

  @override
  State<YubaguMarkedPage> createState() => _YubaguMarkedPageState();
}

class _YubaguMarkedPageState extends State<YubaguMarkedPage> {
  late Set<int> _mids = {...Pref.yubaguMarkedMids};
  late List<int> _sharedOnly = YubaguCloud.sharedOnlyUids();

  @override
  void initState() {
    super.initState();
    YubaguCloud.syncAndFlush().then((_) {
      if (!mounted) return;
      YubaguFilterRuntime.reload();
      setState(() {
        _mids = {...Pref.yubaguMarkedMids};
        _sharedOnly = YubaguCloud.sharedOnlyUids();
      });
    });
  }

  void _refresh() {
    YubaguFilterRuntime.reload();
    setState(() {
      _mids = {...Pref.yubaguMarkedMids};
      _sharedOnly = YubaguCloud.sharedOnlyUids();
    });
  }

  Future<void> _onAddMid(String mid) async {
    if (mid.isEmpty) return;
    try {
      final parsed = int.parse(mid);
      await YubaguCloud.mark(mid: parsed, authorName: '', sampleMessage: '');
    } catch (e) {
      SmartDialog.showToast(e.toString());
      return;
    }
    SmartDialog.showToast('已标记');
    _refresh();
  }

  void _showAddMidDialog() {
    var text = '';
    showConfirmDialog(
      context: context,
      title: const Text('标记 AI 用户'),
      content: TextField(
        autofocus: true,
        textInputAction: .done,
        keyboardType: .number,
        onChanged: (value) => text = value,
        onSubmitted: (value) {
          Get.back();
          _onAddMid(value);
        },
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(
          labelText: 'UID',
          border: OutlineInputBorder(),
        ),
      ),
      onConfirm: () => _onAddMid(text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('已标记 AI 用户'),
        actions: [
          IconButton(
            tooltip: '同步共享名单',
            onPressed: () async {
              await YubaguCloud.syncPublicList();
              if (!mounted) return;
              _refresh();
              SmartDialog.showToast('共享名单已同步');
            },
            icon: const Icon(Icons.sync),
          ),
        ],
      ),
      fab: ViewSafeArea.fab(
        minRight: kFloatingActionButtonMargin,
        minBottom: kFloatingActionButtonMargin,
        child: FloatingActionButton(
          tooltip: '添加',
          onPressed: _showAddMidDialog,
          child: const Icon(Icons.add),
        ),
      ),
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          ViewSliverSafeArea.all(
            minBottom: 180,
            sliver: SliverPadding(
              padding: const .fromLTRB(12, 12, 12, 0),
              sliver: SliverList.list(
                children: [
                  Text('本机标记', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  if (_mids.isEmpty)
                    Text('暂无本机标记', style: theme.textTheme.bodySmall),
                  for (final mid in _mids)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('$mid'),
                      subtitle: Text(YubaguCloud.uploadStatusLabel(mid)),
                      onTap: () => Get.toNamed('/member?mid=$mid'),
                      onLongPress: () => showConfirmDialog(
                        context: context,
                        title: const Text('确定取消标记该用户？'),
                        onConfirm: () async {
                          await YubaguCloud.unmark(mid);
                          if (!mounted) return;
                          _refresh();
                        },
                      ),
                    ),
                  const SizedBox(height: 16),
                  Text('共享名单', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  if (_sharedOnly.isEmpty)
                    Text('暂无额外共享用户', style: theme.textTheme.bodySmall),
                  for (final mid in _sharedOnly)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('$mid'),
                      subtitle: const Text('来自共同屏蔽名单，长按可在本机排除'),
                      onTap: () => Get.toNamed('/member?mid=$mid'),
                      onLongPress: () => showConfirmDialog(
                        context: context,
                        title: const Text('确定在本机排除该共享用户？'),
                        onConfirm: () async {
                          await YubaguCloud.optOutShared(mid);
                          if (!mounted) return;
                          _refresh();
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
