import 'dart:io';

import 'package:flutter/services.dart';

/// v2.0.111：把 App 生成的文件统一保存到手机公共 `Download/Camby` 目录。
///
/// 走 Android 原生 `MediaStore.Downloads`（API 29+），**免存储权限、不弹授权框**：
/// Dart 侧先把文件写好到自己的 cache，再把**路径**传给原生层流式 copy 到公共
/// 目录；原生层失败或 Android 9 及更早时返回 [PublicSaveResult.fallback]，由
/// 调用方降级到 App 可写目录 —— 任何异常都不向上抛，保证 GIF / 字幕功能不崩。
class PublicSaveResult {
  const PublicSaveResult({
    required this.ok,
    required this.fallback,
    required this.displayPath,
    this.uri,
    this.error,
  });

  /// 是否成功落到公共 Download 目录。
  final bool ok;

  /// 是否走了降级（原生未实现 / API<29 / 写入失败）。
  final bool fallback;

  /// 给用户看 / 复制的路径。成功时为 `/storage/emulated/0/Download/Camby/xxx`；
  /// 降级时由调用方回填实际可读路径。
  final String displayPath;

  /// MediaStore content uri（仅记录，不用于 File 读写）。
  final String? uri;

  final String? error;
}

const String publicDownloadsChannel = 'cn.camby.camby/storage';
const String publicDownloadsSubDir = 'Camby';

/// 把 [cacheFilePath] 指向的已有文件保存到公共 `Download/Camby/[relativeSubDir]`。
///
/// [displayName] 含扩展名；[mimeType] 如 `image/gif` / `text/plain`。
/// 非 Android 平台或任何异常都返回 [PublicSaveResult] 的 fallback 结果，
/// 调用方据此决定是否降级写本地可读目录。
Future<PublicSaveResult> saveToPublicDownloads({
  required String cacheFilePath,
  required String displayName,
  required String mimeType,
  String relativeSubDir = publicDownloadsSubDir,
}) async {
  final fallback = PublicSaveResult(
    ok: false,
    fallback: true,
    displayPath: '',
    error: 'platform_unsupported',
  );
  if (!Platform.isAndroid) return fallback;

  try {
    final res = await const MethodChannel(publicDownloadsChannel)
        .invokeMapMethod<String, dynamic>('saveToDownloads', <String, dynamic>{
      'sourcePath': cacheFilePath,
      'displayName': displayName,
      'mimeType': mimeType,
      'relativeSubDir': relativeSubDir,
    });
    if (res == null) {
      return PublicSaveResult(
        ok: false,
        fallback: true,
        displayPath: '',
        error: 'null_result',
      );
    }
    return PublicSaveResult(
      ok: res['ok'] == true,
      fallback: res['fallback'] == true,
      displayPath: (res['displayPath'] as String?) ?? '',
      uri: res['uri'] as String?,
      error: res['error'] as String?,
    );
  } on MissingPluginException {
    return const PublicSaveResult(
      ok: false,
      fallback: true,
      displayPath: '',
      error: 'channel_missing',
    );
  } catch (e) {
    return PublicSaveResult(
      ok: false,
      fallback: true,
      displayPath: '',
      error: '$e',
    );
  }
}
