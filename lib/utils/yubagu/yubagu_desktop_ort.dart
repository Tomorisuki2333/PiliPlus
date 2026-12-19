import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:PiliPlus/utils/yubagu/yubagu_model_store.dart';
import 'package:PiliPlus/utils/yubagu/yubagu_wordpiece_tokenizer.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as path;

/// Desktop ONNX inference using the downloaded runtime and the bundled helper.
abstract final class YubaguDesktopOrt {
  static DynamicLibrary? _lib;
  static bool _opened = false;
  static String? _loadedModel;
  static YubaguWordPieceTokenizer? _tokenizer;
  static int _maxSeqLen = 192;
  static bool _needsTokenTypes = true;

  static bool get isSupported => Platform.isWindows || Platform.isLinux;

  static bool open() {
    if (!isSupported) return false;
    if (_opened && _loadedModel == YubaguModelStore.onnxPath) return true;
    close();
    if (!YubaguModelStore.isReady) return false;
    final lib = _loadHelper();
    if (lib == null) return false;
    final open = lib.lookupFunction<_OpenNative, _OpenDart>('yubagu_ort_open');
    final runtime = YubaguModelStore.runtimeDir.toNativeUtf8();
    final model = YubaguModelStore.onnxPath.toNativeUtf8();
    try {
      if (open(runtime, model) != 1) return false;
    } finally {
      malloc
        ..free(runtime)
        ..free(model);
    }
    final meta = _readMeta();
    _maxSeqLen = meta.$1;
    _tokenizer = YubaguWordPieceTokenizer(
      File(YubaguModelStore.vocabPath).readAsLinesSync(),
      maxLength: _maxSeqLen,
      doLowerCase: meta.$2,
    );
    final needs = lib.lookupFunction<_NeedsNative, _NeedsDart>(
      'yubagu_ort_needs_token_type_ids',
    );
    _needsTokenTypes = needs() == 1;
    _lib = lib;
    _opened = true;
    _loadedModel = YubaguModelStore.onnxPath;
    return true;
  }

  static List<double>? predictBatch(List<String> texts) {
    if (texts.isEmpty) return const [];
    if (!open() || _tokenizer == null || _lib == null) return null;
    final tokenizer = _tokenizer!;
    final rawTokens = [for (final text in texts) tokenizer.tokenize(text)];
    final maxTokens = rawTokens.fold<int>(0, (prev, item) => math.max(prev, item.length));
    final seqLen = math.min(_maxSeqLen, math.max(4, maxTokens + 2));
    final batch = texts.length;
    final ids = List<int>.filled(batch * seqLen, tokenizer.padId);
    final mask = List<int>.filled(batch * seqLen, 0);
    final types = List<int>.filled(batch * seqLen, 0);
    for (var b = 0; b < batch; b++) {
      final base = b * seqLen;
      final toks = rawTokens[b];
      final used = math.min(toks.length, seqLen - 2);
      ids[base] = tokenizer.clsId;
      mask[base] = 1;
      for (var i = 0; i < used; i++) {
        ids[base + 1 + i] = toks[i];
        mask[base + 1 + i] = 1;
      }
      ids[base + 1 + used] = tokenizer.sepId;
      mask[base + 1 + used] = 1;
    }

    final idsPtr = malloc<Int64>(ids.length);
    final maskPtr = malloc<Int64>(mask.length);
    final typePtr = malloc<Int64>(types.length);
    final outPtr = malloc<Float>(batch);
    try {
      for (var i = 0; i < ids.length; i++) {
        idsPtr[i] = ids[i];
        maskPtr[i] = mask[i];
        typePtr[i] = types[i];
      }
      final run = _lib!.lookupFunction<_RunNative, _RunDart>('yubagu_ort_run');
      final ok = run(
        batch,
        seqLen,
        idsPtr,
        maskPtr,
        _needsTokenTypes ? typePtr : nullptr,
        outPtr,
      );
      if (ok != 1) return null;
      return [for (var i = 0; i < batch; i++) outPtr[i]];
    } finally {
      malloc
        ..free(idsPtr)
        ..free(maskPtr)
        ..free(typePtr)
        ..free(outPtr);
    }
  }

  static void close() {
    final lib = _lib;
    if (lib != null) {
      lib.lookupFunction<_CloseNative, _CloseDart>('yubagu_ort_close')();
    }
    _lib = null;
    _opened = false;
    _loadedModel = null;
    _tokenizer = null;
  }

  static DynamicLibrary? _loadHelper() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      if (Platform.isWindows) path.join(exeDir, 'yubagu_ort.dll'),
      if (Platform.isLinux) ...[
        path.join(exeDir, 'lib', 'libyubagu_ort.so'),
        path.join(exeDir, 'libyubagu_ort.so'),
      ],
    ];
    for (final candidate in candidates) {
      if (!File(candidate).existsSync()) continue;
      try {
        return DynamicLibrary.open(candidate);
      } catch (_) {}
    }
    return null;
  }

  static (int, bool) _readMeta() {
    var maxLen = 192;
    var lower = false;
    try {
      final file = File(YubaguModelStore.metaPath);
      if (!file.existsSync()) return (maxLen, lower);
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is Map) {
        final ml = raw['max_length'];
        if (ml is num && ml >= 32 && ml <= 512) maxLen = ml.toInt();
        if (raw.containsKey('do_lower_case')) {
          lower = raw['do_lower_case'] == true;
        } else {
          final backbone = (raw['backbone'] as String? ?? '').toLowerCase();
          lower = backbone.isNotEmpty && !backbone.contains('bge-small-zh');
        }
      }
    } catch (_) {}
    return (maxLen, lower);
  }
}

typedef _OpenNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _OpenDart = int Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _NeedsNative = Int32 Function();
typedef _NeedsDart = int Function();
typedef _RunNative = Int32 Function(
  Int32,
  Int32,
  Pointer<Int64>,
  Pointer<Int64>,
  Pointer<Int64>,
  Pointer<Float>,
);
typedef _RunDart = int Function(
  int,
  int,
  Pointer<Int64>,
  Pointer<Int64>,
  Pointer<Int64>,
  Pointer<Float>,
);
typedef _CloseNative = Void Function();
typedef _CloseDart = void Function();
