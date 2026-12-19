/// Optional local AI review of gray-zone comments.
/// When the companion model is unavailable, [isAvailable] is false and the
/// rule engine continues alone.
abstract interface class YubaguAiReviewer {
  Future<bool> get isAvailable;

  /// Returns P(yubagu) in `[0, 1]` for each input, or `null` on timeout/unavailability.
  Future<List<double>?> scoreBatch(List<String> texts);
}

/// Synchronous batch scorer used by [ReplyTreeFilter] when a reviewer is already resolved.
typedef YubaguAiBatchScorer = List<double>? Function(List<String> inputs);

final class YubaguUnavailableAiReviewer implements YubaguAiReviewer {
  const YubaguUnavailableAiReviewer();

  @override
  Future<bool> get isAvailable async => false;

  @override
  Future<List<double>?> scoreBatch(List<String> texts) async => null;
}
