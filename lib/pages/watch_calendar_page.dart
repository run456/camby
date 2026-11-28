import 'package:flutter/material.dart';

import '../app_state.dart';
import '../layout.dart';
import '../models.dart';
import '../theme.dart';
import '../watch_history.dart';
import '../widgets/cached_image.dart';
import '../widgets/empty_state.dart';
import '../widgets/explain_button.dart';
import '../widgets/glass_toast.dart';
import '../widgets/haptics.dart';
import '../widgets/liquid_press.dart';
import '../widgets/poster_wall_card.dart';
import '../widgets/tablet_row.dart';

/// v2.0.145：「每日·看了什么」从「一部一行」改为横向观影胶片。
/// 当天看 1 部还是 30 部，本卡高度都恒定；卡片自身可用宽度决定一行张数。
/// 平板本卡在 calendar/day 的 7:5 右栏（约 480dp），故断点取 420 而非屏宽 840。
const double kFilmStripWideBreakpoint = 420.0;

/// 胶卡片之间的横向间距。
const double kFilmCardGap = 8.0;

/// 一行可见张数：平板右栏 6 张、手机 4 张。布局与单测共用同一判定。
int filmStripVisibleCount(double width) =>
    width >= kFilmStripWideBreakpoint ? 6 : 4;

/// 胶片迷你海报的边长：按可见张数与可用宽算出，保证一行正好铺满 n 张。
/// 高度固定（不随当天影片数增长），是「不再太长」的关键。
double filmCardWidth(double availableWidth, int visible) =>
    (availableWidth - kFilmCardGap * (visible - 1)) / visible;

/// 胶片卡时长角标：紧凑文案（<1 分 / N 分 / N.N 时）。
String filmStripBadge(double minutes) {
  if (minutes <= 0) return '';
  final mins = minutes.round();
  if (mins < 1) return '<1分';
  if (mins < 60) return '$mins分';
  return '${(minutes / 60).toStringAsFixed(1)}时';
}

/// 统计页的视图。v2.0.86 用户确认：默认落「日历」，底部导航一个像素不动。
/// v2.0.130 新增 `year`（观影年报）。
enum StatsMode { calendar, insight, year }

/// 与 `LibraryIndexSegment` 同款的低干扰双分段，日历页与洞察页共用。
class StatsModeSegment extends StatelessWidget {
  const StatsModeSegment({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  final StatsMode mode;
  final ValueChanged<StatsMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: AppColors.w.withValues(alpha: 0.06),
        border: Border.all(color: AppColors.w.withValues(alpha: 0.10)),
      ),
      child: Row(
        children: [for (final m in StatsMode.values) Expanded(child: _item(m))],
      ),
    );
  }

  Widget _item(StatsMode m) {
    final on = m == mode;
    return LiquidPress(
      radius: 999,
      scale: 0.96,
      onTap: () {
        AppHaptics.light();
        onChanged(m);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        height: 36,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: on
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x38FFFFFF), Color(0x14FFFFFF)],
                )
              : null,
          border: Border.all(
            color: on
                ? AppColors.w.withValues(alpha: 0.26)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              m == StatsMode.calendar
                  ? Icons.calendar_month_outlined
                  : m == StatsMode.insight
                  ? Icons.insights_outlined
                  : Icons.calendar_view_month_outlined,
              size: 13,
              color: on ? Colors.white : AppColors.w.withValues(alpha: 0.55),
            ),
            const SizedBox(width: 5),
            Text(
              m == StatsMode.calendar
                  ? '观影日历'
                  : m == StatsMode.insight
                  ? '数据洞察'
                  : '观影年报',
              style: TextStyle(
                fontSize: 12,
                fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                color: on ? Colors.white : AppColors.w.withValues(alpha: 0.55),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 观影日历：把「按日聚合的分钟数」升级成「那天看了什么、看到哪里」。
class WatchCalendarView extends StatefulWidget {
  const WatchCalendarView({
    super.key,
    required this.state,
    required this.onModeChanged,
    this.showHeader = true,
    this.header,
    this.embeddedTopPad,
  });

  final AppState state;
  final ValueChanged<StatsMode> onModeChanged;

  /// v2.0.124：由 StatsPage 统一渲染 header 时传 false，避免两页标题/tab
  /// 各渲染一套导致切换跳动。默认 true 保持独立调用（测试/其它入口）兼容。
  final bool showHeader;

  /// v2.0.126：由 StatsPage 传入的统一 header（标题 + tab）。作为 body 滚动流
  /// 的第一个 item，随页面整体滚动；不再固定钉顶，与其他页面滚动手感一致。
  /// 提供时优先于 [showHeader] 自己渲染的 header。
  final Widget? header;

  /// 嵌入时顶部内边距：跟随 header 一起滚，故这里给安全区留白。
  final double? embeddedTopPad;

  @override
  State<WatchCalendarView> createState() => _WatchCalendarViewState();
}

class _WatchCalendarViewState extends State<WatchCalendarView> {
  late DateTime _month;
  DateTime? _selected;
  bool _busy = false;
  final GlobalKey _shareKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
    _selected = DateTime(now.year, now.month, now.day);
  }

  void _shiftMonth(int delta) {
    AppHaptics.light();
    setState(() {
      _month = DateTime(_month.year, _month.month + delta, 1);
      _selected = null;
    });
  }

  void _goThisMonth() {
    final now = DateTime.now();
    setState(() {
      _month = DateTime(now.year, now.month, 1);
      _selected = DateTime(now.year, now.month, now.day);
    });
  }

  Future<void> _backfill() async {
    if (_busy) return;
    setState(() => _busy = true);
    final n = await widget.state.backfillWatchHistory();
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(context, n > 0 ? '已回填 $n 条历史观看（按片长估算）' : '没有可回填的历史观看记录');
  }

  /// 把「本月海报墙」这张已经挂在屏幕上的卡片直接截成 PNG 分享。
  /// v2.0.132：分享逻辑与卡片样式一起收敛到公共组件，三处完全一致。
  Future<void> _sharePosterWall(MonthSummary sum) => sharePosterWallImage(
        context,
        boundaryKey: _shareKey,
        fileName:
            'camby-${sum.year}-${sum.month.toString().padLeft(2, '0')}-月报.png',
        subject: '${sum.year} 年 ${sum.month} 月 · 我的观影月报',
      );

  @override
  Widget build(BuildContext context) {
    final wide = context.isTablet;
    final top = MediaQuery.of(context).padding.top;
    final hpad = wide ? 24.0 : 14.0;
    final events = widget.state.watchEvents;
    final cal = WatchCalendar(events);
    final sum = cal.month(_month.year, _month.month);

    // v2.0.126：外部统一 header 优先。它作为 body 第一个 item 随页整体滚动。
    final header = widget.header ?? (widget.showHeader ? _header() : null);
    final calendarCard = _calendarCard(cal);
    final summaryCard = _summaryCard(sum);
    final dayCard = _dayCard(cal);
    // v2.0.141：海报墙次数榜排除预告片，日历/概览仍用全量事件。
    final posterCard = _posterWall(widget.state.countableWatchEvents, sum);

    final sections = <Widget>[
      if (widget.header != null) ...[
        // v2.0.126：统一 header 作为滚动流第一个 item，紧接范围选择器。
        widget.header!,
        const SizedBox(height: 12),
        // v2.0.131：筛选栏始终通栏，与 tab 栏 / 日历卡片三者同宽；
        // 旧版手机端 fullWidth=false 会缩成内容宽，比日历卡片窄一截。
        _scopeChip(fullWidth: true),
        const SizedBox(height: 12),
      ] else if (header != null) ...[
        header,
        const SizedBox(height: 12),
      ] else ...[
        _scopeChip(fullWidth: wide),
        const SizedBox(height: 12),
      ],
      if (wide) ...[
        // v2.0.133 平板重排：月历主区仍 7:5 并排；月度概览与本月海报墙
        // 各自独占整行——概览卡矮、海报墙高，旧版 6:6 配对会在概览下方
        // 留出大片空白，且宽幅海报被压成半宽。海报墙整行后限宽居中。
        proportionalRow(context, calendarCard, dayCard,
            leftFlex: 7, rightFlex: 5),
        const SizedBox(height: 12),
        summaryCard,
        const SizedBox(height: 12),
        posterCard,
        const SizedBox(height: 12),
      ] else ...[
        calendarCard,
        const SizedBox(height: 12),
        summaryCard,
        const SizedBox(height: 12),
        dayCard,
        const SizedBox(height: 12),
        posterCard,
      ],
      const SizedBox(height: 12),
      _footnote(),
      // 首次同步入口：整份事件流为空、或用户从未做过回填时都给一次机会。
      if (!widget.state.watchBackfillDone && widget.state.server != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _SyncCard(busy: _busy, onSync: _backfill),
        ),
    ];

    final list = ListView.builder(
      padding: EdgeInsets.fromLTRB(
        hpad,
        widget.embeddedTopPad ?? (top + 10),
        hpad,
        kFloatingNavInset,
      ),
      itemCount: sections.length,
      itemBuilder: (ctx, i) => sections[i],
    );
    // v2.0.130：平板限宽居中，卡片不被拉到 1600+dp 那么扁。
    if (wide) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kTabletContentMaxWidth),
          child: list,
        ),
      );
    }
    return list;
  }

  Widget _header() {
    final label = widget.state.demoMode
        ? '演示数据 · 连接 Emby 后显示真实观影记录'
        : widget.state.sourceLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.calendar_month_outlined, size: 20, color: AppColors.ink),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '观影日历',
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
                  if (!widget.state.demoMode)
                    Text(
                      '服务器 + 媒体库双重隔离 · 只统计当前范围',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 9.5, color: AppColors.muted),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // v2.0.106：双分段与数据洞察页统一为满宽通栏，平板不再限死 320px
        // 左对齐窄条——两页同款控件必须同宽，否则切来切去样式跳变。
        SizedBox(
          width: double.infinity,
          child: StatsModeSegment(
            mode: StatsMode.calendar,
            onChanged: widget.onModeChanged,
          ),
        ),
        const SizedBox(height: 8),
        _scopeChip(),
      ],
    );
  }

  /// 观影数据范围入口。v2.0.102 之前只按服务器隔离，一台服务器下挂多个
  /// 媒体库时，活动日志 / 已看历史照样把所有库的记录混进同一份日历。
  Widget _scopeChip({bool fullWidth = false}) {
    final st = widget.state;
    final scoped = st.effectiveWatchScopeId != null;
    final inner = LiquidPress(
      radius: 12,
      onTap: _pickWatchScope,
      child: Container(
        width: fullWidth ? double.infinity : null,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: AppColors.w.withValues(alpha: scoped ? 0.10 : 0.05),
          border: Border.all(
            color: scoped
                ? AppColors.primary.withValues(alpha: 0.45)
                : AppColors.w.withValues(alpha: 0.12),
          ),
        ),
        child: Row(
          mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Icon(
              scoped ? Icons.filter_alt_rounded : Icons.filter_alt_outlined,
              size: 13,
              color: scoped ? AppColors.accent : AppColors.muted,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '观影数据：${st.watchScopeLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              scoped ? '仅此媒体库' : '点此按库隔离',
              style: TextStyle(fontSize: 9.5, color: AppColors.muted),
            ),
            const SizedBox(width: 3),
            Icon(Icons.expand_more_rounded, size: 14, color: AppColors.muted),
          ],
        ),
      ),
    );
    if (fullWidth) return inner;
    return Align(alignment: Alignment.centerLeft, child: inner);
  }

  /// 返回 null = 用户取消；空串 = 跟随媒体库选择；其余 = 范围值。
  Future<void> _pickWatchScope() async {
    final st = widget.state;
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _WatchScopeSheet(
        views: st.views,
        current: st.watchScopeId,
        followLabel: st.selectedViewId == null ? '全部影片' : '媒体库页当前选择',
      ),
    );
    if (picked == null || !mounted) return;
    await st.setWatchScope(picked.isEmpty ? null : picked);
    if (mounted) {
      showToast(context, '观影数据范围：${st.watchScopeLabel}');
    }
  }

  Widget _monthNav(MonthSummary sum) {
    return Row(
      children: [
        _NavBtn(icon: Icons.chevron_left_rounded, onTap: () => _shiftMonth(-1)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${_month.year} 年 ${_month.month} 月',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
        ),
        if (sum.badge != MonthBadge.none)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: AppColors.secondary.withOpacity(0.20),
              border: Border.all(color: AppColors.secondary.withOpacity(0.55)),
            ),
            child: Text(
              '${monthBadgeIcon(sum.badge)} ${monthBadgeLabel(sum.badge, streak: sum.bestStreak)}',
              style: const TextStyle(fontSize: 10, color: Color(0xFFD8CCFF)),
            ),
          ),
        const SizedBox(width: 8),
        _NavBtn(icon: Icons.chevron_right_rounded, onTap: () => _shiftMonth(1)),
      ],
    );
  }

  Widget _calendarCard(WatchCalendar cal) {
    final first = DateTime(_month.year, _month.month, 1);
    final leading = first.weekday - 1; // 周一开头
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final rows = ((leading + days) / 7).ceil();
    final nowKey = watchDayKey(DateTime.now());

    return Glass(
      radius: 18,
      blur: 20,
      tint: 0.08,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _monthNav(cal.month(_month.year, _month.month)),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final w in const ['一', '二', '三', '四', '五', '六', '日'])
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: TextStyle(
                        fontSize: 10,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var r = 0; r < rows; r++) ...[
            if (r > 0) const SizedBox(height: 4),
            Row(
              children: [
                for (var c = 0; c < 7; c++) ...[
                  if (c > 0) const SizedBox(width: 4),
                  Expanded(
                    child: () {
                      final idx = r * 7 + c;
                      final day = idx - leading + 1;
                      if (day < 1 || day > days) {
                        return const SizedBox(height: 42);
                      }
                      final date = DateTime(_month.year, _month.month, day);
                      return _dayCell(date, cal, nowKey);
                    }(),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '颜色越亮，当天看得越久',
                style: TextStyle(fontSize: 9.5, color: AppColors.muted),
              ),
              const Spacer(),
              LiquidPress(
                radius: 13,
                onTap: _goThisMonth,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: AppColors.w.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Text(
                    '回到本月',
                    style: TextStyle(fontSize: 10, color: AppColors.muted),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayCell(DateTime date, WatchCalendar cal, String nowKey) {
    final key = watchDayKey(date);
    final mins = cal.minutesOn(date);
    final count = cal.countOn(date);
    final has = count > 0;
    final on = _selected != null && watchDayKey(_selected!) == key;
    final today = key == nowKey;
    final intensity = mins <= 0 ? 0.20 : (mins / 180).clamp(0.28, 1.0);

    return LiquidPress(
      radius: 12,
      scale: 0.94,
      onTap: () {
        AppHaptics.light();
        setState(() => _selected = date);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        height: 42,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: has
              ? AppColors.primary.withOpacity(0.10 + 0.32 * intensity)
              : (on ? AppColors.w.withValues(alpha: 0.08) : Colors.transparent),
          border: Border.all(
            color: on
                ? AppColors.accent
                : today
                ? AppColors.w.withValues(alpha: 0.42)
                : AppColors.w.withValues(alpha: 0.07),
            width: on ? 1.4 : 0.8,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${date.day}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: has ? FontWeight.w800 : FontWeight.w500,
                color: has ? Colors.white : AppColors.muted,
              ),
            ),
            const SizedBox(height: 3),
            if (has)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < count.clamp(1, 3); i++) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Container(
                      width: 3.5,
                      height: 3.5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.accent.withOpacity(
                          0.55 + 0.45 * intensity,
                        ),
                      ),
                    ),
                  ],
                ],
              )
            else
              const SizedBox(height: 3.5),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard(MonthSummary sum) {
    return Glass(
      radius: 18,
      blur: 20,
      tint: 0.08,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '月度概览',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _Metric('观看时长', _hours(sum.minutes), AppColors.primary),
              _Metric('观看天数', '${sum.activeDays} 天', AppColors.secondary),
              _Metric('电影', '${sum.movies} 部', AppColors.cyan),
              _Metric('剧集', '${sum.episodes} 集', AppColors.warn),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            sum.isEmpty
                ? '这个月还没有观影记录。选一个有颜色的日子，或翻到上个月的日历看看。'
                : '本月共 ${sum.titles} 部作品 · 最长连续 ${sum.bestStreak} 天 · ${monthBadgeLabel(sum.badge, streak: sum.bestStreak)}',
            style: TextStyle(fontSize: 10.5, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  static String _hours(double minutes) {
    if (minutes < 60) return '${minutes.round()} 分';
    return '${(minutes / 60).toStringAsFixed(1)} 小时';
  }

  Widget _dayCard(WatchCalendar cal) {
    final d = _selected;
    // v2.0.121：同一部片当天看多次合并成一条，避免 IPZZ-037 刷屏。
    final groups = d == null ? const <DayEventGroup>[] : cal.mergedEventsOn(d);
    final title = d == null ? '单日明细' : '${d.month} 月 ${d.day} 日 · 看了什么';
    return Glass(
      radius: 18,
      blur: 20,
      tint: 0.08,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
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
              if (groups.isNotEmpty)
                Text(
                  '${groups.length} 部影片',
                  style: TextStyle(fontSize: 10, color: AppColors.muted),
                ),
            ],
          ),
          const SizedBox(height: 9),
          if (d == null)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  '点日历里的任意一天，看那天看了什么、看到哪里',
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ),
            )
          else if (groups.isEmpty)
            SizedBox(
              height: 240,
              child: EmptyState(
                icon: Icons.event_busy_outlined,
                title: '这天没有观影记录',
                reason: '换一天看看，或者先同步一次服务器上的历史观看记录。',
                primaryLabel: widget.state.watchBackfillDone ? null : '同步历史观看',
                onPrimary: widget.state.watchBackfillDone ? null : _backfill,
              ),
            )
          else
            // v2.0.145：一部一行 → 横向观影胶片，高度与影片数彻底解耦。
            LayoutBuilder(
              builder: (context, box) => _FilmStrip(
                groups: groups,
                availableWidth: box.maxWidth,
                onOpenDetail: (g) => _showFilmDetail(g),
                onOpenAll: () => _showDayAll(groups),
              ),
            ),
        ],
      ),
    );
  }

  /// v2.0.145：点胶片卡片弹出该片完整详情（时长/进度/来源/估算收进弹层）。
  void _showFilmDetail(DayEventGroup group) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _FilmDetailSheet(group: group),
    );
  }

  /// v2.0.145：「查看全部」兜底——复用原 [_EventRow] 的完整紧凑列表。
  void _showDayAll(List<DayEventGroup> groups) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _DayAllSheet(groups: groups),
    );
  }

  Widget _posterWall(List<WatchEvent> events, MonthSummary sum) {
    // v2.0.144：先剔除库外影片（媒体库里找不到条目的事件），不占 12 格。
    final libraryIds = {for (final e in widget.state.items) e.id};
    events = events.where((e) => libraryIds.contains(e.itemId)).toList(growable: false);
    final prefix =
        '${sum.year.toString().padLeft(4, '0')}-${sum.month.toString().padLeft(2, '0')}-';
    // 角标要显示「本月这部片一共看了多久」，不是海报恰好取到的那一条事件
    // 的时长。先在完整月事件上按 itemId 聚合，再挑海报 —— 否则取满 12 张就
    // break，同一部片后续几次观看会被漏算。
    final totals = aggregateMonthWatchMinutes(events, prefix);
    final minutesByItem = totals.minutes;

    // v2.0.132：三处海报墙统一为 4×3 = 12 部，仍是「本月观看次数最多」的前 12 部
    // （用户确认口径）。每个 WatchEvent 是一次 Start/Stop 配对会话 = 看一次，
    // 按 itemId 统计当月会话数降序取前 12；每部保留起播最近的一次作海报代表。
    // 次数相同按聚合时长降序，时长相同按 itemId 稳定排序，避免抖动。
    final counts = <String, int>{};
    final representative = <String, WatchEvent>{};
    for (final e in events) {
      if (!e.date.startsWith(prefix)) continue;
      counts[e.itemId] = (counts[e.itemId] ?? 0) + 1;
      final prev = representative[e.itemId];
      if (prev == null ||
          (e.startAt?.millisecondsSinceEpoch ?? 0) >
              (prev.startAt?.millisecondsSinceEpoch ?? 0)) {
        representative[e.itemId] = e;
      }
    }
    final topIds = counts.keys.toList()..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      if (c != 0) return c;
      final m = (minutesByItem[b] ?? 0).compareTo(minutesByItem[a] ?? 0);
      if (m != 0) return m;
      return a.compareTo(b);
    });
    final posters = <WatchEvent>[
      for (final id in topIds.take(PosterWallCard.maxItems)) representative[id]!,
    ];
    // v2.0.133：三处海报墙角标统一为观看次数（用户确认）。月报此前显示
    // 本月累计时长，现按当月 Start/Stop 会话数（counts，已按 itemId 聚合）显示。
    final items = [
      for (final e in posters)
        PosterWallItem(
          name: e.name,
          posterUrl: e.posterUrl,
          // v2.0.143：次数为主、角标叠加本月累计时长。
          badge: watchBadge(counts[e.itemId] ?? 0, minutesByItem[e.itemId] ?? 0),
          // v2.0.148：拼贴版主块按观看时长取最大值。
          minutes: minutesByItem[e.itemId] ?? 0,
        ),
    ];

    return Glass(
      radius: 18,
      blur: 20,
      tint: 0.08,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '本月海报墙',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 5),
              const ExplainButton(
                title: '本月海报墙 · 统计口径',
                message: kMonthlyExplain,
              ),
              const Spacer(),
              const PosterWallStyleSwitch(),
              const SizedBox(width: 6),
              PosterWallShareButton(
                label: '分享月报',
                onTap: () => _sharePosterWall(sum),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // v2.0.133：用公共整行区块（通栏 + 大屏限宽居中 + 截图边界）；
          // 按钮在卡片上方，点得到时它已绘制。限宽在边界外层，分享图无留白。
          PosterWallSection(
            boundaryKey: _shareKey,
            title: '${sum.year} 年 ${sum.month} 月 · 观影月报',
            subtitle: '${(sum.minutes / 60).toStringAsFixed(1)} 小时 · '
                '${sum.activeDays} 天 · ${sum.titles} 部作品 · '
                '${monthBadgeLabel(sum.badge, streak: sum.bestStreak)}',
            items: items,
            emptyText: '这个月还没有观影记录',
          ),
          const SizedBox(height: 8),
          Text(
            '分享图按当前海报墙生成；海报来自媒体库，未缓存时会显示占位色块。点标题旁 ? 看统计口径。',
            style: TextStyle(fontSize: 9.5, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _footnote() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        '数据从哪来：优先读服务器上的真实播放记录（点了看、看到哪儿）；'
        '没记全的部分再用历史记录补上，这类时长会标「估算」，只看个大概。'
        '切到某个媒体库后只统计这个库；服务器上看过、库里已删除的会显示成「库外影片」。'
        '想看细规则，点「本月海报墙」旁边的 ?。',
        style: TextStyle(fontSize: 10, color: AppColors.muted, height: 1.5),
      ),
    );
  }
}

class _NavBtn extends StatelessWidget {
  const _NavBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LiquidPress(
    radius: 15,
    onTap: onTap,
    child: Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.w.withValues(alpha: 0.18)),
      ),
      child: Icon(icon, size: 17, color: AppColors.ink),
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(height: 3),
        Text(label, style: TextStyle(fontSize: 9.5, color: AppColors.muted)),
      ],
    ),
  );
}

/// v2.0.145：单日明细横向观影胶片。
///
/// 当天 N 部片排成一条可横滑的迷你海报带，卡高恒定（海报 + 片名 + 次数/时长
/// + 细进度条），无论 1 部还是 30 部都只占这一行；末尾「查看全部」格进入原
/// 完整列表兜底。点任意一张弹出 [_FilmDetailSheet] 看时长/进度/来源。
class _FilmStrip extends StatelessWidget {
  const _FilmStrip({
    required this.groups,
    required this.availableWidth,
    required this.onOpenDetail,
    required this.onOpenAll,
  });

  final List<DayEventGroup> groups;
  final double availableWidth;
  final ValueChanged<DayEventGroup> onOpenDetail;
  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context) {
    final visible = filmStripVisibleCount(availableWidth);
    final cardW = filmCardWidth(availableWidth, visible);
    // 海报按 2:3 竖版，宽由可用宽均分得到；整卡高度固定，与 groups.length 无关。
    final posterH = cardW * 1.42;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: posterH + 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.antiAlias,
            itemCount: groups.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: kFilmCardGap),
            itemBuilder: (_, i) {
              if (i == groups.length) {
                return SizedBox(
                  width: cardW,
                  child: LiquidPress(
                    radius: 10,
                    onTap: onOpenAll,
                    child: Container(
                      height: posterH,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.w.withValues(alpha: 0.16),
                        ),
                        color: AppColors.w.withValues(alpha: 0.03),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '查看全部',
                            style: TextStyle(
                              fontSize: 9.5,
                              color: AppColors.primary,
                            ),
                          ),
                          Text(
                            '${groups.length} 部',
                            style: TextStyle(
                              fontSize: 8.5,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }
              return _FilmCard(
                group: groups[i],
                width: cardW,
                posterHeight: posterH,
                index: i + 1,
                onTap: () => onOpenDetail(groups[i]),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '← 横滑看更多 · 点卡片看详情',
          style: TextStyle(fontSize: 9, color: AppColors.muted),
        ),
      ],
    );
  }
}

class _FilmCard extends StatelessWidget {
  const _FilmCard({
    required this.group,
    required this.width,
    required this.posterHeight,
    required this.index,
    required this.onTap,
  });

  final DayEventGroup group;
  final double width;
  final double posterHeight;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final e = group.event;
    final badge = filmStripBadge(e.minutes);
    final meta = group.times > 1 ? '共 ${group.times} 次' : '1 次';
    return SizedBox(
      width: width,
      child: LiquidPress(
        radius: 10,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: width,
                height: posterHeight,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CachedImage(
                        url: e.posterUrl,
                        memWidth: 200,
                        filterQuality: FilterQuality.medium,
                        fallbackLabel: e.name,
                        errorWidget: Container(
                          color: AppColors.secondary.withValues(alpha: 0.22),
                          child: Icon(
                            Icons.movie_outlined,
                            size: 17,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                    ),
                    if (group.times > 1)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(7),
                            color: AppColors.primary.withValues(alpha: 0.92),
                          ),
                          child: Text(
                            '×${group.times}',
                            style: const TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    if (badge.isNotEmpty)
                      Positioned(
                        left: 4,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            color: const Color(0xB3000000),
                          ),
                          child: Text(
                            badge,
                            style: const TextStyle(
                              fontSize: 8.5,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              e.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              meta,
              style: TextStyle(fontSize: 8.5, color: AppColors.muted),
            ),
            const SizedBox(height: 3),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: e.progress.clamp(0.0, 1.0).toDouble(),
                minHeight: 2.5,
                backgroundColor: AppColors.w.withValues(alpha: 0.10),
                valueColor: AlwaysStoppedAnimation(AppColors.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// v2.0.145：点胶片卡弹出的单片详情（原 _EventRow 的完整信息 + 来源/估算）。
class _FilmDetailSheet extends StatelessWidget {
  const _FilmDetailSheet({required this.group});
  final DayEventGroup group;

  @override
  Widget build(BuildContext context) {
    final e = group.event;
    return FractionallySizedBox(
      heightFactor: 0.55,
      child: Glass(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        radius: 22,
        blur: 22,
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    e.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 84,
                    height: 120,
                    child: CachedImage(
                      url: e.posterUrl,
                      memWidth: 240,
                      filterQuality: FilterQuality.medium,
                      fallbackLabel: e.name,
                      errorWidget: Container(
                        color: AppColors.secondary.withValues(alpha: 0.22),
                        child: Icon(
                          Icons.movie_outlined,
                          size: 22,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.isEpisode ? '剧集' : '电影',
                        style: TextStyle(fontSize: 10, color: AppColors.muted),
                      ),
                      const SizedBox(height: 8),
                      _DetailChip(
                        label: group.times > 1
                            ? '当天看了 ${group.times} 次'
                            : '当天看了 1 次',
                      ),
                      const SizedBox(height: 6),
                      if (e.progress >= 0.97)
                        const _DetailChip(label: '已看完')
                      else if (e.progress > 0)
                        _DetailChip(label: '看到 ${(e.progress * 100).round()}%'),
                      const SizedBox(height: 6),
                      if (e.minutes > 0)
                        _DetailChip(label: '累计 ${filmStripBadge(e.minutes)}'),
                      const SizedBox(height: 6),
                      _DetailChip(
                        label: e.isEstimated ? '估算' : watchSourceLabel(e.source),
                        warn: e.isEstimated,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailChip extends StatelessWidget {
  const _DetailChip({required this.label, this.warn = false});
  final String label;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: (warn ? AppColors.warn : AppColors.primary)
            .withValues(alpha: 0.16),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          color: warn ? AppColors.warn : const Color(0xFFA9C4FF),
        ),
      ),
    );
  }
}

/// v2.0.145：「查看全部」兜底弹层——原完整紧凑列表，一条不漏。
class _DayAllSheet extends StatelessWidget {
  const _DayAllSheet({required this.groups});
  final List<DayEventGroup> groups;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      heightFactor: 0.72,
      child: Glass(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        radius: 22,
        blur: 22,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '这天看了什么 · 全部 ${groups.length} 部',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '同一部片当天多次已合并；时长 / 进度 / 来源一目了然。',
              style: TextStyle(fontSize: 10.5, color: AppColors.muted),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                itemCount: groups.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) =>
                    _EventRow(e: groups[i].event, times: groups[i].times),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.e, this.times = 1});
  final WatchEvent e;

  /// v2.0.121：同一部片当天观看次数（合并后 >1）。
  final int times;

  /// v2.0.121：详情行文案。修复旧写法 "看了 3 分钟 · 3 分钟" 的数字重复：
  /// 有进度（看完 / 看到 N%）时只补一次时长，没有进度时才用「看了 N 分钟」
  /// 承载时长；同片合并后附加「共 N 次」。
  String get _eventDetail {
    final parts = <String>[];
    if (e.progress >= 0.97) {
      parts.add('已看完');
    } else if (e.progress > 0) {
      parts.add('看到 ${(e.progress * 100).round()}%');
    }
    final mins = e.minutes.round();
    if (e.minutes > 0) {
      parts.add(mins < 1 ? '看了不足 1 分钟' : '看了 $mins 分钟');
    } else if (parts.isEmpty) {
      parts.add('时长未知');
    }
    if (times > 1) parts.add('共 $times 次');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: AppColors.w.withValues(alpha: 0.045),
        border: Border.all(color: AppColors.w.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: SizedBox(
              width: 34,
              height: 50,
              child: CachedImage(
                url: e.posterUrl,
                memWidth: 200,
                filterQuality: FilterQuality.medium,
                fallbackLabel: e.name,
                errorWidget: Container(
                  color: AppColors.secondary.withOpacity(0.22),
                  child: Icon(
                    Icons.movie_outlined,
                    size: 15,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: e.progress.clamp(0.0, 1.0).toDouble(),
                    minHeight: 3,
                    backgroundColor: AppColors.w.withValues(alpha: 0.10),
                    valueColor: AlwaysStoppedAnimation(AppColors.accent),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _eventDetail,
                  style: TextStyle(fontSize: 10, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: e.isEstimated
                  ? AppColors.warn.withOpacity(0.16)
                  : AppColors.primary.withOpacity(0.16),
            ),
            child: Text(
              e.isEstimated ? '估算' : watchSourceLabel(e.source),
              style: TextStyle(
                fontSize: 9,
                color: e.isEstimated ? AppColors.warn : const Color(0xFFA9C4FF),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 观影数据范围选择面板。刻意不复用媒体库选择器：那边带「最近添加 /
/// 继续观看」两个虚拟库，而数据范围只能是真实库或「全部影片」。
class _WatchScopeSheet extends StatelessWidget {
  const _WatchScopeSheet({
    required this.views,
    required this.current,
    required this.followLabel,
  });

  final List<LibraryView> views;
  final String? current;
  final String followLabel;

  @override
  Widget build(BuildContext context) {
    final options = <(String, String, String, IconData)>[
      (kWatchScopeAll, '全部影片', '当前服务器所有媒体库合并统计', Icons.grid_view_rounded),
      ('', '跟随媒体库选择', followLabel, Icons.link_rounded),
      for (final v in views)
        (v.id, v.name, '只统计这个媒体库的观看记录', Icons.folder_outlined),
    ];
    return FractionallySizedBox(
      heightFactor: 0.62,
      child: Glass(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        radius: 22,
        blur: 22,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '观影数据范围',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: AppColors.ink,
                  ),
                ),
                const Spacer(),
                Text(
                  'v2.0.102',
                  style: TextStyle(fontSize: 10, color: AppColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '服务器与媒体库分别隔离；切范围后日历、月报、概览一起变。',
              style: TextStyle(fontSize: 10.5, color: AppColors.muted),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                itemCount: options.length,
                separatorBuilder: (_, __) => const SizedBox(height: 7),
                itemBuilder: (_, i) {
                  final (value, title, desc, icon) = options[i];
                  final selected = value.isEmpty
                      ? current == null
                      : current == value;
                  return LiquidPress(
                    radius: 13,
                    onTap: () => Navigator.pop(context, value),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        color: AppColors.w.withValues(
                          alpha: selected ? 0.12 : 0.05,
                        ),
                        border: Border.all(
                          color: selected
                              ? AppColors.primary.withValues(alpha: 0.5)
                              : AppColors.w.withValues(alpha: 0.10),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            icon,
                            size: 18,
                            color: selected
                                ? AppColors.accent
                                : AppColors.muted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                                Text(
                                  desc,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (selected)
                            Icon(
                              Icons.check_circle_rounded,
                              size: 17,
                              color: AppColors.accent,
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SyncCard extends StatelessWidget {
  const _SyncCard({required this.busy, required this.onSync});
  final bool busy;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 18,
    blur: 20,
    tint: 0.08,
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '同步以前看过的片子',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          '首次可同步最近一年服务器标记为「已看」的记录，按片长估算观看时长，'
          '并在日历里标注「估算」。已经存在的本机记录不会被覆盖。',
          style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.5),
        ),
        const SizedBox(height: 10),
        LiquidPress(
          radius: 14,
          onTap: busy ? null : onSync,
          child: Container(
            height: 36,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: AppColors.ctaGradient,
            ),
            child: Center(
              child: busy
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      '同步最近一年',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
            ),
          ),
        ),
      ],
    ),
  );
}
