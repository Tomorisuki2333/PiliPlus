import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/yubagu/filter_config.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_companion_cloud.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_companion_settings.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as path;

/// Same public list and intake APIs used by the standalone 屏蔽鱼八股 app.
abstract final class YubaguCloud {
  static const publicListUrl =
      'https://raw.githubusercontent.com/Tomorisuki2333/io.github.tomorisuki2333.blockerai/main/shared/uids.txt';
  static const intakeUrl = 'https://blocker.kawaiii.moe/api/blockerai/intake';

  static const _sharedFile = 'shared_uids.txt';
  static const _optOutFile = 'shared_opt_out.txt';
  static const _queueFile = 'cloud_report_queue.json';
  static const _etagKey = 'yubaguCloudEtag';
  static const _installIdKey = 'yubaguCloudInstallId';

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      followRedirects: true,
      headers: const {'User-Agent': 'PiliPlus'},
    ),
  );

  static Timer? _timer;
  static bool _started = false;
  static void Function()? onChanged;
  static Set<int>? _sharedCache;
  static Set<int>? _optOutCache;
  static List<YubaguCloudReport>? _queueCache;

  static String get _dir => path.join(appSupportDirPath, 'yubagu_cloud');

  static bool get usesCompanion =>
      Pref.yubaguAiMode == YubaguAiMode.companionApp;

  static Future<void> start() async {
    if (_started) {
      unawaited(syncAndFlush());
      return;
    }
    _started = true;
    Directory(_dir).createSync(recursive: true);
    unawaited(syncAndFlush());
    _timer ??= Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(syncAndFlush());
    });
  }

  static Set<int> effectiveBlockedMids() {
    if (usesCompanion) {
      return YubaguCompanionSettings.last?.blockedUserIds ??
          Pref.yubaguMarkedMids;
    }
    final local = Pref.yubaguMarkedMids;
    if (!Pref.yubaguCloudSync) return local;
    final optOut = optOutUids();
    return {
      ...local,
      for (final mid in sharedUids())
        if (!optOut.contains(mid)) mid,
    };
  }

  static Set<int> sharedUids() =>
      _sharedCache ??= _loadUidFile(_sharedFile);

  static Set<int> optOutUids() =>
      _optOutCache ??= _loadUidFile(_optOutFile);

  static List<int> sharedOnlyUids() {
    if (!Pref.yubaguCloudSync) return const [];
    final local = Pref.yubaguMarkedMids;
    final optOut = optOutUids();
    return [
      for (final mid in sharedUids())
        if (!local.contains(mid) && !optOut.contains(mid)) mid,
    ]..sort();
  }

  static String uploadStatusLabel(int mid, {String sampleMessage = ''}) {
    if (sharedUids().contains(mid)) return '已出现在公开名单';
    if (sampleMessage.trim().isEmpty) return '仅本地';
    if (!Pref.yubaguCloudUpload) return '未开启上报';
    final report = latestForMid(mid);
    if (report == null) return '未开启上报';
    return switch (report.state) {
      YubaguCloudReport.pendingUpload => '待上传',
      YubaguCloudReport.uploadFailed => '上传失败',
      YubaguCloudReport.submitted ||
      YubaguCloudReport.pendingWithdraw =>
        '已提交审核',
      YubaguCloudReport.withdrawn => '未开启上报',
      _ => '已提交审核',
    };
  }

  static Future<bool> isMarked(int mid) async {
    if (usesCompanion) {
      YubaguCompanionSettings.last = await YubaguCompanionSettings.fetch();
    }
    return effectiveBlockedMids().contains(mid);
  }

  static Future<void> mark({
    required int mid,
    required String authorName,
    required String sampleMessage,
  }) async {
    if (mid <= 0) return;
    if (usesCompanion) {
      await YubaguCompanionCloud.mark(
        mid: mid,
        authorName: authorName,
        sampleMessage: sampleMessage,
      );
      YubaguCompanionSettings.last = await YubaguCompanionSettings.fetch();
      return;
    }
    Pref.setYubaguMarkedMid(mid);
    _removeOptOut(mid);
    await onLocalMarked(mid, authorName, sampleMessage);
  }

  static Future<void> unmark(int mid) async {
    if (mid <= 0) return;
    if (usesCompanion) {
      await YubaguCompanionCloud.unmark(mid);
      YubaguCompanionSettings.last = await YubaguCompanionSettings.fetch();
      return;
    }
    final localBefore = Pref.yubaguMarkedMids.contains(mid);
    Pref.removeYubaguMarkedMid(mid);
    await onLocalUnmarked(mid);
    if (!localBefore && sharedUids().contains(mid)) {
      _addOptOut(mid);
    }
  }

  static Future<void> optOutShared(int mid) async {
    if (usesCompanion) {
      await YubaguCompanionCloud.optOut(mid);
      YubaguCompanionSettings.last = await YubaguCompanionSettings.fetch();
      return;
    }
    _addOptOut(mid);
  }

  static Future<void> onLocalMarked(
    int mid,
    String authorName,
    String sampleMessage,
  ) async {
    if (usesCompanion) return;
    if (!Pref.yubaguCloudUpload || mid <= 0 || sampleMessage.trim().isEmpty) {
      return;
    }
    _enqueueUpload(mid, authorName, sampleMessage);
    await flushUploads();
  }

  static Future<void> onLocalUnmarked(int mid) async {
    if (usesCompanion) return;
    if (sharedUids().contains(mid)) return;
    if (_requestWithdraw(mid) == null) return;
    await flushWithdrawals();
  }

  static Future<void> syncAndFlush() async {
    if (usesCompanion) return;
    if (Pref.yubaguCloudSync) {
      await syncPublicList();
    }
    if (Pref.yubaguCloudUpload) {
      await flushUploads();
    }
    await flushWithdrawals();
  }

  static Future<void> syncPublicList() async {
    if (usesCompanion || !Pref.yubaguCloudSync) return;
    try {
      final etag = GStorage.setting.get(_etagKey, defaultValue: '') as String? ?? '';
      final response = await _dio.get<String>(
        publicListUrl,
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            'Accept': 'text/plain',
            if (etag.isNotEmpty) 'If-None-Match': etag,
          },
          validateStatus: (code) =>
              code != null && (code == 304 || (code >= 200 && code < 300)),
        ),
      );
      if (response.statusCode == 304) return;
      final parsed = parseUidList(response.data);
      if (parsed == null) return;
      _writeUidFile(_sharedFile, parsed);
      _sharedCache = parsed;
      final nextEtag = response.headers.value('etag') ?? '';
      await GStorage.setting.put(_etagKey, nextEtag);
      onChanged?.call();
    } catch (_) {}
  }

  static Future<void> flushUploads() async {
    if (usesCompanion || !Pref.yubaguCloudUpload) return;
    final installId = _installId();
    for (final report in pendingUploads()) {
      if (report.sampleMessage.trim().isEmpty) continue;
      final ok = await _postJson({
        'action': 'report',
        'reportId': report.reportId,
        'mid': report.mid,
        'authorName': report.authorName,
        'sampleMessage': report.sampleMessage,
        'installId': installId,
        'createdAtMs': report.createdAtMs,
      });
      _updateState(
        report.reportId,
        ok ? YubaguCloudReport.submitted : YubaguCloudReport.uploadFailed,
      );
    }
  }

  static Future<void> flushWithdrawals() async {
    if (usesCompanion) return;
    final installId = _installId();
    for (final report in pendingWithdrawals()) {
      final ok = await _postJson({
        'action': 'withdraw',
        'reportId': report.reportId,
        'mid': report.mid,
        'installId': installId,
      });
      if (ok) {
        _updateState(report.reportId, YubaguCloudReport.withdrawn);
      }
    }
  }

  static YubaguCloudReport? latestForMid(int mid) {
    final list = _queue();
    for (var i = list.length - 1; i >= 0; i--) {
      if (list[i].mid == mid) return list[i];
    }
    return null;
  }

  static List<YubaguCloudReport> pendingUploads() => [
    for (final report in _queue())
      if (report.state == YubaguCloudReport.pendingUpload ||
          report.state == YubaguCloudReport.uploadFailed)
        report,
  ];

  static List<YubaguCloudReport> pendingWithdrawals() => [
    for (final report in _queue())
      if (report.state == YubaguCloudReport.pendingWithdraw) report,
  ];

  static Set<int>? parseUidList(String? raw) {
    if (raw == null) return null;
    final out = <int>{};
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final mid = int.tryParse(trimmed);
      if (mid == null || mid <= 0) return null;
      out.add(mid);
    }
    return out;
  }

  static Set<int> computeEffective({
    required Iterable<int> localMarks,
    required Iterable<int> sharedMarks,
    required Iterable<int> localOptOut,
    required bool syncEnabled,
  }) {
    final effective = <int>{
      for (final mid in localMarks)
        if (mid > 0) mid,
    };
    if (syncEnabled) {
      final optOut = localOptOut.toSet();
      for (final mid in sharedMarks) {
        if (mid > 0 && !optOut.contains(mid)) effective.add(mid);
      }
    }
    return effective;
  }

  static Future<bool> _postJson(Map<String, Object?> body) async {
    try {
      final response = await _dio.post<dynamic>(
        intakeUrl,
        data: jsonEncode(body),
        options: Options(
          contentType: 'application/json; charset=utf-8',
          headers: const {'Accept': 'application/json'},
          validateStatus: (code) => code != null && code >= 200 && code < 300,
        ),
      );
      return response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300;
    } catch (_) {
      return false;
    }
  }

  static void _enqueueUpload(int mid, String authorName, String sampleMessage) {
    final list = _queue();
    YubaguCloudReport? existing;
    for (var i = list.length - 1; i >= 0; i--) {
      if (list[i].mid == mid && list[i].state != YubaguCloudReport.withdrawn) {
        existing = list[i];
        break;
      }
    }
    if (existing != null && existing.state != YubaguCloudReport.uploadFailed) {
      return;
    }
    list.add(
      YubaguCloudReport(
        reportId: _newId(),
        mid: mid,
        authorName: authorName.length > 64 ? authorName.substring(0, 64) : authorName,
        sampleMessage: sampleMessage.length > 300
            ? sampleMessage.substring(0, 300)
            : sampleMessage,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
        state: YubaguCloudReport.pendingUpload,
      ),
    );
    _saveQueue(list);
  }

  static YubaguCloudReport? _requestWithdraw(int mid) {
    final list = _queue();
    var idx = -1;
    for (var i = list.length - 1; i >= 0; i--) {
      final state = list[i].state;
      if (list[i].mid == mid &&
          (state == YubaguCloudReport.pendingUpload ||
              state == YubaguCloudReport.uploadFailed ||
              state == YubaguCloudReport.submitted ||
              state == YubaguCloudReport.pendingWithdraw)) {
        idx = i;
        break;
      }
    }
    if (idx < 0) return null;
    final current = list[idx];
    final nextState =
        current.state == YubaguCloudReport.submitted ||
            current.state == YubaguCloudReport.pendingWithdraw
        ? YubaguCloudReport.pendingWithdraw
        : YubaguCloudReport.withdrawn;
    list[idx] = current.copyWith(state: nextState);
    _saveQueue(list);
    return list[idx];
  }

  static void _updateState(String reportId, String state) {
    final list = _queue();
    final idx = list.indexWhere((item) => item.reportId == reportId);
    if (idx < 0) return;
    list[idx] = list[idx].copyWith(state: state);
    _saveQueue(list);
  }

  static List<YubaguCloudReport> _queue() {
    final cached = _queueCache;
    if (cached != null) return cached;
    final file = File(path.join(_dir, _queueFile));
    final loaded = <YubaguCloudReport>[];
    if (file.existsSync()) {
      try {
        final raw = jsonDecode(file.readAsStringSync());
        if (raw is List) {
          for (final item in raw) {
            if (item is Map) {
              final report = YubaguCloudReport.fromJson(item);
              if (report != null) loaded.add(report);
            }
          }
        }
      } catch (_) {}
    }
    return _queueCache = loaded;
  }

  static void _saveQueue(List<YubaguCloudReport> list) {
    _queueCache = list;
    Directory(_dir).createSync(recursive: true);
    File(path.join(_dir, _queueFile)).writeAsStringSync(
      jsonEncode([for (final item in list) item.toJson()]),
    );
  }

  static Set<int> _loadUidFile(String name) {
    final file = File(path.join(_dir, name));
    if (!file.existsSync()) return <int>{};
    return parseUidList(file.readAsStringSync()) ?? <int>{};
  }

  static void _writeUidFile(String name, Set<int> uids) {
    Directory(_dir).createSync(recursive: true);
    File(path.join(_dir, name)).writeAsStringSync(
      (uids.where((mid) => mid > 0).toList()..sort()).join('\n'),
    );
  }

  static void _addOptOut(int mid) {
    if (mid <= 0) return;
    final next = {...optOutUids(), mid};
    _writeUidFile(_optOutFile, next);
    _optOutCache = next;
  }

  static void _removeOptOut(int mid) {
    final next = {...optOutUids()}..remove(mid);
    _writeUidFile(_optOutFile, next);
    _optOutCache = next;
  }

  static String _installId() {
    final existing = GStorage.setting.get(_installIdKey);
    if (existing is String && existing.isNotEmpty) return existing;
    final created = _newId();
    GStorage.setting.put(_installIdKey, created);
    return created;
  }

  static String _newId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}

class YubaguCloudReport {
  const YubaguCloudReport({
    required this.reportId,
    required this.mid,
    required this.authorName,
    required this.sampleMessage,
    required this.createdAtMs,
    required this.state,
  });

  static const pendingUpload = 'pending_upload';
  static const submitted = 'submitted';
  static const uploadFailed = 'upload_failed';
  static const pendingWithdraw = 'pending_withdraw';
  static const withdrawn = 'withdrawn';

  final String reportId;
  final int mid;
  final String authorName;
  final String sampleMessage;
  final int createdAtMs;
  final String state;

  YubaguCloudReport copyWith({String? state}) {
    return YubaguCloudReport(
      reportId: reportId,
      mid: mid,
      authorName: authorName,
      sampleMessage: sampleMessage,
      createdAtMs: createdAtMs,
      state: state ?? this.state,
    );
  }

  Map<String, Object?> toJson() => {
    'reportId': reportId,
    'mid': mid,
    'authorName': authorName,
    'sampleMessage': sampleMessage,
    'createdAtMs': createdAtMs,
    'state': state,
  };

  static YubaguCloudReport? fromJson(Map<dynamic, dynamic> raw) {
    final mid = raw['mid'];
    final reportId = raw['reportId'];
    if (mid is! num || reportId is! String || reportId.isEmpty) return null;
    return YubaguCloudReport(
      reportId: reportId,
      mid: mid.toInt(),
      authorName: raw['authorName'] as String? ?? '',
      sampleMessage: raw['sampleMessage'] as String? ?? '',
      createdAtMs: (raw['createdAtMs'] as num?)?.toInt() ?? 0,
      state: raw['state'] as String? ?? pendingUpload,
    );
  }
}
