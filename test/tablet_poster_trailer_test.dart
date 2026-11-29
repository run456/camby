// v2.0.141 回归测试：平板海报墙 6×2 + 三处统计排除预告片
import 'dart:io';

import 'package:camby/models.dart';
import 'package:camby/watch_history.dart';
import 'package:camby/widgets/poster_wall_card.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String rel) => File(rel).readAsStringSync();

void main() {
  group('平板海报墙列数', () {
    test('手机 4 列 / 平板 6 列，总数仍 12', () {
      expect(PosterWallCard.columnsForWidth(390), 4);
      expect(PosterWallCard.columnsForWidth(839.9), 4);
      expect(PosterWallCard.columnsForWidth(840), 6);
      expect(PosterWallCard.columnsForWidth(1194), 6);
      expect(PosterWallCard.maxItems, 12);
      // 6×2 与 4×3 都正好 12，不浪费格子
      expect(PosterWallCard.tabletColumns * 2, PosterWallCard.maxItems);
      expect(PosterWallCard.columns * PosterWallCard.rows,
          PosterWallCard.maxItems);
    });

    test('断点与限宽常量已抽共用，平板限宽放宽到 1160', () {
      final card = src('lib/widgets/poster_wall_card.dart');
      expect(card.contains('kPosterWallTabletBreakpoint = 840.0'), isTrue);
      expect(card.contains('kPosterWallWideMaxWidth = 1160.0'), isTrue);
      // 卡片 build 用动态列数，不再写死 columns。
      // v2.0.150：grid 走手机 4 / 平板 6；wide 固定 3（一行 3 个）。
      expect(card.contains('columnsFor(MediaQuery.sizeOf(context).width, style)'),
          isTrue);
      expect(card.contains('final cols = columnsFor('), isTrue);
      expect(card.contains('for (var c = 0; c < cols; c++)'), isTrue);
    });
  });

  group('预告片事件识别', () {
    WatchEvent ev(String name) => WatchEvent(itemId: 'x', name: name, date: '2026-11-01');

    test('中文「预告片」命中（事件名 / 条目名 / 反查名任一）', () {
      expect(isTrailerEvent(ev('预告片')), isTrue);
      expect(isTrailerEvent(ev('库外影片'), itemName: '预告片'), isTrue);
      expect(isTrailerEvent(ev('库外影片'), activityName: 'XXX 预告片'), isTrue);
    });

    test('英文 trailer 命中且大小写不敏感', () {
      expect(isTrailerEvent(ev('Official Trailer')), isTrue);
      expect(isTrailerEvent(ev('库外影片'), itemName: 'movie-TRAILER-01.mp4'),
          isTrue);
    });

    test('正片名字不误伤', () {
      expect(isTrailerEvent(ev('IPZZ-037')), isFalse);
      expect(isTrailerEvent(ev('库外影片'), itemName: 'SSNI-392'), isFalse);
      expect(isTrailerEvent(ev('库外影片'), activityName: '初始的 galaxy'),
          isFalse);
    });

    test('空名字不误伤', () {
      expect(isTrailerEvent(ev('')), isFalse);
      expect(isTrailerEvent(ev('库外影片')), isFalse);
    });
  });

  group('三处海报榜统一排除预告片', () {
    test('app_state 提供 countableWatchEvents 且 topMoviesFromEvents 用它', () {
      final s = src('lib/app_state.dart');
      expect(s.contains('List<WatchEvent> get countableWatchEvents'), isTrue);
      expect(s.contains('isTrailerEvent(\n              e,'), isTrue);
      // 偏好影片榜用过滤后的事件流（v2.0.143 经 aggregateWatchStats 聚合）
      // v2.0.144：先剔除库外影片（inLibrary）再聚合
      expect(s.contains('aggregateWatchStats(inLibrary,'), isTrue);
      // 日历/概览仍用全量（口径刻意不同）
      expect(s.contains('List<WatchEvent> get watchEvents'), isTrue);
    });

    test('洞察页海报墙用 countableWatchEvents，日历概览仍用 watchEvents', () {
      final s = src('lib/pages/stats_page.dart');
      expect(s.contains('widget.state.countableWatchEvents'), isTrue);
      expect(s.contains('aggregateWatchStats(inLibrary, prefix)'), isTrue);
      final calSrc = src('lib/pages/watch_calendar_page.dart');
      expect(calSrc.contains('PosterWallSection('), isFalse);
      // 概览/日历仍从全量 watchEvents 构建
      expect(calSrc.contains('final events = widget.state.watchEvents;'), isTrue);
      expect(calSrc.contains('final cal = WatchCalendar(events);'), isTrue);
    });

    test('年报年度偏好用 countableWatchEvents，概览仍用全量', () {
      final s = src('lib/pages/year_report_page.dart');
      // v2.0.143：经 aggregateWatchStats 聚合过滤后的事件流
      expect(s.contains('aggregateWatchStats(inLibrary, yearPrefix)'),
          isTrue);
      expect(s.contains('final cal = WatchCalendar(events);'), isTrue);
    });
  });

  test('版本号', () {
    expect(kClientVersion, '2.0.152');
  });
}
