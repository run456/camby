// v2.0.104：平板「数据」tab 统一布局守卫。
//
// 用户明确选择「等宽双列 · 按行对齐 · 等高拉伸填满」。本测试锁定：
// 1. 两个子页共用 equalHeightRow（IntrinsicHeight + Row stretch + 两 Expanded）；
// 2. 洞察页卡片两两打包成行、概览平板下拆两张半幅组卡，日历页两行按行配对；
// 3. 两页底部留白统一引用 kFloatingNavInset，手机布局零漂移；
// 4. 平板宽度下两页都能渲染、IntrinsicHeight 拉伸不抛溢出异常。
import 'dart:io';

import 'package:camby/app_state.dart';
import 'package:camby/pages/stats_page.dart';
import 'package:camby/widgets/tablet_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppState.disablePersistence = true;
  });

  group('共享等宽行组件', () {
    testWidgets('equalHeightRow = IntrinsicHeight + Row(stretch) + 两 Expanded',
        (tester) async {
      expect(kTabletColumnGap, 14.0);
      expect(kFloatingNavInset, 150.0);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => equalHeightRow(
              ctx,
              const Text('L'),
              const Text('R'),
            ),
          ),
        ),
      ));

      expect(find.byType(IntrinsicHeight), findsOneWidget);
      final r = tester.widget<Row>(find.byType(Row));
      expect(r.crossAxisAlignment, CrossAxisAlignment.stretch);
      expect(r.children.length, 3);
      expect(r.children[0], isA<Expanded>());
      expect(r.children[1], isA<SizedBox>());
      expect(r.children[2], isA<Expanded>());
    });

    // v2.0.151：三列等高行——IntrinsicHeight + Row(stretch) + 三 Expanded
    testWidgets('tripleColumnRow = IntrinsicHeight + Row(stretch) + 三 Expanded',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => tripleColumnRow(
              ctx,
              const Text('A'),
              const Text('B'),
              const Text('C'),
            ),
          ),
        ),
      ));

      expect(find.byType(IntrinsicHeight), findsOneWidget);
      final r = tester.widget<Row>(find.byType(Row));
      expect(r.crossAxisAlignment, CrossAxisAlignment.stretch);
      expect(r.children.length, 5);
      expect(r.children[0], isA<Expanded>());
      expect(r.children[1], isA<SizedBox>());
      expect(r.children[2], isA<Expanded>());
      expect(r.children[3], isA<SizedBox>());
      expect(r.children[4], isA<Expanded>());
    });
  });

  group('源码守卫', () {
    test('stats_page：v2.0.151 三列等高行 + 概览整行 + 限宽居中，懒构造保留', () {
      final s = File('lib/pages/stats_page.dart').readAsStringSync();
      // 守卫要求保留的懒构造骨架
      expect(s.contains('final cells = <_StatCell>['), isTrue);
      expect(s.contains('itemBuilder: (ctx, i) => allRows[i](ctx)'), isTrue);
      expect(s.contains('List<WidgetBuilder> _tabletColumns('), isTrue);
      expect(s.contains('if (c.spacer) continue'), isTrue);
      expect(s.contains('if (w is SizedBox) continue'), isFalse);
      // v2.0.151 三列等高：三个一组打包成行 + 概览整行单卡 + 限宽
      expect(
        s.contains('tripleColumnRow(\n          context,\n          a(context),\n          b?.call(context),\n          c?.call(context),\n        )'),
        isTrue,
      );
      expect(s.contains('proportionalRow(context, left(context)'), isFalse);
      expect(s.contains('equalHeightRow(context, left(context)'), isFalse);
      expect(s.contains('isCard: wide ? false : true'), isTrue,
          reason: '平板概览整行单卡，独占一行不与别的卡并排');
      expect(s.contains('half: 0'), isFalse);
      expect(s.contains('half: 1'), isFalse);
      expect(s.contains('kTabletContentMaxWidth'), isTrue,
          reason: '平板内容限宽居中');
      expect(s.contains('kFloatingNavInset'), isTrue);
    });

    test('watch_calendar_page：v2.0.151 三列等高 + 海报墙整行 + 筛选栏通栏', () {
      final s = File('lib/pages/watch_calendar_page.dart').readAsStringSync();
      expect(
        s.contains('tripleColumnRow(context, calendarCard, dayCard, summaryCard)'),
        isTrue,
      );
      // v2.0.133：概览与海报墙不再 6:6 配对，各自独占整行（消除概览下方留白）
      expect(s.contains('proportionalRow(context, summaryCard, posterCard,'), isFalse);
      expect(s.contains('\n        summaryCard,\n'), isTrue);
      expect(s.contains('\n        posterCard,\n'), isTrue);
      expect(s.contains('_scopeChip(fullWidth: wide)'), isTrue,
          reason: '平板库筛选栏通栏，与日历卡同宽');
      expect(s.contains('kTabletContentMaxWidth'), isTrue);
      expect(s.contains('kFloatingNavInset'), isTrue);
      // 海报墙走公共整行区块（含 RepaintBoundary + 大屏限宽居中）
      expect(s.contains('PosterWallSection('), isTrue);
      // v2.0.132：海报渲染/分享实现抽到公共卡片，三处共用
      final card = File('lib/widgets/poster_wall_card.dart').readAsStringSync();
      expect(card.contains('toImage(pixelRatio: 3.0)'), isTrue);
      expect(card.contains('memWidth: decodeWidthForColumns(cols)'), isTrue);
      expect(card.contains('memWidth: 1200'), isFalse);
      expect(card.contains('posterUrlAtWidth(item.posterUrl, 1200)'), isTrue);
    });
  });

  group('平板渲染', () {
    testWidgets('横屏平板下洞察页与日历页都不溢出、不抛异常', (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = AppState();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(body: StatsPage(state: state)),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      // v2.0.151：默认落观影日历——日历/当日/概览三列 1 行等高；海报墙整行。
      expect(find.byType(IntrinsicHeight), findsNWidgets(1));
      expect(tester.takeException(), isNull);

      // 切到数据洞察：概览整行 + 其余信息卡三个一组成行。
      await tester.tap(find.text('数据洞察'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.byType(IntrinsicHeight), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
