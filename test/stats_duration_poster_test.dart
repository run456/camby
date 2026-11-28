// v2.0.143 回归：统计角标叠加时长 + 库外影片按 itemId 补海报
import 'dart:io';

import 'package:camby/models.dart';
import 'package:camby/watch_history.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String rel) => File(rel).readAsStringSync();

WatchEvent ev(String itemId, double minutes, {String date = '2026-11-28'}) =>
    WatchEvent(
      itemId: itemId,
      name: itemId,
      date: date,
      minutes: minutes,
    );

void main() {
  group('aggregateWatchStats 次数+时长聚合', () {
    test('按 itemId 累加次数与时长，prefix 过滤生效', () {
      final events = [
        ev('a', 3, date: '2026-11-01'),
        ev('a', 2, date: '2026-11-28'),
        ev('b', 10, date: '2026-11-28'),
        ev('c', 5, date: '2026-10-15'),
      ];
      final r = aggregateWatchStats(events, '2026-11-');
      expect(r.counts['a'], 2);
      expect(r.minutes['a'], 5);
      expect(r.counts['b'], 1);
      expect(r.minutes['b'], 10);
      expect(r.counts.containsKey('c'), isFalse); // 10 月被过滤
    });

    test('空 prefix 聚合全时段', () {
      final r = aggregateWatchStats(
        [ev('a', 1, date: '2026-01-01'), ev('a', 2, date: '2026-11-01')],
        '',
      );
      expect(r.counts['a'], 2);
      expect(r.minutes['a'], 3);
    });

    test('时长为 0 的条目仍计次数', () {
      final r = aggregateWatchStats([ev('x', 0)], '');
      expect(r.counts['x'], 1);
      expect(r.minutes['x'], 0);
    });
  });

  group('watchBadge 角标文案', () {
    test('次数为主、时长为辅，紧凑格式', () {
      expect(watchBadge(12, 30), '12次·30分');
      expect(watchBadge(3, 2.4), '3次·2分');
    });

    test('时长未知退化为纯次数', () {
      expect(watchBadge(4, 0), '4次');
      expect(watchBadge(4, -1), '4次');
    });

    test('不足 1 分钟记作 1 分，避免 0 分误导', () {
      expect(watchBadge(1, 0.5), '1次·1分');
    });
  });

  group('库外影片按 itemId 补海报', () {
    test('AppState 暴露 activityItemPosters 映射', () {
      final s = src('lib/app_state.dart');
      expect(s.contains('Map<String, String> _activityPosters'), isTrue);
      expect(s.contains('Map<String, String> get activityItemPosters'), isTrue);
    });

    test('反查片名时按 id 拼海报地址（imageUrl，不依赖 ImageTags）', () {
      final s = src('lib/app_state.dart');
      expect(s.contains('_server!.imageUrl(id, maxWidth: 320)'), isTrue);
      expect(s.contains('for (final id in _activityNames.keys)'), isTrue);
    });

    test('watchEvents 逐层兜底：库内海报 → itemId反查 → 片名反查', () {
      final s = src('lib/app_state.dart');
      expect(s.contains('String? posterFor(WatchEvent e)'), isTrue);
      expect(s.contains('byId[e.itemId]?.posterUrl'), isTrue);
      // v2.0.144：片名归一化兜底（库里有封面但 id 对不上）
      expect(s.contains('posterByName[normalizeWatchName(nm)]'), isTrue);
      // v2.0.146：番号兜底 + 按 id 现拼 URL 退到最末
      expect(s.contains('posterByCode[code]'), isTrue);
      expect(s.contains('return _activityPosters[e.itemId];'), isTrue);
      expect(s.contains('posterUrl: posterFor(e)'), isTrue);
    });

    test('偏好影片 / 年报海报墙也用反查海报兜底', () {
      final s = src('lib/app_state.dart');
      expect(s.contains("'posterUrl': byId[e.key]?.posterUrl ?? _activityPosters[e.key]"), isTrue);
      final yr = src('lib/pages/year_report_page.dart');
      expect(yr.contains('widget.state.activityItemPosters[e.key]'), isTrue);
    });

    test('换服务器时清空反查海报映射', () {
      final s = src('lib/app_state.dart');
      expect(s.contains('_activityPosters = const {};'), isTrue);
    });
  });

  group('三处角标统一 watchBadge', () {
    test('偏好 / 月报 / 年报都调用 watchBadge', () {
      final stats = src('lib/pages/stats_page.dart');
      final cal = src('lib/pages/watch_calendar_page.dart');
      final yr = src('lib/pages/year_report_page.dart');
      expect(stats.contains('badge: watchBadge('), isTrue);
      expect(cal.contains('badge: watchBadge(counts[e.itemId] ?? 0'), isTrue);
      expect(yr.contains('badge: watchBadge(count, minutes)'), isTrue);
    });

    test('统计口径文案说明次数+时长', () {
      final help = src('lib/widgets/explain_button.dart');
      expect(help.contains('角标看次数+时长'), isTrue);
      expect(help.contains('X次·N分'), isTrue);
    });
  });

  group('v2.0.144 按片名补封面 / 角标位置 / 剔除库外', () {
    test('片名归一化：大小写、空白、全角空格', () {
      expect(normalizeWatchName('  IPZ-835  '), 'ipz-835');
      expect(normalizeWatchName('IPZ　835'), 'ipz 835');
      expect(normalizeWatchName('AbC  Def'), 'abc def');
    });

    test('片名索引：跳过无海报条目，同名保留首个', () {
      final idx = buildPosterByNameIndex([
        (name: 'IPZ-835', posterUrl: 'http://a/835.jpg'),
        (name: 'ipz-835', posterUrl: 'http://a/dup.jpg'),
        (name: 'NO-POSTER', posterUrl: null),
        (name: 'EMPTY', posterUrl: ''),
      ]);
      expect(idx['ipz-835'], 'http://a/835.jpg');
      expect(idx.containsKey('no-poster'), isFalse);
      expect(idx.containsKey('empty'), isFalse);
      expect(idx.length, 1);
    });

    test('角标移到底部片名区，不再盖海报', () {
      final card = src('lib/widgets/poster_wall_card.dart');
      expect(card.contains('v2.0.144：角标移到底部片名区'), isTrue);
      expect(card.contains('if (item.badge.isNotEmpty)'), isTrue);
      // 底部渐变条内同时含角标与片名（Column 结构）
      expect(card.contains('mainAxisSize: MainAxisSize.min'), isTrue);
      // 旧的右上角角标 Positioned(top:4,right:4) 已移除
      expect(card.contains('top: 4,\n            right: 4,'), isFalse);
    });

    test('三处榜单剔除库外影片（按 _items/items 的 id 过滤）', () {
      final app = src('lib/app_state.dart');
      expect(app.contains('final libraryIds = {for (final e in _items) e.id};'), isTrue);
      expect(app.contains('libraryIds.contains(e.itemId)'), isTrue);
      final cal = src('lib/pages/watch_calendar_page.dart');
      expect(cal.contains('final libraryIds = {for (final e in widget.state.items) e.id};'), isTrue);
      expect(cal.contains('events.where((e) => libraryIds.contains(e.itemId))'), isTrue);
      final yr = src('lib/pages/year_report_page.dart');
      expect(yr.contains('final libraryIds = {for (final e in widget.state.items) e.id};'), isTrue);
      expect(yr.contains('libraryIds.contains(e.itemId)'), isTrue);
    });

    test('byId 改用全量 _items 反查，库内影片不误标库外', () {
      final app = src('lib/app_state.dart');
      expect(app.contains('final byId = {for (final e in _items) e.id: e};'), isTrue);
    });
  });

  group('版本号', () {
    test('升到 2.0.150 (350)', () {
      expect(kClientVersion, '2.0.150');
    });
  });
}
