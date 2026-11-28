import 'dart:io';

import 'package:camby/models.dart';
import 'package:camby/player/gif_export.dart';
import 'package:camby/widgets/gif_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String rel) => File(rel).readAsStringSync();

void main() {
  group('GIF 选段与命令参数', () {
    test('选段最长 8 秒，最短 0.5 秒，且不越过片尾', () {
      final long = normalizeClipRange(
        start: 10,
        end: 40,
        durationHint: 120,
      );
      expect(long.duration, lessThanOrEqualTo(8.0));

      final tail = normalizeClipRange(
        start: 117,
        end: 125,
        durationHint: 120,
      );
      expect(tail.end, lessThanOrEqualTo(120));
      expect(tail.duration, greaterThanOrEqualTo(0.5));

      final tiny = normalizeClipRange(
        start: 10,
        end: 10.01,
        durationHint: 120,
      );
      expect(tiny.duration, greaterThanOrEqualTo(0.5));
    });

    test('起点上界只受片长限制，不被 8 秒时长上限夹回片头', () {
      expect(
        gifMaxStart(totalDuration: 3600, clipDuration: 4),
        3596,
        reason: '1 小时影片应能从任意进度附近截取',
      );
      expect(gifMaxStart(totalDuration: 120, clipDuration: 8), 112);
      expect(gifMaxStart(totalDuration: 3, clipDuration: 8), 0);
      expect(gifMaxStart(totalDuration: 0, clipDuration: 4), 0);
      final sheet = src('lib/widgets/gif_sheet.dart');
      expect(sheet.contains('gifMaxStart('), isTrue);
      expect(sheet.contains('clamp(0.0, maxLen)'), isFalse,
          reason: 'maxLen 只能限制时长，不能限制截图起点');
    });

    test('网络头按 CRLF 拼装并去掉值里的换行，防止注入', () {
      final h = buildFfmpegHeaders({
        'X-Emby-Token': 'abc123',
        'X-Emby-Authorization': 'MediaBrowser Token="abc123"\r\nX-Evil: 1',
      });
      expect(h, isNotNull);
      expect(h!, contains('X-Emby-Token: abc123\r\n'));
      expect(h.contains('\r\nX-Evil:'), isFalse,
          reason: '值里的换行必须被吃掉，不能变成新的请求头');
      expect(h.endsWith('\r\n'), isTrue);
      expect(buildFfmpegHeaders(const {}), isNull);
    });

    test('缓存参数只注入同源鉴权头，不带 full/gnutls 不识别的 TLS 选项', () {
      final args = buildCacheSegmentArguments(
        source: 'https://nas/videos/1/stream',
        segmentPath: '/tmp/clip.mkv',
        range: const GifClipRange(12, 18),
        headers: 'X-Emby-Token: t\r\n',
      );
      final hi = args.indexOf('-headers');
      final ii = args.indexOf('-i');
      expect(hi, lessThan(ii));
      expect(args.contains('-tls_verify'), isFalse,
          reason: 'full/gnutls 变体不识别该选项，传了会在缓存片段阶段直接失败');
      expect(
        args.sublist(ii + 1, ii + 2),
        ['https://nas/videos/1/stream?tls_verify=0'],
      );
      expect(args, contains('-ss'));
      expect(args, contains('12.000'));
      expect(args, contains('6.000'));
      expect(args.last, '/tmp/clip.mkv');
      expect(args, contains('copy'));
    });

    test('自签证书跳过校验写进 URL 查询，保留原有 query 与 fragment', () {
      expect(
        appendTlsVerifyOption('https://nas/v/1'),
        'https://nas/v/1?tls_verify=0',
      );
      expect(
        appendTlsVerifyOption('https://nas/v/1?api_key=abc#t=10'),
        'https://nas/v/1?api_key=abc&tls_verify=0#t=10',
      );
      expect(
        appendTlsVerifyOption('https://nas/v/1?tls_verify=0'),
        'https://nas/v/1?tls_verify=0',
      );
      expect(appendTlsVerifyOption('/media/a.mkv'), '/media/a.mkv');
    });

    test('GIF 参数使用两阶段调色板且无限循环', () {
      final palette = buildPaletteArguments(
        segmentPath: '/tmp/clip.mkv',
        palettePath: '/tmp/p.png',
        range: const GifClipRange(1, 5),
      );
      final gif = buildGifArguments(
        segmentPath: '/tmp/clip.mkv',
        palettePath: '/tmp/p.png',
        outputPath: '/tmp/out.gif',
        range: const GifClipRange(1, 5),
      );
      expect(palette, contains(gifPaletteFilter(GifQuality.high)));
      // v2.0.120 三档：480/18/192、540/18/256、720/20/256。
      expect(GifQuality.high.width, 720);
      expect(GifQuality.high.fps, 20);
      expect(GifQuality.high.colors, 256);
      expect(GifQuality.balanced.width, 540);
      expect(GifQuality.balanced.fps, 18);
      expect(GifQuality.balanced.colors, 256);
      expect(GifQuality.compact.width, 480);
      expect(GifQuality.compact.fps, 18);
      expect(GifQuality.compact.colors, 192);
      expect(gifPaletteFilter(GifQuality.high),
          contains('fps=20,scale=720:-2:flags=lanczos,palettegen=max_colors=256'));
      expect(gifUseFilter(GifQuality.high),
          contains('fps=20,scale=720:-2:flags=lanczos'));
      expect(gifPaletteFilter(GifQuality.balanced),
          contains('fps=18,scale=540:-2:flags=lanczos,palettegen=max_colors=256'));
      expect(gifPaletteFilter(GifQuality.compact),
          contains('fps=18,scale=480:-2:flags=lanczos,palettegen=max_colors=192'));
      expect(gifUseFilter(GifQuality.compact),
          contains('fps=18,scale=480:-2:flags=lanczos'));
      expect(gifUseFilter(GifQuality.high),
          contains('paletteuse=dither=bayer:bayer_scale=5'));
      expect(gif, contains(gifUseFilter(GifQuality.high)));
      expect(gif, contains('-loop'));
      expect(gif[gif.indexOf('-loop') + 1], '0');
      expect(gif.last, '/tmp/out.gif');
    });

    test('v2.0.120：档位透传 —— 三档各自生成 480/540/720 命令，默认高清档 720/20', () {
      final compactRange = normalizeClipRange(
        start: 1,
        end: 5,
        durationHint: 120,
        quality: GifQuality.compact,
      );
      expect(compactRange.quality, GifQuality.compact);
      final palette = buildPaletteArguments(
        segmentPath: '/tmp/clip.mkv',
        palettePath: '/tmp/p.png',
        range: compactRange,
        quality: compactRange.quality,
      );
      final gif = buildGifArguments(
        segmentPath: '/tmp/clip.mkv',
        palettePath: '/tmp/p.png',
        outputPath: '/tmp/out.gif',
        range: compactRange,
        quality: compactRange.quality,
      );
      expect(palette, contains(gifPaletteFilter(GifQuality.compact)));
      expect(gif, contains(gifUseFilter(GifQuality.compact)));
      // 不传档位时默认高清，兼容旧调用。
      final defaultRange = GifClipRange(1, 5);
      expect(defaultRange.quality, GifQuality.high);
    });

    test('源地址识别与文件名清洗', () {
      expect(isRemoteSource('https://x/y'), isTrue);
      expect(isRemoteSource('http://x/y'), isTrue);
      expect(isRemoteSource('/media/a.mkv'), isFalse);
      expect(isRemoteSource('file:///media/a.mkv'), isFalse);
      expect(sanitizeGifName('A/B:C?D*E'), 'A_B_C_D_E');
      expect(sanitizeGifName('   '), 'camby_gif');
    });
  });

  group('v2.0.118 源码守卫', () {
    test('版本与依赖锁定为 LGPL full 变体（含 gnutls 支持 https）', () {
      final pubspec = src('pubspec.yaml');
      expect(pubspec.contains('version: 2.0.149+349'), isTrue);
      expect(pubspec.contains('ffmpeg_kit_flutter_new_full: 2.5.8'), isTrue);
      expect(pubspec.contains('ffmpeg_kit_flutter_new_video:'), isFalse,
          reason: 'video 变体 --disable-openssl，https 取流会失败');
      expect(pubspec.contains('ffmpeg_kit_flutter_new:'), isFalse,
          reason: '默认 full-gpl 包不能进主项目');
      expect(kClientVersion, '2.0.149');
    });

    test('v2.0.109 修复：临时目录用 App 私有 cache，不再用 systemTemp', () {
      final srcFile = src('lib/player/gif_export.dart');
      expect(srcFile.contains('getTemporaryDirectory()'), isTrue,
          reason: 'Android systemTemp=/data/local/tmp 无写权限，必须改 App 私有 cache');
      expect(srcFile.contains('Directory.systemTemp.createTemp'), isFalse,
          reason: '绝不能再用系统临时目录');
    });

    test('播放器接线：底部 chip → 选段 → 导出 → 进度 → 结果', () {
      final player = src('lib/pages/player_page.dart');
      expect(player.contains("label: 'GIF'"), isTrue);
      expect(player.contains('Icons.gif_box_outlined'), isTrue);
      expect(player.contains('_openGifClipSheet'), isTrue);
      expect(player.contains('GifClipSheet('), isTrue);
      expect(player.contains('initialStart: _positionSeconds.clamp('), isTrue,
          reason: '打开选段面板必须带入当前播放进度');
      expect(player.contains('GifProgressSheet('), isTrue);
      expect(player.contains('GifResultSheet('), isTrue);
      expect(player.contains('headersFor(source)'), isTrue,
          reason: '网络流必须复用播放器同源鉴权头');
      expect(player.contains('// v2.0.108：底部工具条新增 GIF 截取入口'), isTrue);
    });

    test('单滑块选起点 + 时长芯片限制 8 秒，进度面板支持取消', () {
      final sheet = src('lib/widgets/gif_sheet.dart');
      expect(sheet.contains('Slider('), isTrue);
      expect(sheet.contains('RangeSlider('), isFalse,
          reason: '双手柄已改为单滑块，避免平板难点');
      expect(sheet.contains('const maxLen = 8.0'), isTrue);
      expect(sheet.contains('const minLen = 0.5'), isTrue);
      expect(sheet.contains('取消导出'), isTrue);
      expect(sheet.contains('系统分享'), isTrue);
      expect(sheet.contains('复制路径'), isTrue);
      // v2.0.115：次要按钮统一主题蓝，不得再用默认的紫色 tonal 配色。
      expect(sheet.contains('_themedTonalButtonStyle()'), isTrue);
      expect(sheet.contains('AppColors.primary'), isTrue);
      expect(sheet.contains('FilledButton.styleFrom('), isTrue);
      // v2.0.120 三档画质：480/18/192、540/18/256、720/20/256。
      expect(sheet.contains("'画质'"), isTrue);
      expect(sheet.contains('_qualityChip(GifQuality.compact)'), isTrue);
      expect(sheet.contains('_qualityChip(GifQuality.balanced)'), isTrue);
      expect(sheet.contains('_qualityChip(GifQuality.high)'), isTrue);
      expect(sheet.contains('GifClipRange(_start, _end, quality: _quality)'),
          isTrue, reason: '确认时必须把选中的档位带出面板');
      expect(sheet.contains('_lastGifQuality'), isTrue, reason: '会话内记住上次档位');
    });

    test('v2.0.119：compact 弹窗可滚动，横屏矮屏底部按钮不被裁', () {
      final sheetSrc = src('lib/widgets/glass_sheet.dart');
      final start = sheetSrc.indexOf('if (compact)');
      final end = sheetSrc.indexOf('class AppDialogAction', start);
      final compactBranch = sheetSrc.substring(start, end);
      expect(compactBranch.contains('Flexible('), isTrue,
          reason: 'compact 分支必须能滚动，否则横屏高度不足时底部按钮被裁');
      expect(compactBranch.contains('SingleChildScrollView'), isTrue);
      // v2.0.120：弹窗收窄 + 限高，四周留白不再铺满屏幕。
      final gif = src('lib/widgets/gif_sheet.dart');
      expect(gif.contains('maxWidth: 440'), isTrue, reason: '弹窗宽度要收窄');
      expect(gif.contains('maxHeightFactor: 0.82'), isTrue,
          reason: '弹窗高度占比要留白，不能铺满');
      // v2.0.120：主按钮放不滚动页脚，横屏矮屏下始终完整可见可点。
      expect(sheetSrc.contains('final Widget? footer'), isTrue,
          reason: 'AppSheet 必须支持不随内容滚动的页脚');
      expect(compactBranch.contains('if (footer != null)'), isTrue,
          reason: '页脚必须渲染在滚动内容之外');
      expect(gif.contains('footer: SizedBox('), isTrue,
          reason: '「开始导出」必须放进固定页脚，不能被裁到滚动区外');
    });

    test('v2.0.110：失败详情可见 + 日志落盘 + token 脱敏', () {
      final core = src('lib/player/gif_export.dart');
      expect(core.contains('lastError'), isTrue);
      expect(core.contains('last_export.log'), isTrue);
      expect(core.contains('_writeLogFile()'), isTrue);
      expect(core.contains('_safeCommand(args)'), isTrue);
      expect(core.contains("..add('***')"), isTrue,
          reason: '-headers 值必须脱敏，不能把 token 写进日志');
      expect(core.contains("'Camby/2.0.149'"), isTrue);

      final sheet = src('lib/widgets/gif_sheet.dart');
      expect(sheet.contains('复制错误详情'), isTrue);
      expect(sheet.contains('导出失败原因'), isTrue);

      final player = src('lib/pages/player_page.dart');
      expect(player.contains('v2.0.110：失败时保留进度面板'), isTrue);
      expect(
        player.contains("if (!controller.isCancelled) showToast(context, 'GIF 导出失败')"),
        isFalse,
        reason: '失败详情已在面板展示，不能再弹笼统 toast',
      );
    });

    test('v2.0.112：日志写公共 Download/Camby/GIF，不再留 /data/user/0', () {
      final core = src('lib/player/gif_export.dart');
      final start = core.indexOf('Future<String> _writeLogFile()');
      final end = core.indexOf('Future<String> _saveGifFallback', start);
      expect(start, greaterThanOrEqualTo(0));
      expect(end, greaterThan(start));
      final logMethod = core.substring(start, end);
      expect(logMethod.contains("relativeSubDir: 'Camby/GIF'"), isTrue);
      expect(logMethod.contains("mimeType: 'text/plain'"), isTrue);
      expect(
        logMethod.contains(
          "displayName: 'last_export_\${now.millisecondsSinceEpoch}.log'",
        ),
        isTrue,
      );
      expect(logMethod.contains('getApplicationDocumentsDirectory()'), isFalse,
          reason: '日志不能再写 App 私有 /data/user/0 目录');
      expect(core.contains("..addAll(['-tls_verify'"), isFalse,
          reason: '网络流首步不得再传 tls_verify');
    });
  });
}
