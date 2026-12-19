import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_filter_runtime.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_model_store.dart';
import 'package:material_ui/material_ui.dart';

class CommonSetting extends StatefulWidget {
  const CommonSetting({
    super.key,
    required this.settingType,
    this.showAppBar = true,
  });

  final bool showAppBar;
  final SettingType settingType;

  @override
  State<CommonSetting> createState() => _CommonSettingState();
}

class _CommonSettingState extends State<CommonSetting> {
  late List<SettingsModel> settings;
  bool _listening = false;

  void _initSettings() {
    settings = widget.settingType.settings;
  }

  void _syncListeners() {
    final needListen = widget.settingType == SettingType.replySetting;
    if (needListen && !_listening) {
      YubaguModelStore.refreshFromDisk();
      YubaguFilterRuntime.revision.addListener(_reloadSettings);
      YubaguModelStore.revision.addListener(_reloadSettings);
      _listening = true;
    } else if (!needListen && _listening) {
      YubaguFilterRuntime.revision.removeListener(_reloadSettings);
      YubaguModelStore.revision.removeListener(_reloadSettings);
      _listening = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _initSettings();
    _syncListeners();
  }

  @override
  void dispose() {
    if (_listening) {
      YubaguFilterRuntime.revision.removeListener(_reloadSettings);
      YubaguModelStore.revision.removeListener(_reloadSettings);
      _listening = false;
    }
    super.dispose();
  }

  void _reloadSettings() {
    if (!mounted) return;
    setState(_initSettings);
  }

  @override
  void didUpdateWidget(CommonSetting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settingType != oldWidget.settingType) {
      _initSettings();
      _syncListeners();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showAppBar = widget.showAppBar;
    return SimpleScaffold(
      appBar: showAppBar ? AppBar(title: Text(widget.settingType.title)) : null,
      body: CustomScrollView(
        key: ValueKey(widget.settingType),
        slivers: [
          ViewSliverSafeArea.bottom(
            left: showAppBar,
            right: showAppBar,
            sliver: SliverList.builder(
              itemCount: settings.length,
              itemBuilder: (context, index) => settings[index].widget,
            ),
          ),
        ],
      ),
    );
  }
}
