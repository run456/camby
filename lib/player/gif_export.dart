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

/// v2.0.112：GIF 截取导出（修复网络流 TLS 参数 + 日志迁到公共目录）。
///
/// 技术路线：
///  1. FFmpegKit 先把所选片段**缓存成本地 MKV**（网络流带同源鉴权头，
///     自签证书跳过校验改用 FFmpeg 实际接收的 URL 查询参数 `tls_verify=0`）；
///  2. 再走 `palettegen + paletteuse` 两阶段编码，避免偏色和色带；
///  3. 产物写入公共 `Download/Camby`，失败日志也写到
///     `Download/Camby/GIF`，用户可以直接在文件管理器里打开。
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
///
/// v2.0.112：日志不再留在 App 私有的 `/data/user/0/...`，而是经
/// `saveToPublicDownloads()` 写入 `Download/Camby/GIF/last_export_*.log`；
/// 公共目录不可用时才降级到 App 外部私有目录，绝不写回 `/data/user/0`。
/// v2.0.120：GIF 导出三档，按分辨率 / 色数 / 帧率区分（用户实机选定）：
///
/// - [compact]：480px / 192 色 / 18fps —— 省空间，手机本地看；
/// - [balanced]：540px / 256 色 / 18fps —— 均衡，默认档；
/// - [high]：720px / 256 色 / 20fps —— 高清，投屏 / 放大看。
///
/// 色数 480 档用 192（而非 128）：GIF 用 LZW，192 色比 256 色省一档索引熵、
/// 体积略降，又明显好于 128 色的色带；540/720 保持 256 色保证画质。
enum GifQuality { compact, balanced, high }

extension GifQualitySpec on GifQuality {
  int get width => switch (this) {
        GifQuality.high => 720,
        GifQuality.balanced => 540,
        GifQuality.compact => 480,
      };
  int get fps => this == GifQuality.high ? 20 : 18;
  int get colors => this == GifQuality.compact ? 192 : 256;
  /// 精简为纯参数，三个芯片宽度接近、Wrap 放不下自动换行，不撑满弹窗。
  String get label => switch (this) {
        GifQuality.high => '720P·20帧',
        GifQuality.balanced => '540P·18帧',
        GifQuality.compact => '480P·18帧',
      };

  /// 色数文案单独展示，避免芯片过长。
  String get colorLabel => this == GifQuality.compact ? '192色' : '256色';
}

class GifClipRange {
  const GifClipRange(
    this.start,
    this.end, {
    this.quality = GifQuality.high,
  });

  final double start;
  final double end;

  /// v2.0.117：选段面板选中的导出档位。
  final GifQuality quality;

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

  /// 把完整日志写到用户能打开的公共 `Download/Camby/GIF`，返回展示路径；
  /// 公共目录不可用时降级到 App 外部私有目录，失败才返回空串。
  ///
  /// v2.0.112：不再写 `/data/user/0/...`，那是普通文件管理器进不去的
  /// App 数据目录。日志文件名带时间戳，避免 MediaStore 反复插入同名文件
  /// 变成 `last_export (1).log`；稳定名 `last_export.log` 仅作降级文件名。
  Future<String> _writeLogFile() async {
    final now = DateTime.now();
    final content = 'Camby GIF 导出日志 · $now\n'
        '────────────────────────────\n'
        '$_logBuffer';
    try {
      final cacheRoot = await getTemporaryDirectory();
      final cacheDir = Directory(
        '${cacheRoot.path}${Platform.pathSeparator}camby_gif_logs',
      );
      if (!cacheDir.existsSync()) await cacheDir.create(recursive: true);
      final cachePath =
          '${cacheDir.path}${Platform.pathSeparator}last_export.log';
      await File(cachePath).writeAsString(content, mode: FileMode.write);

      final saved = await saveToPublicDownloads(
        cacheFilePath: cachePath,
        displayName: 'last_export_${now.millisecondsSinceEpoch}.log',
        mimeType: 'text/plain',
        relativeSubDir: 'Camby/GIF',
      );
      if (saved.ok && saved.displayPath.isNotEmpty) return saved.displayPath;

      // 公共目录不可用（Android 9 / MediaStore 异常）时的兜底：
      // Android/data/cn.camby.camby/files/Camby/GIF，仍比 /data/user/0 可访问。
      Directory? base;
      try {
        base = await getExternalStorageDirectory();
      } catch (_) {}
      if (base == null) return '';
      final dir = Directory(
        '${base.path}${Platform.pathSeparator}Camby${Platform.pathSeparator}GIF',
      );
      if (!dir.existsSync()) await dir.create(recursive: true);
      final target = '${dir.path}${Platform.pathSeparator}last_export.log';
      await File(target).writeAsString(content, mode: FileMode.write);
      return target;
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
      quality: request.range.quality,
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

      final quality = range.quality;
      _set(0.48, '生成调色板', 'palettegen · ${quality.colors} 色');
      await _run(
        buildPaletteArguments(
          segmentPath: segment,
          palettePath: palette,
          range: range,
          quality: quality,
        ),
        phase: '生成调色板',
        progressFrom: 0.48,
        progressTo: 0.58,
        range: range,
      );

      _set(0.60, '编码 GIF',
          '${quality.width} px · ${quality.fps} fps · bayer dither');
      await _run(
        buildGifArguments(
          segmentPath: segment,
          palettePath: palette,
          outputPath: output,
          range: range,
          quality: quality,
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

/// 给同源网络流追加 TLS 选项。
///
/// v2.0.112：不要把 `tls_verify` 当全局命令行参数传给 FFmpegKit full 变体，
/// 它会报 `Option tls_verify not found.`；TLS 是下层协议私有选项，写进 URL
/// 查询串才能被正确消费。只在本项目自己注入鉴权头时追加，避免污染第三方
/// 签名 CDN 地址；保留已有 query / fragment，不重新编码整条 URL。
String appendTlsVerifyOption(String source) {
  if (!isRemoteSource(source) || source.contains('tls_verify=')) return source;
  final hash = source.indexOf('#');
  final base = hash < 0 ? source : source.substring(0, hash);
  final fragment = hash < 0 ? '' : source.substring(hash);
  final sep = base.contains('?') ? '&' : '?';
  return '$base${sep}tls_verify=0$fragment';
}

/// 把任意起止时间规整为 0.5～8 秒的合法选段。
GifClipRange normalizeClipRange({
  required double start,
  required double end,
  required double durationHint,
  GifQuality quality = GifQuality.high,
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
  return GifClipRange(s, e, quality: quality);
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
  final inputSource = headers == null ? source : appendTlsVerifyOption(source);
  if (headers != null) {
    // v2.0.112：命令行 `-tls_verify` 在 full/gnutls 变体会直接报未知选项；
    // 跳过自签证书校验改走 URL 查询参数，由下层 TLS 协议读取。
    args
      ..addAll(['-user_agent', 'Camby/2.0.146'])
      ..addAll(['-headers', headers]);
  }
  args
    ..addAll(['-ss', _fmt(range.start)])
    ..addAll(['-i', inputSource])
    ..addAll(['-t', _fmt(range.duration)])
    ..addAll(['-map', '0:v:0', '-an', '-c:v', 'copy'])
    ..addAll(['-avoid_negative_ts', 'make_zero'])
    ..addAll(['-y', segmentPath]);
  return args;
}

/// v2.0.120：GIF 编码参数按三档生成（见 [GifQuality]）：
/// 480px/192色/18fps、540px/256色/18fps、720px/256色/20fps。
/// 宽度取偶数（-2 保偶数）；bayer dither + diff_mode 保持不变。
String gifScaleFilter(GifQuality q) =>
    'fps=${q.fps},scale=${q.width}:-2:flags=lanczos';

String gifPaletteFilter(GifQuality q) =>
    '${gifScaleFilter(q)},palettegen=max_colors=${q.colors}';

String gifUseFilter(GifQuality q) =>
    '${gifScaleFilter(q)}[x];[x][1:v]paletteuse='
    'dither=bayer:bayer_scale=5:diff_mode=rectangle';

List<String> buildPaletteArguments({
  required String segmentPath,
  required String palettePath,
  required GifClipRange range,
  GifQuality quality = GifQuality.high,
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
    gifPaletteFilter(quality),
    '-y',
    palettePath,
  ];
}

List<String> buildGifArguments({
  required String segmentPath,
  required String palettePath,
  required String outputPath,
  required GifClipRange range,
  GifQuality quality = GifQuality.high,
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
    gifUseFilter(quality),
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
