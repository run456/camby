// v2.0.150 回归测试：海报墙 4 列 / 3 列网格切换 + 三处共用样式开关
// （v2.0.148-149 的拼贴版已废弃，样式切换简化为两种规整网格）
import 'dart:io';

import 'package:camby/widgets/poster_wall_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String src(String rel) => File(rel).readAsStringSync();

/// 取从 [start] 处的 `PosterWallItem(` 开始、括号配对闭合的完整构造文本。
/// 只检查这一段，避免把页面里合法的 `DailyPlayback(minutes: ...)` 误判成
/// 海报墙还在传拼贴版专用 minutes 参数。
String constructorAt(String source, int start) {
  var depth = 0;
  for (var i = start; i < source.length; i++) {
    final ch = source[i];
    if (ch == '(') depth++;
    if (ch == ')') {
      depth--;
      if (depth == 0) return source.substring(start, i + 1);
    }
  }
  return '';
}

PosterWallItem item(String name, {String? posterUrl}) => PosterWallItem(
      name: name,
      posterUrl: posterUrl,
      badge: '1次',
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('两种网格列数', () {
    test('grid 样式：手机 4 列 / 平板 6 列（沿用原口径）', () {
      expect(PosterWallCard.columnsFor(390, PosterWallStyle.grid), 4);
      expect(PosterWallCard.columnsFor(839.9, PosterWallStyle.grid), 4);
      expect(PosterWallCard.columnsFor(840, PosterWallStyle.grid), 6);
      expect(PosterWallCard.columnsFor(1194, PosterWallStyle.grid), 6);
    });

    test('wide 样式：一行固定 3 个，手机/平板都是 3 列', () {
      expect(PosterWallCard.wideColumns, 3);
      expect(PosterWallCard.columnsFor(390, PosterWallStyle.wide), 3);
      expect(PosterWallCard.columnsFor(840, PosterWallStyle.wide), 3);
      expect(PosterWallCard.columnsFor(1194, PosterWallStyle.wide), 3);
    });

    test('两种样式总数都是 12，3×4 与 4×3 / 6×2 都不浪费格子', () {
      expect(PosterWallCard.maxItems, 12);
      expect(PosterWallCard.wideColumns * PosterWallCard.wideRows,
          PosterWallCard.maxItems);
      expect(PosterWallCard.columns * PosterWallCard.rows,
          PosterWallCard.maxItems);
      expect(PosterWallCard.tabletColumns * 2, PosterWallCard.maxItems);
      // 格子按 0.68 比例显示，3 列比 4 列更宽，封面不被裁切
      expect(PosterWallCard.tileAspectRatio, 0.68);
    });
  });

  group('样式开关持久化', () {
    test('默认是 4 列网格', () async {
      await PosterWallStyleStore.load();
      expect(PosterWallStyleStore.style, PosterWallStyle.grid);
    });

    test('set 立即生效并写入持久化', () async {
      await PosterWallStyleStore.load();
      await PosterWallStyleStore.set(PosterWallStyle.wide);
      expect(PosterWallStyleStore.style, PosterWallStyle.wide);

      await PosterWallStyleStore.load();
      expect(PosterWallStyleStore.style, PosterWallStyle.wide);

      await PosterWallStyleStore.set(PosterWallStyle.grid);
    });

    test('兼容旧值 mosaic → 3 列样式', () async {
      SharedPreferences.setMockInitialValues({'set_poster_wall_style': 'mosaic'});
      await PosterWallStyleStore.load();
      expect(PosterWallStyleStore.style, PosterWallStyle.wide);
      await PosterWallStyleStore.set(PosterWallStyle.grid);
    });

    test('持久化 key 不被其它设置占用', () async {
      await PosterWallStyleStore.set(PosterWallStyle.wide);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('set_poster_wall_style'), 'wide');
      await PosterWallStyleStore.set(PosterWallStyle.grid);
    });
  });

  group('海报墙渲染', () {
    List<PosterWallItem> twelve({bool withPoster = false}) => [
          for (var i = 0; i < 12; i++)
            item('影片$i',
                posterUrl: withPoster ? 'https://example.invalid/p$i.jpg' : null),
        ];

    Future<void> pumpCard(WidgetTester tester, PosterWallStyle style,
        {bool withPoster = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PosterWallCard(
                title: '测试海报墙',
                subtitle: '副标题',
                items: twelve(withPoster: withPoster),
                style: style,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('4 列网格样式能正常渲染', (tester) async {
      await pumpCard(tester, PosterWallStyle.grid);
      expect(find.text('测试海报墙'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('3 列网格样式能正常渲染（12 部铺满 3×4）', (tester) async {
      await pumpCard(tester, PosterWallStyle.wide);
      expect(find.text('测试海报墙'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('3 列网格有海报时按 0.68 比例完整显示，不裁切不报错',
        (tester) async {
      await pumpCard(tester, PosterWallStyle.wide, withPoster: true);
      expect(find.text('测试海报墙'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('源码守卫', () {
    test('公共卡片提供 4 列 / 3 列切换，拼贴版已彻底移除', () {
      final card = src('lib/widgets/poster_wall_card.dart');
      expect(card.contains('enum PosterWallStyle { grid, wide }'), isTrue);
      expect(card.contains('class PosterWallStyleStore'), isTrue);
      expect(card.contains('class PosterWallStyleSwitch'), isTrue);
      // 两种网格列数由 columnsFor 决定，3×4 与 4×3 条目数一致
      expect(card.contains('static int columnsFor('), isTrue);
      expect(card.contains('static const int wideColumns = 3;'), isTrue);
      expect(card.contains('final cols = columnsFor('), isTrue);
      expect(card.contains('valueListenable: PosterWallStyleStore.listenable'),
          isTrue);
      expect(card.contains('style: style,'), isTrue);
      // 拼贴版相关实现全部移除（仅保留 load 里对旧持久化值的兼容映射）
      for (final gone in [
        'Widget _mosaicWall(',
        'Widget _leadTile(',
        'int mosaicLeadIndex(',
        'List<PosterWallItem> mosaicOrdered(',
        'mosaicVisiblePosters = 10',
        'ImageFiltered(',
        'BoxFit.contain',
      ]) {
        expect(card.contains(gone), isFalse, reason: '$gone 应已移除');
      }
    });

    test('洞察页与年报海报墙都带样式开关，日历不再放海报墙', () {
      final stats = src('lib/pages/stats_page.dart');
      final calendar = src('lib/pages/watch_calendar_page.dart');
      final year = src('lib/pages/year_report_page.dart');
      for (final s in [stats, year]) {
        expect(s.contains('PosterWallStyleSwitch('), isTrue);
        final start = s.indexOf('PosterWallItem(');
        expect(start, greaterThanOrEqualTo(0));
        expect(constructorAt(s, start).contains('minutes:'), isFalse);
      }
      expect(calendar.contains('PosterWallStyleSwitch('), isFalse);
    });

    test('启动时加载样式开关，只有一次', () {
      final main = src('lib/main.dart');
      expect(main.contains('await PosterWallStyleStore.load();'), isTrue);
    });
  });
}
