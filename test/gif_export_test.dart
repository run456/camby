import 'dart:io';

import 'package:camby/models.dart';
import 'package:camby/player/gif_export.dart';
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

    test('缓存参数先注入头和 TLS 选项，再取片段并落到本地 MKV', () {
      final args = buildCacheSegmentArguments(
        source: 'https://nas/videos/1/stream',
        segmentPath: '/tmp/clip.mkv',
        range: const GifClipRange(12, 18),
        headers: 'X-Emby-Token: t\r\n',
      );
      final hi = args.indexOf('-headers');
      final ii = args.indexOf('-i');
      expect(hi, lessThan(ii));
      expect(args.indexOf('-tls_verify'), lessThan(ii));
      expect(args.sublist(ii + 1, ii + 2), ['https://nas/videos/1/stream']);
      expect(args, contains('-ss'));
      expect(args, contains('12.000'));
      expect(args, contains('6.000'));
      expect(args.last, '/tmp/clip.mkv');
      expect(args, contains('copy'));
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
      expect(palette, contains(gifPaletteFilter));
      expect(gifPaletteFilter, contains('palettegen=max_colors=256'));
      expect(gifUseFilter, contains('paletteuse=dither=bayer:bayer_scale=5'));
      expect(gif, contains(gifUseFilter));
      expect(gif, contains('-loop'));
      expect(gif[gif.indexOf('-loop') + 1], '0');
      expect(gif.last, '/tmp/out.gif');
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

  group('v2.0.111 源码守卫', () {
    test('版本与依赖锁定为 LGPL full 变体（含 gnutls 支持 https）', () {
      final pubspec = src('pubspec.yaml');
      expect(pubspec.contains('version: 2.0.111+311'), isTrue);
      expect(pubspec.contains('ffmpeg_kit_flutter_new_full: 2.5.8'), isTrue);
      expect(pubspec.contains('ffmpeg_kit_flutter_new_video:'), isFalse,
          reason: 'video 变体 --disable-openssl，https 取流会失败');
      expect(pubspec.contains('ffmpeg_kit_flutter_new:'), isFalse,
          reason: '默认 full-gpl 包不能进主项目');
      expect(kClientVersion, '2.0.111');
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
    });

    test('v2.0.110：失败详情可见 + 日志落盘 + token 脱敏', () {
      final core = src('lib/player/gif_export.dart');
      expect(core.contains('lastError'), isTrue);
      expect(core.contains('last_export.log'), isTrue);
      expect(core.contains('_writeLogFile()'), isTrue);
      expect(core.contains('_safeCommand(args)'), isTrue);
      expect(core.contains("..add('***')"), isTrue,
          reason: '-headers 值必须脱敏，不能把 token 写进日志');
      expect(core.contains("'Camby/2.0.111'"), isTrue);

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
  });
}
