import 'package:flutter/services.dart';

/// Forwards mark / unmark / shared-list actions to the standalone app.
abstract final class YubaguCompanionCloud {
  static const _channel = MethodChannel('com.example.piliplus/yubagu_ai');

  static Future<bool> mark({
    required int mid,
    required String authorName,
    required String sampleMessage,
  }) async {
    try {
      final raw = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('markAiUser', {
            'mid': mid,
            'authorName': authorName,
            'sampleMessage': sampleMessage,
          })
          .timeout(const Duration(seconds: 5));
      return raw?['ready'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> unmark(int mid) async {
    try {
      final raw = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('unmarkAiUser', {'mid': mid})
          .timeout(const Duration(seconds: 5));
      return raw?['ready'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> optOut(int mid) async {
    try {
      final raw = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('optOutSharedUser', {'mid': mid})
          .timeout(const Duration(seconds: 5));
      return raw?['ready'] == true;
    } catch (_) {
      return false;
    }
  }
}
