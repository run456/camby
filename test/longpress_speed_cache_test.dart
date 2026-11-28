// v2.0.142 回归测试：长按画面临时 2.5× + 图片缓存优化（解决平板未响应）
import 'dart:io';

import 'package:camby/widgets/poster_wall_card.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String rel) => File(rel).readAsStringSync();

void main() {
  group('长按画面临时 2.5×', () {
    test('主手势区挂载长按开始/结束/取消回调，与横纵拖动并存', () {
      final s = src('lib/pages/player_page.dart');
      expect(s.contains('onLongPressStart: (_) => _beginLongPressSpeed()'),
          isTrue);
      expect(s.contains('onLongPressEnd: (_) => _endLongPressSpeed()'), isTrue);
      expect(s.contains('onLongPressCancel: _endLongPressSpeed'), isTrue);
      // 原有横拖快进 / 纵拖亮度音量不能被移除
      expect(s.contains('onHorizontalDragStart: _onHorizontalStart'), isTrue);
      expect(s.contains('onVerticalDragStart: _onVerticalStart'), isTrue);
    });

    test('记住原速、松手恢复，不污染用户选定档位', () {
      final s = src('lib/pages/player_page.dart');
      expect(s.contains('double? _speedBeforeLongPress;'), isTrue);
      // 长按时记录原速，再切 2.5
      expect(s.contains('_speedBeforeLongPress = _playbackSpeed;'), isTrue);
      expect(s.contains('_player?.setSpeed(2.5)'), isTrue);
      // 松手恢复记录的原速
      expect(s.contains('_player?.setSpeed(restore)'), isTrue);
      // 关键：临时加速不写 _playbackSpeed 字段（字段保留用户档位）
      expect(s.contains('setState(() => _playbackSpeed = 2.5)'), isFalse);
      // 本来就是 2.5 时不重复临时切换
      expect(s.contains('if (_playbackSpeed == 2.5) return;'), isTrue);
    });
  });

  group('海报墙解码宽度（内存优化）', () {
    test('按列数取解码宽度：平板 600 / 手机 480，均低于原 1200', () {
      expect(PosterWallCard.decodeWidthForColumns(4), 480);
      expect(PosterWallCard.decodeWidthForColumns(6), 600);
      expect(PosterWallCard.decodeWidthForColumns(4) < 1200, isTrue);
      expect(PosterWallCard.decodeWidthForColumns(6) < 1200, isTrue);
    });

    test('磁盘仍保留 1200 原图，分享不糊；采样降为 medium', () {
      final card = src('lib/widgets/poster_wall_card.dart');
      expect(card.contains('posterUrlAtWidth(item.posterUrl, 1200)'), isTrue);
      expect(card.contains('fullResDiskCache: true'), isTrue);
      expect(card.contains('filterQuality: FilterQuality.medium'), isTrue);
      expect(card.contains('filterQuality: FilterQuality.high'), isFalse);
    });
  });

  group('图片缓存限制（磁盘 + 内存）', () {
    test('磁盘缓存限制 400 对象 / 30 天，不再无限增长', () {
      final s = src('lib/widgets/image_ssl.dart');
      expect(s.contains('maxNrOfCacheObjects: 400'), isTrue);
      expect(s.contains('stalePeriod: const Duration(days: 30)'), isTrue);
      // 仍用默认 key，升级不失效已缓存海报
      expect(s.contains('DefaultCacheManager.key'), isTrue);
    });

    test('内存图片缓存上限下调到 900 张 / 128MB', () {
      final s = src('lib/main.dart');
      expect(s.contains('..maximumSize = 900'), isTrue);
      expect(s.contains('..maximumSizeBytes = 128 << 20'), isTrue);
      expect(s.contains('..maximumSize = 1200'), isFalse);
      expect(s.contains('..maximumSizeBytes = 192 << 20'), isFalse);
    });
  });

  test('版本号', () {
    expect(src('lib/models.dart').contains("kClientVersion = '2.0.147'"),
        isTrue);
  });
}
