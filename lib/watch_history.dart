import 'dart:math' as math;

/// v2.0.86：观影日历的数据层。
///
/// 以前统计页只有「按日聚合的分钟数」，能画柱状图，但回答不了
/// 「10 月我看了什么」—— 因为一次观看从来没有被存成一条带日期的事件。
/// 这里把观看记录统一成 [WatchEvent]，并用 [WatchCalendar] 做月历聚合。
///
/// 刻意不 import models.dart：models.dart 里的 ActivitySummary 要引用
/// WatchEvent，避免循环依赖，本文件只依赖 dart:math。

/// 事件来源。UI 上必须标出来，因为「估算」和「精确」不能混为一谈。
enum WatchSource { local, activity, imported }

String watchSourceLabel(WatchSource s) => switch (s) {
  WatchSource.local => '本机记录',
  WatchSource.activity => '活动日志',
  WatchSource.imported => '历史估算',
};

/// 海报墙角标用的紧凑时长文案（v2.0.101）。
///
/// 0 / 负数 / 非有限值都表示「有记录但推算不出时长」，返回空串让角标不出现，
/// 不写「0 分钟」这种假信息。历史回填是按片长估的，加 `~` 前缀和日历脚注
/// 「时长仅供参考」的口径保持一致。
String formatWatchMinutes(double minutes, {bool estimated = false}) {
  if (minutes <= 0 || !minutes.isFinite) return '';
  final m = minutes.round();
  final h = m ~/ 60;
  final mm = m % 60;
  final label = m < 60 ? '$m 分钟' : (mm == 0 ? '$h 小时' : '$h 小时 $mm 分');
  return estimated ? '~$label' : label;
}

/// v2.0.141：判断一条观看事件是否「预告片」。
///
/// 预告片是点正片详情页里的「预告」卡片播放的，每看一次也会落一条
/// WatchEvent；但它是宣传片，不该算进「偏好影片 / 年度 / 月度」的次数榜。
/// WatchEvent 本身没有 isTrailer 字段（历史数据也没有），所以按可拿到的
/// 线索判定：条目名 / 反查名 / 海报占位名里出现「预告片」「trailer」即可。
/// 传入 [name]、[itemName]、[activityName] 三路名字，任一命中即视为预告片。
/// 大小写不敏感，兼容英文 trailer 与中文「预告片」。
bool isTrailerEvent(
  WatchEvent e, {
  String? itemName,
  String? activityName,
}) {
  bool looks(String? s) {
    if (s == null || s.isEmpty) return false;
    final l = s.toLowerCase();
    return l.contains('预告片') || l.contains('trailer');
  }

  return looks(e.name) || looks(itemName) || looks(activityName);
}

/// 按月按片聚合观看时长（v2.0.101，海报墙角标用）。
///
/// 必须在**完整月事件**上算：海报墙只取前 6 张，但同一部片这个月可能看了
/// 好几次，只取海报对应的那一条会把后面的都漏掉。只要有一次是历史估算，
/// 整部片的时长就标成估算，不把「精确」和「按片长估的」混成一个数。
({Map<String, double> minutes, Map<String, bool> estimated})
aggregateMonthWatchMinutes(List<WatchEvent> events, String monthPrefix) {
  final minutes = <String, double>{};
  final estimated = <String, bool>{};
  for (final e in events) {
    if (!e.date.startsWith(monthPrefix)) continue;
    minutes[e.itemId] = (minutes[e.itemId] ?? 0) + e.minutes;
    estimated[e.itemId] = (estimated[e.itemId] ?? false) || e.isEstimated;
  }
  return (minutes: minutes, estimated: estimated);
}

/// v2.0.143：按 itemId 聚合观看次数与累计时长（偏好/月报/年报三处共用）。
///
/// [prefix] 为日期前缀：偏好传 ''（全时段）、月报传 'YYYY-MM-'、年报传 'YYYY-'。
/// 次数 = Start/Stop 会话数（每条 WatchEvent 一次）；时长 = 各条 minutes 累加。
/// 时长为 0（只有起播、时长未知）的条目仍计入次数，角标据此只显示次数。
({Map<String, int> counts, Map<String, double> minutes})
aggregateWatchStats(List<WatchEvent> events, String prefix) {
  final counts = <String, int>{};
  final minutes = <String, double>{};
  for (final e in events) {
    if (!e.date.startsWith(prefix)) continue;
    counts[e.itemId] = (counts[e.itemId] ?? 0) + 1;
    minutes[e.itemId] = (minutes[e.itemId] ?? 0) + e.minutes;
  }
  return (counts: counts, minutes: minutes);
}

/// v2.0.143：海报墙角标文案 —— 「X次·N分」，时长未知时退化为「X次」。
///
/// 紧凑格式适配 9px 单行角标：分钟取整，>0 才拼；不足 1 分钟记作 1 分
/// （避免「0分」误导成没看过）。抽成纯函数供三处与测试复用，口径一致。
String watchBadge(int count, double minutes) {
  if (minutes <= 0) return '$count次';
  final m = minutes < 1 ? 1 : minutes.round();
  return '$count次·${m}分';
}

/// v2.0.144：片名归一化 —— 去首尾空白、转小写、合并空白与常见全角空格。
/// 用于观看事件片名与库条目的兜底匹配（活动日志 itemId 有时对不上库条目 id，
/// 但片名一致）。抽成纯函数便于单测。
String normalizeWatchName(String name) => name
    .trim()
    .toLowerCase()
    .replaceAll('\u3000', ' ')
    .replaceAll(RegExp(r'\s+'), ' ');

/// v2.0.144：按归一化片名建立「片名 → 海报地址」索引，供观看事件补封面兜底。
/// 只收录有海报的条目；同名多条时保留先出现的一条（库内通常唯一）。
Map<String, String> buildPosterByNameIndex(Iterable<({String name, String? posterUrl})> items) {
  final out = <String, String>{};
  for (final it in items) {
    if (it.posterUrl == null || it.posterUrl!.isEmpty) continue;
    final key = normalizeWatchName(it.name);
    if (key.isEmpty) continue;
    out.putIfAbsent(key, () => it.posterUrl!);
  }
  return out;
}

/// v2.0.146：提取番号（2–5 个字母 + 可选连字符 + 2–5 位数字 → `ABCD-123`）。
/// 与在线字幕模块 `OnlineSubtitle.extractCode` 同语义，但大小写不敏感且统一
/// 输出大写 —— 跨端匹配时两边标题的大小写可能不一致。刻意自包含在此文件
/// （本文件不 import 其它模块，避免循环依赖）。番号在「活动日志条目」与
/// 「媒体库条目」两边都稳定，是标题后缀不同时唯一可靠的匹配键。
String extractWatchCode(String name) {
  final m = RegExp(r'\b([A-Z]{2,5})-?([0-9]{2,5})\b', caseSensitive: false)
      .firstMatch(name);
  if (m == null) return '';
  return '${m.group(1)!.toUpperCase()}-${m.group(2)}';
}

/// v2.0.146：按番号建立「番号 → 海报地址」索引，片名兜底失败后的最后一层。
/// 只收录能提取到番号且有海报的条目；同番号多条保留先出现的一条。
Map<String, String> buildPosterByCodeIndex(Iterable<({String name, String? posterUrl})> items) {
  final out = <String, String>{};
  for (final it in items) {
    if (it.posterUrl == null || it.posterUrl!.isEmpty) continue;
    final code = extractWatchCode(it.name);
    if (code.isEmpty) continue;
    out.putIfAbsent(code, () => it.posterUrl!);
  }
  return out;
}

/// 单日明细里「同一部片合并后」的一条展示项（v2.0.121）。
///
/// [event] 是合并后的代表事件（时长已累加、进度取最大）；
/// [times] 是当天这部片被合并了多少条原始事件，用于显示「看了 N 次」。
typedef DayEventGroup = ({WatchEvent event, int times});

/// 把同一天的观看事件按影片 itemId 合并，供「单日明细」展示。
///
/// 活动日志对同一部片的每次播放都留一条，一天看多次就刷出多行。这里只在
/// 展示层聚合，产出 [DayEventGroup]：
///  - minutes：当天所有同片事件的时长累加；
///  - progress：取当天最大进度（最贴近「现在看到哪」）；
///  - startAt：取最近一次起播时刻，用于列表倒序；
///  - 其余字段（片名 / 海报 / 来源 / 服务器 / 库）取最近一条的值。
///  - times：合并了多少条。
///
/// 刻意不改动底层事件，也不参与持久化；月历、海报墙、月度统计仍用逐条事件，
/// 口径不变。同名不同 id（如不同版本的同一片名）不合并，避免误吞。
List<DayEventGroup> mergeDayEventsByItem(Iterable<WatchEvent> events) {
  final groups = <String, DayEventGroup>{};
  for (final e in events) {
    final prev = groups[e.itemId];
    if (prev == null) {
      groups[e.itemId] = (event: e, times: 1);
      continue;
    }
    final cur = prev.event;
    final curTs = cur.startAt?.millisecondsSinceEpoch ?? 0;
    final newTs = e.startAt?.millisecondsSinceEpoch ?? 0;
    final newer = newTs >= curTs;
    groups[e.itemId] = (
      event: WatchEvent(
        itemId: cur.itemId,
        name: newer && e.name.isNotEmpty ? e.name : cur.name,
        date: cur.date,
        minutes: cur.minutes + e.minutes,
        startAt: newer ? e.startAt : cur.startAt,
        progress: e.progress > cur.progress ? e.progress : cur.progress,
        source: newer ? e.source : cur.source,
        isEpisode: cur.isEpisode || e.isEpisode,
        posterUrl: (newer ? e.posterUrl : cur.posterUrl) ?? cur.posterUrl ?? e.posterUrl,
        serverId: (newer ? e.serverId : cur.serverId) ?? cur.serverId ?? e.serverId,
        libraryId: (newer ? e.libraryId : cur.libraryId) ?? cur.libraryId ?? e.libraryId,
      ),
      times: prev.times + 1,
    );
  }
  final out = groups.values.toList()
    ..sort(
      (a, b) => (b.event.startAt?.millisecondsSinceEpoch ?? 0).compareTo(
        a.event.startAt?.millisecondsSinceEpoch ?? 0,
      ),
    );
  return out;
}

/// 一次观看 = 一条事件。
class WatchEvent {
  const WatchEvent({
    required this.itemId,
    required this.name,
    required this.date,
    this.minutes = 0,
    this.startAt,
    this.progress = 0,
    this.source = WatchSource.local,
    this.isEpisode = false,
    this.posterUrl,
    this.serverId,
    this.libraryId,
  });

  final String itemId;
  final String name;

  /// yyyy-MM-dd（本地日期，跨时区不做换算）
  final String date;

  /// 本次观看分钟数；0 表示「有记录但无法推算时长」
  final double minutes;

  /// 起播时刻（用于深夜徽章与单日排序）
  final DateTime? startAt;

  /// 本次结束时的观看进度 0..1
  final double progress;
  final WatchSource source;
  final bool isEpisode;
  final String? posterUrl;

  /// v2.0.99：归属的服务器 profile id（null = 演示模式 / 升级前的老记录）。
  ///
  /// 以前没有这个字段，A 服务器的本机记录在切到 B 之后仍会出现在日历里 ——
  /// 因为所有服务器的事件共用一份 watch_events_json，取数时又不过滤。
  final String? serverId;

  /// v2.0.102：归属的媒体库（Emby UserView / LibraryView.id）。
  ///
  /// 只有 serverId 不够：一台 Emby 服务器下挂多个媒体库时，活动日志与
  /// 「已看历史」都是**服务器级**接口，会把所有库的播放记录一起返回。
  /// 于是切到某个库之后，日历里仍然混着另一个库的片子。null 表示
  /// 无法归类（库外影片 / 升级前的老记录），仅在「全部影片」范围显示。
  final String? libraryId;

  DateTime get day {
    final p = date.split('-');
    if (p.length != 3) return DateTime(1970);
    return DateTime(
      int.tryParse(p[0]) ?? 1970,
      int.tryParse(p[1]) ?? 1,
      int.tryParse(p[2]) ?? 1,
    );
  }

  bool get isEstimated => source == WatchSource.imported;

  String get progressLabel {
    if (minutes <= 0 && progress <= 0) return '看过';
    if (progress >= 0.97) return '已看完';
    final pct = (progress * 100).round();
    return pct > 0 ? '看到 $pct%' : '看了 ${minutes.round()} 分钟';
  }

  WatchEvent copyWith({
    String? name,
    String? posterUrl,
    double? minutes,
    double? progress,
    WatchSource? source,
    bool? isEpisode,
    String? serverId,
    String? libraryId,
  }) => WatchEvent(
    itemId: itemId,
    name: name ?? this.name,
    date: date,
    minutes: minutes ?? this.minutes,
    startAt: startAt,
    progress: progress ?? this.progress,
    source: source ?? this.source,
    isEpisode: isEpisode ?? this.isEpisode,
    posterUrl: posterUrl ?? this.posterUrl,
    serverId: serverId ?? this.serverId,
    libraryId: libraryId ?? this.libraryId,
  );

  Map<String, dynamic> toJson() => {
    'id': itemId,
    'n': name,
    'd': date,
    'm': minutes,
    't': startAt?.millisecondsSinceEpoch,
    'p': progress,
    's': source.index,
    'e': isEpisode,
    'u': posterUrl,
    if (serverId != null) 'sid': serverId,
    if (libraryId != null) 'lid': libraryId,
  };

  factory WatchEvent.fromJson(Map<String, dynamic> j) => WatchEvent(
    itemId: (j['id'] ?? '').toString(),
    name: (j['n'] ?? '').toString(),
    date: (j['d'] ?? '').toString(),
    minutes: (j['m'] as num?)?.toDouble() ?? 0,
    startAt: j['t'] is int
        ? DateTime.fromMillisecondsSinceEpoch(j['t'] as int)
        : null,
    progress: ((j['p'] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0).toDouble(),
    source: _safeSource(j['s']),
    isEpisode: j['e'] == true,
    posterUrl: j['u'] as String?,
    serverId: j['sid'] as String?,
    libraryId: j['lid'] as String?,
  );
}

/// 老缓存 / 手工数据里的下标可能越界，绝不让一条脏数据把整页日历打崩。
WatchSource _safeSource(dynamic v) {
  final i = (v as num?)?.toInt() ?? 0;
  return (i >= 0 && i < WatchSource.values.length)
      ? WatchSource.values[i]
      : WatchSource.local;
}

/// yyyy-MM-dd
String watchDayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

bool isWatchDayKey(String s) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s);

/// 播放器进度 tick（100ns）与本地会话推算观看分钟数。
///
/// 优先级：
///  1. [watchedSeconds]：播放器侧实测的「本次播放中位置向前推进的秒数」，
///     天然扣掉暂停、缓冲、拖动与续播定位 —— 最准（v2.0.96 起由播放页累加）；
///  2. 「结束位置 − 起播位置」的 tick 差：扣掉了暂停，但**续播/拖动会虚高**
///     （从 12:00 续播只看 1 分钟，旧算法会记成 12 分钟）；
///  3. 墙钟时长兜底。
///
/// 第 2 条另有**墙钟封顶**（+1 分钟抖动）：真实观看不可能超过「进了播放页
/// 到退出」的时长很多，超过就说明中间有大跳变，按墙钟计。
double resolveWatchMinutes({
  required int positionTicks,
  required int startTicks,
  required int elapsedMinutes,
  required int runtimeMinutes,
  double? watchedSeconds,
}) {
  if (watchedSeconds != null && watchedSeconds > 0.5) {
    var m = watchedSeconds / 60.0;
    if (runtimeMinutes > 0 && m > runtimeMinutes)
      return runtimeMinutes.toDouble();
    return m;
  }
  final advanced = (positionTicks - startTicks) / 10000000.0 / 60.0;
  var m = advanced > 0.5 ? advanced : elapsedMinutes.toDouble();
  if (elapsedMinutes > 0) {
    final cap = elapsedMinutes + 1.0;
    if (m > cap) m = cap;
  }
  if (m < 0) m = 0;
  if (runtimeMinutes > 0 && m > runtimeMinutes) m = runtimeMinutes.toDouble();
  return m;
}

/// 一次「播放会话」的配对结果：[start] 起播时刻，[minutes] 本次观看分钟数
/// （秒级精度，可能是零点几分钟）。
typedef PlaybackSession = ({DateTime start, double minutes});

class _PlaybackTick {
  const _PlaybackTick(this.at, this.isStart);
  final DateTime at;
  final bool isStart;
}

/// 把同一部片的 PlaybackStart / PlaybackStop 时刻配成一次次观看。
///
/// v2.0.121 修复「每次只看几十秒，日历却显示 263 分钟」：
/// 旧实现把 starts、stops 各自排序后**按索引**配（start[i]↔stop[i]），
/// 一旦某次 Stop 丢失、上报乱序或 Start/Stop 数量不等，就会把很早的 Start
/// 配给很晚的 Stop，算出几百分钟的假时长。
///
/// 新算法按**时间线**顺序扫描：
///  - Start 开一个会话；若已有未闭合会话（上次 Stop 丢了 / 重复 Start），
///    先把旧会话按「无 Stop」记 0 分钟，再用新 Start 重开——绝不会把旧
///    Start 和后来的 Stop 错配到一起；
///  - Stop 闭合当前会话，时长 = (stop − start) 的**秒数** / 60。秒级精度
///    让「几十秒」累计成零点几分钟，不再被 `inMinutes` 截成 0 而显示
///    「时长未知」；
///  - 落单的 Stop（前面没有 Start）忽略；
///  - 单次会话超过 [maxMinutes]（默认 6 小时）视为异常脏数据，记 0 分钟，
///    杜绝再出现「263 分钟」这种离谱值。
List<PlaybackSession> pairPlaybackSessions(
  Iterable<DateTime> starts,
  Iterable<DateTime> stops, {
  double maxMinutes = 6 * 60,
}) {
  final timeline = <_PlaybackTick>[
    for (final t in starts) _PlaybackTick(t, true),
    for (final t in stops) _PlaybackTick(t, false),
  ]..sort((a, b) {
      final c = a.at.compareTo(b.at);
      if (c != 0) return c;
      // 同一时刻先处理 Start 再处理 Stop，让零时长会话也能被正确闭合。
      return a.isStart == b.isStart ? 0 : (a.isStart ? -1 : 1);
    });

  final out = <PlaybackSession>[];
  DateTime? open;
  for (final tick in timeline) {
    if (tick.isStart) {
      if (open != null) {
        // 上一个 Start 没等到 Stop：记 0 分钟，避免错配给后面的 Stop。
        out.add((start: open, minutes: 0));
      }
      open = tick.at;
    } else {
      if (open == null) continue; // 落单 Stop
      final secs = tick.at.difference(open).inSeconds;
      final mins = secs > 0 ? secs / 60.0 : 0.0;
      out.add((
        start: open,
        minutes: (mins > 0 && mins <= maxMinutes) ? mins : 0,
      ));
      open = null;
    }
  }
  // 只有 Start 没有 Stop：仍留一条 0 分钟事件，日历上「那天看了什么」不空白。
  if (open != null) out.add((start: open, minutes: 0));
  return out;
}

/// 由结束位置与片长推算观看进度（0..1）。
double resolveWatchProgress(int positionTicks, int runtimeMinutes) {
  if (runtimeMinutes <= 0 || positionTicks <= 0) return 0;
  final total = runtimeMinutes * 60 * 10000000.0;
  return (positionTicks / total).clamp(0.0, 1.0).toDouble();
}

/// 升级迁移：把没有服务器归属的老事件归给 [serverId]。
///
/// v2.0.98 及以前没有 serverId 字段，老事件无法追溯原始归属；
/// 归给当前服务器虽然不完美，但好过继续让 A 的记录出现在 B 的日历里。
List<WatchEvent> assignServerToOrphans(
  Iterable<WatchEvent> events,
  String? serverId,
) {
  if (serverId == null || serverId.isEmpty) return events.toList();
  return events
      .map((e) => e.serverId == null ? e.copyWith(serverId: serverId) : e)
      .toList();
}

/// 「观影数据范围」的取值约定（v2.0.102）。
///
/// 存进 SharedPreferences 的 `watch_scope_view`：
///  · null              → 跟随媒体库页当前选中的库（没选具体库时等于全部）
///  · [kWatchScopeAll]  → 强制「全部影片」，不做库过滤
///  · 其它字符串         → 指定的 LibraryView.id
const String kWatchScopeAll = '__camby_scope_all__';

/// 按媒体库范围过滤观看事件。[scopeId] 为 null 表示「全部影片」。
///
/// [resolve] 用于给**老事件**现场反查归属：v2.0.101 及以前落库的事件没有
/// libraryId，不能因为升级就让它们凭空消失。反查不出来（库外影片）才在
/// 指定库的范围里隐藏，切回「全部影片」仍能看到。
List<WatchEvent> filterWatchEventsForScope(
  Iterable<WatchEvent> events,
  String? scopeId, {
  String? Function(String itemId)? resolve,
}) {
  if (scopeId == null || scopeId.isEmpty) return events.toList();
  return [
    for (final e in events)
      if ((e.libraryId ?? resolve?.call(e.itemId)) == scopeId) e,
  ];
}

/// 去重口径：同一台服务器、同一天、同一部片只算一次。
/// v2.0.99 加上服务器前缀 —— 以前 A/B 两台服务器的同片同日记录会互相吞掉。
/// 刻意**不加** libraryId：Emby 的 itemId 全局唯一，加了反而会让升级前后
/// 的同一条记录（老的无 libraryId）去不掉重。
String watchEventKey(WatchEvent e) =>
    '${e.serverId ?? ''}|${e.date}|${e.itemId}';

/// 本地精确事件 + 活动日志明细合并去重。
///
/// 同一天同一部片看多次是合法的（会留下多条），这里只去掉「本机已记过、
/// 活动日志又记了一遍」的重复；本地数据优先，因为它的进度最准。
List<WatchEvent> mergeWatchEvents({
  required List<WatchEvent> local,
  required List<WatchEvent> activity,
  Map<String, String> names = const {},
}) {
  final out = <WatchEvent>[...local];
  final seen = <String>{for (final e in local) watchEventKey(e)};
  for (final e in activity) {
    final k = watchEventKey(e);
    if (seen.contains(k)) continue;
    seen.add(k);
    final nm = e.name.isNotEmpty ? e.name : (names[e.itemId] ?? '库外影片');
    out.add(e.name == nm ? e : e.copyWith(name: nm));
  }
  out.sort((a, b) {
    final c = b.date.compareTo(a.date);
    if (c != 0) return c;
    return (b.startAt?.millisecondsSinceEpoch ?? 0).compareTo(
      a.startAt?.millisecondsSinceEpoch ?? 0,
    );
  });
  return out;
}

/// 历史回填的输入种子：只带最少字段，避免把 MediaItem 拖进纯数据层。
class HistorySeed {
  const HistorySeed({
    required this.id,
    required this.name,
    required this.when,
    required this.minutes,
    this.isEpisode = false,
    this.posterUrl,
    this.serverId,
    this.libraryId,
  });

  final String id;
  final String name;
  final DateTime when;
  final double minutes;
  final bool isEpisode;
  final String? posterUrl;
  final String? serverId;
  final String? libraryId;
}

/// 最近 [days] 天的已看历史 → 估算事件。
///
/// 服务器只给「最后一次播放时间」和「是否已看」，没有逐次记录，所以
/// 一条历史只能生成一条事件，时长按片长估算，并统一标成 imported。
const int kWatchBackfillDays = 365;

List<WatchEvent> eventsFromHistory(
  Iterable<HistorySeed> seeds, {
  DateTime? now,
  int days = kWatchBackfillDays,
}) {
  final anchor = now ?? DateTime.now();
  final cutoff = anchor.subtract(Duration(days: days));
  final out = <WatchEvent>[];
  for (final s in seeds) {
    if (s.when.isAfter(anchor) || s.when.isBefore(cutoff)) continue;
    if (s.id.isEmpty) continue;
    out.add(
      WatchEvent(
        itemId: s.id,
        name: s.name,
        date: watchDayKey(s.when),
        minutes: s.minutes,
        startAt: s.when,
        progress: 1,
        source: WatchSource.imported,
        isEpisode: s.isEpisode,
        posterUrl: s.posterUrl,
        serverId: s.serverId,
        libraryId: s.libraryId,
      ),
    );
  }
  return out;
}

/// 月度徽章。只做「能从现有数据算出来」的，不引入服务器排播信息。
enum MonthBadge { none, kickoff, streak, marathon, explorer, nightOwl }

String monthBadgeLabel(MonthBadge b, {int streak = 0}) => switch (b) {
  MonthBadge.none => '本月还没开张',
  MonthBadge.kickoff => '本月开张',
  MonthBadge.streak => '连续 $streak 天',
  MonthBadge.marathon => '单日马拉松',
  MonthBadge.explorer => '阅片达人',
  MonthBadge.nightOwl => '深夜场常客',
};

String monthBadgeIcon(MonthBadge b) => switch (b) {
  MonthBadge.none => '○',
  MonthBadge.kickoff => '◈',
  MonthBadge.streak => '✦',
  MonthBadge.marathon => '◆',
  MonthBadge.explorer => '★',
  MonthBadge.nightOwl => '☾',
};

class MonthSummary {
  const MonthSummary({
    required this.year,
    required this.month,
    required this.minutes,
    required this.activeDays,
    required this.movies,
    required this.episodes,
    required this.titles,
    required this.bestStreak,
    required this.badge,
    required this.topDayMinutes,
    this.topDay,
  });

  final int year;
  final int month;
  final double minutes;
  final int activeDays;
  final int movies;
  final int episodes;

  /// 去重后的作品数
  final int titles;
  final int bestStreak;
  final MonthBadge badge;
  final double topDayMinutes;
  final DateTime? topDay;

  double get hours => minutes / 60;
  bool get isEmpty => activeDays == 0;
}

/// 年度观影汇总（v2.0.130）。口径与 [MonthSummary] 一致，只是聚合窗口
/// 从单月扩到整年：取数/去重规则不变，作品数按全年 itemId 去重。
class YearSummary {
  const YearSummary({
    required this.year,
    required this.minutes,
    required this.activeDays,
    required this.movies,
    required this.episodes,
    required this.titles,
    required this.bestStreak,
    required this.monthlyMinutes,
    required this.monthlyTitles,
    required this.topMonth,
  });

  final int year;
  final double minutes;
  final int activeDays;
  final int movies;
  final int episodes;

  /// 全年去重后的作品数。
  final int titles;
  final int bestStreak;

  /// 12 个月各自的观看分钟数（下标 0=1 月）。
  final List<double> monthlyMinutes;

  /// 12 个月各自的去重作品数（下标 0=1 月）。
  final List<int> monthlyTitles;

  /// 观看时长最多的月份（1..12），无数据时为 null。
  final int? topMonth;

  double get hours => minutes / 60;
  bool get isEmpty => activeDays == 0;
}

/// 月历索引：按日分组，供日历格子、单日明细、月度概览共用一份计算结果。
class WatchCalendar {
  WatchCalendar(Iterable<WatchEvent> events) {
    for (final e in events) {
      if (!isWatchDayKey(e.date)) continue;
      _byDay.putIfAbsent(e.date, () => <WatchEvent>[]).add(e);
    }
    for (final list in _byDay.values) {
      list.sort(
        (a, b) => (b.startAt?.millisecondsSinceEpoch ?? 0).compareTo(
          a.startAt?.millisecondsSinceEpoch ?? 0,
        ),
      );
    }
  }

  final Map<String, List<WatchEvent>> _byDay = <String, List<WatchEvent>>{};

  List<WatchEvent> eventsOn(DateTime day) =>
      List<WatchEvent>.unmodifiable(_byDay[watchDayKey(day)] ?? const []);

  double minutesOn(DateTime day) => (_byDay[watchDayKey(day)] ?? const [])
      .fold<double>(0, (a, e) => a + e.minutes);

  int countOn(DateTime day) => (_byDay[watchDayKey(day)] ?? const []).length;

  /// v2.0.121：把某一天的事件按影片（itemId）合并成一条，供「单日明细」展示。
  ///
  /// 活动日志里同一部片每次播放都留一条事件，一天看 8 次就刷出 8 行，
  /// 用户截图里 IPZZ-037 重复十几次。这里只在**展示层**合并：时长累加、
  /// 进度取当天最大、起播取最近一次用于排序、次数写进 [DayEventGroup.times]。
  /// 底层逐条事件不动，月历/海报墙/统计口径全部保持原样。
  List<DayEventGroup> mergedEventsOn(DateTime day) =>
      mergeDayEventsByItem(eventsOn(day));

  bool get isEmpty => _byDay.isEmpty;

  /// 有记录的最早 / 最晚日期，用于「翻月」按钮的可用范围提示。
  DateTime? get firstDay =>
      _byDay.keys.isEmpty ? null : (_byDay.keys.toList()..sort()).first.dayOf();
  DateTime? get lastDay =>
      _byDay.keys.isEmpty ? null : (_byDay.keys.toList()..sort()).last.dayOf();

  MonthSummary month(int year, int month) {
    final prefix =
        '${year.toString().padLeft(4, '0')}-'
        '${month.toString().padLeft(2, '0')}-';
    final evs = <WatchEvent>[];
    _byDay.forEach((k, v) {
      if (k.startsWith(prefix)) evs.addAll(v);
    });

    double mins = 0;
    var movies = 0;
    var episodes = 0;
    var nights = 0;
    final titles = <String>{};
    final active = <int>{};
    final perDay = <int, double>{};
    for (final e in evs) {
      mins += e.minutes;
      titles.add(e.itemId);
      if (e.isEpisode) {
        episodes++;
      } else {
        movies++;
      }
      final d = int.tryParse(e.date.substring(8)) ?? 0;
      active.add(d);
      perDay[d] = (perDay[d] ?? 0) + e.minutes;
      if (e.startAt != null && e.startAt!.hour >= 22) nights++;
    }

    var streak = 0;
    var best = 0;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    for (var d = 1; d <= daysInMonth; d++) {
      if (active.contains(d)) {
        streak++;
        best = math.max(best, streak);
      } else {
        streak = 0;
      }
    }

    var topMinutes = 0.0;
    DateTime? topDay;
    perDay.forEach((d, m) {
      if (m > topMinutes) {
        topMinutes = m;
        topDay = DateTime(year, month, d);
      }
    });

    final badge = evs.isEmpty
        ? MonthBadge.none
        : best >= 7
        ? MonthBadge.streak
        : topMinutes >= 180
        ? MonthBadge.marathon
        : titles.length >= 10
        ? MonthBadge.explorer
        : nights >= 3
        ? MonthBadge.nightOwl
        : MonthBadge.kickoff;

    return MonthSummary(
      year: year,
      month: month,
      minutes: mins,
      activeDays: active.length,
      movies: movies,
      episodes: episodes,
      titles: titles.length,
      bestStreak: best,
      badge: badge,
      topDayMinutes: topMinutes,
      topDay: topDay,
    );
  }

  /// v2.0.130：年度汇总，口径与 [month] 完全一致，窗口扩到整年。
  ///
  /// 复用逐月 [month] 结果再合并，保证「同一部片不同月重复观看」在全年
  /// [titles] 里按 itemId 去重一次，而时长/次数按月累加——与月报口径同源。
  YearSummary year(int year) {
    final prefix = year.toString().padLeft(4, '0');
    var minutes = 0.0;
    var movies = 0;
    var episodes = 0;
    final allTitles = <String>{};
    final activeDays = <int>{};
    final monthlyMinutes = List<double>.filled(12, 0);
    final monthlyTitles = List<int>.filled(12, 0);

    // 全年逐条事件：按 itemId 全局去重算 titles，按 (月-日) 算活跃天与连续。
    final evs = <WatchEvent>[];
    _byDay.forEach((k, v) {
      if (k.startsWith('$prefix-')) evs.addAll(v);
    });
    for (final e in evs) {
      minutes += e.minutes;
      allTitles.add(e.itemId);
      if (e.isEpisode) {
        episodes++;
      } else {
        movies++;
      }
      final mm = int.tryParse(e.date.substring(5, 7)) ?? 0;
      final dd = int.tryParse(e.date.substring(8)) ?? 0;
      if (mm >= 1 && mm <= 12) {
        monthlyMinutes[mm - 1] += e.minutes;
      }
      // 活跃天用「月*100+日」做 key，跨月不互相吞掉。
      activeDays.add(mm * 100 + dd);
    }
    // 每月去重作品数：复用 month()。
    for (var m = 1; m <= 12; m++) {
      monthlyTitles[m - 1] = month(year, m).titles;
    }

    // 全年最长连续：按真实日期推进，跨月也连续。
    final activeDateKeys = <String>{
      for (final e in evs) e.date,
    };
    var best = 0;
    var streak = 0;
    final cursor = DateTime(year, 1, 1);
    final end = DateTime(year + 1, 1, 1);
    for (var d = cursor; d.isBefore(end); d = d.add(const Duration(days: 1))) {
      if (activeDateKeys.contains(watchDayKey(d))) {
        streak++;
        if (streak > best) best = streak;
      } else {
        streak = 0;
      }
    }

    int? topMonth;
    var topMin = 0.0;
    for (var m = 0; m < 12; m++) {
      if (monthlyMinutes[m] > topMin) {
        topMin = monthlyMinutes[m];
        topMonth = m + 1;
      }
    }

    return YearSummary(
      year: year,
      minutes: minutes,
      activeDays: activeDays.length,
      movies: movies,
      episodes: episodes,
      titles: allTitles.length,
      bestStreak: best,
      monthlyMinutes: monthlyMinutes,
      monthlyTitles: monthlyTitles,
      topMonth: topMonth,
    );
  }
}

extension _DayKeyX on String {
  DateTime dayOf() {
    final p = split('-');
    return DateTime(
      int.tryParse(p[0]) ?? 1970,
      p.length > 1 ? int.tryParse(p[1]) ?? 1 : 1,
      p.length > 2 ? int.tryParse(p[2]) ?? 1 : 1,
    );
  }
}
