// 观影年报视图（v2.0.130）
//
// 与观影月报同源：数据来自 AppState.watchEvents（三级口径：活动日志 → 已看
// 历史估算 → 本机记录），聚合窗口扩到整年。统计口径见 watch_history.dart
// 的 YearSummary / WatchCalendar.year()。整体可一键分享成 PNG。
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../layout.dart';
import '../models.dart';
import '../theme.dart';
import '../watch_history.dart';
import '../widgets/explain_button.dart';
import '../widgets/liquid_press.dart';
import '../widgets/poster_wall_card.dart';
import '../widgets/tablet_row.dart';

/// 观影年报：年度总览 + 月度热力 + 年度偏好影片 + 徽章墙，可分享。
class YearReportView extends StatefulWidget {
  const YearReportView({super.key, required this.state, this.header});

  final AppState state;

  /// 由 StatsPage 传入的共用 header（标题 + 同步 + 分段 tab），作为滚动流
  /// 第一个 item，与内容一起整体滚动，保持与其他 tab 一致的手感。
  final Widget? header;

  @override
  State<YearReportView> createState() => _YearReportViewState();
}

class _YearReportViewState extends State<YearReportView> {
  late int _year;
  final GlobalKey _shareKey = GlobalKey();
  final GlobalKey _topShareKey = GlobalKey();
  bool _busy = false;
  bool _topBusy = false;

  @override
  void initState() {
    super.initState();
    _year = DateTime.now().year;
  }

  static String _hours(double minutes) {
    final h = minutes / 60.0;
    return h >= 10 ? '${h.round()}' : h.toStringAsFixed(1);
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    await sharePosterWallImage(
      context,
      boundaryKey: _shareKey,
      fileName: 'camby-$_year-观影年报.png',
      subject: '$_year 年 · 我的观影年报',
    );
    if (mounted) setState(() => _busy = false);
  }

  /// 年度偏好影片单独分享：与月报海报墙同一张深色卡、同一套 PNG 参数。
  Future<void> _shareTop() async {
    if (_topBusy) return;
    setState(() => _topBusy = true);
    await sharePosterWallImage(
      context,
      boundaryKey: _topShareKey,
      fileName: 'camby-$_year-年度偏好影片-top12.png',
      subject: '$_year 年 · 我的年度偏好影片 TOP 12',
    );
    if (mounted) setState(() => _topBusy = false);
  }

  Future<void> _pickYear() async {
    final nowYear = DateTime.now().year;
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('选择年份'),
        children: [
          for (var y = nowYear; y >= nowYear - 10; y--)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, y),
              child: Text('$y 年${y == nowYear ? '（今年）' : ''}'),
            ),
        ],
      ),
    );
    if (picked != null && picked != _year && mounted) {
      setState(() => _year = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = context.isTablet;
    final top = MediaQuery.of(context).padding.top;
    final hpad = wide ? 24.0 : 14.0;
    final events = widget.state.watchEvents;
    final cal = WatchCalendar(events);
    final sum = cal.year(_year);

    // 年度偏好影片：在全年事件上按 itemId 聚合次数，次数为主、时长为辅排序。
    // v2.0.143：角标叠加时长；v2.0.141：用排除预告片后的事件流，与偏好影片 /
    // 月报海报墙口径一致；概览 / 日历仍用全量 events（预告片确实看过，只是不参与偏好排名）。
    final yearPrefix = '$_year-';
    // v2.0.144：先剔除库外影片（_items 里找不到条目的事件），不占 12 格。
    final libraryIds = {for (final e in widget.state.items) e.id};
    final inLibrary = widget.state.countableWatchEvents
        .where((e) => libraryIds.contains(e.itemId))
        .toList(growable: false);
    final stats = aggregateWatchStats(inLibrary, yearPrefix);
    final counts = stats.counts;
    final minutes = stats.minutes;
    // 事件已按 scope 过滤，用全量 items 反查避免库内影片被误标库外。
    final byId = {for (final e in widget.state.items) e.id: e};
    final names = <String, String>{
      for (final e in widget.state.items) e.id: e.name,
      ...widget.state.activityItemNames,
    };
    final ranked = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        final byMin = (minutes[b.key] ?? 0).compareTo(minutes[a.key] ?? 0);
        if (byMin != 0) return byMin;
        return a.key.compareTo(b.key);
      });
    final tops = <(MediaItem?, String, int, double, String?)>[];
    for (final e in ranked.take(PosterWallCard.maxItems)) {
      tops.add((
        byId[e.key],
        names[e.key] ?? '库外影片',
        e.value,
        minutes[e.key] ?? 0,
        // v2.0.143：库外影片用 itemId 反查拼出的海报兜底。
        byId[e.key]?.posterUrl ?? widget.state.activityItemPosters[e.key],
      ));
    }

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.header != null) ...[
          widget.header!,
          const SizedBox(height: 14),
        ],
        // 年份选择 + 分享
        Row(
          children: [
            LiquidPress(
              onTap: _pickYear,
              radius: 12,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: AppColors.w.withValues(alpha: 0.06),
                  border: Border.all(color: AppColors.w.withValues(alpha: 0.12)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.calendar_view_month_outlined,
                        size: 15, color: AppColors.accent),
                    const SizedBox(width: 7),
                    Text('$_year 年',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 4),
                    Icon(Icons.expand_more_rounded,
                        size: 15, color: AppColors.muted),
                  ],
                ),
              ),
            ),
            const Spacer(),
            LiquidPress(
              onTap: _busy ? null : _share,
              radius: 12,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: AppColors.ctaGradient,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _busy
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.ios_share_rounded,
                            size: 14, color: Colors.white),
                    const SizedBox(width: 6),
                    const Text('分享年报',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        // 被分享的整张卡片
          RepaintBoundary(
            key: _shareKey,
            child: _YearCard(
              sum: sum,
              tops: tops,
              topSharing: _topBusy,
              topBoundaryKey: _topShareKey,
              onShareTop: _shareTop,
            ),
          ),
        const SizedBox(height: 12),
        Text(
          '数据从哪来：优先读服务器上的真实播放记录，没记全的用历史记录补上（这类时长标「估算」）。'
          '一部片看多次会累计时长，但「去重作品」只算 1 部；只看当前媒体库范围。'
          '想看细规则，点「年度偏好影片」旁边的 ?。',
          style: TextStyle(fontSize: 10, color: AppColors.muted),
        ),
      ],
    );

    // v2.0.131：页面背景由 StatsPage 统一提供（与观影日历 / 数据洞察同一层
    // _LiquidBackground + 遮罩），年报不再自己画一套静态渐变，三 tab 观感一致。
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kTabletContentMaxWidth),
        child: ListView(
          padding:
              EdgeInsets.fromLTRB(hpad, top + 10, hpad, kFloatingNavInset),
          children: [content],
        ),
      ),
    );
  }
}

class _YearCard extends StatelessWidget {
  const _YearCard({
    required this.sum,
    required this.tops,
    required this.topSharing,
    required this.topBoundaryKey,
    required this.onShareTop,
  });

  final YearSummary sum;
  final List<(MediaItem?, String, int, double, String?)> tops;
  final bool topSharing;
  final GlobalKey topBoundaryKey;
  final VoidCallback onShareTop;

  @override
  Widget build(BuildContext context) {
    final wide = context.isTablet;
    final months = <Widget>[];
    var maxMin = 1.0;
    for (final m in sum.monthlyMinutes) {
      if (m > maxMin) maxMin = m;
    }
    for (var i = 0; i < 12; i++) {
      final ratio = sum.monthlyMinutes[i] / maxMin;
      months.add(
        Expanded(
          child: Tooltip(
            message: '${i + 1} 月 · ${sum.monthlyTitles[i]} 部 · ${_YearReportViewState._hours(sum.monthlyMinutes[i])} 小时',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${i + 1}',
                    style: TextStyle(fontSize: 9, color: AppColors.muted)),
                const SizedBox(height: 4),
                Container(
                  // v2.0.131：左右留白，避免 12 根柱子挤在一起连成一片。
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  height: 8 + 56 * ratio,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    gradient: ratio > 0
                        ? AppColors.ctaGradient
                        : null,
                    color: ratio <= 0 ? AppColors.w.withValues(alpha: 0.06) : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final hero = Glass(
      radius: 20,
      blur: 20,
      tint: 0.10,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${sum.year}',
                  style: const TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1)),
              const SizedBox(width: 8),
              Text('年度观影报告',
                  style: TextStyle(fontSize: 13, color: AppColors.muted)),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _Metric('全年时长', '${_YearReportViewState._hours(sum.minutes)} h',
                  AppColors.primary),
              _Metric('观影天数', '${sum.activeDays} 天', AppColors.secondary),
              _Metric('去重作品', '${sum.titles} 部', AppColors.cyan),
              _Metric('最长连续', '${sum.bestStreak} 天', AppColors.warn),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            sum.isEmpty
                ? '这一年还没有观影记录。'
                : '电影 ${sum.movies} 部 · 剧集 ${sum.episodes} 集 · 最热的月份是 ${sum.topMonth ?? 0} 月',
            style: TextStyle(fontSize: 11, color: AppColors.muted),
          ),
        ],
      ),
    );

    final heat = Glass(
      radius: 18,
      blur: 20,
      tint: 0.08,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('月度热力',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: months),
        ],
      ),
    );

    // v2.0.132：年度偏好影片换成月报同款深色 4×3 卡，角标为观看次数；
    // 除整份年报分享外，这张卡也能单独分享成同款 PNG。
    final topItems = [
      for (final (item, name, count, minutes, posterUrl) in tops)
        PosterWallItem(
          name: name,
          posterUrl: item?.posterUrlFor(320) ?? item?.posterUrl ?? posterUrl,
          // v2.0.143：次数为主、角标叠加时长。
          badge: watchBadge(count, minutes),
        ),
    ];
    final topCard = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('年度偏好影片 TOP',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
            const ExplainButton(
              title: '年度偏好影片 · 统计口径',
              message: kYearTopExplain,
              color: Colors.white,
            ),
            const SizedBox(width: 7),
            const PosterWallStyleSwitch(color: Colors.white),
            const SizedBox(width: 7),
            PosterWallShareButton(
              label: '分享偏好',
              busy: topSharing,
              onTap: onShareTop,
            ),
          ],
        ),
        const SizedBox(height: 10),
        // v2.0.133：公共整行区块（大屏限宽居中 + 截图边界），与月报同款。
        PosterWallSection(
          boundaryKey: topBoundaryKey,
          title: '${sum.year} 年 · 年度偏好影片',
          subtitle: '按今年观看次数排序 · 前 12 部',
          icon: Icons.star_rounded,
          items: topItems,
          emptyText: '暂无年度观影记录',
        ),
      ],
    );

    final badges = Glass(
      radius: 18,
      blur: 20,
      tint: 0.08,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('年度成就',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 12,
            children: [
              _Badge(icon: '✦', label: '连续 ${sum.bestStreak} 天',
                  on: sum.bestStreak >= 7),
              _Badge(icon: '☾', label: '深夜场', on: sum.movies >= 30),
              _Badge(icon: '★', label: '阅片 ${sum.titles} 部',
                  on: sum.titles >= 100),
              _Badge(icon: '◆', label: '马拉松',
                  on: sum.monthlyMinutes.any((m) => m >= 180)),
            ],
          ),
        ],
      ),
    );

    // v2.0.151：第三张信息卡「观影构成」——复用 hero 已有的真实字段
    // （电影/剧集/最热月/观影天数），只为在平板上凑齐三列，不引入新口径。
    final composition = Glass(
      radius: 18,
      blur: 20,
      tint: 0.08,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('观影构成',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          _Metric('电影', '${sum.movies} 部', AppColors.primary),
          const SizedBox(height: 10),
          _Metric('剧集', '${sum.episodes} 集', AppColors.cyan),
          const SizedBox(height: 10),
          _Metric('最热月份', '${sum.topMonth ?? 0} 月', AppColors.warn),
          const SizedBox(height: 10),
          _Metric('观影天数', '${sum.activeDays} 天', AppColors.secondary),
        ],
      ),
    );

    final gap = wide ? 14.0 : 12.0;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        hero,
        SizedBox(height: gap),
        // v2.0.151 平板三列等高：月度热力 / 年度成就 / 观影构成；
        // hero 与年度偏好影片海报墙仍是整行，海报墙高度不牵连其它卡。
        if (wide)
          tripleColumnRow(context, heat, badges, composition)
        else ...[
          heat,
          SizedBox(height: gap),
          badges,
        ],
        SizedBox(height: gap),
        topCard,
      ],
    );

    // v2.0.131：分享图必须自带深色底与品牌落款 —— 这张卡被 RepaintBoundary
    // 单独截成 PNG，不含页面液态背景。旧版是透明 Glass 卡，分享出去发白、
    // 没头没尾；这里加深色渐变底 + 顶部标题 + 底部落款，与月报分享卡同款。
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF16223C), Color(0xFF0B1120)],
        ),
        border: Border.all(color: AppColors.w.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.calendar_view_month_outlined,
                  size: 15, color: AppColors.accent),
              const SizedBox(width: 7),
              const Text(
                '观影年报 · 我的年度记录',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 12),
          body,
          const SizedBox(height: 12),
          const Text(
            'Camby · 我的观影日历',
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 9.5, color: Color(0xFF9FB0CC)),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label, required this.on});
  final String icon;
  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: on ? 1 : 0.35,
        child: SizedBox(
          width: 74,
          child: Column(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: on
                      ? AppColors.ctaGradient
                      : null,
                  color: on ? null : AppColors.w.withValues(alpha: 0.08),
                ),
                alignment: Alignment.center,
                child: Text(icon,
                    style: const TextStyle(fontSize: 22, color: Colors.white)),
              ),
              const SizedBox(height: 6),
              Text(label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10, color: AppColors.muted)),
            ],
          ),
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
                  fontSize: 18, fontWeight: FontWeight.w800, color: color),
            ),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(fontSize: 10, color: AppColors.muted)),
          ],
        ),
      );
}
