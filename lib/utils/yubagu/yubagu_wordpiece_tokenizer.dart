/// BERT WordPiece tokenizer ported from 屏蔽鱼八股 under GPL-3.0.
class YubaguWordPieceTokenizer {
  YubaguWordPieceTokenizer(
    List<String> vocabLines, {
    this.maxLength = 192,
    this.doLowerCase = true,
  }) {
    for (var i = 0; i < vocabLines.length; i++) {
      final token = vocabLines[i].replaceAll('\r', '').replaceAll('\n', '');
      if (token.isNotEmpty) {
        _vocab.putIfAbsent(token, () => i);
      }
    }
    padId = _vocab['[PAD]'] ?? 0;
    unkId = _vocab['[UNK]'] ?? 100;
    clsId = _vocab['[CLS]'] ?? 101;
    sepId = _vocab['[SEP]'] ?? 102;
  }

  final int maxLength;
  final bool doLowerCase;
  final Map<String, int> _vocab = {};
  late final int padId;
  late final int unkId;
  late final int clsId;
  late final int sepId;

  List<int> tokenize(String text) {
    final basicTokens = _basicTokenize(text);
    final out = <int>[];
    for (final token in basicTokens) {
      _wordPiece(token, out);
      if (out.length >= maxLength - 2) break;
    }
    return out;
  }

  List<String> _basicTokenize(String text) {
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      if (rune == 0 || rune == 0xFFFD || _isControl(rune)) continue;
      if (_isWhitespace(rune)) {
        buffer.write(' ');
      } else if (_isChineseChar(rune)) {
        buffer
          ..write(' ')
          ..writeCharCode(rune)
          ..write(' ');
      } else {
        buffer.writeCharCode(rune);
      }
    }
    final result = <String>[];
    for (final piece in buffer.toString().trim().split(RegExp(r'\s+'))) {
      if (piece.isEmpty) continue;
      final normalized = doLowerCase ? _stripAccents(piece.toLowerCase()) : piece;
      _splitOnPunctuation(normalized, result);
    }
    return result;
  }

  String _stripAccents(String token) {
    // Combining marks are uncommon in the Chinese comments this model scores.
    return token;
  }

  void _splitOnPunctuation(String text, List<String> out) {
    final current = StringBuffer();
    for (final rune in text.runes) {
      if (_isPunctuation(rune)) {
        if (current.isNotEmpty) {
          out.add(current.toString());
          current.clear();
        }
        out.add(String.fromCharCode(rune));
      } else {
        current.writeCharCode(rune);
      }
    }
    if (current.isNotEmpty) out.add(current.toString());
  }

  void _wordPiece(String token, List<int> out) {
    if (token.length > 100) {
      out.add(unkId);
      return;
    }
    final direct = _vocab[token];
    if (direct != null) {
      out.add(direct);
      return;
    }
    final subIds = <int>[];
    var start = 0;
    var bad = false;
    while (start < token.length) {
      var end = token.length;
      int? found;
      while (start < end) {
        final substr = start > 0
            ? '##${token.substring(start, end)}'
            : token.substring(start, end);
        final id = _vocab[substr];
        if (id != null) {
          found = id;
          break;
        }
        end--;
      }
      if (found == null) {
        bad = true;
        break;
      }
      subIds.add(found);
      start = end;
    }
    if (bad) {
      out.add(unkId);
    } else {
      out.addAll(subIds);
    }
  }

  bool _isWhitespace(int cp) =>
      cp == 0x20 || cp == 0x09 || cp == 0x0A || cp == 0x0D;

  bool _isControl(int cp) {
    if (cp == 0x09 || cp == 0x0A || cp == 0x0D) return false;
    return cp < 0x20 || (cp >= 0x7F && cp <= 0x9F);
  }

  bool _isPunctuation(int cp) {
    if ((cp >= 33 && cp <= 47) ||
        (cp >= 58 && cp <= 64) ||
        (cp >= 91 && cp <= 96) ||
        (cp >= 123 && cp <= 126)) {
      return true;
    }
    return false;
  }

  bool _isChineseChar(int cp) {
    return (cp >= 0x4E00 && cp <= 0x9FFF) ||
        (cp >= 0x3400 && cp <= 0x4DBF) ||
        (cp >= 0x20000 && cp <= 0x2A6DF) ||
        (cp >= 0x2A700 && cp <= 0x2B73F) ||
        (cp >= 0x2B740 && cp <= 0x2B81F) ||
        (cp >= 0x2B820 && cp <= 0x2CEAF) ||
        (cp >= 0xF900 && cp <= 0xFAFF) ||
        (cp >= 0x2F800 && cp <= 0x2FA1F);
  }
}
