import 'package:PiliPlus/utils/yubagu/ai_reviewer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android MethodChannel client for `content://io.github.yubagublocker.ai`.
/// Non-Android platforms and missing companion apps report unavailable.
final class YubaguAndroidAiReviewer implements YubaguAiReviewer {
  YubaguAndroidAiReviewer();

  static final instance = YubaguAndroidAiReviewer();

  static const _channel = MethodChannel('com.example.piliplus/yubagu_ai');
  static const _coldTimeout = Duration(milliseconds: 6000);
  static const _steadyTimeout = Duration(milliseconds: 2000);
  static const _backoff = Duration(milliseconds: 12000);

  bool _warmed = false;
  DateTime? _backoffUntil;

  @override
  Future<bool> get isAvailable async {
    if (kIsWeb) return false;
    if (_inBackoff) return false;
    try {
      final ready = await _channel
          .invokeMethod<bool>('status')
          .timeout(_warmed ? _steadyTimeout : _coldTimeout);
      if (ready == true) {
        _warmed = true;
        _backoffUntil = null;
        return true;
      }
      _markUnavailable();
      return false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      _markUnavailable();
      return false;
    }
  }

  @override
  Future<List<double>?> scoreBatch(List<String> texts) async {
    if (texts.isEmpty) return const [];
    if (!await isAvailable) return null;
    try {
      final raw = await _channel
          .invokeMethod<List<dynamic>>('scoreBatch', {'inputs': texts})
          .timeout(_warmed ? _steadyTimeout : _coldTimeout);
      if (raw == null || raw.length != texts.length) {
        _markUnavailable();
        return null;
      }
      final probs = <double>[];
      for (final value in raw) {
        if (value is! num) {
          _markUnavailable();
          return null;
        }
        probs.add(value.toDouble());
      }
      _warmed = true;
      _backoffUntil = null;
      return probs;
    } on MissingPluginException {
      return null;
    } catch (_) {
      _markUnavailable();
      return null;
    }
  }

  bool get _inBackoff {
    final until = _backoffUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  void _markUnavailable() {
    _backoffUntil = DateTime.now().add(_backoff);
  }
}
