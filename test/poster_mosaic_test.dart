// v2.0.148 回归测试：拼贴版海报墙 + 三处共用样式开关
import 'dart:io';

import 'package:camby/widgets/poster_wall_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String src(String rel) => File(rel).readAsStringSync();

PosterWallItem item(String name,
        {double minutes = 0, String? posterUrl}) => PosterWallItem(
      name: name,
      posterUrl: posterUrl,
      badge: '',
      minutes: minutes,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('拼贴版主块选取', () {
    test('空列表返回 -1', () {
      expect(mosaicLeadIndex([]), -1);
    });

    test('取观看时长最高的一部，而不是传入顺序第一部', () {
      final items = [
        item('A', minutes: 30),
        item('B', minutes: 120), // 时长最高
        item('C', minutes: 60),
      ];
      expect(mosaicLeadIndex(items), 1);
    });

    test('时长相同时取传入顺序靠前者（口径稳定）', () {
      final items = [
        item('A', minutes: 100),
        item('B', minutes: 100),
        item('C', minutes: 100),
      ];
      expect(mosaicLeadIndex(items), 0);
    });

    test('全 0 时长时仍取第一部（不越界）', () {
      expect(mosaicLeadIndex([item('A'), item('B')]), 0);
    });
  });

  group('拼贴版排序', () {
    test('主块提到最前，其余保持原顺序', () {
      final items = [
        item('A', minutes: 30),
        item('B', minutes: 120),
        item('C', minutes: 60),
        item('D', minutes: 10),
      ];
      final ordered = mosaicOrdered(items);
      expect(ordered.map((e) => e.name).toList(), ['B', 'A', 'C', 'D']);
    });

    test('已是首位时不重复拷贝', () {
      final items = [item('A', minutes: 120), item('B', minutes: 60)];
      final ordered = mosaicOrdered(items);
      expect(ordered.map((e) => e.name).toList(), ['A', 'B']);
    });

    test('空列表与单元素不报错', () {
      expect(mosaicOrdered([]), isEmpty);
      expect(mosaicOrdered([item('A', minutes: 5)]).length, 1);
    });
  });

  group('样式开关持久化', () {
    test('默认是规整网格', () async {
      await PosterWallStyleStore.load();
      expect(PosterWallStyleStore.style, PosterWallStyle.grid);
    });

    test('set 立即生效并写入持久化', () async {
      await PosterWallStyleStore.load();
      await PosterWallStyleStore.set(PosterWallStyle.mosaic);
      expect(PosterWallStyleStore.style, PosterWallStyle.mosaic);

      // 重新 load 应从磁盘读回拼贴
      await PosterWallStyleStore.load();
      expect(PosterWallStyleStore.style, PosterWallStyle.mosaic);

      // 复位，避免污染同进程其他测试
      await PosterWallStyleStore.set(PosterWallStyle.grid);
    });

    test('持久化 key 不被其它设置占用', () async {
      await PosterWallStyleStore.set(PosterWallStyle.mosaic);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('set_poster_wall_style'), 'mosaic');
      await PosterWallStyleStore.set(PosterWallStyle.grid);
    });
  });

  group('海报墙渲染', () {
    List<PosterWallItem> twelve({bool withPoster = false}) => [
          for (var i = 0; i < 12; i++)
            item('影片$i',
                minutes: 10 + i * 5,
                // 测试宿主不联网，用一个必然失败的 URL 触发 errorWidget 兜底；
                // 关键是让主块走到 ImageFiltered + contain 的分支，确认不抛异常。
                posterUrl: withPoster ? 'https://example.invalid/p$i.jpg' : null),
        ];

    Future<void> pumpCard(WidgetTester tester, PosterWallStyle style) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PosterWallCard(
                title: '测试海报墙',
                subtitle: '副标题',
                items: twelve(),
                style: style,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('规整网格样式能正常渲染', (tester) async {
      await pumpCard(tester, PosterWallStyle.grid);
      expect(find.text('测试海报墙'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('拼贴样式能正常渲染（主块+中块+小块+聚合块）', (tester) async {
      await pumpCard(tester, PosterWallStyle.mosaic);
      expect(find.text('测试海报墙'), findsOneWidget);
      // 12 部 → 10 张海报 + 其余 2 部聚合块
      expect(find.text('2 部'), findsOneWidget);
      expect(find.text('其余'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('拼贴主块有海报时走 contain + 模糊底衬分支，不裁切不报错',
        (tester) async {
      // 覆盖 _leadTile 中 hasPoster=true 的 ImageFiltered + BoxFit.contain 分支。
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PosterWallCard(
                title: '海报墙',
                subtitle: '副标题',
                items: twelve(withPoster: true),
                style: PosterWallStyle.mosaic,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('海报墙'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('源码守卫', () {
    test('公共卡片提供拼贴布局与样式开关', () {
      final card = src('lib/widgets/poster_wall_card.dart');
      expect(card.contains('enum PosterWallStyle { grid, mosaic }'), isTrue);
      expect(card.contains('class PosterWallStyleStore'), isTrue);
      expect(card.contains('class PosterWallStyleSwitch'), isTrue);
      expect(card.contains('Widget _mosaicWall('), isTrue);
      expect(card.contains('mosaicVisiblePosters = 10'), isTrue);
      // 分享边界随样式重绘
      expect(card.contains('valueListenable: PosterWallStyleStore.listenable'),
          isTrue);
      expect(card.contains('style: style,'), isTrue);
    });

    test('v2.0.149：主块海报完整显示（contain + 模糊底衬），不被裁切', () {
      final card = src('lib/widgets/poster_wall_card.dart');
      // 主块走独立的 _leadTile，不再用 cell() 的 cover 裁切。
      expect(card.contains('Widget? lead()'), isTrue);
      expect(card.contains('_leadTile(posters[0], cols)'), isTrue);
      // 上层完整海报用 contain；底层同图 cover + 模糊 + 压暗填留白。
      expect(card.contains('fit: BoxFit.contain,'), isTrue);
      expect(card.contains('ImageFiltered('), isTrue);
      expect(card.contains('ui.ImageFilter.blur('), isTrue);
      expect(card.contains('Color(0x9906080E)'), isTrue);
      // 其余块仍用 cover（比例接近海报，不裁切）。
      expect(card.contains('Widget cell(PosterWallItem item'), isTrue);
      expect(card.contains('_posterTile(item, cols, radius: 2, fontScale: scale)'),
          isTrue);
      // 模糊底图用小尺寸解码，避免重现 12 张大图爆内存。
      expect(card.contains('decodeWidthForColumns(cols) / 2'), isTrue);
    });

    test('三处海报墙都传了 minutes 与样式开关', () {
      final stats = src('lib/pages/stats_page.dart');
      final calendar = src('lib/pages/watch_calendar_page.dart');
      final year = src('lib/pages/year_report_page.dart');
      for (final s in [stats, calendar, year]) {
        expect(s.contains('minutes:'), isTrue);
        expect(s.contains('PosterWallStyleSwitch('), isTrue);
      }
    });

    test('启动时加载样式开关，只有一次', () {
      final main = src('lib/main.dart');
      expect(main.contains('await PosterWallStyleStore.load();'), isTrue);
    });
  });
}
