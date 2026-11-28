// v2.0.147 回归：本机数据备份/迁移 —— 编解码 + 合并去重（纯逻辑）。
import 'dart:convert';

import 'package:camby/storage/data_backup.dart';
import 'package:camby/watch_history.dart';
import 'package:flutter_test/flutter_test.dart';

WatchEvent ev(String id, String date, double minutes,
        {int? t, double progress = 0}) =>
    WatchEvent(
      itemId: id,
      name: id,
      date: date,
      minutes: minutes,
      startAt: t == null ? null : DateTime.fromMillisecondsSinceEpoch(t),
      progress: progress,
    );

void main() {
  group('BackupPayload 编解码', () {
    test('round-trip 保住观看事件 / 次数 / 设置 / 范围', () {
      final src = BackupPayload(
        watchEvents: [
          ev('IPZ-919', '2026-11-28', 42, t: 1000, progress: 0.8),
          ev('ABP-123', '2026-11-29', 0),
        ],
        watchBackfillDone: true,
        watchScopeView: 'view-1',
        playCount: {'IPZ-919': 3},
        settings: {'set_play_engine': 1, 'set_hw_decode': true, 'camby_sub_size': 1.2},
        savedAt: '2026-11-29T01:00:00',
      );
      final back = BackupPayload.fromJson(jsonEncode(src.toJson()));
      expect(back.watchEvents.length, 2);
      expect(back.watchEvents.first.minutes, 42);
      expect(back.watchEvents.first.startAt!.millisecondsSinceEpoch, 1000);
      expect(back.watchBackfillDone, isTrue);
      expect(back.watchScopeView, 'view-1');
      expect(back.playCount['IPZ-919'], 3);
      expect(back.settings['set_hw_decode'], true);
      expect(back.settings['camby_sub_size'], 1.2);
    });

    test('非法 JSON / 非 Camby 包 / 高版本 → FormatException', () {
      expect(() => BackupPayload.fromJson('not json'), throwsFormatException);
      expect(() => BackupPayload.fromJson('{"app":"other"}'), throwsFormatException);
      expect(
        () => BackupPayload.fromJson(
            '{"app":"camby","version":${kBackupVersion + 1}}'),
        throwsFormatException,
      );
    });
  });

  group('backupEventKey 去重键', () {
    test('同片同日同时刻 = 同一条；不同时刻/不同片 = 不同条', () {
      expect(backupEventKey(ev('a', '2026-11-28', 10, t: 100)),
          backupEventKey(ev('a', '2026-11-28', 99, t: 100)));
      expect(backupEventKey(ev('a', '2026-11-28', 10, t: 100)),
          isNot(backupEventKey(ev('a', '2026-11-28', 10, t: 200))));
      expect(backupEventKey(ev('a', '2026-11-28', 10)),
          isNot(backupEventKey(ev('b', '2026-11-28', 10))));
    });
  });

  group('mergeBackup 合并去重', () {
    test('新事件补进来，重复事件不翻倍，时长取较大者', () {
      final r = mergeBackup(
        localEvents: [
          ev('a', '2026-11-28', 10, t: 100),
          ev('a', '2026-11-28', 5, t: 100, progress: 0.9),
        ],
        localPlayCount: {'a': 2},
        localSettings: {'set_hw_decode': false, 'local_only': 'keep'},
        backup: BackupPayload(
          watchEvents: [
            ev('a', '2026-11-28', 20, t: 100), // 已有 → 补时长
            ev('b', '2026-11-29', 30, t: 200), // 新 → 加入
          ],
          playCount: {'a': 5, 'b': 1},
          settings: {'set_hw_decode': true},
        ),
      );
      expect(r.addedCount, 1);
      expect(r.watchEvents.length, 2); // a + b，不重复
      final a = r.watchEvents.firstWhere((e) => e.itemId == 'a');
      expect(a.minutes, 20);
      expect(a.progress, 0.9);
      expect(r.playCount['a'], 5); // 取 max，不累加
      expect(r.playCount['b'], 1);
      expect(r.settings['set_hw_decode'], true); // 备份覆盖
      expect(r.settings['local_only'], 'keep'); // 本机独有保留
    });

    test('重复导入同一备份不会翻倍', () {
      final backup = BackupPayload(
        watchEvents: [ev('a', '2026-11-28', 10, t: 100)],
        playCount: {'a': 7},
      );
      final first = mergeBackup(
        localEvents: [],
        localPlayCount: {},
        localSettings: {},
        backup: backup,
      );
      final second = mergeBackup(
        localEvents: first.watchEvents,
        localPlayCount: first.playCount,
        localSettings: first.settings,
        backup: backup,
      );
      expect(second.addedCount, 0);
      expect(second.watchEvents.length, 1);
      expect(second.playCount['a'], 7);
    });

    test('applySettings=false 时不动本机设置', () {
      final r = mergeBackup(
        localEvents: [],
        localPlayCount: {},
        localSettings: {'set_play_engine': 0},
        backup: BackupPayload(settings: {'set_play_engine': 1}),
        applySettings: false,
      );
      expect(r.settings['set_play_engine'], 0);
    });
  });
}
