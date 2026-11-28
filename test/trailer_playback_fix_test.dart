import 'dart:io';

import 'package:camby/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// v2.0.139 回归测试：预告片无法播放的三处根因。
///
/// ① 起播弹窗对本地 mp4 误报 STRM；
/// ② MPV open 异步假成功，HLS 兜底从不尝试；
/// ③ 预告片探测端点没请求 Fields，isStrm 判成 false。
void main() {
  String src(String path) => File(path).readAsStringSync();

  MediaItem mk({
    String id = 'x',
    String filePath = '',
    String container = 'MKV',
  }) =>
      MediaItem(
        id: id,
        name: id,
        overview: '',
        colors: const [],
        type: MediaType.movie,
        container: container,
        filePath: filePath,
      );

  group('① 弹窗按 isStrm 分流', () {
    test('StrmBootOverlay 的 STRM 副文案与插件提示都受 isStrm 约束', () {
      final s = src('lib/widgets/strm_boot_overlay.dart');
      // 副文案有两分支：本地片不再是「STRM 首次播放...」
      expect(s.contains("isStrm\n                    ? 'STRM 首次播放需要服务器探测远端视频"), isTrue);
      expect(s.contains("正在连接媒体服务器并读取视频信息"), isTrue);
      // 插件提示只在 strm 时出现
      expect(s.contains('if (showPlugin && isStrm)'), isTrue);
    });
  });

  group('② MPV 起播确认（假成功不再吞掉兜底地址）', () {
    test('_start 对所有 MPV 轮询首帧/错误，不再只在绿联等 900ms', () {
      final s = src('lib/pages/player_page.dart');
      expect(s.contains('if (engine == PlaybackEngine.mpv) {'), isTrue);
      expect(s.contains("throw StateError('libmpv: \$err')"), isTrue);
      expect(s.contains('p.firstFrameReady'), isTrue);
      // 旧的绿联专属短等待已被移除
      expect(s.contains('(widget.state.server?.isUgreen ?? false) {\n        await Future<void>.delayed(const Duration(milliseconds: 900))'),
          isFalse);
    });
  });

  group('③ 预告片探测端点补齐 Fields', () {
    test('LocalTrailers / Trailer / SpecialFeatures 全部带 Fields', () {
      final s = src('lib/emby_client.dart');
      // 探测清单里显式声明了 childFields 且套用到所有端点
      expect(s.contains('probeQuery'), isTrue);
      expect(s.contains("'Path,ExtraType,MediaSources,MediaStreams,Container,Overview,RunTimeTicks'"),
        isTrue);
      // 5 个探测端点（Items×3 + Users×2）都应挂上 probeQuery
      final probeQueryUses =
          'query: probeQuery'.allMatches(s).length;
      expect(probeQueryUses, greaterThanOrEqualTo(5));
    });

    test('library 兜底扫描也带 MediaSources / Container', () {
      final s = src('lib/emby_client.dart');
      expect(s.contains("'Fields': 'Path,ExtraType,MediaSources,Container'"), isTrue);
    });

    test('strm 预告片（Path 后缀 / 容器名）仍被 isStrm 正确识别', () {
      expect(mk(filePath: '/media/ABP-018/trailer/clip.strm').isStrm, isTrue);
      expect(mk(filePath: '', container: 'STRM').isStrm, isTrue);
      // 本地 mp4 预告片不该被误判成 strm（否则弹窗/内核策略都错）
      expect(mk(filePath: '/media/ABP-018/trailer/clip.mp4').isStrm, isFalse);
    });
  });

  group('版本号', () {
    test('版本号与 pubspec 一致', () {
      expect(kClientVersion, '2.0.145');
      expect(src('pubspec.yaml').contains('version: 2.0.145+345'), isTrue);
    });
  });
}
