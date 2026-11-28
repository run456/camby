// v2.0.148 回归测试：拼贴版海报墙 + 三处共用样式开关
import 'dart:io';

import 'package:camby/widgets/poster_wall_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String src(String rel) => File(rel).readAsStringSync();

PosterWallItem item(String name, {double minutes = 0}) => PosterWallItem(
      name: name,
      posterUrl: null,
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
    List<PosterWallItem> twelve() => [
          for (var i = 0; i < 12; i++)
            item('影片$i', minutes: 10 + i * 5),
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
