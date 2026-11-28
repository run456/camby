import 'dart:io';

import 'package:camby/app_state.dart';
import 'package:camby/emby_client.dart';
import 'package:camby/models.dart';
import 'package:camby/watch_history.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:camby/pages/stats_page.dart';
import 'package:camby/pages/watch_calendar_page.dart';

/// v2.0.86：「最近添加」虚拟媒体库 + 观影日历的回归守卫。
///
/// 两条最容易悄悄退化的链路：
/// ① 虚拟库绝不能变成一次真实网络请求，也不能混进 state.views；
/// ② 活动日志解析出来的逐次观看明细必须活到日历页，而不是算完日级
///    分钟数就被丢掉。
String src(String path) => File(path).readAsStringSync();

List<WatchEvent> _days(
  int n, {
  double minutes = 60,
  int hour = 20,
  String? sameId,
}) => [
  for (var d = 1; d <= n; d++)
    WatchEvent(
      itemId: sameId ?? 'm$d',
      name: '片$d',
      date: '2026-10-${d.toString().padLeft(2, '0')}',
      minutes: minutes,
      startAt: DateTime(2026, 10, d, hour),
    ),
];

/// 只用来给 AppState 注入一个「当前服务器 id」，不发起任何网络请求。
class _StubServer extends EmbyServer {
  _StubServer()
    : super(
        host: 'h',
        port: 8096,
        secure: false,
        username: 'u',
        password: 'p',
        kind: ServerKind.emby,
      );
}

MediaItem _movie(String id) => MediaItem(
  id: id,
  name: '片 $id',
  type: MediaType.movie,
  overview: '',
  colors: const [Color(0xFF112233)],
  runtimeMin: 100,
);

void main() {
  group('虚拟媒体库 · 常量与身份', () {
    test('哨兵 ID 不会被误判成真实 UserView', () {
      expect(kRecentViewId, '__camby_recent__');
      expect(isVirtualViewId(kRecentViewId), isTrue);
      expect(isVirtualViewId(null), isFalse);
      expect(isVirtualViewId(''), isFalse);
      expect(isVirtualViewId('6f1b6c'), isFalse);
      expect(kRecentView.id, kRecentViewId);
      expect(kRecentView.name, '最近添加');
      // Emby Id 是 GUID / 数字，演示库 Id 是 demo-N，都不会撞上双下划线哨兵。
      for (final e in demoLibrary) {
        expect(isVirtualViewId(e.id), isFalse);
      }
    });

    test('虚拟库不进 AppState.views', () {
      final s = AppState();
      expect(s.views.any((v) => v.id == kRecentViewId), isFalse);
      s.selectedViewId = kRecentViewId;
      expect(s.selectedViewId, kRecentViewId);
      expect(s.views.any((v) => v.id == kRecentViewId), isFalse);
      s.dispose();
    });
  });

  group('WatchEvent · 序列化与纯计算', () {
    test('日期键与合法性', () {
      expect(watchDayKey(DateTime(2026, 10, 1)), '2026-10-01');
      expect(watchDayKey(DateTime(2024, 2, 29)), '2024-02-29');
      expect(isWatchDayKey('2026-10-01'), isTrue);
      expect(isWatchDayKey('2026-1-1'), isFalse);
      expect(isWatchDayKey(''), isFalse);
    });

    test('JSON 往返保留来源 / 进度 / 起播时刻', () {
      const e = WatchEvent(
        itemId: 'x1',
        name: '星际穿越',
        date: '2026-10-03',
        minutes: 88.5,
        startAt: null,
        progress: 0.62,
        source: WatchSource.activity,
        isEpisode: true,
      );
      final back = WatchEvent.fromJson(e.toJson());
      expect(back.itemId, 'x1');
      expect(back.minutes, closeTo(88.5, 0.001));
      expect(back.progress, closeTo(0.62, 0.001));
      expect(back.source, WatchSource.activity);
      expect(back.isEpisode, isTrue);
      expect(back.isEstimated, isFalse);
      expect(back.day, DateTime(2026, 10, 3));
    });

    test('脏缓存的来源下标越界不会崩，安全降级为 local', () {
      final e = WatchEvent.fromJson({
        'id': 'x',
        'n': 'n',
        'd': '2026-10-01',
        's': 99,
        'p': 5,
      });
      expect(e.source, WatchSource.local);
      expect(e.progress, 1.0);
    });

    test('v2.0.99：JSON 往返保留服务器归属；老缓存无 sid 时为 null', () {
      const e = WatchEvent(
        itemId: 'x1',
        name: '星际穿越',
        date: '2026-10-03',
        minutes: 88.5,
        serverId: 'srv-A',
      );
      final back = WatchEvent.fromJson(e.toJson());
      expect(back.serverId, 'srv-A');
      expect(e.toJson().containsKey('sid'), isTrue);

      final legacy = WatchEvent.fromJson({
        'id': 'x',
        'n': 'n',
        'd': '2026-10-01',
      });
      expect(legacy.serverId, isNull);
      expect(legacy.toJson().containsKey('sid'), isFalse);
    });

    test('v2.0.99：合并去重按服务器隔离，A/B 同片同日不会互相吞掉', () {
      final a = WatchEvent(
        itemId: 'm1',
        name: '同片',
        date: '2026-10-01',
        minutes: 10,
        serverId: 'srv-A',
      );
      final b = WatchEvent(
        itemId: 'm1',
        name: '同片',
        date: '2026-10-01',
        minutes: 20,
        serverId: 'srv-B',
      );
      final merged = mergeWatchEvents(local: [a], activity: [b]);
      expect(merged.length, 2);
      expect(merged.map((e) => e.serverId), containsAll(['srv-A', 'srv-B']));

      // 同一台服务器内仍要去重（本机精确优先）
      final aAgain = b.copyWith(serverId: 'srv-A', minutes: 99);
      expect(mergeWatchEvents(local: [a], activity: [aAgain]).length, 1);
    });

    test('v2.0.99：老事件迁移只补无归属的，已有归属的不动', () {
      final orphan = WatchEvent(
        itemId: 'm1',
        name: '老记录',
        date: '2026-10-01',
        minutes: 10,
      );
      final owned = WatchEvent(
        itemId: 'm2',
        name: 'B 的记录',
        date: '2026-10-02',
        minutes: 10,
        serverId: 'srv-B',
      );
      final migrated = assignServerToOrphans([orphan, owned], 'srv-A');
      expect(migrated[0].serverId, 'srv-A');
      expect(migrated[1].serverId, 'srv-B');

      // 没确定服务器时不能瞎归属
      expect(assignServerToOrphans([orphan], null).single.serverId, isNull);
    });

    test('进度文案：看完 / 看到 N% / 只有时长', () {
      expect(
        const WatchEvent(
          itemId: 'a',
          name: 'a',
          date: '2026-10-01',
          minutes: 100,
          progress: 1,
        ).progressLabel,
        '已看完',
      );
      expect(
        const WatchEvent(
          itemId: 'a',
          name: 'a',
          date: '2026-10-01',
          minutes: 50,
          progress: 0.5,
        ).progressLabel,
        '看到 50%',
      );
      expect(
        const WatchEvent(
          itemId: 'a',
          name: 'a',
          date: '2026-10-01',
          minutes: 0,
          progress: 0,
        ).progressLabel,
        '看过',
      );
    });

    test('观看时长优先用播放器 tick 差，并按片长封顶', () {
      // 100 分钟片，从 0 播到 50 分钟位置
      expect(
        resolveWatchMinutes(
          positionTicks: 50 * 60 * 10000000,
          startTicks: 0,
          elapsedMinutes: 55,
          runtimeMinutes: 100,
        ),
        closeTo(50, 0.001),
      );
      // 续播：从 40 分钟开始，播到 90 分钟 → 本次只算 50 分钟
      expect(
        resolveWatchMinutes(
          positionTicks: 90 * 60 * 10000000,
          startTicks: 40 * 60 * 10000000,
          elapsedMinutes: 90,
          runtimeMinutes: 100,
        ),
        closeTo(50, 0.001),
      );
      // 没有 tick 差时退回墙钟，但不能超过片长
      expect(
        resolveWatchMinutes(
          positionTicks: 0,
          startTicks: 0,
          elapsedMinutes: 300,
          runtimeMinutes: 100,
        ),
        closeTo(100, 0.001),
      );
      // 负数 tick 不产生负时长
      expect(
        resolveWatchMinutes(
          positionTicks: 0,
          startTicks: 10000000,
          elapsedMinutes: 0,
          runtimeMinutes: 100,
        ),
        0,
      );
    });

    test('进度换算与片长缺失', () {
      expect(resolveWatchProgress(0, 100), 0);
      expect(resolveWatchProgress(1000, 0), 0);
      expect(
        resolveWatchProgress(50 * 60 * 10000000, 100),
        closeTo(0.5, 0.001),
      );
      expect(resolveWatchProgress(999 * 60 * 10000000, 100), 1.0);
    });

    test('合并：本地优先、活动日志补漏、补片名、按日期倒序', () {
      const local = WatchEvent(
        itemId: 'a',
        name: '本地片名',
        date: '2026-10-03',
        minutes: 30,
        source: WatchSource.local,
      );
      const log = WatchEvent(
        itemId: 'a',
        name: '',
        date: '2026-10-03',
        minutes: 28,
        source: WatchSource.activity,
      );
      const other = WatchEvent(
        itemId: 'b',
        name: '',
        date: '2026-10-05',
        minutes: 40,
        source: WatchSource.activity,
      );
      final out = mergeWatchEvents(
        local: const [local],
        activity: const [log, other],
        names: const {'b': '补出来的片名'},
      );
      expect(out.length, 2);
      expect(out.first.date, '2026-10-05');
      expect(out.first.name, '补出来的片名');
      expect(out.last.name, '本地片名');
      expect(out.last.source, WatchSource.local);
    });

    test('历史回填只取最近一年，统一标估算', () {
      final now = DateTime(2026, 10, 15);
      final evs = eventsFromHistory([
        HistorySeed(
          id: 'a',
          name: '三个月前',
          when: now.subtract(const Duration(days: 90)),
          minutes: 120,
        ),
        HistorySeed(
          id: 'b',
          name: '太久以前',
          when: now.subtract(const Duration(days: 400)),
          minutes: 120,
        ),
        HistorySeed(
          id: 'c',
          name: '未来',
          when: now.add(const Duration(days: 2)),
          minutes: 120,
        ),
        HistorySeed(
          id: '',
          name: '空 Id',
          when: now.subtract(const Duration(days: 1)),
          minutes: 120,
        ),
      ], now: now);
      expect(evs.length, 1);
      expect(evs.single.itemId, 'a');
      expect(evs.single.source, WatchSource.imported);
      expect(evs.single.isEstimated, isTrue);
      expect(evs.single.minutes, 120);
      expect(kWatchBackfillDays, 365);
    });
  });

  group('WatchCalendar · 月历聚合与徽章', () {
    test('空日历', () {
      final c = WatchCalendar(const []);
      expect(c.isEmpty, isTrue);
      expect(c.month(2026, 10).badge, MonthBadge.none);
      expect(c.month(2026, 10).isEmpty, isTrue);
      expect(c.firstDay, isNull);
      expect(c.lastDay, isNull);
    });

    test('按日分组、时长累加、单日明细按起播倒序', () {
      final c = WatchCalendar([
        ..._days(2, minutes: 45, hour: 20),
        WatchEvent(
          itemId: 'z',
          name: '深夜那部',
          date: '2026-10-01',
          minutes: 20,
          startAt: DateTime(2026, 10, 1, 23),
        ),
      ]);
      expect(c.isEmpty, isFalse);
      expect(c.countOn(DateTime(2026, 10, 1)), 2);
      expect(c.minutesOn(DateTime(2026, 10, 1)), closeTo(65, 0.001));
      expect(c.eventsOn(DateTime(2026, 10, 1)).first.itemId, 'z');
      expect(c.minutesOn(DateTime(2026, 10, 9)), 0);
      expect(c.firstDay, DateTime(2026, 10, 1));
      expect(c.lastDay, DateTime(2026, 10, 2));
    });

    test('月度概览：时长 / 天数 / 电影 / 剧集 / 去重作品数', () {
      final c = WatchCalendar([
        ..._days(3, minutes: 60, sameId: 'same'),
        const WatchEvent(
          itemId: 'ep1',
          name: '第一集',
          date: '2026-10-02',
          minutes: 45,
          isEpisode: true,
        ),
        const WatchEvent(
          itemId: 'out',
          name: '上个月',
          date: '2026-09-30',
          minutes: 999,
        ),
      ]);
      final m = c.month(2026, 10);
      expect(m.minutes, closeTo(225, 0.001));
      expect(m.activeDays, 3);
      expect(m.movies, 3);
      expect(m.episodes, 1);
      expect(m.titles, 2);
      expect(m.bestStreak, 3);
      expect(m.topDayMinutes, closeTo(105, 0.001));
      expect(c.month(2026, 9).minutes, 999);
    });

    test('徽章优先级：连续 > 马拉松 > 阅片 > 深夜 > 开张', () {
      expect(WatchCalendar(_days(7)).month(2026, 10).badge, MonthBadge.streak);
      expect(
        WatchCalendar(const [
          WatchEvent(itemId: 'a', name: 'a', date: '2026-10-04', minutes: 200),
        ]).month(2026, 10).badge,
        MonthBadge.marathon,
      );
      expect(
        WatchCalendar(
          _days(1, minutes: 10, sameId: null)..addAll([
            for (var i = 0; i < 9; i++)
              WatchEvent(
                itemId: 'x$i',
                name: 'x$i',
                date: '2026-10-01',
                minutes: 10,
              ),
          ]),
        ).month(2026, 10).badge,
        MonthBadge.explorer,
      );
      expect(
        WatchCalendar(_days(3, minutes: 10, hour: 23)).month(2026, 10).badge,
        MonthBadge.nightOwl,
      );
      expect(WatchCalendar(_days(1)).month(2026, 10).badge, MonthBadge.kickoff);
      expect(monthBadgeLabel(MonthBadge.streak, streak: 9), '连续 9 天');
      expect(monthBadgeIcon(MonthBadge.none), '○');
    });

    test('闰年 2 月天数不会越界', () {
      final c = WatchCalendar([
        ..._days(1),
        const WatchEvent(
          itemId: 'f',
          name: '闰日',
          date: '2024-02-29',
          minutes: 30,
        ),
      ]);
      expect(c.month(2024, 2).activeDays, 1);
      expect(c.month(2024, 2).minutes, 30);
    });
  });

  group('v2.0.145 · 每日看了什么横向观影胶片', () {
    test('一行张数：手机 4 / 平板 6，只看卡片可用宽度', () {
      expect(kFilmStripWideBreakpoint, 420.0);
      expect(filmStripVisibleCount(360), 4);
      expect(filmStripVisibleCount(419.9), 4);
      expect(filmStripVisibleCount(420), 6);
      expect(filmStripVisibleCount(480), 6);
      // 平板 dayCard 在 7:5 右栏（约 480dp）也能显示 6 张。
    });

    test('卡片宽度：n 张+间距正好铺满可用宽，不溢出', () {
      for (final width in [280.0, 360.0, 480.0, 700.0]) {
        final n = filmStripVisibleCount(width);
        final cardW = filmCardWidth(width, n);
        expect(cardW * n + kFilmCardGap * (n - 1), closeTo(width, 0.001));
        expect(cardW, greaterThan(20));
      }
    });

    test('时长角标：紧凑文案与边界', () {
      expect(filmStripBadge(0), '');
      expect(filmStripBadge(-5), '');
      expect(filmStripBadge(0.4), '<1分');
      expect(filmStripBadge(0.5), '1分'); // round(.5)=1
      expect(filmStripBadge(9), '9分');
      expect(filmStripBadge(59.4), '59分');
      expect(filmStripBadge(59.6), '1.0时');
      expect(filmStripBadge(90), '1.5时');
    });

    test('源码守卫：纵向长列表改胶片，详情与查看全部仍在', () {
      final page = src('lib/pages/watch_calendar_page.dart');
      expect(page.contains('class _FilmStrip extends StatelessWidget'), isTrue);
      expect(page.contains('scrollDirection: Axis.horizontal'), isTrue);
      expect(page.contains('class _FilmDetailSheet extends StatelessWidget'), isTrue);
      expect(page.contains('class _DayAllSheet extends StatelessWidget'), isTrue);
      // 旧的「一部一行 for 循环」必须移除，否则仍会被撑长。
      expect(page.contains('for (var i = 0; i < groups.length; i++) ...['), isFalse);
      // 数据口径未变：同片合并仍来自 mergedEventsOn。
      expect(page.contains('cal.mergedEventsOn(d)'), isTrue);
    });
  });

  group('ActivitySummary · 逐次明细不再被丢弃', () {
    test('events 默认为空，构造可注入', () {
      final a = ActivitySummary(
        itemPlays: const {'a': 2},
        hourHist: List<int>.filled(24, 0),
        total: 2,
      );
      expect(a.events, isEmpty);
      const e = WatchEvent(itemId: 'a', name: 'a', date: '2026-10-01');
      final b = ActivitySummary(
        itemPlays: const {'a': 2},
        hourHist: List<int>.filled(24, 0),
        total: 2,
        events: const [e],
      );
      expect(b.events.length, 1);
      expect(b.isEmpty, isFalse);
    });
  });

  group('AppState · 本机事件与回填', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AppState.disablePersistence = true;
    });

    test('起播 + 退出落一条带进度与真实时长的本机事件', () async {
      final s = AppState();
      s.installTestItems([
        MediaItem(
          id: 'real-1',
          name: '测试片',
          type: MediaType.movie,
          overview: '',
          colors: const [Color(0xFF112233)],
          runtimeMin: 100,
        ),
      ]);
      await s.reportServerPlaybackStart('real-1', positionTicks: 0);
      await s.reportServerPlaybackStop(
        'real-1',
        50 * 60 * 10000000,
        played: false,
      );
      expect(s.localWatchEvents.length, 1);
      final e = s.localWatchEvents.single;
      expect(e.itemId, 'real-1');
      expect(e.name, '测试片');
      expect(e.source, WatchSource.local);
      expect(e.minutes, closeTo(50, 0.001));
      expect(e.progress, closeTo(0.5, 0.001));
      expect(s.watchEvents.length, 1);
      s.dispose();
    });

    test('v2.0.99：本机事件按服务器隔离，切到另一台不会串台', () async {
      final s = AppState();
      s.installTestServer(_StubServer(), 'srv-A', const []);
      s.installTestItems([_movie('m1')]);

      await s.reportServerPlaybackStart('m1', positionTicks: 0);
      await s.reportServerPlaybackStop('m1', 10 * 60 * 10000000, played: false);
      expect(s.watchEvents.length, 1);
      expect(s.watchEvents.single.serverId, 'srv-A');
      expect(s.localWatchEvents.single.serverId, 'srv-A');

      // 切到 B：A 的记录必须消失，即使本机 JSON 里还留着
      s.installTestServer(_StubServer(), 'srv-B', const []);
      expect(s.watchEvents, isEmpty);
      expect(s.localWatchEvents.length, 1);

      // B 自己看一部，两台各有一条、互不覆盖
      await s.reportServerPlaybackStart('m1', positionTicks: 0);
      await s.reportServerPlaybackStop('m1', 20 * 60 * 10000000, played: false);
      expect(s.watchEvents.length, 1);
      expect(s.watchEvents.single.serverId, 'srv-B');
      expect(s.watchEvents.single.minutes, closeTo(20, 0.001));
      expect(s.localWatchEvents.length, 2);

      s.installTestServer(_StubServer(), 'srv-A', const []);
      expect(s.watchEvents.length, 1);
      expect(s.watchEvents.single.serverId, 'srv-A');
      expect(s.watchEvents.single.minutes, closeTo(10, 0.001));
      s.dispose();
    });

    test('演示条目不污染日历；没有服务器时回填返回 0', () async {
      final s = AppState();
      await s.reportServerPlaybackStart('demo-1', positionTicks: 0);
      await s.reportServerPlaybackStop('demo-1', 1000);
      expect(s.localWatchEvents, isEmpty);
      expect(await s.backfillWatchHistory(), 0);
      expect(s.watchBackfillDone, isFalse);
      s.dispose();
    });

    test('v2.0.107：服务器活动日志为准，本机事件不再混进全局', () async {
      final s = AppState();
      s.installTestServer(_StubServer(), 'srv-X', const []);
      s.installTestItems([_movie('m1'), _movie('m2')]);

      // 本机看了 m1（手机独有），服务器活动日志里两部都有（跨端同一份）
      await s.reportServerPlaybackStart('m1', positionTicks: 0);
      await s.reportServerPlaybackStop('m1', 60 * 60 * 10000000, played: false);
      s.installTestActivity(
        ActivitySummary(
          itemPlays: const {'m1': 1, 'm2': 1},
          hourHist: List.filled(24, 0),
          total: 2,
          events: [
            WatchEvent(
              itemId: 'm1',
              name: '片 m1',
              date: '2026-11-16',
              minutes: 30,
              startAt: DateTime(2026, 11, 16, 20),
              source: WatchSource.activity,
            ),
            WatchEvent(
              itemId: 'm2',
              name: '片 m2',
              date: '2026-11-16',
              minutes: 45,
              startAt: DateTime(2026, 11, 16, 21),
              source: WatchSource.activity,
            ),
          ],
        ),
      );

      // 两端都读服务器 → 都看到 m1+m2 两条，而不是各自本机的那一条
      final ids = s.watchEvents.map((e) => e.itemId).toSet();
      expect(ids, {'m1', 'm2'});
      expect(s.watchEvents.every((e) => e.source == WatchSource.activity), isTrue);
      s.dispose();
    });

    test('v2.0.107：活动日志不可用时以服务器已看历史兜底，两端一致', () async {
      final a = AppState();
      final b = AppState();
      for (final s in [a, b]) {
        s.installTestServer(_StubServer(), 'srv-Y', const []);
        s.installTestItems([_movie('p1')]);
        // 模拟"平板 / 手机各自本机看过不同片"，但服务器已看历史只有 p1
        s.installTestActivity(null);
        s.installTestPlayedHistory([
          _movie('p1').copyWith(
            lastPlayedAt: DateTime(2026, 11, 15, 22).millisecondsSinceEpoch,
            userPlayed: true,
          ),
        ]);
      }
      // A 本机额外看一部、B 本机看另一部——都不应影响日历
      await a.reportServerPlaybackStart('ghost-a', positionTicks: 0);
      await a.reportServerPlaybackStop('ghost-a', 1000);
      expect(a.watchEvents.map((e) => e.itemId).toSet(), {'p1'});
      expect(b.watchEvents.map((e) => e.itemId).toSet(), {'p1'});
      a.dispose();
      b.dispose();
    });

    test('v2.0.107：服务器全空才退回本机，避免日历空窗', () async {
      final s = AppState();
      s.installTestServer(_StubServer(), 'srv-Z', const []);
      s.installTestItems([_movie('m1')]);
      s.installTestActivity(null);
      s.installTestPlayedHistory(const []);
      await s.reportServerPlaybackStart('m1', positionTicks: 0);
      await s.reportServerPlaybackStop('m1', 15 * 60 * 10000000, played: false);
      expect(s.watchEvents.length, 1);
      expect(s.watchEvents.single.source, WatchSource.local);
      s.dispose();
    });
  });

  group('源码守卫（真机/服务端难以稳定复现的结构性错误）', () {
    test('models：哨兵常量与虚拟判定都在，且未写进 views', () {
      final s = src('lib/models.dart');
      expect(
        s.contains("const String kRecentViewId = '__camby_recent__';"),
        isTrue,
      );
      expect(
        s.contains("const String kContinueViewId = '__camby_continue__';"),
        isTrue,
      );
      expect(s.contains('bool isVirtualViewId(String? id)'), isTrue);
      expect(s.contains('bool isContinueViewId(String? id)'), isTrue);
      expect(s.contains('final List<WatchEvent> events;'), isTrue);
    });

    test('main / home：最近添加与继续观看各回各家虚拟库', () {
      final main = src('lib/main.dart');
      expect(main.contains('void _openRecentLibrary()'), isTrue);
      expect(main.contains('void _openContinueLibrary()'), isTrue);
      expect(main.contains('_state.selectedViewId = kRecentViewId;'), isTrue);
      expect(main.contains('_state.selectedViewId = kContinueViewId;'), isTrue);
      expect(main.contains('onOpenRecent: _openRecentLibrary,'), isTrue);
      expect(main.contains('onOpenContinue: _openContinueLibrary,'), isTrue);
      // v2.0.88：不再有「点更多一律打回全部」的兜底回调
      expect(main.contains('void _openAllLibrary()'), isFalse);
      final home = src('lib/pages/home_page.dart');
      expect(home.contains('required this.onOpenRecent,'), isTrue);
      expect(home.contains('required this.onOpenContinue,'), isTrue);
      expect(home.contains('onAction: widget.onOpenRecent'), isTrue);
      expect(home.contains('onAction: widget.onOpenContinue'), isTrue);
      expect(home.contains("action: '查看全部'"), isTrue);
      expect(home.contains('onOpenAll:'), isFalse);
    });

    test('library：虚拟库零网络请求、走本地派生列表、按入库时间排', () {
      final s = src('lib/pages/library_page.dart');
      expect(s.contains('if (isVirtualViewId(vid))'), isTrue);
      expect(s.contains('return widget.state.recentlyAdded;'), isTrue);
      expect(s.contains('return widget.state.continueWatching;'), isTrue);
      // v2.0.103：chip 行 = 全部 + 2 虚拟 + 最多 6 个真实库 + ⊞ 全部媒体库
      expect(s.contains("'全部媒体库'"), isTrue);
      expect(s.contains('showLibraryPickerSheet('), isTrue);
      expect(s.contains('_selectView(kRecentViewId)'), isTrue);
      expect(s.contains('_selectView(kContinueViewId)'), isTrue);
      // 真实库不再只留「当前选中的那一个」，而是平铺成可横滑的 6 个
      expect(s.contains('_realChips(state)'), isTrue);
      expect(s.contains('_kMaxRealChips = 6'), isTrue);
      expect(s.contains('_currentRealChip'), isFalse);
      // 弹窗封面复用首页按库预览缓存（最近入库的影片），不拉全库
      expect(s.contains('prewarmViewPreviews()'), isTrue);
      expect(s.contains('viewPosterUrls(v.id)'), isTrue);
      expect(s.contains('_DashedOvalPainter'), isTrue);
      expect(s.contains('· 虚拟媒体库 · '), isTrue);
      expect(s.contains('_sort = 0;'), isTrue);
      expect(s.contains('是 Camby 按入库时间生成的虚拟媒体库'), isTrue);
      // 虚拟库分支必须出现在任何 itemsForView 调用之前
      expect(
        s.indexOf('if (isVirtualViewId(vid))') <
            s.indexOf('await state.itemsForView(view)'),
        isTrue,
      );
    });

    test('emby_client：活动日志把配对结果留成 events 而不是丢掉', () {
      final s = src('lib/emby_client.dart');
      expect(s.contains('final events = <WatchEvent>[];'), isTrue);
      expect(s.contains('events: events,'), isTrue);
      expect(s.contains('source: WatchSource.activity'), isTrue);
      expect(s.contains('只起播、没配上 Stop 的会话'), isTrue);
      expect(s.contains("import 'watch_history.dart';"), isTrue);
      // v2.0.121：时间线配对取代按索引配对，杜绝「263 分钟」假时长。
      expect(s.contains('pairPlaybackSessions('), isTrue);
      expect(s.contains('final s = starts[id]!..sort();'), isFalse,
          reason: '按索引配对必须移除');
    });

    test('v2.0.121：活动日志时间线配对——乱序/缺 Stop/秒级精度/异常封顶', () {
      final t = DateTime.utc;
      // 正常一组 Start→Stop：秒级精度，几十秒也能累计成零点几分钟。
      final one = pairPlaybackSessions(
        [t(2026, 11, 17, 10, 0, 0)],
        [t(2026, 11, 17, 10, 0, 40)],
      );
      expect(one.length, 1);
      expect(one.first.minutes, closeTo(40 / 60, 0.001));

      // 同片多次：两组 Start/Stop 各自乱序，时间线配对必须一一对应，
      // 不再把最早 Start 配给最晚 Stop（旧算法会算出横跨几小时的假时长）。
      final multi = pairPlaybackSessions(
        [t(2026, 11, 17, 10, 5, 0), t(2026, 11, 17, 9, 0, 0)],
        [t(2026, 11, 17, 10, 5, 30), t(2026, 11, 17, 9, 0, 20)],
      );
      expect(multi.length, 2);
      expect(multi.map((e) => e.minutes).toList()
        ..sort(),
        {20 / 60, 30 / 60}.toList()..sort());

      // 缺 Stop：连续两个 Start，前一个记 0 分钟，绝不和后来的 Stop 错配。
      final missing = pairPlaybackSessions(
        [t(2026, 11, 17, 8, 0, 0), t(2026, 11, 17, 12, 0, 0)],
        [t(2026, 11, 17, 12, 0, 30)],
      );
      expect(missing.length, 2);
      expect(missing.first.minutes, 0);
      expect(missing.last.minutes, closeTo(30 / 60, 0.001));

      // 落单 Stop（无 Start）忽略；异常超长会话封顶为 0（杜绝 263 分钟）。
      final dirty = pairPlaybackSessions(
        [t(2026, 11, 17, 1, 0, 0)],
        [t(2026, 11, 17, 1, 0, 10), t(2026, 11, 17, 20, 0, 0)],
      );
      expect(dirty.where((e) => e.minutes > 0).length, 1);
      expect(dirty.first.minutes, closeTo(10 / 60, 0.001));
      final absurd = pairPlaybackSessions(
        [t(2026, 11, 16, 0, 0, 0)],
        [t(2026, 11, 17, 4, 23, 0)], // 28 小时
      );
      expect(absurd.single.minutes, 0);
    });

    test('v2.0.121：同片当天合并——时长累加/进度取最大/次数', () {
      final base = DateTime(2026, 11, 17);
      final events = [
        WatchEvent(itemId: 'ipzz037', name: 'IPZZ-037', date: '2026-11-17',
            minutes: 3, progress: 0.2, startAt: base.add(const Duration(hours: 9)),
            source: WatchSource.activity),
        WatchEvent(itemId: 'ipzz037', name: 'IPZZ-037', date: '2026-11-17',
            minutes: 4, progress: 0.5, startAt: base.add(const Duration(hours: 10)),
            source: WatchSource.activity),
        WatchEvent(itemId: 'other', name: '另一部', date: '2026-11-17',
            minutes: 41, progress: 0, startAt: base.add(const Duration(hours: 8)),
            source: WatchSource.activity),
      ];
      final merged = mergeDayEventsByItem(events);
      expect(merged.length, 2, reason: '两部片合并成两条');
      final g = merged.firstWhere((e) => e.event.itemId == 'ipzz037');
      expect(g.times, 2);
      expect(g.event.minutes, closeTo(7, 0.001), reason: '时长累加');
      expect(g.event.progress, closeTo(0.5, 0.001), reason: '进度取最大');
      // 按最近起播倒序：IPZZ-037（10 点）排在 another（8 点）前
      expect(merged.first.event.itemId, 'ipzz037');
    });

    test('app_state：起播/退出配对、落盘、恢复、一年回填都在', () {
      final s = src('lib/app_state.dart');
      expect(s.contains('_watchSessions[itemId] = _WatchSession('), isTrue);
      expect(s.contains('void _recordLocalWatch('), isTrue);
      expect(s.contains('_recordLocalWatch('), isTrue);
      expect(s.contains("itemId.startsWith('demo-')"), isTrue);
      expect(s.contains("'watch_events_json'"), isTrue);
      expect(s.contains('await _loadWatchEvents();'), isTrue);
      expect(s.contains('Future<int> backfillWatchHistory()'), isTrue);
      expect(s.contains('s.playedHistory(limit: 400)'), isTrue);
      expect(s.contains('eventsFromHistory(seeds)'), isTrue);
      // v2.0.107：服务器为准 —— 活动日志优先、已看历史兜底、本机仅末位兜底，
      // 本机事件不再通过 mergeWatchEvents 混进全局（否则两端各算各的对不上）。
      expect(s.contains('if (fromLog.isNotEmpty) return fromLog;'), isTrue);
      expect(s.contains('if (fromHistory.isNotEmpty) return fromHistory;'), isTrue);
      expect(s.contains('服务器完全无数据才用本机事件兜底'), isTrue);
      expect(s.contains('_watchEvents.length > 2000'), isTrue);
      // v2.0.99：观影日历按服务器隔离的四道锁，少一道就会重新串台
      expect(s.contains('e.serverId == sid'), isTrue);
      expect(s.contains('serverId: _activeServerId,'), isTrue);
      expect(s.contains('assignServerToOrphans(_watchEvents, sid)'), isTrue);
      expect(s.contains('watchEventKey(e)'), isTrue);
      expect(s.contains('_watchSessions.clear();'), isTrue);
      // v2.0.102：再按媒体库隔离。活动日志 / 已看历史都是服务器级接口，
      // 少了这一层，一台服务器挂两个库照样串台。
      expect(s.contains('filterWatchEventsForScope('), isTrue);
      expect(s.contains('effectiveWatchScopeId'), isTrue);
      expect(s.contains('_rebuildLibraryIndex()'), isTrue);
      expect(s.contains('libraryIdFor(e.itemId)'), isTrue);
      expect(s.contains('setWatchScope('), isTrue);
      expect(s.contains('scopedStats'), isTrue);
      expect(
        s.contains("'lid': libraryId"),
        isFalse,
      ); // 序列化在 watch_history.dart
    });

    test('stats / calendar：默认日历、双分段、分享成图、同步 CTA', () {
      final stats = src('lib/pages/stats_page.dart');
      expect(stats.contains('StatsMode _mode = StatsMode.calendar;'), isTrue);
      expect(stats.contains('if (_mode == StatsMode.calendar)'), isTrue);
      expect(stats.contains('StatsModeSegment('), isTrue);
      final page = src('lib/pages/watch_calendar_page.dart');
      // v2.0.130：新增 year（观影年报），enum 拆为多行注释 + 三值声明
      expect(
        page.contains('enum StatsMode { calendar, insight, year }'),
        isTrue,
      );
      // v2.0.133：海报墙走公共整行区块（内部含 RepaintBoundary）
      expect(page.contains('PosterWallSection('), isTrue);
      final card = src('lib/widgets/poster_wall_card.dart');
      expect(card.contains('toImage(pixelRatio: 3.0)'), isTrue);
      expect(card.contains('SharePlus.instance.share('), isTrue);
      expect(page.contains('backfillWatchHistory()'), isTrue);
      expect(page.contains('最近一年'), isTrue);
      expect(page.contains('数据从哪来：优先读服务器上的真实播放记录'), isTrue);
      expect(page.contains('服务器 + 媒体库双重隔离 · 只统计当前范围'), isTrue);
      // v2.0.106：日历页双分段与数据洞察页统一满宽通栏，平板不再限死 320px。
      expect(page.contains('width: double.infinity,'), isTrue);
      expect(page.contains('wide ? 320 : double.infinity'), isFalse);
      // v2.0.102：范围选择器 + 概览按范围取数 + 海报不降采样
      expect(page.contains('_scopeChip()'), isTrue);
      expect(page.contains('_WatchScopeSheet('), isTrue);
      expect(page.contains('kWatchScopeAll'), isTrue);
      expect(card.contains('posterUrlAtWidth(item.posterUrl, 1200)'), isTrue);
      expect(card.contains('memWidth: decodeWidthForColumns(cols)'), isTrue);
      expect(card.contains('fullResDiskCache: true'), isTrue);
      expect(card.contains('memWidth: 1200'), isFalse);
      expect(stats.contains('widget.state.scopedStats'), isTrue);
      expect(stats.contains('widget.state.scopedItems'), isTrue);
      // 明确不做的东西不能偷偷混进来
      expect(page.contains('桌面小组件'), isFalse);
      expect(page.contains('追剧更新'), isFalse);
    });

    test('v2.0.126：统计页 header 随页整体滚动 + 偏好影片网格铺满左对齐', () {
      final stats = src('lib/pages/stats_page.dart');
      final cal = src('lib/pages/watch_calendar_page.dart');
      // header 作为滚动流第一个 item，随页整体滚动（不再钉顶固定）。
      expect(stats.contains('headerBuilder'), isTrue,
          reason: '洞察页把 header 作为首项插入滚动列表');
      expect(stats.contains('final allRows = <WidgetBuilder>[...headerBuilder, ...rows]'),
          isTrue, reason: 'header 与内容排在同一滚动流，物理不重叠不盖 tab');
      expect(stats.contains('header: _statsHeader(),'), isTrue,
          reason: 'v2.0.133：日历页 header 不再双层 horizontal padding，与日历卡片同宽');
      expect(stats.contains('header: Padding('), isFalse,
          reason: 'v2.0.133：去掉双层 padding，tab 不再比日历卡片窄');
      expect(cal.contains('final Widget? header;'), isTrue);
      expect(cal.contains('widget.header ?? (widget.showHeader ? _header() : null)'),
          isTrue, reason: '外部 header 优先，作为滚动流第一项');
      expect(stats.contains('_kStatsHeaderH'), isFalse,
          reason: '旧 Stack+Positioned 固定 header 方案已移除');
      // 偏好影片：v2.0.133 起与月报共用深色 4×3 公共卡片，去掉单张分享
      final card = src('lib/widgets/poster_wall_card.dart');
      expect(stats.contains("import '../widgets/poster_wall_card.dart';"), isTrue);
      expect(stats.contains('_TopMovies(') &&
          stats.contains('widget.state.topMoviesFromEvents('), isTrue,
          reason: 'v2.0.137：偏好影片改用事件流全时段聚合，与年报/月报同源');
      expect(card.contains('static const int columns = 4;'), isTrue);
      expect(card.contains('static const int rows = 3;'), isTrue);
      expect(card.contains('static const int maxItems = columns * rows;'), isTrue);
      expect(card.contains("'Camby · 我的观影日历'"), isTrue);
      expect(stats.contains('分享 TOP 图'), isFalse);
      expect(stats.contains('_share(singleIndex: i)'), isFalse);
      expect(stats.contains('WrapAlignment.center'), isFalse);
    });

    test('v2.0.133：观影年报 tab + 海报墙次数Top12(4×3) + 三处共用海报卡', () {
      final stats = src('lib/pages/stats_page.dart');
      final cal = src('lib/pages/watch_calendar_page.dart');
      final wh = src('lib/watch_history.dart');
      final yr = src('lib/pages/year_report_page.dart');
      final card = src('lib/widgets/poster_wall_card.dart');
      // 年报：第三 tab + YearSummary + 全年视图 + 分享
      expect(cal.contains('enum StatsMode { calendar, insight, year }'), isTrue);
      expect(cal.contains('观影年报'), isTrue);
      expect(wh.contains('class YearSummary'), isTrue);
      expect(wh.contains('YearSummary year(int year)'), isTrue);
      expect(stats.contains('if (_mode == StatsMode.year)'), isTrue);
      expect(stats.contains("import 'year_report_page.dart';"), isTrue);
      expect(yr.contains('class YearReportView'), isTrue);
      expect(card.contains('toImage(pixelRatio: 3.0)'), isTrue);
      // 海报墙：观看次数降序 Top12（4×3）
      expect(cal.contains('counts[b]!.compareTo(counts[a]!)'), isTrue);
      expect(cal.contains('for (final id in topIds.take(PosterWallCard.maxItems))'), isTrue);
      expect(yr.contains('for (final e in ranked.take(PosterWallCard.maxItems))'), isTrue);
      // 三处共用同一张卡：高清请求 / 原图磁盘缓存 / 深色底 / 品牌落款
      expect(card.contains('posterUrlAtWidth(item.posterUrl, 1200)'), isTrue);
      expect(card.contains('memWidth: decodeWidthForColumns(cols)'), isTrue);
      expect(card.contains('fullResDiskCache: true'), isTrue);
      expect(card.contains('Color(0xFF16223C)'), isTrue);
      expect(card.contains("'Camby · 我的观影日历'"), isTrue);
      expect(stats.contains('分享 TOP 图'), isFalse);
      expect(stats.contains('_share(singleIndex: i)'), isFalse);
    });

    test('v2.0.133：三处 4×3 通栏 + 年报背景统一 + 深色分享图/问号口径', () {
      final stats = src('lib/pages/stats_page.dart');
      final cal = src('lib/pages/watch_calendar_page.dart');
      final yr = src('lib/pages/year_report_page.dart');
      final card = src('lib/widgets/poster_wall_card.dart');
      final help = src('lib/widgets/explain_button.dart');
      // ① 三处统一 4×3=12 部 / 筛选栏通栏 / 三 tab 同宽（去掉双层 padding）
      expect(cal.contains('for (final id in topIds.take(PosterWallCard.maxItems))'), isTrue);
      expect(yr.contains('for (final e in ranked.take(PosterWallCard.maxItems))'), isTrue);
      expect(stats.contains('widget.movies.take(PosterWallCard.maxItems)'), isTrue);
      expect(card.contains('static const int columns = 4;'), isTrue);
      expect(card.contains('static const int rows = 3;'), isTrue);
      expect(cal.contains('_scopeChip(fullWidth: true)'), isTrue);
      expect(stats.contains('header: _statsHeader(),'), isTrue);
      expect(stats.contains('header: Padding('), isFalse);
      // ② 年报背景与日历/洞察统一为同一层液态背景
      expect(stats.contains('const Positioned.fill(child: _LiquidBackground()),'),
          isTrue);
      expect(yr.contains('class _YearBg'), isFalse,
          reason: '年报不再自画静态渐变背景');
      // ③ 旧的 3×3 / 单张分享实现全部移除
      expect(yr.contains('crossAxisCount: 3,'), isFalse);
      expect(yr.contains('crossAxisCount: wide ? 5 : 4,'), isFalse);
      expect(stats.contains('_share(singleIndex: i)'), isFalse);
      // ④ 分享图自带深色底 + 品牌落款
      expect(yr.contains('观影年报 · 我的年度记录'), isTrue);
      expect(card.contains("'Camby · 我的观影日历'"), isTrue);
      // ⑤ 热力柱子加左右间隔，不再黏连
      expect(yr.contains('margin: const EdgeInsets.symmetric(horizontal: 3),'),
          isTrue);
      // ⑥ 月报 / 年报标题行的问号口径弹窗（复用 showAppDialog）
      expect(cal.contains('kMonthlyExplain'), isTrue);
      expect(yr.contains('kYearTopExplain'), isTrue);
      expect(help.contains('class ExplainButton'), isTrue);
      expect(help.contains('showAppDialog<void>'), isTrue);
      // ⑦ 通俗口径文案与 12 部口径同步
      expect(help.contains('前 12 部'), isTrue);
      expect(help.contains('4 列 × 3 行'), isTrue);
      expect(cal.contains('数据口径：本机播放记录（精确）'), isFalse);
      expect(yr.contains('口径：统计范围'), isFalse);
    });

    test('v2.0.133：三处海报墙平板通栏 + 大屏限宽居中 + 角标统一次数', () {
      final card = src('lib/widgets/poster_wall_card.dart');
      final stats = src('lib/pages/stats_page.dart');
      final cal = src('lib/pages/watch_calendar_page.dart');
      final yr = src('lib/pages/year_report_page.dart');
      final help = src('lib/widgets/explain_button.dart');
      // ① 公共整行区块：Center + 限宽 + RepaintBoundary + Card
      expect(card.contains('class PosterWallSection'), isTrue);
      expect(card.contains('kPosterWallWideMaxWidth = 1160.0'), isTrue,
          reason: 'v2.0.141：平板 6×2 后限宽放宽到 1160');
      expect(card.contains('const BoxConstraints(maxWidth: kPosterWallWideMaxWidth)'),
          isTrue);
      expect(card.contains('if (screenW < kPosterWallTabletBreakpoint) return card;'),
          isTrue, reason: '仅平板限宽，手机端不限制仍通栏铺满');
      // ② 三处都改用 PosterWallSection，替换手写 RepaintBoundary+Card
      expect(cal.contains('PosterWallSection('), isTrue);
      expect(stats.contains('PosterWallSection('), isTrue);
      expect(yr.contains('PosterWallSection('), isTrue);
      // ③ 平板分栏：偏好影片整行；概览/海报墙整行（去掉旧 6:6 配对）
      expect(stats.contains('widget.state.topMoviesFromEvents(') &&
          stats.contains('isCard: false,'), isTrue);
      expect(stats.contains('void flushCards()'), isTrue,
          reason: '顺序遍历 + 就地整行，整行项不再被提到顶部');
      expect(cal.contains('proportionalRow(context, summaryCard, posterCard,'),
          isFalse);
      // ④ v2.0.143：三处角标次数叠加时长（watchBadge），口径统一
      expect(card.contains('角标文字由调用方决定'), isTrue);
      expect(cal.contains('watchBadge(counts[e.itemId] ?? 0, minutesByItem[e.itemId] ?? 0)'), isTrue);
      expect(stats.contains("badge: watchBadge("), isTrue);
      expect(yr.contains('badge: watchBadge(count, minutes)'), isTrue);
      // ⑤ 口径文案同步：角标说明改为次数+时长
      expect(help.contains('角标看次数+时长'), isTrue);
    });

    test('v2.0.127：统计页「同步记录」按钮 + AppState.syncWatchData', () {
      final stats = src('lib/pages/stats_page.dart');
      final state = src('lib/app_state.dart');
      // 公开同步方法：复用 _loadPlayback，notifyListeners 触发统计页自动刷新
      expect(state.contains('Future<bool> syncWatchData() async'), isTrue,
          reason: 'AppState 暴露公开同步方法');
      expect(state.contains('await _loadPlayback();'), isTrue,
          reason: '同步复用的拉取逻辑');
      // 统计页 header 同步按钮
      expect(stats.contains("import '../widgets/liquid_press.dart';"), isTrue);
      expect(stats.contains("import '../widgets/glass_toast.dart';"), isTrue);
      expect(stats.contains('bool _syncing = false;'), isTrue);
      expect(stats.contains('Future<void> _syncRecords() async'), isTrue);
      expect(stats.contains('widget.state.syncWatchData()'), isTrue);
      expect(stats.contains('Icons.sync_rounded'), isTrue);
      expect(stats.contains("message: '同步观看记录'"), isTrue);
      expect(stats.contains('观看记录已同步'), isTrue);
    });

    test('版本与文档同步到 v2.0.107', () {
      expect(src('pubspec.yaml').contains('version: 2.0.145+345'), isTrue);
      expect(src('README.md').contains('v2.0.145 (345)'), isTrue);
      expect(src('CHANGELOG.md').contains('v2.0.145 (345)'), isTrue);
      expect(src('VERIFICATION.md').contains('§100'), isTrue);
      expect(src('VERIFICATION.md').contains('§109'), isTrue);
      expect(
        src('lib/dlna/dlna_protocol.dart').contains("'Camby/2.0.145 "),
        isTrue,
      );
    });
  });

  group('统计页 · 双分段（widget）', () {
    testWidgets('v2.0.124：固定「数据统计」header，切 tab 只换下方内容不跳动',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      AppState.disablePersistence = true;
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
      // 标题与两个 tab 恒定：默认落观影日历，两个子页共用同一个固定 header。
      expect(find.text('数据统计'), findsOneWidget);
      expect(find.text('观影日历'), findsWidgets);
      expect(find.text('数据洞察'), findsOneWidget);
      // 洞察页内容（概览分区标题）此时还没出现。
      expect(find.text('概览 · 一屏看全局'), findsNothing);

      await tester.tap(find.text('数据洞察'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      // 切 tab 后 header 原地不动，只把 body 换成洞察页卡片。
      expect(find.text('数据统计'), findsOneWidget);
      expect(find.text('概览 · 一屏看全局'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
