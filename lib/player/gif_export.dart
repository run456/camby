import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_full/log.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:ffmpeg_kit_flutter_new_full/statistics.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../storage/public_downloads.dart';

/// v2.0.111：GIF 截取导出（修复 v2.0.109 失败详情不可见 + 日志落盘）。
///
/// 技术路线：
///  1. FFmpegKit 先把所选片段**缓存成本地 MKV**（网络流带同源鉴权头 +
///     `-tls_verify 0` 放行自签证书）；
///  2. 再走 `palettegen + paletteuse` 两阶段编码，避免偏色和色带；
///  3. 产物落到 App 文档目录，播放页负责「已保存 / 分享 / 复制路径」。
///
/// v2.0.109 两处关键修复（v2.0.108 无论本地/网络都失败的直接原因）：
///  * 临时目录由 `Directory.systemTemp`（Android=/data/local/tmp，普通 App
///    无写权限）改为 `getTemporaryDirectory()`（App 私有 cache）——
///    原先 `createTemp` 一上来就抛异常，本地与网络导出全军覆没；
///  * FFmpegKit 由不含 TLS 的 `video` 变体（`--disable-openssl`，https 取流
///    直接 `Protocol not found`）换成同为 LGPL 的 `full` 变体（含 gnutls），
///    网络流 https 取流恢复可用。
///
/// v2.0.110：失败时把错误详情写入 `lastError` 并落盘 `last_export.log`，
/// 面板不再被立即关闭，用户可一键复制错误详情发给开发者。
class GifClipRange {
  const GifClipRange(this.start, this.end);

  final double start;
  final double end;

  double get duration => end - start;
}

class GifExportRequest {
  const GifExportRequest({
    required this.source,
    required this.range,
    required this.name,
    required this.totalDuration,
    this.headers = const <String, String>{},
  });

  /// 播放器当前实际取流地址：本地文件路径或 http(s) 网络流。
  final String source;

  /// 选段范围（秒）。
  final GifClipRange range;

  /// 影片总时长（秒），用于规整选段上界。
  final double totalDuration;

  /// 输出文件名主体，调用方已做展示名清洗。
  final String name;

  /// 只对同源服务器地址注入，调用方用 `server.headersFor(url)` 传入。
  final Map<String, String> headers;
}

class GifExportResult {
  const GifExportResult({
    required this.path,
    required this.bytes,
    required this.duration,
    this.previewPath = '',
    this.isPublic = false,
    this.publicUri,
  });

  /// 展示 / 复制给用户的路径：成功落公共目录时为
  /// `/storage/emulated/0/Download/Camby/xxx.gif`，降级时为实际可读路径。
  final String path;

  final int bytes;
  final double duration;

  /// cache 里的实际文件，供 `Image.file` 预览与 `XFile` 分享使用。
  /// Android 11+ 无法用 `File(公共路径)` 直接读取，预览/分享一律走这里。
  final String previewPath;

  /// 是否成功写入公共 Download/Camby（false 表示走了降级路径）。
  final bool isPublic;

  /// MediaStore content uri，仅记录。
  final String? publicUri;
}

class GifExportCanceled implements Exception {
  const GifExportCanceled();
}

class GifExportException implements Exception {
  const GifExportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一次导出过程的状态。取消时直接对当前 FFmpeg session 发 cancel。
class GifExportController {
  final ValueNotifier<double> progress = ValueNotifier<double>(0);
  final ValueNotifier<String> stage = ValueNotifier<String>('准备片段');
  final ValueNotifier<String> detail = ValueNotifier<String>('');
  /// v2.0.110：失败详情（含日志文件路径），供面板展示与一键复制。
  final ValueNotifier<String> lastError = ValueNotifier<String>('');

  final StringBuffer _logBuffer = StringBuffer();
  int? _sessionId;
  bool _cancelled = false;

  /// 记录一条导出日志。命令里的 -headers 值在调用处已脱敏。
  void _logLine(String line) => _logBuffer.writeln(line);

  /// 记录命令时剔除 -headers 的值，避免把鉴权 token 写进日志/剪贴板。
  List<String> _safeCommand(List<String> args) {
    final out = <String>[];
    for (var i = 0; i < args.length; i++) {
      if (args[i] == '-headers' && i + 1 < args.length) {
        out..add('-headers')..add('***');
        i++;
      } else {
        out.add(args[i]);
      }
    }
    return out;
  }

  /// 把完整日志落到 App 文档目录，返回路径；失败时返回空串。
  Future<String> _writeLogFile() async {
    try {
      final dir = await gifOutputDirectory();
      final path = '${dir.path}${Platform.pathSeparator}last_export.log';
      await File(path).writeAsString(
        'Camby GIF 导出日志 · ${DateTime.now()}\n'
        '────────────────────────────\n'
        '$_logBuffer',
        mode: FileMode.write,
      );
      return path;
    } catch (_) {
      return '';
    }
  }

  /// v2.0.111：公共目录写入失败时的降级——复制 cache 文件到 App 外部私有
  /// 可写目录（文件管理器可见、免权限）。再失败就返回原 cache 路径，
  /// 保证结果面板始终有可预览 / 分享的文件，功能不崩。
  Future<String> _saveGifFallback(String cachePath, String fileName) async {
    try {
      Directory base;
      try {
        base = await getExternalStorageDirectory() ??
            await getApplicationDocumentsDirectory();
      } catch (_) {
        base = await getApplicationDocumentsDirectory();
      }
      final dir = Directory(
        '${base.path}${Platform.pathSeparator}Camby'
        '${Platform.pathSeparator}GIF',
      );
      if (!dir.existsSync()) await dir.create(recursive: true);
      final target = '${dir.path}${Platform.pathSeparator}$fileName';
      await File(cachePath).copy(target);
      return target;
    } catch (_) {
      return cachePath;
    }
  }

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    final id = _sessionId;
    if (id != null) unawaited(FFmpegKit.cancel(id));
    _safeSet(() => detail.value = '正在取消…');
  }

  Future<GifExportResult> export(GifExportRequest request) async {
    _logBuffer.clear();
    final range = normalizeClipRange(
      start: request.range.start,
      end: request.range.end,
      durationHint: request.totalDuration,
    );
    // v2.0.109：绝不能用 Directory.systemTemp —— Android 上它指向
    // /data/local/tmp，普通 App 没有写权限，createTemp 会直接抛异常，
    // 导致本地/网络所有 GIF 导出在第一阶段就失败。改用 App 私有 cache。
    final tmpRoot = await getTemporaryDirectory();
    final dir = await tmpRoot.createTemp('camby_gif_');
    final segment = '${dir.path}${Platform.pathSeparator}clip.mkv';
    final palette = '${dir.path}${Platform.pathSeparator}palette.png';
    final fileName = '${sanitizeGifName(request.name)}_'
        '${DateTime.now().millisecondsSinceEpoch}.gif';
    // v2.0.111：GIF 先输出到一个**独立的持久 cache 文件**——它不在下面
    // finally 会删除的 `camby_gif_` 临时目录内，导出完成后还要留给结果面板
    // 做 Image.file 预览与 XFile 分享（Android 11+ 无法用 File 读公共路径）。
    final exportDir = Directory(
      '${tmpRoot.path}${Platform.pathSeparator}camby_gif_exports',
    );
    if (!exportDir.existsSync()) {
      await exportDir.create(recursive: true);
    }
    final output = '${exportDir.path}${Platform.pathSeparator}$fileName';
    final network = isRemoteSource(request.source);
    final headers = network ? buildFfmpegHeaders(request.headers) : null;

    try {
      _set(0.02, '缓存片段', '先截取 ${range.duration.toStringAsFixed(1)} 秒片段');
      final cacheArgs = buildCacheSegmentArguments(
        source: request.source,
        segmentPath: segment,
        range: range,
        headers: headers,
      );
      await _run(
        cacheArgs,
        phase: '缓存片段',
        progressFrom: 0.05,
        progressTo: 0.45,
        range: range,
      );

      _set(0.48, '生成调色板', 'palettegen · 256 色');
      await _run(
        buildPaletteArguments(
          segmentPath: segment,
          palettePath: palette,
          range: range,
        ),
        phase: '生成调色板',
        progressFrom: 0.48,
        progressTo: 0.58,
        range: range,
      );

      _set(0.60, '编码 GIF', '720px · 25fps · bayer dither');
      await _run(
        buildGifArguments(
          segmentPath: segment,
          palettePath: palette,
          outputPath: output,
          range: range,
        ),
        phase: '编码 GIF',
        progressFrom: 0.60,
        progressTo: 0.98,
        range: range,
      );

      final file = File(output);
      if (!file.existsSync() || file.lengthSync() <= 0) {
        throw const GifExportException('GIF 文件为空');
      }
      final head = file.openSync().readByteSync();
      if (head != 0x47) {
        throw const GifExportException('GIF 文件头异常');
      }
      final bytes = file.lengthSync();

      // v2.0.111：写公共 Download/Camby（免权限）。失败则降级到 App 外部
      // 可写目录，保证功能不崩；无论哪种，预览/分享都走 cache 的 output。
      _set(0.99, '保存文件', '写入 Download/Camby');
      final saved = await saveToPublicDownloads(
        cacheFilePath: output,
        displayName: fileName,
        mimeType: 'image/gif',
      );
      String displayPath;
      bool isPublic;
      String? publicUri;
      if (saved.ok && saved.displayPath.isNotEmpty) {
        displayPath = saved.displayPath;
        isPublic = true;
        publicUri = saved.uri;
      } else {
        final fallback = await _saveGifFallback(output, fileName);
        displayPath = fallback;
        isPublic = false;
      }
      _logLine('[保存] ${isPublic ? "公共目录" : "降级目录"}：$displayPath');

      _set(1, '完成', isPublic ? '已保存到 Download/Camby' : '已保存到手机');
      return GifExportResult(
        path: displayPath,
        bytes: bytes,
        duration: range.duration,
        previewPath: output,
        isPublic: isPublic,
        publicUri: publicUri,
      );
    } on GifExportCanceled {
      _safeSet(() {
        stage.value = '已取消';
        detail.value = '导出已取消';
      });
      rethrow;
    } catch (e) {
      final msg = e.toString();
      final logPath = await _writeLogFile();
      final full = logPath.isEmpty ? msg : '$msg\n完整日志：$logPath';
      _safeSet(() {
        stage.value = '失败';
        detail.value = msg;
        lastError.value = full;
      });
      rethrow;
    } finally {
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
      _sessionId = null;
    }
  }

  Future<void> _run(
    List<String> args, {
    required String phase,
    required double progressFrom,
    required double progressTo,
    required GifClipRange range,
  }) async {
    if (_cancelled) throw const GifExportCanceled();
    final done = Completer<FFmpegSession>();
    final logs = <String>[];
    _logLine('[$phase] ' + _safeCommand(args).join(' '));

    final session = await FFmpegKit.executeWithArgumentsAsync(
      args,
      (s) {
        if (!done.isCompleted) done.complete(s);
      },
      (Log log) {
        final msg = log.getMessage();
        if (msg.isEmpty) return;
        logs.add(msg);
        _logLine('[$phase] ' + msg);
        if (logs.length > 20) logs.removeAt(0);
        _safeSet(() => detail.value = msg.length > 140 ? msg.substring(0, 140) : msg);
      },
      (Statistics statistics) {
        final totalMs = math.max(1, (range.duration * 1000).round());
        final p = (statistics.getTime() / totalMs).clamp(0.0, 1.0);
        _safeSet(() => progress.value = progressFrom + (progressTo - progressFrom) * p);
      },
    );

    _sessionId = session.getSessionId();
    if (_cancelled) {
      unawaited(FFmpegKit.cancel(_sessionId!));
      throw const GifExportCanceled();
    }

    final ended = await done.future.timeout(
      const Duration(minutes: 12),
      onTimeout: () {
        final id = _sessionId;
        if (id != null) unawaited(FFmpegKit.cancel(id));
        throw const GifExportException('FFmpeg 超时，已停止');
      },
    );
    final rc = await ended.getReturnCode();
    if (_cancelled || ReturnCode.isCancel(rc)) throw const GifExportCanceled();
    if (!ReturnCode.isSuccess(rc)) {
      final tail = logs.isEmpty
          ? '退出码 $rc'
          : logs.skip(math.max(0, logs.length - 3)).join(' | ');
      _logLine('[$phase] 失败，退出码 $rc：$tail');
      throw GifExportException('$phase失败：$tail');
    }
    _logLine('[$phase] 完成');
  }

  void _set(double value, String phase, String text) {
    _safeSet(() {
      progress.value = value;
      stage.value = phase;
      detail.value = text;
    });
  }

  void _safeSet(void Function() action) {
    try {
      action();
    } catch (_) {}
  }
}

/// 是否网络流。file:// 与本机路径都按本地文件处理。
bool isRemoteSource(String source) =>
    source.startsWith('http://') || source.startsWith('https://');

/// FFmpeg `-headers` 需要 CRLF 结尾；去掉值里的换行，避免注入额外请求头。
String? buildFfmpegHeaders(Map<String, String> headers) {
  if (headers.isEmpty) return null;
  final cleaned = headers.entries
      .where((e) => e.key.trim().isNotEmpty && e.value.isNotEmpty)
      .map(
        (e) =>
            '${e.key.trim()}: ${e.value.replaceAll(RegExp(r'[\r\n]'), '')}',
      )
      .toList();
  if (cleaned.isEmpty) return null;
  return '${cleaned.join('\r\n')}\r\n';
}

/// 把任意起止时间规整为 0.5～8 秒的合法选段。
GifClipRange normalizeClipRange({
  required double start,
  required double end,
  required double durationHint,
}) {
  const maxLen = 8.0;
  const minLen = 0.5;
  final total = durationHint.isFinite && durationHint > 0 ? durationHint : maxLen;
  var s = start.isFinite ? start : 0.0;
  var e = end.isFinite ? end : s + 4;
  s = s.clamp(0.0, math.max(0.0, total - minLen)).toDouble();
  e = e.clamp(s + minLen, math.min(total, s + maxLen)).toDouble();
  if (e - s < minLen) {
    s = math.max(0.0, e - minLen).toDouble();
  }
  return GifClipRange(s, e);
}

String _fmt(double seconds) => seconds.toStringAsFixed(3);

/// 先缓存片段。MKV 容器对 MP4/TS 的 `-c copy` 都更宽容。
List<String> buildCacheSegmentArguments({
  required String source,
  required String segmentPath,
  required GifClipRange range,
  required String? headers,
}) {
  final args = <String>['-hide_banner', '-loglevel', 'error'];
  if (headers != null) {
    args
      ..addAll(['-user_agent', 'Camby/2.0.111'])
      ..addAll(['-headers', headers])
      // 绿联 / 家用 NAS 常用自签证书，取流时按项目既有策略跳过校验
      ..addAll(['-tls_verify', '0']);
  }
  args
    ..addAll(['-ss', _fmt(range.start)])
    ..addAll(['-i', source])
    ..addAll(['-t', _fmt(range.duration)])
    ..addAll(['-map', '0:v:0', '-an', '-c:v', 'copy'])
    ..addAll(['-avoid_negative_ts', 'make_zero'])
    ..addAll(['-y', segmentPath]);
  return args;
}

const String gifPaletteFilter =
    'fps=25,scale=720:-2:flags=lanczos,palettegen=max_colors=256';

const String gifUseFilter =
    'fps=25,scale=720:-2:flags=lanczos[x];[x][1:v]paletteuse='
    'dither=bayer:bayer_scale=5:diff_mode=rectangle';

List<String> buildPaletteArguments({
  required String segmentPath,
  required String palettePath,
  required GifClipRange range,
}) {
  return <String>[
    '-hide_banner',
    '-loglevel',
    'error',
    '-i',
    segmentPath,
    '-t',
    _fmt(range.duration),
    '-vf',
    gifPaletteFilter,
    '-y',
    palettePath,
  ];
}

List<String> buildGifArguments({
  required String segmentPath,
  required String palettePath,
  required String outputPath,
  required GifClipRange range,
}) {
  return <String>[
    '-hide_banner',
    '-loglevel',
    'error',
    '-i',
    segmentPath,
    '-i',
    palettePath,
    '-lavfi',
    gifUseFilter,
    '-t',
    _fmt(range.duration),
    '-loop',
    '0',
    '-y',
    outputPath,
  ];
}

String sanitizeGifName(String raw) {
  final cleaned = raw
      .replaceAll(RegExp(r'[<>:"/\\|?*\u0000-\u001F]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) return 'camby_gif';
  final short = cleaned.length > 48 ? cleaned.substring(0, 48) : cleaned;
  return short.trim();
}

Future<Directory> gifOutputDirectory() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}${Platform.pathSeparator}Camby'
      '${Platform.pathSeparator}GIF');
  if (!dir.existsSync()) await dir.create(recursive: true);
  return dir;
}
