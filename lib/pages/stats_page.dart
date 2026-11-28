import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../watch_history.dart';
import '../layout.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass_sheet.dart';
import '../widgets/glass_toast.dart';
import '../widgets/liquid_press.dart';
import '../widgets/poster_wall_card.dart';
import '../widgets/tablet_row.dart';
import 'watch_calendar_page.dart';
import 'year_report_page.dart';

/// 数据总结：液态玻璃风格
/// A 本地库聚合（精确） + B Playback Reporting / 活动日志（真实行为）
class StatsPage extends StatefulWidget {
  const StatsPage({super.key, required this.state});
  final AppState state;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  /// v2.0.86：总结页内部默认落「观影日历」，14 张原统计卡片整体收进「数据洞察」。
  /// 底部一级 Tab 数量与顺序完全不动。
  StatsMode _mode = StatsMode.calendar;

  /// v2.0.127：同步记录按钮的转圈状态。
  bool _syncing = false;

  /// 手动重拉服务器观看记录；_loadPlayback 结束会 notifyListeners 触发本页 rebuild。
  Future<void> _syncRecords() async {
    if (_syncing) return;
    if (widget.state.demoMode || widget.state.server == null) {
      showToast(context, '未连接服务器，当前为演示数据', icon: Icons.info_outline_rounded);
      return;
    }
    setState(() => _syncing = true);
    final ok = await widget.state.syncWatchData();
    if (!mounted) return;
    setState(() => _syncing = false);
    showToast(
      context,
      ok ? '观看记录已同步' : '同步失败，请检查服务器连接',
      icon: ok ? Icons.cloud_done_rounded : Icons.info_outline_rounded,
    );
  }

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  /// v2.0.126：header（标题 + 副标题 + tab）到滚动内容的间距。
  /// header 现在是滚动流第一个 item，此间距随页一起滚，两个 tab 留白一致。
  static const double _kHeaderBodyGap = 14.0;

  /// v2.0.124：观影日历 / 数据洞察共用的顶部 header——统一标题「数据统计」、
  /// 同一图标与副标题、同一满宽 tab。钉在滚动区之外，切 tab 只换下方内容，
  /// 标题与 tab 不再随页面滚动或切换而跳动。
  Widget _statsHeader() {
    final label = widget.state.demoMode
        ? '演示数据 · 连接 Emby 后显示真实数据'
        : widget.state.sourceLabel;
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.query_stats_outlined, size: 20, color: AppColors.ink),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '数据统计',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              LiquidPress(
                onTap: _syncing ? null : _syncRecords,
                radius: 999,
                scale: 0.92,
                glow: 0.14,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.w.withValues(alpha: 0.06),
                    border: Border.all(color: AppColors.w.withValues(alpha: 0.12)),
                  ),
                  child: _syncing
                      ? Padding(
                          padding: const EdgeInsets.all(8),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.muted,
                          ),
                        )
                      : Tooltip(
                          message: '同步观看记录',
                          child: Icon(
                            Icons.sync_rounded,
                            size: 18,
                            color: AppColors.muted,
                          ),
                        ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          StatsModeSegment(
            mode: _mode,
            onChanged: (m) => setState(() => _mode = m),
          ),
        ],
      ),
    );
  }

  /// 每日观看时长：插件逐日数据优先 → 活动日志配对时长 →
  /// v2.0.11 已看历史近似（DatePlayed 当天按片长计 1 次，日志/插件都不可用时兜底）
  static List<DailyPlayback> _buildDaily(
    PlaybackReport? playback,
    ActivitySummary? activity,
    List<MediaItem> history,
  ) {
    if (playback != null && playback.daily.isNotEmpty) return playback.daily;
    final dm = activity?.dailyMinutes;
    if (dm == null || dm.isEmpty) {
      if (history.isEmpty) return const [];
      final now = DateTime.now();
      final daily = <String, DailyPlayback>{};
      for (final e in history) {
        final t = e.lastPlayedAt;
        if (t == null || t <= 0) continue;
        final d = DateTime.fromMillisecondsSinceEpoch(t);
        if (now.difference(d).inDays > 30) continue;
        final k =
            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        final cur = daily[k];
        daily[k] = DailyPlayback(
          date: DateTime(d.year, d.month, d.day),
          minutes: (cur?.minutes ?? 0) + e.runtimeMin,
          plays: (cur?.plays ?? 0) + 1,
        );
      }
      if (daily.isEmpty) return const [];
      // 补齐 30 天序列（空天为 0）
      final out = <DailyPlayback>[];
      for (var i = 29; i >= 0; i--) {
        final d = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(Duration(days: i));
        final k =
            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        out.add(daily[k] ?? DailyPlayback(date: d, minutes: 0, plays: 0));
      }
      return out;
    }
    final now = DateTime.now();
    return List.generate(30, (i) {
      final d = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: 29 - i));
      final k =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      return DailyPlayback(date: d, minutes: dm[k] ?? 0, plays: 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = context.isTablet;
    // v2.0.102：概览里的「影片 / 剧集 / 收藏 / 完成率 / 偏好」必须跟着观影
    // 数据范围走。以前一律用全库 items，一台服务器挂两个媒体库时这些数字
    // 永远是两库合计，用户看到的就是「两个媒体库的信息都显示了」。
    final stats = widget.state.scopedStats;
    final playback = widget.state.playback;
    final activity = widget.state.activity;
    final items = widget.state.scopedItems;
    final top = MediaQuery.of(context).padding.top;
    final hpad = wide ? 24.0 : 14.0;

    // v2.0.126：标题 + tab 作为滚动内容第一个 item，随整页一起滚动——与其他
    // 页面手感一致（用户反馈 v2.0.125 把 header 钉顶不对）。因 header 与 body
    // 排在同一个 ListView 流里、物理不重叠，既不会像 v2.0.124 那样被内容盖住，
    // 也不再固定。两个 tab 仍共用同一个 [_statsHeader]，文案一致不会乱跳。
    if (_mode == StatsMode.calendar) {
      return Stack(
        children: [
          const Positioned.fill(child: _LiquidBackground()),
          Container(
            color: AppColors.isDark
                ? Colors.black.withValues(alpha: 0.34)
                : Colors.white.withValues(alpha: 0.62),
          ),
          WatchCalendarView(
            state: widget.state,
            onModeChanged: (m) => setState(() => _mode = m),
            showHeader: false,
            // v2.0.131：header 不再额外包 horizontal padding —— WatchCalendarView
            // 的 ListView 已有左右 hpad，双层缩进会让 tab 比日历卡片窄一圈。
            // 去掉后 tab / 筛选栏 / 日历卡片三者同宽，以日历卡片为准。
            header: _statsHeader(),
            embeddedTopPad: top + 10,
          ),
        ],
      );
    }

    // v2.0.130：观影年报——第三 tab，统计当年 1/1-12/31，可分享。
    // v2.0.131：背景与日历/洞察统一为同一层 _LiquidBackground + 遮罩，
    // 年报不再自己画一套静态渐变；header 也与内容共用 ListView 的左右 hpad。
    if (_mode == StatsMode.year) {
      return Stack(
        children: [
          const Positioned.fill(child: _LiquidBackground()),
          Container(
            color: AppColors.isDark
                ? Colors.black.withValues(alpha: 0.34)
                : Colors.white.withValues(alpha: 0.62),
          ),
          YearReportView(
            state: widget.state,
            header: _statsHeader(),
          ),
        ],
      );
    }

    // 常看作品：优先活动日志的条目级次数，其次 UserData.PlayCount
    // v1.7.72：库列表没有的条目先反查服务器片名（activityItemNames），
    // 仍查不到的显示「库外影片」（多半已从服务器删除），不再显示裸 Id
    final itemById = {for (final e in items) e.id: e};
    final resolvedNames = widget.state.activityItemNames;
    // v2.0.1：空态同时给出「日志匹配情况」与「APP 上报失败原因」
    final diag = [
      widget.state.activityDiag,
      widget.state.sessionDiag,
    ].where((e) => e.trim().isNotEmpty).join('；');
    final topWatched = <(String, int)>[];
    if (activity != null && activity.itemPlays.isNotEmpty) {
      final entries = activity.itemPlays.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final e in entries.take(5)) {
        final nm = itemById[e.key]?.name ?? resolvedNames[e.key] ?? '库外影片（已删除）';
        topWatched.add((nm, e.value));
      }
    } else {
      final mostPlayed = items.where((e) => e.userPlayCount > 0).toList()
        ..sort((a, b) => b.userPlayCount.compareTo(a.userPlayCount));
      for (final e in mostPlayed.take(5)) {
        topWatched.add((e.name, e.userPlayCount));
      }
      // v2.0.11：库列表 PlayCount 也全 0 时（部分服务器不带 UserData），
      // 用「已看历史」的条目级 PlayCount 兜底（普通用户权限 100% 可用）
      if (topWatched.isEmpty) {
        final hist =
            widget.state.playedHistory
                .where((e) => e.userPlayCount > 0)
                .toList()
              ..sort((a, b) => b.userPlayCount.compareTo(a.userPlayCount));
        for (final e in hist.take(5)) {
          topWatched.add((e.name, e.userPlayCount));
        }
      }
    }

    // 时段：活动日志优先，其次已看历史的最后播放时间，再次本地
    var hourBuckets = stats.hourBuckets;
    if (activity != null) {
      final ab = activity.hourBuckets;
      if (ab.fold<int>(0, (a, b) => a + b) > 0) hourBuckets = ab;
    } else {
      // v2.0.11：活动日志不可用（部分服务器返回空）时，用「已看历史」
      // 每条的 DatePlayed 小时分布近似（普通用户权限即可拿到）
      final histHours = List<int>.filled(24, 0);
      for (final e in widget.state.playedHistory) {
        final t = e.lastPlayedAt;
        if (t != null && t > 0)
          histHours[DateTime.fromMillisecondsSinceEpoch(t).hour]++;
      }
      if (histHours.fold<int>(0, (a, b) => a + b) > 0) hourBuckets = histHours;
    }

    // v2.0.81 P2：卡片改成「延迟构造」描述，主列表用 ListView.builder。
    // 原先 children: [...] 首帧就要把 12+ 张重型 Glass 卡片全部建好；
    // 现在每项只在进入视口时才 build，平板双栏仍由 _tabletColumns 统一排布。
    final cells = <_StatCell>[
      // v2.0.124：标题行与 tab 已上提到 StatsPage 的固定 [_statsHeader]，
      // 两子页共用，这里只放滚动内容，切 tab 时 header 不再跳动。
      // ── 概览 ──
      // v2.0.104：平板下拆成「库内 4 项 / 观看 4 项」两张半幅组卡，作为等高双列
      // 的第一行，消除原先整行 1552px 宽、每格仅 58px 高的扁宽留白；手机保持
      // 原 4×2 整卡不变（手机布局零漂移）。
      _StatCell((_) => const _SectionHead('概览 · 一屏看全局')),
      // v2.0.130：平板概览改为整行一张 4×2 卡（不再拆成两张半幅卡），配合
      // 内容限宽后每格有合理宽度；isCard:false 让它独占整行、不与别的卡并排。
      _StatCell(
        (_) => _OverviewGrid(stats: stats, playback: playback, activity: activity),
        isCard: wide ? false : true,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),

      // 完成率 + 最近播放 10 部
      // v2.0.21：库存覆盖率与完成率高度重复，覆盖率数据（已看/库内/未看）
      // 并入观看完成率卡片，独立卡片移除
      _StatCell(
        (_) => _SectionCard(
          title: '观看完成率',
          child: _CompletionCard(
            stats: stats,
            recent: widget.state.recentPlayedItems,
            total: items.length,
          ),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),

      // 偏好演员
      _StatCell(
        (_) => _SectionCard(
          title: '偏好演员',
          badge: const _ExplainButton(
            title: '偏好演员 · 计算说明',
            message: _kActorExplain,
          ),
          child: _TopPeople(people: stats.topPeople, unit: '次'),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),

      // 演员影片 Top（紧随偏好演员）
      _StatCell(
        (_) => _SectionCard(
          title: '演员影片 Top',
          badge: const _SourceBadge(text: '按参演影片数'),
          child: _TopPeople(people: stats.topCast, unit: '部'),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),

      // 偏好影片：全时段观看次数取前 12 部，4×3 海报墙。
      // v2.0.137：数据源改为与年度偏好/月报海报墙同源的 watchEvents 事件流，
      // 只是这里全时段不过滤——三处天然满足「偏好影片≥年度≥月度」。
      _StatCell(
        (_) => _TopMovies(
          movies: widget.state.topMoviesFromEvents(PosterWallCard.maxItems),
        ),
        isCard: false,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),

      // 标签
      _StatCell(
        (_) => _SectionCard(
          title: '标签分布',
          badge: _SourceBadge(text: '${stats.tagSource} 字段'),
          child: _TagBars(dist: stats.tagDistribution),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),
      _StatCell(
        (_) => _SectionCard(
          title: '热门标签',
          child: _TagCloud(tags: stats.tagCounts),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),

      // 画质规格：8 项双排
      _StatCell(
        (_) => _SectionCard(
          title: '画质规格构成',
          child: _QualityChips(
            res4k: stats.res4kPct,
            res1080: stats.res1080Pct,
            res720: stats.res720Pct,
            res480: stats.res480Pct,
            hdr: stats.hdrPct,
            dv: stats.dvPct,
            atmos: stats.atmosPct,
            hevc: stats.hevcPct,
          ),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),

      _StatCell(
        (_) => _SectionCard(
          title: '入库时间趋势（近 12 月）',
          child: _TrendBars(trend: stats.addedTrend),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 12), spacer: true),

      // ── 观看行为（无分区标题）──
      _StatCell(
        (_) => _SectionCard(
          title: '每日观看时长（近 30 天）',
          badge: _SourceBadge(
            text: playback != null
                ? 'B 插件'
                : (activity != null
                      ? '活动日志'
                      : (widget.state.playedHistory.isNotEmpty
                            ? '已看历史近似'
                            : '无数据')),
            ab:
                playback != null ||
                activity != null ||
                widget.state.playedHistory.isNotEmpty,
          ),
          child: _DailyBars(
            daily: _buildDaily(playback, activity, widget.state.playedHistory),
            playsOverride: playback?.totalPlays ?? activity?.total,
            hint: diag,
          ),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),
      _StatCell(
        (_) => _SectionCard(
          title: '播放时段统计',
          badge: _SourceBadge(
            text: activity != null
                ? '活动日志'
                : (widget.state.playedHistory.isNotEmpty ? '已看历史近似' : '本地近似'),
          ),
          child: _HourBars(buckets: hourBuckets, hint: diag),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),
      _StatCell(
        (_) => _SectionCard(
          title: '最常看作品 Top',
          badge: _SourceBadge(text: activity != null ? '活动日志' : '播放次数'),
          child: _TopItems(entries: topWatched, hint: diag),
        ),
        isCard: true,
      ),
      _StatCell((_) => const SizedBox(height: 12), spacer: true),

      // ── 续看清单（无分区标题）──
      if (widget.state.continueWatching.isNotEmpty)
        _StatCell(
          (_) => _SectionCard(
            title: '续看未完成清单',
            child: _ContinueList(
              items: widget.state.continueWatching.take(5).toList(),
            ),
          ),
          isCard: true,
        ),
      _StatCell((_) => const SizedBox(height: 10), spacer: true),

      // ── 数据质量（最后）──
      _StatCell(
        (_) => _SectionCard(
          title: '数据质量',
          child: _QualityRow(
            missingPoster: stats.missingPoster,
            missingOverview: stats.missingOverview,
            posterTitles: stats.missingPosterTitles,
            overviewTitles: stats.missingOverviewTitles,
          ),
        ),
        isCard: true,
      ),
    ];
    final rows = _tabletColumns(wide, cells);

    // v2.0.126：统一 header 作为滚动流第一个 item，与内容一起整体滚动，
    // 手感与其他页面一致；两 tab 共用同一个 [_statsHeader] 文案不会乱跳。
    final headerBuilder = <WidgetBuilder>[
      // v2.0.131：同样去掉双层 horizontal padding —— ListView 已有左右 hpad，
      // 三 tab 的 header 统一宽度，切换时 tab 栏不再忽宽忽窄。
      (ctx) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _statsHeader(),
              const SizedBox(height: _kHeaderBodyGap),
            ],
          ),
    ];
    final allRows = <WidgetBuilder>[...headerBuilder, ...rows];

    return Stack(
      children: [
        const Positioned.fill(child: _LiquidBackground()),
        // v2.0.76：压一层更重的黑，光球只当「玻璃后面有点东西」，
        // 不再是整屏彩色雾——那是卡片显脏的源头。
        Container(
          color: AppColors.isDark
              ? Colors.black.withValues(alpha: 0.34)
              : Colors.white.withValues(alpha: 0.62),
        ),
        Center(
          child: ConstrainedBox(
            // v2.0.130：平板限宽居中，手机端 maxWidth 远大于屏宽等于不限制。
            constraints: const BoxConstraints(maxWidth: kTabletContentMaxWidth),
            child: ListView.builder(
              padding:
                  EdgeInsets.fromLTRB(hpad, top + 10, hpad, kFloatingNavInset),
              itemCount: allRows.length,
              itemBuilder: (ctx, i) => allRows[i](ctx),
            ),
          ),
        ),
      ],
    );
  }
}

/// v2.0.81 P2：统计页列表单元的「延迟构造」描述。
/// [build] 只在 item 真正进入视口时调用；[isCard] 供平板双栏分栏使用，
/// 代替原先对 `_SectionCard` 类型的运行时判断（那要求先把 Widget 建出来）。
/// [spacer] 是纯竖向间距：双栏模式下由栏内 gap 接管，需要跳过。
class _StatCell {
  const _StatCell(this.build, {this.isCard = false, this.spacer = false});

  final WidgetBuilder build;
  final bool isCard;
  final bool spacer;
}

/// 平板三栏布局（v2.0.151 重写）：4+4+4 三列 · 按行对齐 · 同行等高。
///
/// 旧实现（v2.0.104-150）两两打包成双列，宽屏上每张卡被拉到 ~500dp 而内容
/// 只占半屏；用户要求一屏三块信息且三卡高度固定一致。新规则：页头/分区标题/
/// 概览/偏好影片海报墙保持整行；信息卡按顺序三个一组打包成"行"，每行经
/// [tripleColumnRow] 做到三列等宽、同行等高拉伸；每行作为一个 ListView
/// item，进入视口时才 build，保持懒构造（守卫要求）。
List<WidgetBuilder> _tabletColumns(bool wide, List<_StatCell> cells) {
  // 手机：每项（含间距）原样交给 ListView.builder，只在进入视口时构造。
  if (!wide) return [for (final c in cells) c.build];

  // v2.0.151：改为「顺序遍历 + 三列等高整行」。
  // 用户反馈双列在宽屏上每张卡被拉到 ~500dp、内容只占半屏，浪费横向空间；
  // 三列 4+4+4 一屏看三块信息。遇到整行项（分区标题/概览/偏好影片海报墙）
  // 先把手上累积的信息卡三个一组冲刷成行，再按原始顺序输出整行项；
  // 信息卡三个一组、等宽、同行等高拉伸（高度一致），海报墙仍独占整行。
  final out = <WidgetBuilder>[];
  final cards = <WidgetBuilder>[];

  void flushCards() {
    for (var i = 0; i < cards.length; i += 3) {
      final a = cards[i];
      final b = i + 1 < cards.length ? cards[i + 1] : null;
      final c = i + 2 < cards.length ? cards[i + 2] : null;
      out.add((context) => Padding(
        padding: const EdgeInsets.only(bottom: kTabletColumnGap),
        child: tripleColumnRow(
          context,
          a(context),
          b?.call(context),
          c?.call(context),
        ),
      ));
    }
    cards.clear();
  }

  for (final c in cells) {
    if (c.spacer) continue; // 竖向间距由行底 padding / 整行 gap 接管
    if (c.isCard) {
      cards.add(c.build);
    } else {
      // 整行项：分区标题 / 概览 / 偏好影片海报墙等宽幅内容
      flushCards();
      out.add(c.build);
      out.add((_) => const SizedBox(height: kTabletColumnGap));
    }
  }
  flushCards();
  return out;
}

/// 偏好演员等卡片标题行的「?」说明按钮：点击弹出计算口径说明
class _ExplainButton extends StatelessWidget {
  const _ExplainButton({required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _showExplainDialog(context, title, message),
      child: SizedBox(
        width: 18,
        height: 18,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColors.w.withValues(alpha: 0.45),
              width: 1,
            ),
          ),
          child: const Text(
            '?',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              height: 1,
              leadingDistribution: TextLeadingDistribution.even,
              fontWeight: FontWeight.w800,
              color: Color(0xFFD8E2FB),
            ),
          ),
        ),
      ),
    );
  }
}

/// v2.0.64：统计页各图表空态的说明文案。
const String _kStatsEmptyExplain = '''
统计页的数据来自服务端活动日志与本地播放记录。

在 App 内点开看过的影片会累计播放次数，随后出现在「播放排行」「观看趋势」
「时段分布」等图表里；服务端活动日志需要开启活动记录，且日志里的账号
要和当前登录账号一致。

如果这里长期为空，先去媒体库点开一部影片播放一会儿，再回来下拉刷新。
''';

/// 统计页空态：保留原本的原因说明，再给一个能点的「了解统计口径」入口。
/// 弹窗复用页面上已有的玻璃说明组件，不是摆设按钮。
Widget _statsEmpty(BuildContext context, String message) => EmptyHint(
  message: message,
  actionLabel: '了解统计口径',
  onAction: () => _showExplainDialog(context, '统计口径', _kStatsEmptyExplain),
);

/// 计算说明弹窗：v2.0.82 起统一走 [showAppDialog]（与「选择字幕」同款），
/// 动作文字统一蓝色，不再单独用青绿色「知道了」。
void _showExplainDialog(BuildContext context, String title, String message) {
  showAppDialog<void>(
    context: context,
    title: title,
    message: message,
    actions: const [AppDialogAction(label: '知道了')],
  );
}

/// 偏好演员口径说明文案
const String _kActorExplain = '''
统计口径：在「继续观看」与「完成观看」的影片里统计每位演员的出现频次，按频次从高到低取前 5 名。

什么叫「继续观看」：播放进度在 1%～99% 之间的影片（正在看、还没看完的片）。
什么叫「完成观看」：服务器标记为已看，或播放进度 ≥90% 的影片。
进度 0%（还没开始）的影片不计入；同一部片不会重复计数。

每部影片最多取前 5 位演员参与计数（按影片内演员顺序去重取前 5），避免主角反复刷榜。

「次」的含义：该演员出现在多少部「继续观看 / 完成观看」影片中（即出现频次）。

条形长度：按「出现次数 ÷ 最高次数」归一化，仅用于显示相对长短；右侧数字标签为实际的「次」数。''';

/// 来源小标签
class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.text, this.ab = false});
  final String text;
  final bool ab;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: ab
            ? const LinearGradient(
                colors: [Color(0x4D4F8CFF), Color(0x407B5CFF)],
              )
            : const LinearGradient(
                colors: [Color(0x33FFFFFF), Color(0x14FFFFFF)],
              ),
        border: Border.all(
          color: AppColors.w.withValues(alpha: 0.20),
          width: 1,
        ),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w700,
          color: Color(0xFFD8E2FB),
        ),
      ),
    );
  }
}

class _SectionHead extends StatelessWidget {
  const _SectionHead(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(3, 2, 3, 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
          color: Color(0xFFD3DDF7),
        ),
      ),
    );
  }
}

/// 液态背景：流动彩色光斑
class _LiquidBackground extends StatefulWidget {
  const _LiquidBackground();

  @override
  State<_LiquidBackground> createState() => _LiquidBackgroundState();
}

class _LiquidBackgroundState extends State<_LiquidBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  /// v2.0.81 P1：4 个径向渐变圆提为「只构建一次」的静态子树，各自
  /// RepaintBoundary 隔离成独立 layer。AnimatedBuilder 每帧只重排
  /// Positioned 的 left/top —— 移动独立 layer 只做合成，不再每帧重建
  /// 4 份 BoxDecoration / RadialGradient（原来一帧重建 4 个大渐变）。
  /// 动画控制器（26s repeat）、sin/cos 轨迹与周期完全不变，动效零改动。
  late final List<Widget> _blobLayers;

  static const _blobs = [
    (
      Color(0xFF2F6BFF),
      Color(0xFF1B3FD8),
      Offset(0.05, 0.02),
      340.0,
      0.0,
      42.0,
    ),
    (
      Color(0xFF8A5CFF),
      Color(0xFF4A2BB8),
      Offset(0.95, 0.28),
      320.0,
      1.7,
      52.0,
    ),
    (
      Color(0xFF00D4C8),
      Color(0xFF0A6B8A),
      Offset(0.02, 0.62),
      300.0,
      3.6,
      46.0,
    ),
    (
      Color(0xFFFF5FA2),
      Color(0xFF7B1E6A),
      Offset(0.98, 0.85),
      280.0,
      5.1,
      60.0,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 26))
      ..repeat();
    _blobLayers = [
      for (final b in _blobs)
        RepaintBoundary(
          child: Container(
            width: b.$4,
            height: b.$4,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [b.$1.withOpacity(0.32), b.$2.withOpacity(0.0)],
                stops: const [0.0, 1.0],
              ),
            ),
          ),
        ),
    ];
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Container(
      color: AppColors.bg,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value * 2 * math.pi;
          // v2.0.98：浅色主题下这 4 块高饱和径向斑块会糊成一片脏色，
          // 压到 28% 只留一点冷暖偏移。AnimatedBuilder 每帧重跑 build，
          // 所以切主题时会自己跟上（不需要额外监听）。
          return Opacity(
            opacity: AppColors.isDark ? 1.0 : 0.28,
            child: Stack(
              children: [
                for (int i = 0; i < _blobs.length; i++)
                  Positioned(
                    left:
                        _blobs[i].$3.dx * size.width -
                        _blobs[i].$4 / 2 +
                        math.sin(t + _blobs[i].$5) * _blobs[i].$6,
                    top:
                        _blobs[i].$3.dy * size.height -
                        _blobs[i].$4 / 2 +
                        math.cos(t * 0.8 + _blobs[i].$5) * _blobs[i].$6 * 0.7,
                    child: _blobLayers[i],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child, this.badge});
  final String title;
  final Widget child;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    return Glass(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      radius: 18,
      blur: 20,
      tint: 0.08,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (badge != null) badge!,
            ],
          ),
          const SizedBox(height: 9),
          child,
        ],
      ),
    );
  }
}

/// 概览：影片 / 剧集 / 库内总时长 / 收藏
///       真实观看 / 真实播放次数 / 已看 / 完成率
class _OverviewGrid extends StatelessWidget {
  const _OverviewGrid({
    required this.stats,
    required this.playback,
    required this.activity,
  });
  final LibraryStats stats;
  final PlaybackReport? playback;
  final ActivitySummary? activity;

  static const _cardH = 58.0;

  @override
  Widget build(BuildContext context) {
    final p = playback;
    // 三级兜底：插件 → 活动日志配对时长 → 已看内容总时长
    final hours =
        p?.totalHours ??
        ((activity != null && activity!.totalMinutes > 0)
            ? activity!.totalHours
            : (stats.watchedHours > 0 ? stats.watchedHours.toDouble() : null));
    final realHours = hours == null
        ? '—'
        : '${hours.toStringAsFixed(hours >= 10 ? 0 : 1)}h';
    final fromReal =
        p != null || (activity != null && activity!.totalMinutes > 0);
    final plays = p?.totalPlays ?? activity?.total;
    final realPlays = plays == null ? '—' : '$plays';

    final rows = <List<(String, String, Color)>>[
      [
        ('影片', '${stats.movieCount}', AppColors.ink),
        ('剧集', '${stats.seriesCount}', AppColors.ink),
        ('库内总时长', '${stats.totalLibraryHours}h', AppColors.ink),
        ('收藏', '${stats.favoriteCount}', AppColors.ink),
      ],
      [
        (
          '真实观看',
          realHours,
          hours == null
              ? AppColors.muted
              : (fromReal ? AppColors.cyan : AppColors.ink),
        ),
        ('真实播放次数', realPlays, plays == null ? AppColors.muted : AppColors.cyan),
        ('已看', '${stats.watchedCount}', AppColors.ink),
        ('完成率', '${(stats.completionRate * 100).round()}%', AppColors.accent),
      ],
    ];

    // 手机整卡：原 4×2 布局，逐像素保持原样。
    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          SizedBox(
            height: _cardH,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rows[r].length; i++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: i == 3 ? 0 : 8),
                      child: _metricCell(rows[r][i]),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// 单个指标卡。[big] 用于平板半幅（更大字号、水平内距更宽）；
  /// [bare] 用于已包在外层 Glass 内的场景，只铺一层极淡底色避免嵌套模糊。
  Widget _metricCell((String, String, Color) e,
      {bool big = false, bool bare = false}) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                e.$2,
                style: TextStyle(
                  fontSize: big ? 19 : 16,
                  fontWeight: FontWeight.w800,
                  color: e.$3,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ),
        ),
        Text(
          e.$1,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: big ? 10 : 8.5,
            color: AppColors.muted,
            height: 1.1,
          ),
        ),
      ],
    );
    if (bare) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.w.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(13),
        ),
        child: content,
      );
    }
    return Glass(
      padding: EdgeInsets.symmetric(
        horizontal: big ? 12 : 9,
        vertical: big ? 9 : 7,
      ),
      radius: 15,
      blur: 18,
      tint: 0.08,
      child: content,
    );
  }
}

/// 完成率 + 最近播放 10 部（含完成度）
class _CompletionCard extends StatelessWidget {
  const _CompletionCard({
    required this.stats,
    required this.recent,
    required this.total,
  });
  final LibraryStats stats;
  final List<MediaItem> recent;

  /// 库内总片数（v2.0.21 并入库存覆盖率数据用）
  final int total;

  @override
  Widget build(BuildContext context) {
    // 优先使用服务端 DatePlayed 倒序的最近播放，其次回退本地最后播放时间
    final List<(String, double)> list = recent.isNotEmpty
        ? recent
              .map(
                (e) => (e.name, e.userPlayed ? 1.0 : (e.resumeProgress ?? 0)),
              )
              .toList()
        : stats.recentPlayed
              .map((e) => (e['name'] as String, e['pct'] as double))
              .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 观看完成率 = 已看 / 库内（与「库内已看完影片占比」同一口径，去重只展示一次）
        _CoverageGauge(
          rate: stats.watchCoverage,
          watched: stats.watchedCount,
          total: total,
        ),

        if (list.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(height: 1, color: AppColors.w.withValues(alpha: 0.07)),
          const SizedBox(height: 8),
          Text(
            '最近播放 10 部',
            style: TextStyle(fontSize: 10, color: AppColors.muted),
          ),
          const SizedBox(height: 6),
          ...list.map((e) {
            final pct = (e.$2 * 100).round();
            final done = pct >= 90;
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(
                    done
                        ? Icons.check_circle_rounded
                        : Icons.play_circle_outline_rounded,
                    size: 12.5,
                    color: done ? AppColors.cyan : AppColors.muted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      e.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFFD2DEFA),
                      ),
                    ),
                  ),
                  Text(
                    '$pct%',
                    style: TextStyle(fontSize: 9, color: AppColors.muted),
                  ),
                ],
              ),
            );
          }),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _statsEmpty(context, '服务端暂无播放记录'),
          ),
      ],
    );
  }
}

/// 标签分布
class _TagBars extends StatelessWidget {
  const _TagBars({required this.dist});
  final Map<String, double> dist;

  @override
  Widget build(BuildContext context) {
    if (dist.isEmpty) return _statsEmpty(context, '暂无标签数据');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: dist.entries.map((e) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      e.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFD2DEFA),
                      ),
                    ),
                  ),
                  Text(
                    '${(e.value * 100).round()}%',
                    style: TextStyle(fontSize: 9.5, color: AppColors.muted),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: e.value,
                  minHeight: 5,
                  backgroundColor: AppColors.w.withValues(alpha: 0.1),
                  valueColor: AlwaysStoppedAnimation(AppColors.primary),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _TagCloud extends StatelessWidget {
  const _TagCloud({required this.tags});
  final Map<String, int> tags;

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) return _statsEmpty(context, '暂无标签数据');
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: tags.entries.map((e) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: LinearGradient(
              colors: [
                AppColors.w.withValues(alpha: 0.14),
                AppColors.w.withValues(alpha: 0.04),
              ],
            ),
            border: Border.all(
              color: AppColors.w.withValues(alpha: 0.16),
              width: 1,
            ),
          ),
          child: Text.rich(
            TextSpan(
              text: e.key,
              style: const TextStyle(
                fontSize: 10,
                color: Color(0xFFE3EAFF),
                fontWeight: FontWeight.w600,
              ),
              children: [
                TextSpan(
                  text: ' ${e.value}',
                  style: TextStyle(fontSize: 9, color: AppColors.muted),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// 画质规格：8 项，双排 4 列
class _QualityChips extends StatelessWidget {
  const _QualityChips({
    required this.res4k,
    required this.res1080,
    required this.res720,
    required this.res480,
    required this.hdr,
    required this.dv,
    required this.atmos,
    required this.hevc,
  });
  final double res4k, res1080, res720, res480, hdr, dv, atmos, hevc;

  @override
  Widget build(BuildContext context) {
    final chips = [
      ('4K', res4k),
      ('1080P', res1080),
      ('720P', res720),
      ('480P', res480),
      ('HDR', hdr),
      ('杜比视界', dv),
      ('全景声', atmos),
      ('HEVC', hevc),
    ];
    final rows = [chips.sublist(0, 4), chips.sublist(4, 8)];
    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 7),
          Row(
            children: [
              for (var i = 0; i < rows[r].length; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i == 3 ? 0 : 7),
                    child: Container(
                      height: 46,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: LinearGradient(
                          colors: [
                            AppColors.w.withValues(alpha: 0.12),
                            AppColors.w.withValues(alpha: 0.04),
                          ],
                        ),
                        border: Border.all(
                          color: AppColors.w.withValues(alpha: 0.14),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${(rows[r][i].$2 * 100).round()}%',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          const SizedBox(height: 1),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              rows[r][i].$1,
                              style: TextStyle(
                                fontSize: 9,
                                color: AppColors.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// 库存覆盖率
class _CoverageGauge extends StatelessWidget {
  const _CoverageGauge({
    required this.rate,
    required this.watched,
    required this.total,
  });
  final double rate;
  final int watched;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          height: 72,
          width: 72,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CircularProgressIndicator(
                value: rate,
                strokeWidth: 7,
                backgroundColor: AppColors.w.withValues(alpha: 0.1),
                valueColor: AlwaysStoppedAnimation(AppColors.secondary),
              ),
              Text(
                '${(rate * 100).round()}%',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                fontSize: 10.5,
                color: AppColors.muted,
                height: 1.6,
              ),
              children: [
                const TextSpan(text: '已看 '),
                TextSpan(
                  text: '$watched',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const TextSpan(text: ' / 库内 '),
                TextSpan(
                  text: '$total',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const TextSpan(text: ' 部\n还有 '),
                TextSpan(
                  text: '${total - watched} 部',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const TextSpan(text: ' 未看'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TopPeople extends StatelessWidget {
  const _TopPeople({required this.people, this.unit = '次'});
  final List<Map<String, dynamic>> people;
  final String unit;

  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) return _statsEmpty(context, '暂无数据');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: people.map((p) {
        final w = ((p['weight'] as num?) ?? 0).toDouble();
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.ctaGradient,
                  border: Border.all(
                    color: AppColors.w.withValues(alpha: 0.22),
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Text(
                    (p['name'] as String).isNotEmpty
                        ? (p['name'] as String)[0]
                        : '?',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                child: Text(
                  p['name'] as String,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: w,
                    minHeight: 5,
                    backgroundColor: AppColors.w.withValues(alpha: 0.1),
                    valueColor: AlwaysStoppedAnimation(AppColors.primary),
                  ),
                ),
              ),
              SizedBox(
                width: 42,
                child: Text(
                  '${p['count']} $unit',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 9.5, color: AppColors.muted),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

/// 偏好影片：全时段观看次数取前 12 部，月报同款深色 4×3 海报墙。
///
/// v2.0.137：数据源改为与年度偏好影片 / 月报海报墙同源的 watchEvents 事件流
/// （全时段、不过滤类型），三处天然满足「偏好影片≥年度≥月度」。不再使用
/// 本机次数 / 服务器 PlayCount，故移除「同步次数」按钮。
class _TopMovies extends StatefulWidget {
  const _TopMovies({required this.movies});

  /// 每项：item(MediaItem? 可为 null) / name(兜底片名) / count(观看次数)。
  final List<Map<String, dynamic>> movies;

  @override
  State<_TopMovies> createState() => _TopMoviesState();
}

class _TopMoviesState extends State<_TopMovies> {
  final GlobalKey _shareKey = GlobalKey();
  bool _sharing = false;

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    await sharePosterWallImage(
      context,
      boundaryKey: _shareKey,
      fileName: 'camby-偏好影片-top12.png',
      subject: '我的偏好影片 TOP 12',
    );
    if (mounted) setState(() => _sharing = false);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.movies.isEmpty) {
      return _SectionCard(
        title: '偏好影片',
        badge: const _SourceBadge(text: '全时段次数·时长'),
        child: _statsEmpty(
          context,
          '暂无观看记录（观看事件流还是空的；用同一账号在任意设备/官方客户端看过的影片都会按次数出现在这里）',
        ),
      );
    }
    final items = <PosterWallItem>[
      for (final m in widget.movies.take(PosterWallCard.maxItems))
        PosterWallItem(
          name: (m['name'] as String?) ?? (m['item'] as MediaItem?)?.name ?? '库外影片',
          posterUrl: (m['item'] as MediaItem?)?.posterUrlFor(320) ??
              (m['item'] as MediaItem?)?.posterUrl ??
              (m['posterUrl'] as String?),
          // v2.0.143：次数为主、角标叠加时长（未知时长退化成「X次」）。
          badge: watchBadge(
            (m['count'] as int?) ?? 0,
            (m['minutes'] as num?)?.toDouble() ?? 0,
          ),
        ),
    ];
    return Glass(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      radius: 18,
      blur: 20,
      tint: 0.08,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '偏好影片',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
              const PosterWallStyleSwitch(),
              const SizedBox(width: 6),
              PosterWallShareButton(
                label: '分享偏好',
                busy: _sharing,
                onTap: _share,
              ),
            ],
          ),
          const SizedBox(height: 10),
          // v2.0.133：公共整行区块（大屏限宽居中 + 截图边界），与月报同款。
          PosterWallSection(
            boundaryKey: _shareKey,
            title: '偏好影片 TOP 12',
            subtitle: '全时段 · 次数为主时长为辅 · 前 12 部',
            icon: Icons.star_rounded,
            items: items,
            emptyText: '暂无观看记录',
          ),
        ],
      ),
    );
  }
}
/// 最常看作品 Top（活动日志条目级 / PlayCount）
class _TopItems extends StatelessWidget {
  const _TopItems({required this.entries, this.hint = ''});
  final List<(String, int)> entries;
  final String hint;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      final suffix = hint.isEmpty ? '' : '（$hint）';
      return _statsEmpty(context, '暂无播放记录（服务端活动日志里没有本账号的播放$suffix）');
    }
    return Column(
      children: entries.map((e) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.ctaGradient,
                  border: Border.all(
                    color: AppColors.w.withValues(alpha: 0.22),
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Text(
                    e.$1.isNotEmpty ? e.$1[0] : '?',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  e.$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${e.$2} 次',
                style: TextStyle(fontSize: 9.5, color: AppColors.muted),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

/// 续看未完成清单
class _ContinueList extends StatelessWidget {
  const _ContinueList({required this.items});
  final List<MediaItem> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: items.map((e) {
        final pct = ((e.resumeProgress ?? 0) * 100).round();
        final sub = e.seasonNumber != null
            ? 'S${e.seasonNumber}${e.episodeNumber != null ? ' · E${e.episodeNumber}' : ''}'
            : '';
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFC55A), Color(0xFFFF8A4C)],
                  ),
                  border: Border.all(
                    color: AppColors.w.withValues(alpha: 0.22),
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Text(
                    '$pct%',
                    style: const TextStyle(
                      fontSize: 7.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  e.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                sub,
                style: TextStyle(fontSize: 9.5, color: AppColors.muted),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

/// 每日观看时长（B 插件真实数据）
class _DailyBars extends StatelessWidget {
  const _DailyBars({required this.daily, this.playsOverride, this.hint = ''});
  final List<DailyPlayback> daily;
  final int? playsOverride;
  final String hint;

  @override
  Widget build(BuildContext context) {
    if (daily.isEmpty) {
      final suffix = hint.isEmpty ? '' : '；$hint';
      return _statsEmpty(context, '暂无每日观看数据（数据来自服务器活动日志$suffix）');
    }
    final maxMin = daily.fold<double>(
      1,
      (a, b) => b.minutes > a ? b.minutes : a,
    );
    final totalMin = daily.fold<double>(0, (a, b) => a + b.minutes);
    final totalPlays =
        playsOverride ?? daily.fold<int>(0, (a, b) => a + b.plays);
    final hours = totalMin / 60;
    final hasData = totalMin > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '合计 ${hours.toStringAsFixed(hours >= 10 ? 0 : (hours >= 1 ? 1 : 2))} 小时 · $totalPlays 次播放',
          style: TextStyle(fontSize: 10.5, color: AppColors.muted),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 56,
          child: hasData
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: daily.map((d) {
                    final h = (d.minutes / maxMin) * 50;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Container(
                          height: h <= 1 ? 2 : h,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(2),
                            gradient: AppColors.ctaGradient,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                )
              : Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: AppColors.w.withValues(alpha: 0.04),
                  ),
                  child: Text(
                    '近 30 天无观看时长记录',
                    style: TextStyle(fontSize: 10, color: AppColors.muted),
                  ),
                ),
        ),
      ],
    );
  }
}

/// 播放时段统计：12 档（每 2 小时）
class _HourBars extends StatelessWidget {
  const _HourBars({required this.buckets, this.hint = ''});
  final List<int> buckets;
  final String hint;

  static String _label(int i) {
    final s = i * 2;
    return '${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final total = buckets.fold<int>(0, (a, b) => a + b);
    if (total == 0) {
      final suffix = hint.isEmpty ? '' : '；$hint';
      return _statsEmpty(context, '暂无播放时段数据（数据来自服务器活动日志$suffix）');
    }
    final max = buckets.fold<int>(1, (a, b) => b > a ? b : a);
    final peak = buckets.indexOf(max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '共 $total 次播放 · 高峰 ${_label(peak)}:00–${(_label(peak).isEmpty ? '' : (peak * 2 + 2).toString().padLeft(2, '0'))}:00',
          style: TextStyle(fontSize: 10.5, color: AppColors.muted),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 64,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(buckets.length, (i) {
              final h = (buckets[i] / max) * 52;
              final isPeak = i == peak;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Container(
                    height: h <= 1 ? 2 : h,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      gradient: isPeak ? AppColors.ctaGradient : null,
                      color: isPeak
                          ? null
                          : AppColors.primary.withOpacity(0.35),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 3),
        Row(
          children: List.generate(buckets.length, (i) {
            return Expanded(
              child: Text(
                _label(i),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 7, color: AppColors.muted),
              ),
            );
          }),
        ),
      ],
    );
  }
}

/// 入库趋势
class _TrendBars extends StatelessWidget {
  const _TrendBars({required this.trend});
  final List<double> trend;

  @override
  Widget build(BuildContext context) {
    if (trend.isEmpty) return _statsEmpty(context, '暂无趋势数据');
    final max = trend.fold<double>(1, (a, b) => b > a ? b : a);
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '每月新增入库条目数（电影 + 剧集）',
          style: TextStyle(
            fontSize: 9.5,
            color: AppColors.muted.withOpacity(0.9),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 72,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(trend.length, (i) {
              final v = trend[i];
              final h = max == 0 ? 0.0 : (v / max) * 58;
              final m = DateTime(
                now.year,
                now.month - (trend.length - 1 - i),
              ).month;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: h <= 1 ? 2 : h,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          gradient: AppColors.ctaGradient,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$m',
                        style: TextStyle(fontSize: 7.5, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _QualityRow extends StatelessWidget {
  const _QualityRow({
    required this.missingPoster,
    required this.missingOverview,
    required this.posterTitles,
    required this.overviewTitles,
  });
  final int missingPoster;
  final int missingOverview;
  final List<String> posterTitles;
  final List<String> overviewTitles;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _stat('缺海报', missingPoster),
            const SizedBox(width: 14),
            _stat('缺简介', missingOverview),
          ],
        ),
        if (posterTitles.isNotEmpty) ...[
          const SizedBox(height: 9),
          Text('缺海报', style: TextStyle(fontSize: 9.5, color: AppColors.muted)),
          const SizedBox(height: 4),
          ...posterTitles.map(_title),
        ],
        if (overviewTitles.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('缺简介', style: TextStyle(fontSize: 9.5, color: AppColors.muted)),
          const SizedBox(height: 4),
          ...overviewTitles.map(_title),
        ],
      ],
    );
  }

  Widget _stat(String label, int count) {
    final ok = count == 0;
    return Row(
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : Icons.warning_rounded,
          size: 14,
          color: ok ? AppColors.cyan : AppColors.warn,
        ),
        const SizedBox(width: 5),
        Text(
          '$label $count 部',
          style: const TextStyle(fontSize: 10.5, color: Color(0xFFD2DEFA)),
        ),
      ],
    );
  }

  Widget _title(String name) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 3,
            decoration: BoxDecoration(
              color: AppColors.muted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10, color: Color(0xFFC3D3EE)),
            ),
          ),
        ],
      ),
    );
  }
}
