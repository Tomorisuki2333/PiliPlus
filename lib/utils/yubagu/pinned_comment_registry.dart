// Ported from 屏蔽鱼八股 (`io.github.yubagublocker.core`) under GPL-3.0.

/// Bounded LRU registry of pinned comment IDs per subject oid. Needed because
/// Bilibili returns top replies only on the first page, while pinned replies
/// can reappear inside `replies` on later pages.
class PinnedCommentRegistry {
  PinnedCommentRegistry({
    this.maxSubjects = 256,
    this.maxPinnedPerSubject = 64,
  });

  final int maxSubjects;
  final int maxPinnedPerSubject;
  final _map = <int, Set<int>>{};

  void recordPinned(int oid, Iterable<int> rpids) {
    if (oid <= 0) return;
    var set = _map.remove(oid);
    set ??= <int>{};
    for (final rpid in rpids) {
      if (rpid <= 0) continue;
      if (set.length < maxPinnedPerSubject) {
        set.add(rpid);
      }
    }
    _map[oid] = set;
    if (_map.length > maxSubjects) {
      _map.remove(_map.keys.first);
    }
  }

  bool isPinned(int oid, int rpid) {
    if (oid <= 0 || rpid <= 0) return false;
    final set = _map.remove(oid);
    if (set == null) return false;
    _map[oid] = set;
    return set.contains(rpid);
  }

  void clear() => _map.clear();
}
