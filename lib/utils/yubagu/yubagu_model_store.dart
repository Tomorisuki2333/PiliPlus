import 'dart:io';
import 'dart:isolate';

import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/yubagu/filter_config.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;

enum YubaguModelDownloadState { missing, downloading, ready, failed }

/// Downloads the ONNX model pack and runtime only after the user selects
/// the in-app model option. Neither artifact is bundled in the APK.
abstract final class YubaguModelStore {
  static const pageUrl =
      'https://github.com/Tomorisuki2333/io.github.tomorisuki2333.blockerai/blob/main/app/src/main/assets/builtin_yubagu_onnx_v4.zip';

  static const modelSha256 =
      '7bd9478c2fc6b47226a3f1bca0eb0c0d66cc341968801aa30a5633d6655b6498';
  static const modelZipBytes = 7509956;
  static const runtimeAarBytes = 27867924;
  static const runtimeWinBytes = 65562355;
  static const runtimeLinuxBytes = 6184676;

  static const githubDownloadUrls = [
    'https://raw.githubusercontent.com/Tomorisuki2333/io.github.tomorisuki2333.blockerai/main/app/src/main/assets/builtin_yubagu_onnx_v4.zip',
    'https://github.com/Tomorisuki2333/io.github.tomorisuki2333.blockerai/raw/main/app/src/main/assets/builtin_yubagu_onnx_v4.zip',
    'https://cdn.jsdelivr.net/gh/Tomorisuki2333/io.github.tomorisuki2333.blockerai@main/app/src/main/assets/builtin_yubagu_onnx_v4.zip',
  ];

  static const ghProxyDownloadUrls = [
    'https://gh-proxy.org/https://raw.githubusercontent.com/Tomorisuki2333/io.github.tomorisuki2333.blockerai/main/app/src/main/assets/builtin_yubagu_onnx_v4.zip',
    'https://gh-proxy.com/https://raw.githubusercontent.com/Tomorisuki2333/io.github.tomorisuki2333.blockerai/main/app/src/main/assets/builtin_yubagu_onnx_v4.zip',
  ];

  static List<String> get downloadUrls {
    if (Pref.yubaguModelMirror == YubaguModelMirror.ghProxy) {
      return [...ghProxyDownloadUrls, ...githubDownloadUrls];
    }
    return [...githubDownloadUrls, ...ghProxyDownloadUrls];
  }

  static const runtimeVersion = '1.20.0';
  static const runtimeSha256 =
      '07a8f71ef890afed8c6087a56220e6d558a492804276ee2dd7cb7f6262242027';
  static const runtimeDownloadUrls = [
    'https://repo1.maven.org/maven2/com/microsoft/onnxruntime/onnxruntime-android/1.20.0/onnxruntime-android-1.20.0.aar',
    'https://repo.maven.apache.org/maven2/com/microsoft/onnxruntime/onnxruntime-android/1.20.0/onnxruntime-android-1.20.0.aar',
    'https://maven.aliyun.com/repository/central/com/microsoft/onnxruntime/onnxruntime-android/1.20.0/onnxruntime-android-1.20.0.aar',
    'https://mirrors.cloud.tencent.com/nexus/repository/maven-public/com/microsoft/onnxruntime/onnxruntime-android/1.20.0/onnxruntime-android-1.20.0.aar',
    'https://repo.huaweicloud.com/repository/maven/com/microsoft/onnxruntime/onnxruntime-android/1.20.0/onnxruntime-android-1.20.0.aar',
  ];

  static const onnxName = 'model_int8.onnx';
  static const vocabName = 'vocab.txt';
  static const metaName = 'meta.json';
  static const runtimeDirName = 'runtime';
  static String get ortLibName {
    if (Platform.isWindows) return 'onnxruntime.dll';
    return 'libonnxruntime.so';
  }

  static const ortJniLibName = 'libonnxruntime4j_jni.so';
  static const ortWinSharedName = 'onnxruntime_providers_shared.dll';
  static const ortLinuxSharedName = 'libonnxruntime_providers_shared.so';

  static const runtimeWinSha256 =
      'b372de85cedd9387a0d4386b982265e8420e5bcc2f29394317e76525b832942e';
  static const runtimeLinuxSha256 =
      'aa70d48b22e264b82e83f63245b51ddc9a47ae4a3a66903efaff1ba68b7b5930';
  static const runtimeWinUrls = [
    'https://github.com/microsoft/onnxruntime/releases/download/v1.20.0/onnxruntime-win-x64-1.20.0.zip',
    'https://gh-proxy.org/https://github.com/microsoft/onnxruntime/releases/download/v1.20.0/onnxruntime-win-x64-1.20.0.zip',
  ];
  static const runtimeLinuxUrls = [
    'https://github.com/microsoft/onnxruntime/releases/download/v1.20.0/onnxruntime-linux-x64-1.20.0.tgz',
    'https://gh-proxy.org/https://github.com/microsoft/onnxruntime/releases/download/v1.20.0/onnxruntime-linux-x64-1.20.0.tgz',
  ];

  static const _channel = MethodChannel('com.example.piliplus/yubagu_ai');

  static final revision = ValueNotifier<int>(0);
  static YubaguModelDownloadState state = YubaguModelDownloadState.missing;
  static double progress = 0;
  static String? lastError;
  static String phase = '';
  static Future<bool>? _inflight;
  static VoidCallback? _progressListener;

  static String get modelDir => path.join(appSupportDirPath, 'yubagu_model');
  static String get onnxPath => path.join(modelDir, onnxName);
  static String get vocabPath => path.join(modelDir, vocabName);
  static String get metaPath => path.join(modelDir, metaName);
  static String get runtimeDir => path.join(modelDir, runtimeDirName);
  static String get ortLibPath => path.join(runtimeDir, ortLibName);
  static String get ortJniLibPath => path.join(runtimeDir, ortJniLibName);
  static String get ortSharedLibPath => path.join(
    runtimeDir,
    Platform.isWindows ? ortWinSharedName : ortLinuxSharedName,
  );

  static bool get isModelReady {
    try {
      final onnx = File(onnxPath);
      final vocab = File(vocabPath);
      return onnx.existsSync() &&
          onnx.lengthSync() > 1024 &&
          vocab.existsSync() &&
          vocab.lengthSync() > 256;
    } catch (_) {
      return false;
    }
  }

  static bool get isRuntimeReady {
    try {
      final ort = File(ortLibPath);
      if (!ort.existsSync() || ort.lengthSync() <= 1024) return false;
      if (Platform.isAndroid) {
        final jni = File(ortJniLibPath);
        return jni.existsSync() && jni.lengthSync() > 1024;
      }
      if (Platform.isWindows || Platform.isLinux) {
        final shared = File(ortSharedLibPath);
        return shared.existsSync() && shared.lengthSync() > 1024;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static bool get isReady => isModelReady && isRuntimeReady;

  static int get installedBytes {
    var total = 0;
    for (final filePath in [
      onnxPath,
      vocabPath,
      metaPath,
      ortLibPath,
      if (Platform.isAndroid) ortJniLibPath,
      if (Platform.isWindows || Platform.isLinux) ortSharedLibPath,
    ]) {
      try {
        final file = File(filePath);
        if (file.existsSync()) total += file.lengthSync();
      } catch (_) {}
    }
    return total;
  }

  static String get sizeText {
    if (isReady) {
      return '总体积 ${_formatSize(installedBytes)}';
    }
    final runtimeBytes = Platform.isWindows
        ? runtimeWinBytes
        : Platform.isLinux
        ? runtimeLinuxBytes
        : runtimeAarBytes;
    return '预计下载 ${_formatSize(modelZipBytes + runtimeBytes)}';
  }

  static String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  static String get statusText {
    if (isReady) {
      state = YubaguModelDownloadState.ready;
      return '模型和运行库已下载，可在本机复核灰区评论，$sizeText';
    }
    final status = switch (state) {
      YubaguModelDownloadState.downloading => phase.startsWith('正在')
          ? phase
          : '正在下载$phase ${(progress * 100).clamp(0, 100).toStringAsFixed(0)}%（需先下载运行库，再下载模型）',
      YubaguModelDownloadState.failed =>
        '下载失败${lastError == null ? '' : '：$lastError'}，点此重试',
      _ => '未下载。需要先下载模型和运行库才能使用',
    };
    return '$status，$sizeText';
  }

  static void refreshFromDisk() {
    final previous = state;
    if (isReady) {
      state = YubaguModelDownloadState.ready;
    } else if (state != YubaguModelDownloadState.downloading &&
        state != YubaguModelDownloadState.failed) {
      state = YubaguModelDownloadState.missing;
    }
    if (state != previous) {
      revision.value++;
    }
  }

  static Future<bool> ensureDownloaded({VoidCallback? onProgress}) {
    if (onProgress != null) {
      _progressListener = onProgress;
    }
    return _inflight ??= _downloadAll().whenComplete(() {
      _inflight = null;
      _progressListener = null;
    });
  }

  static void _notifyProgress() {
    revision.value++;
    _progressListener?.call();
  }

  static Future<bool> _downloadAll() async {
    refreshFromDisk();
    if (isReady) {
      state = YubaguModelDownloadState.ready;
      progress = 1;
      lastError = null;
      _notifyProgress();
      return true;
    }

    state = YubaguModelDownloadState.downloading;
    progress = 0;
    lastError = null;
    _notifyProgress();

    Directory(modelDir).createSync(recursive: true);
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(minutes: 3),
        followRedirects: true,
        headers: const {'User-Agent': 'PiliPlus'},
      ),
    );

    try {
      if (!isRuntimeReady) {
        phase = '运行库';
        progress = 0;
        _notifyProgress();
        await _downloadRuntime(dio);
      }
      if (!isModelReady) {
        phase = '模型';
        progress = 0;
        _notifyProgress();
        await _downloadModel(dio);
      }
      refreshFromDisk();
      if (!isReady) {
        throw StateError('模型或运行库不完整');
      }
      state = YubaguModelDownloadState.ready;
      progress = 1;
      phase = '';
      lastError = null;
      _notifyProgress();
      return true;
    } catch (e) {
      state = YubaguModelDownloadState.failed;
      lastError = _friendlyError(e);
      _notifyProgress();
      return false;
    }
  }

  static Future<void> _downloadRuntime(Dio dio) async {
    if (Platform.isWindows || Platform.isLinux) {
      await _downloadDesktopRuntime(dio);
      return;
    }
    final aarPath = path.join(modelDir, 'onnxruntime-android-$runtimeVersion.aar');
    final partPath = '$aarPath.part';
    final abi = await _deviceAbi();
    if (abi.isEmpty) {
      throw StateError('无法识别当前 CPU 架构');
    }
    Object? lastFailure;
    for (final url in runtimeDownloadUrls) {
      try {
        phase = '运行库';
        progress = 0;
        _notifyProgress();
        await dio.download(
          url,
          partPath,
          onReceiveProgress: (received, total) {
            if (total > 0) {
              progress = received / total;
              _notifyProgress();
            }
          },
        );
        final part = File(partPath);
        if (!part.existsSync() || part.lengthSync() < 1024 * 1024) {
          throw StateError('运行库下载不完整');
        }
        phase = '正在校验运行库';
        _notifyProgress();
        if (File(aarPath).existsSync()) {
          File(aarPath).deleteSync();
        }
        part.renameSync(aarPath);
        phase = '正在解压运行库';
        _notifyProgress();
        final extractAarPath = aarPath;
        final extractRuntimeDir = runtimeDir;
        final extractAbi = abi;
        const extractSha = runtimeSha256;
        await Isolate.run(
          () => yubaguVerifyAndExtractRuntime(
            extractAarPath,
            extractRuntimeDir,
            extractAbi,
            extractSha,
          ),
        );
        if (!isRuntimeReady) {
          throw StateError('运行库缺少当前架构的 .so 文件');
        }
        return;
      } catch (e) {
        lastFailure = e;
        try {
          final part = File(partPath);
          if (part.existsSync()) part.deleteSync();
        } catch (_) {}
      }
    }
    throw lastFailure ?? StateError('运行库下载失败');
  }

  static String _friendlyError(Object error) {
    if (error is DioException) {
      final code = error.response?.statusCode;
      if (code == 404) {
        return '下载地址不可用';
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.connectionError) {
        return '网络连接失败';
      }
      return '网络请求失败';
    }
    final text = error.toString().replaceFirst('Bad state: ', '');
    return text.length > 40 ? '${text.substring(0, 40)}…' : text;
  }

  static Future<void> _downloadModel(Dio dio) async {
    final zipPath = path.join(modelDir, 'builtin_yubagu_onnx_v4.zip');
    final partPath = '$zipPath.part';
    Object? lastFailure;
    for (final url in downloadUrls) {
      try {
        phase = '模型';
        progress = 0;
        _notifyProgress();
        await dio.download(
          url,
          partPath,
          onReceiveProgress: (received, total) {
            if (total > 0) {
              progress = received / total;
              _notifyProgress();
            }
          },
        );
        final part = File(partPath);
        if (!part.existsSync() || part.lengthSync() < 1024 * 1024) {
          throw StateError('模型下载不完整');
        }
        final digest = sha256.convert(part.readAsBytesSync()).toString();
        if (digest != modelSha256) {
          throw StateError('模型校验失败');
        }
        if (File(zipPath).existsSync()) {
          File(zipPath).deleteSync();
        }
        part.renameSync(zipPath);
        phase = '正在解压模型';
        _notifyProgress();
        final unpackZipPath = zipPath;
        final unpackModelDir = modelDir;
        await Isolate.run(
          () => yubaguUnpackModel(unpackZipPath, unpackModelDir),
        );
        if (!isModelReady) {
          throw StateError('压缩包缺少 model_int8.onnx 或 vocab.txt');
        }
        return;
      } catch (e) {
        lastFailure = e;
        try {
          final part = File(partPath);
          if (part.existsSync()) part.deleteSync();
        } catch (_) {}
      }
    }
    throw lastFailure ?? StateError('模型下载失败');
  }

  static Future<void> _downloadDesktopRuntime(Dio dio) async {
    final isWin = Platform.isWindows;
    final archiveName = isWin
        ? 'onnxruntime-win-x64-$runtimeVersion.zip'
        : 'onnxruntime-linux-x64-$runtimeVersion.tgz';
    final archivePath = path.join(modelDir, archiveName);
    final partPath = '$archivePath.part';
    final urls = isWin ? runtimeWinUrls : runtimeLinuxUrls;
    final expectedSha = isWin ? runtimeWinSha256 : runtimeLinuxSha256;
    Object? lastFailure;
    for (final url in urls) {
      try {
        phase = '运行库';
        progress = 0;
        _notifyProgress();
        await dio.download(
          url,
          partPath,
          onReceiveProgress: (received, total) {
            if (total > 0) {
              progress = received / total;
              _notifyProgress();
            }
          },
        );
        final part = File(partPath);
        if (!part.existsSync() || part.lengthSync() < 1024 * 1024) {
          throw StateError('运行库下载不完整');
        }
        phase = '正在校验运行库';
        _notifyProgress();
        if (File(archivePath).existsSync()) {
          File(archivePath).deleteSync();
        }
        part.renameSync(archivePath);
        phase = '正在解压运行库';
        _notifyProgress();
        final extractArchivePath = archivePath;
        final extractRuntimeDir = runtimeDir;
        final extractSha = expectedSha;
        final extractWindows = isWin;
        await Isolate.run(
          () => yubaguExtractDesktopRuntime(
            extractArchivePath,
            extractRuntimeDir,
            extractSha,
            extractWindows,
          ),
        );
        if (!isRuntimeReady) {
          throw StateError('运行库缺少当前平台的库文件');
        }
        return;
      } catch (e) {
        lastFailure = e;
        try {
          final part = File(partPath);
          if (part.existsSync()) part.deleteSync();
        } catch (_) {}
      }
    }
    throw lastFailure ?? StateError('运行库下载失败');
  }

  static Future<String> _deviceAbi() async {
    if (Platform.isWindows) return 'win-x64';
    if (Platform.isLinux) return 'linux-x64';
    try {
      return await _channel
              .invokeMethod<String>('deviceAbi')
              .timeout(const Duration(seconds: 5)) ??
          '';
    } catch (_) {
      return '';
    }
  }
}

void yubaguVerifyAndExtractRuntime(
  String aarPath,
  String runtimeDir,
  String abi,
  String expectedSha,
) {
  final bytes = File(aarPath).readAsBytesSync();
  final digest = sha256.convert(bytes).toString();
  if (digest != expectedSha) {
    throw StateError('运行库校验失败');
  }
  final archive = ZipDecoder().decodeBytes(bytes);
  Directory(runtimeDir).createSync(recursive: true);
  var wroteOrt = false;
  var wroteJni = false;
  for (final file in archive) {
    if (!file.isFile) continue;
    final name = file.name.replaceAll('\\', '/');
    if (name == 'jni/$abi/${YubaguModelStore.ortLibName}') {
      _writeRuntimeLib(
        path.join(runtimeDir, YubaguModelStore.ortLibName),
        file.content,
      );
      wroteOrt = true;
    } else if (name == 'jni/$abi/${YubaguModelStore.ortJniLibName}') {
      _writeRuntimeLib(
        path.join(runtimeDir, YubaguModelStore.ortJniLibName),
        file.content,
      );
      wroteJni = true;
    }
  }
  if (!wroteOrt || !wroteJni) {
    throw StateError('运行库不包含 $abi 架构');
  }
}

void _writeRuntimeLib(String filePath, List<int> content) {
  final file = File(filePath);
  if (file.existsSync()) {
    file.deleteSync();
  }
  file.writeAsBytesSync(content, flush: true);
}

void yubaguExtractDesktopRuntime(
  String archivePath,
  String runtimeDir,
  String expectedSha,
  bool windows,
) {
  final bytes = File(archivePath).readAsBytesSync();
  final digest = sha256.convert(bytes).toString();
  if (digest != expectedSha) {
    throw StateError('运行库校验失败');
  }
  final archive = windows
      ? ZipDecoder().decodeBytes(bytes)
      : TarDecoder().decodeBytes(GZipDecoder().decodeBytes(bytes));
  Directory(runtimeDir).createSync(recursive: true);
  final wanted = windows
      ? {
          YubaguModelStore.ortLibName,
          YubaguModelStore.ortWinSharedName,
        }
      : {
          YubaguModelStore.ortLibName,
          YubaguModelStore.ortLinuxSharedName,
        };
  final wrote = <String>{};
  for (final file in archive) {
    if (!file.isFile) continue;
    final base = path.basename(file.name);
    if (!wanted.contains(base)) continue;
    _writeRuntimeLib(path.join(runtimeDir, base), file.content);
    wrote.add(base);
  }
  if (!wrote.containsAll(wanted)) {
    throw StateError('运行库缺少当前平台的库文件');
  }
}

void yubaguUnpackModel(String zipPath, String modelDir) {
  final archive = ZipDecoder().decodeBytes(File(zipPath).readAsBytesSync());
  var wroteOnnx = false;
  var wroteVocab = false;
  for (final file in archive) {
    if (!file.isFile) continue;
    final base = path.basename(file.name).toLowerCase();
    final targetName = base.endsWith('.onnx')
        ? YubaguModelStore.onnxName
        : switch (base) {
            'vocab.txt' => YubaguModelStore.vocabName,
            'meta.json' => YubaguModelStore.metaName,
            _ => null,
          };
    if (targetName == null) continue;
    File(path.join(modelDir, targetName)).writeAsBytesSync(
      file.content,
      flush: true,
    );
    if (targetName == YubaguModelStore.onnxName) wroteOnnx = true;
    if (targetName == YubaguModelStore.vocabName) wroteVocab = true;
  }
  if (!wroteOnnx || !wroteVocab) {
    throw StateError('压缩包缺少模型文件');
  }
}
