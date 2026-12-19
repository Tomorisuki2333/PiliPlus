// Ported from 屏蔽鱼八股 (`io.github.yubagublocker.core`) under GPL-3.0.

/// Bilibili prepends `回复 @xxx :` to nested replies; strip it before scoring.
final _reQuote = RegExp(r'^回复\s*@[\s\S]{0,40}?\s*[:：]\s*');

String stripQuotePrefix(String full) {
  if (full.length >= 2 && full[0] == '回' && full[1] == '复') {
    final match = _reQuote.firstMatch(full);
    if (match != null && match.start == 0) {
      return full.substring(match.end);
    }
  }
  return full;
}
