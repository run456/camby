// v2.0.146 回归：统计封面「番号兜底」——同一番号、活动日志 id 与库 id 对不上、
// 标题后缀不同时，仍能按番号补到库内海报。
import 'dart:io';

import 'package:camby/models.dart';
import 'package:camby/watch_history.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String rel) => File(rel).readAsStringSync();

void main() {
  group('extractWatchCode 番号提取', () {
    test('带连字符 / 不带连字符 / 大小写混合均归一为 ABCD-123', () {
      expect(extractWatchCode('IPZ-919 調教され'), 'IPZ-919');
      expect(extractWatchCode('ipz919 観'), 'IPZ-919');
      expect(extractWatchCode('ABP-1234 中文标题'), 'ABP-1234');
      expect(extractWatchCode('MIDE-093'), 'MIDE-093');
    });

    test('无番号 / 纯中文 / 数字不足两位 → 空串，不误伤', () {
      expect(extractWatchCode('无番号影片'), '');
      expect(extractWatchCode('IPZ-9 标题'), ''); // 数字仅 1 位
      expect(extractWatchCode('2026 电影'), ''); // 纯数字
      expect(extractWatchCode(''), '');
    });

    test('番号在标题中段也能提取', () {
      expect(extractWatchCode('受限内容 [IPZ-835] 19歳の現役'), 'IPZ-835');
    });
  });

  group('buildPosterByCodeIndex 番号索引', () {
    test('只收录有海报且能提取番号的条目，同番号保留先出现者', () {
      final idx = buildPosterByCodeIndex([
        (name: 'IPZ-919 調教され', posterUrl: 'http://x/919a.jpg'),
        (name: 'IPZ-919 観', posterUrl: 'http://x/919b.jpg'),
        (name: '无番号', posterUrl: 'http://x/none.jpg'),
        (name: 'IPZ-835 19歳', posterUrl: null), // 无海报跳过
      ]);
      expect(idx['IPZ-919'], 'http://x/919a.jpg'); // 先出现者胜出
      expect(idx['IPZ-835'], isNull);
      expect(idx.length, 1);
    });
  });

  group('posterFor 兜底链顺序', () {
    final s = src('lib/app_state.dart');
    final posterForBody = s.substring(
      s.indexOf('String? posterFor(WatchEvent e)'),
      s.indexOf('// ① 服务器活动日志明细'),
    );

    test('库内真实海报（片名/番号）匹配位于按 id 现拼 URL 之前', () {
      final namePos = posterForBody.indexOf('posterByName[normalizeWatchName(nm)]');
      final codePos = posterForBody.indexOf('posterByCode[code]');
      final idUrlPos = posterForBody.indexOf('_activityPosters[e.itemId]');
      expect(namePos, greaterThan(0));
      expect(codePos, greaterThan(namePos));
      expect(idUrlPos, greaterThan(codePos),
          reason: '按 id 现拼的 URL 常为 404，必须最后兜底，否则番号兜底走不到');
    });

    test('番号索引随库失效，避免换库后命中旧海报', () {
      expect(s.contains('_posterByCodeIndex = null;'), isTrue);
      final invalidate = s.substring(
        s.indexOf('void _invalidateDerived()'),
        s.indexOf('List<MediaItem> get items'),
      );
      expect(invalidate.contains('_posterByCodeIndex = null;'), isTrue);
    });
  });

  group('端到端：同番号不同标题能补封面', () {
    test('库内 IPZ-919 調教され 有海报，事件反查名 IPZ-919 観 无海报 → 命中库内海报', () {
      final library = [
        (name: 'IPZ-919 調教され', posterUrl: 'http://x/919.jpg'),
        (name: 'IPZ-835 19歳の現役', posterUrl: 'http://x/835.jpg'),
      ];
      final posterByName = buildPosterByNameIndex(library);
      final posterByCode = buildPosterByCodeIndex(library);

      String? resolve(WatchEvent e) {
        final byName = posterByName[normalizeWatchName(e.name)];
        if (byName != null) return byName;
        final code = extractWatchCode(e.name);
        return code.isEmpty ? null : posterByCode[code];
      }

      // 活动日志反查名与库内标题后缀不同 → 片名匹配失败、番号命中
      expect(posterByName[normalizeWatchName('IPZ-919 観')], isNull);
      expect(
        resolve(WatchEvent(itemId: 'old-id', name: 'IPZ-919 観', date: '2026-11-28', minutes: 10)),
        'http://x/919.jpg',
      );
      expect(
        resolve(WatchEvent(itemId: 'old-id2', name: 'IPZ-835 19…', date: '2026-11-28', minutes: 8)),
        'http://x/835.jpg',
      );
    });

    test('两边都无番号时不误配', () {
      final posterByCode = buildPosterByCodeIndex([
        (name: '无番号电影', posterUrl: 'http://x/a.jpg'),
      ]);
      final code = extractWatchCode('另一部无番号电影');
      expect(code, '');
      expect(posterByCode[code], isNull);
    });
  });
}
