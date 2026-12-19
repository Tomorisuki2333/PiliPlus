import 'dart:io' show Platform;

import 'package:PiliPlus/utils/yubagu/ai_reviewer.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_desktop_ort.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_model_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Runs the GitHub-downloaded ONNX model inside PiliPlus.
final class YubaguLocalAiReviewer implements YubaguAiReviewer {
  YubaguLocalAiReviewer();

  static final instance = YubaguLocalAiReviewer();

  static const _channel = MethodChannel('com.example.piliplus/yubagu_ai');
  static const _timeout = Duration(milliseconds: 6000);
  static const _desktopTimeout = Duration(milliseconds: 15000);

  bool get _desktop => Platform.isWindows || Platform.isLinux;

  @override
  Future<bool> get isAvailable async {
    if (kIsWeb) return false;
    YubaguModelStore.refreshFromDisk();
    if (!YubaguModelStore.isReady) return false;
    if (_desktop) {
      try {
        return YubaguDesktopOrt.open();
      } catch (_) {
        return false;
      }
    }
    if (!Platform.isAndroid) return false;
    try {
      final ready = await _channel
          .invokeMethod<bool>('localStatus', {
            'modelDir': YubaguModelStore.modelDir,
          })
          .timeout(_timeout);
      return ready == true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<double>?> scoreBatch(List<String> texts) async {
    if (texts.isEmpty) return const [];
    if (!await isAvailable) return null;
    if (_desktop) {
      try {
        return YubaguDesktopOrt.predictBatch(texts);
      } catch (_) {
        return null;
      }
    }
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('localScoreBatch', {
            'inputs': texts,
            'modelDir': YubaguModelStore.modelDir,
          })
          .timeout(_desktop ? _desktopTimeout : _timeout);
      if (raw == null || raw.length != texts.length) return null;
      final probs = <double>[];
      for (final value in raw) {
        if (value is! num) return null;
        probs.add(value.toDouble());
      }
      return probs;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }
}
