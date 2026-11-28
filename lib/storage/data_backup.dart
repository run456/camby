import 'dart:convert';

import '../watch_history.dart';

/// v2.0.147：本机数据备份/迁移的纯逻辑层。
///
/// 备份范围（用户确认）：**仅观看与偏好数据**，不含服务器地址 / 账号密码。
/// 新设备登录同一服务器后， watching 数据从备份还原，服务器连接重新填即可。
/// 传输方式：导出为 .json 文件走系统分享；导入由 file_picker 选文件。
/// 合并策略：观看事件按「同一次观看」去重合并，设置以备份为准覆盖。

const int kBackupVersion = 1;

/// 一次观看的去重键：同一部片 + 同一天 + 同一起播时刻 = 同一条记录。
/// 用.startAt 的毫秒数区分当天多次观看；缺 startAt 时退化为 itemId+date。
String backupEventKey(WatchEvent e) => [
      e.itemId,
      e.date,
      e.startAt?.millisecondsSinceEpoch.toString() ?? 'na',
    ].join('|');

/// 备份包的数据载荷。
class BackupPayload {
  const BackupPayload({
    this.watchEvents = const [],
    this.watchBackfillDone = false,
    this.watchScopeView,
    this.playCount = const {},
    this.settings = const {},
    this.savedAt,
  });

  final List<WatchEvent> watchEvents;
  final bool watchBackfillDone;
  final String? watchScopeView;
  final Map<String, int> playCount;

  /// 原样保存 SharedPreferences 里的 `set_*` / `camby_sub_*` 等偏好键值。
  final Map<String, dynamic> settings;
  final String? savedAt;

  Map<String, dynamic> toJson() => {
        'app': 'camby',
        'version': kBackupVersion,
        if (savedAt != null) 'savedAt': savedAt,
        'watchEvents': watchEvents.map((e) => e.toJson()).toList(),
        'watchBackfillDone': watchBackfillDone,
        if (watchScopeView != null) 'watchScopeView': watchScopeView,
        'playCount': playCount,
        'settings': settings,
      };

  /// 解析备份文本；格式非法 / 版本不兼容时抛 [FormatException] 由 UI 兜底。
  factory BackupPayload.fromJson(String text) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      throw const FormatException('不是合法的 JSON');
    }
    if (decoded is! Map) throw const FormatException('备份格式错误');
    final map = Map<String, dynamic>.from(decoded);
    if (map['app'] != 'camby') throw const FormatException('不是 Camby 备份文件');
    final ver = map['version'];
    if (ver is! int || ver > kBackupVersion) {
      throw const FormatException('备份版本不兼容');
    }
    final events = <WatchEvent>[];
    final rawEvents = map['watchEvents'];
    if (rawEvents is List) {
      for (final e in rawEvents) {
        if (e is Map) {
          try {
            events.add(WatchEvent.fromJson(Map<String, dynamic>.from(e)));
          } catch (_) {}
        }
      }
    }
    final counts = <String, int>{};
    final rawCounts = map['playCount'];
    if (rawCounts is Map) {
      rawCounts.forEach((k, v) {
        if (k is String && v is num) counts[k] = v.round();
      });
    }
    final settings = <String, dynamic>{};
    final rawSettings = map['settings'];
    if (rawSettings is Map) {
      rawSettings.forEach((k, v) {
        if (k is String &&
            (v is String || v is num || v is bool || v == null)) {
          settings[k] = v;
        }
      });
    }
    return BackupPayload(
      watchEvents: events,
      watchBackfillDone: map['watchBackfillDone'] == true,
      watchScopeView: map['watchScopeView'] is String
          ? map['watchScopeView'] as String
          : null,
      playCount: counts,
      settings: settings,
      savedAt: map['savedAt'] is String ? map['savedAt'] as String : null,
    );
  }
}

/// 合并结果，供 AppState 一次性应用。
class MergeResult {
  const MergeResult({
    required this.watchEvents,
    required this.playCount,
    required this.settings,
    required this.addedCount,
    required this.watchBackfillDone,
    required this.watchScopeView,
  });

  final List<WatchEvent> watchEvents;
  final Map<String, int> playCount;
  final Map<String, dynamic> settings;
  final int addedCount;
  final bool watchBackfillDone;
  final String? watchScopeView;
}

/// 合并备份数据到本机（用户确认的「合并去重」策略）：
///  - 观看事件按去重键合并，同一条保留时长/进度较大的一方，不重复累加；
///  - 播放次数取两边最大值（不累加，避免同一备份导入两次翻倍）；
///  - 设置以备份为准覆盖本机（偏好是"最后一次设置"，没有合并语义）。
MergeResult mergeBackup({
  required List<WatchEvent> localEvents,
  required Map<String, int> localPlayCount,
  required Map<String, dynamic> localSettings,
  required BackupPayload backup,
  bool applySettings = true,
  bool? localBackfillDone,
  String? localWatchScopeView,
}) {
  final merged = <String, WatchEvent>{};
  for (final e in localEvents) {
    merged[backupEventKey(e)] = e;
  }
  var added = 0;
  for (final e in backup.watchEvents) {
    final key = backupEventKey(e);
    final cur = merged[key];
    if (cur == null) {
      merged[key] = e;
      added++;
    } else if (e.minutes > cur.minutes || e.progress > cur.progress) {
      // 同一条观看：补全更完整的时长/进度，但不改变归属字段
      merged[key] = cur.copyWith(
        minutes: e.minutes > cur.minutes ? e.minutes : cur.minutes,
        progress: e.progress > cur.progress ? e.progress : cur.progress,
      );
    }
  }
  final counts = <String, int>{...localPlayCount};
  backup.playCount.forEach((k, v) {
    counts[k] = v > (counts[k] ?? 0) ? v : counts[k]!;
  });
  final settings = <String, dynamic>{...localSettings};
  if (applySettings) settings.addAll(backup.settings);

  final localScope = localWatchScopeView ??
      (localSettings['watch_scope_view'] is String
          ? localSettings['watch_scope_view'] as String
          : null);

  return MergeResult(
    watchEvents: merged.values.toList(growable: false),
    playCount: counts,
    settings: settings,
    addedCount: added,
    // 回填标记 / 统计范围：备份有值则用备份，否则保留本机。
    watchBackfillDone: (localBackfillDone ?? false) || backup.watchBackfillDone,
    watchScopeView: backup.watchScopeView ?? localScope,
  );
}
