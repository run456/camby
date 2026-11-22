import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';
import '../widgets/liquid_press.dart';
import '../theme.dart';
import '../layout.dart';
import '../widgets/glass_toast.dart';
import '../widgets/library_index_segment.dart';
import '../widgets/library_picker_sheet.dart';
import '../widgets/media_filter_sheet.dart';
import '../widgets/media_poster.dart';
import '../widgets/empty_state.dart';
import '../widgets/skeleton.dart';
import 'actor_index_page.dart';
import 'favorites_page.dart';
import 'series_index_page.dart';

/// 媒体库：排序与筛选收进「两个入口 + 一个底部抽屉」
///  · 顶栏排序按钮：直接显示当前字段 + 方向箭头
///  · 顶栏漏斗按钮：角标 = 激活筛选数
///  · 抽屉内：排序（5 字段 × 升/降）、分辨率多选、中文字幕开关、导演/制造商
///    多选、标签多选（v2.0.55）
///  · 应用后在媒体库行下方显示摘要条，单条可移除、一键清空
///  · 组内「或」、组间「且」；点「应用」才重算列表（_compute 缓存机制不变）
class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.onOpenDetail,
    required this.state,
    this.onGoSettings,
  });

  /// v2.0.140：viewId 是否发生了「需要清空旧列表重载」的变化。
  ///
  /// 抽成纯函数供 [_LibraryPageState._onStateChanged] 与测试共用，
  /// 保证首页「查看全部」跨入口跳转和库内 chip 切换判定一致。
  /// null 与具体 id 视为不同（首次进入 / 退出到「全部」也要重载）。
  static bool needsViewReload(String? applied, String? current) =>
      applied != current;

  final OpenDetail onOpenDetail;
  final AppState state;

  /// v2.0.64：空态「去连接服务器」的真实跳转（由 main 切到「我的」Tab）。
  final VoidCallback? onGoSettings;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  /// 每个排序字段的默认方向（true = 降序）
  static const _defaultDesc = [true, true, false, true, true];
  static const _resBuckets = ['2160P', '1080P', '720P', '480P', '未知'];

  // v2.0.60：媒体库二级浏览维度；v2.0.68 扩为 4 类（影片 / 演员 / 系列 /
  // 收藏）。默认影片，该分支完全沿用下方原有 CustomScrollView，布局零漂移。
  LibraryIndexTab _indexTab = LibraryIndexTab.movies;

  int _sort = 1; // 默认发行日期
  late List<bool> _desc;

  // 筛选条件（组内或、组间且）
  final Set<String> _resFilters = {};
  bool _cnOnly = false;
  final Set<String> _tagFilters = {};
  // v2.0.55：导演 / 制造商与标签同为「组内或、组间且」
  final Set<String> _directorFilters = {};
  final Set<String> _studioFilters = {};
  // v2.0.57：系列（来自 SeriesName）
  final Set<String> _seriesFilters = {};

  bool _viewLoading = false;
  List<MediaItem>? _viewItems;

  /// v2.0.140：当前 [_viewItems] 对应的 viewId。
  ///
  /// 页面保活（Offstage 不销毁），首页「查看全部 / 最近添加 / 继续观看」
  /// 只改 AppState.selectedViewId 并 notify，不会走本页 [_selectView] 的清空
  /// 重载 —— 旧列表就留着显示成上一个库。这里记下已应用的 id，
  /// [_onStateChanged] 检测到变化即强制清空重载。
  String? _appliedViewId;

  // 缓存：避免每帧对上千条重新排序
  List<MediaItem> _cached = const [];
  String _cacheKey = '';

  @override
  void initState() {
    super.initState();
    _desc = List<bool>.from(_defaultDesc);
    _appliedViewId = widget.state.selectedViewId;
    widget.state.addListener(_onStateChanged);
    _loadView(reset: true);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted) return;
    final vid = widget.state.selectedViewId;
    // v2.0.140：viewId 变了（首页「查看全部」等跨入口跳转只改这个值），
    // 必须像 [_selectView] 那样清空旧列表 + 强制重载，否则保活的页面会
    // 继续显示上一个库的媒体，直到用户手动下拉刷新。
    if (LibraryPage.needsViewReload(_appliedViewId, vid)) {
      _appliedViewId = vid;
      _viewItems = null;
      _cacheKey = '';
      _loadView(reset: true);
    } else {
      _loadView(reset: false);
    }
    setState(() {});
  }

  void _setIndexTab(LibraryIndexTab t) {
    if (_indexTab == t) return;
    setState(() => _indexTab = t);
  }

  Future<void> _loadView({required bool reset}) async {
    final state = widget.state;
    final vid = state.selectedViewId;
    // v2.0.86：虚拟媒体库完全由本地派生列表驱动，零网络请求。
    if (isVirtualViewId(vid)) {
      _viewItems = null;
      return;
    }
    if (vid == null || state.demoMode) {
      _viewItems = null;
      return;
    }
    LibraryView? view;
    for (final v in state.views) {
      if (v.id == vid) view = v;
    }
    if (view == null) {
      _viewItems = null;
      return;
    }
    if (!reset && _viewItems != null) return;
    setState(() => _viewLoading = true);
    try {
      final list = await state.itemsForView(view);
      // v2.0.140：await 期间用户可能又切了库（首页入口 + 库内 chip 连点），
      // 旧请求回来时 viewId 已变，丢弃过期结果，避免把上一库的列表写进来。
      if (!mounted) return;
      if (state.selectedViewId != vid) {
        setState(() => _viewLoading = false);
        return;
      }
      setState(() => _viewItems = list);
    } catch (_) {
      if (!mounted) return;
      if (state.selectedViewId != vid) {
        setState(() => _viewLoading = false);
        return;
      }
      setState(() => _viewItems = null);
    }
    if (mounted) setState(() => _viewLoading = false);
  }

  /// 虚拟库取本地派生列表，不查服务端、不依赖 _viewItems。
  /// v2.0.88 增加「继续观看」：直接展示未看完的条目，而不是打回「全部」。
  List<MediaItem> get _source {
    final vid = widget.state.selectedViewId;
    if (isContinueViewId(vid)) return widget.state.continueWatching;
    if (isRecentViewId(vid)) return widget.state.recentlyAdded;
    return _viewItems ?? widget.state.items;
  }

  /// chip 之间的统一间距（设计稿：8dp）。
  Widget _chipPad(Widget child) =>
      Padding(padding: const EdgeInsets.only(right: 8), child: child);

  /// 一屏最多铺几个真实库 chip（其余仍在「全部媒体库」弹窗里）。
  static const int _kMaxRealChips = 6;

  /// v2.0.103：把真实库平铺成可横滑的 6 个选项。
  ///
  /// 以前只放「当前选中的那一个」真实库，想换库每次都得开弹窗；现在库名
  /// 直接可点。选中项一定留在这一批里（库数 > 6 时替换末位），不会像旧版
  /// 横滑带那样被滑出视野找不着。
  List<Widget> _realChips(AppState state) {
    final all = state.views;
    if (all.isEmpty) return const <Widget>[];
    final sel = state.selectedViewId;
    final picked = all.take(_kMaxRealChips).toList();
    LibraryView? selected;
    for (final v in all) {
      if (v.id == sel) {
        selected = v;
        break;
      }
    }
    if (selected != null) {
      final sid = selected.id;
      if (!picked.any((v) => v.id == sid)) picked[picked.length - 1] = selected;
    }
    return [
      for (final v in picked)
        _chipPad(
          _Chip(
            label: v.name,
            selected: sel == v.id,
            icon: v.collectionType == 'tvshows'
                ? Icons.tv_outlined
                : Icons.movie_outlined,
            onTap: () => _selectView(v.id),
          ),
        ),
    ];
  }

  /// 打开「全部媒体库」2 列分类弹窗（v2.0.97 / v2.0.103 补封面）。
  Future<void> _openLibraryPicker() async {
    final state = widget.state;
    // 先把各库「最近几部」的预览缓存补齐（复用首页那套，带 3s 超时），
    // 弹窗卡片才拿得到真实影片封面；已缓存的库不会重复发请求。
    await state.prewarmViewPreviews();
    if (!mounted) return;
    final posters = <String, List<String>>{
      for (final v in state.views) v.id: state.viewPosterUrls(v.id),
    };
    final counts = <String, int>{
      for (final v in state.views) v.id: state.viewCountFor(v.id),
    };
    final pick = await showLibraryPickerSheet(
      context,
      views: state.views,
      items: state.items,
      selectedId: state.selectedViewId,
      recentCount: state.recentlyAdded.length,
      continueCount: state.continueWatching.length,
      posters: posters,
      counts: counts,
    );
    if (pick == null || !mounted) return;
    _selectView(pick.viewId);
  }

  /// 统一处理「全部 / 最近添加（虚拟）/ 真实 Emby 库」的切换。
  /// 虚拟库默认按入库时间从新到旧，与首页「最近添加」顺序一致。
  void _selectView(String? id) {
    final state = widget.state;
    if (state.selectedViewId == id) return;
    // v2.0.140：清空旧列表 + reset 重载统一交给 _onStateChanged —— setter
    // 会同步通知它，且它检测 applied != 新 id 就会清空并强制重载。
    // 这里只调整虚拟库排序偏好，不碰 _viewItems / _appliedViewId。
    state.selectedViewId = id;
    if (isVirtualViewId(id)) {
      _sort = 0;
      _desc = List<bool>.from(_defaultDesc)..[0] = false;
    }
    setState(() {});
  }

  /// 下拉刷新：与首页同一套动作（拉条目 + 视图 + 写缓存），
  /// 用 toast 明确告诉用户同步了多少项
  Future<void> _onRefresh() async {
    final n = await widget.state.refresh();
    if (!mounted) return;
    showToast(context, n >= 0 ? '已同步 $n 项' : '刷新失败，请检查网络或服务器地址');
  }

  // ---------------- 条件管理 ----------------

  void _clearFilters() {
    _resFilters.clear();
    _cnOnly = false;
    _tagFilters.clear();
    _directorFilters.clear();
    _studioFilters.clear();
    _seriesFilters.clear();
  }

  /// 只在筛选/排序/数据变化时重算一次（筛选与排序逻辑统一走 [MediaFilter]）
  List<MediaItem> _compute(String key) {
    if (key == _cacheKey) return _cached;
    _cached = _asFilter.apply(_source);
    _cacheKey = key;
    return _cached;
  }

  // ---------------- 抽屉 ----------------

  /// 把页面状态映射成公共筛选状态（抽屉与顶栏胶囊共用同一份定义）
  MediaFilter get _asFilter => MediaFilter(
    sort: _sort,
    desc: List<bool>.of(_desc),
    res: Set<String>.of(_resFilters),
    cnOnly: _cnOnly,
    tags: Set<String>.of(_tagFilters),
    directors: Set<String>.of(_directorFilters),
    studios: Set<String>.of(_studioFilters),
    series: Set<String>.of(_seriesFilters),
  );

  Future<void> _openSheet() async {
    final result = await showMediaFilterSheet(
      context,
      filter: _asFilter,
      source: _source,
    );
    if (result == null || !mounted) return;
    setState(() {
      _sort = result.sort;
      _desc = List<bool>.of(result.desc);
      _resFilters
        ..clear()
        ..addAll(result.res);
      _cnOnly = result.cnOnly;
      _tagFilters
        ..clear()
        ..addAll(result.tags);
      _directorFilters
        ..clear()
        ..addAll(result.directors);
      _studioFilters
        ..clear()
        ..addAll(result.studios);
      _seriesFilters
        ..clear()
        ..addAll(result.series);
      _cacheKey = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    // v2.0.60 设计稿方案 A：演员 / 系列收进媒体库二级分段；
    // v2.0.68：收藏也并入成为第 4 类，原一级收藏 Tab 换成搜索。
    // 四个索引页各自带标题栏、4 类分段与滚动体，底部导航一个像素都不动。
    if (_indexTab != LibraryIndexTab.movies) {
      if (_indexTab == LibraryIndexTab.favorites) {
        return FavoritesPage(
          state: state,
          onOpenDetail: widget.onOpenDetail,
          onIndexTabChanged: _setIndexTab,
          // 「去连接服务器」仍由 main 切到「我的」Tab。
          onSwitchTab: (_) => widget.onGoSettings?.call(),
        );
      }
      return _indexTab == LibraryIndexTab.actors
          ? ActorIndexPage(
              state: state,
              onOpenDetail: widget.onOpenDetail,
              tab: _indexTab,
              onTabChanged: _setIndexTab,
            )
          : SeriesIndexPage(
              state: state,
              onOpenDetail: widget.onOpenDetail,
              tab: _indexTab,
              onTabChanged: _setIndexTab,
            );
    }
    final wide = context.isTablet;
    final isRecent = isRecentViewId(state.selectedViewId);
    final isContinue = isContinueViewId(state.selectedViewId);
    final isVirtual = isRecent || isContinue;
    final key =
        '${state.selectedViewId}|$_sort|${_desc.join()}|${_resFilters.join()}'
        '|$_cnOnly|${_tagFilters.join()}'
        '|${_directorFilters.join()}|${_studioFilters.join()}|${_seriesFilters.join()}'
        '|${_viewItems?.length ?? -1}|${state.items.length}';
    final list = _compute(key);
    // v2.0.95：绿联把每季登记成独立 Series，媒体库里「同一部剧」会多出多个卡片。
    // 展示层按基名折叠成一条（保留最早季作代表、集数累加），不改动 state.items 原始数据。
    final shown = mergeSiblingSeriesItems(list);
    final top = MediaQuery.of(context).padding.top;

    // 摘要条 chips（灰字标注所属组）
    final summary = <Widget>[];
    for (final r in _resBuckets) {
      if (_resFilters.contains(r)) {
        summary.add(
          _FilterChip(
            '分辨率',
            r,
            () => setState(() {
              _resFilters.remove(r);
              _cacheKey = '';
            }),
          ),
        );
      }
    }
    if (_cnOnly) {
      summary.add(
        _FilterChip(
          '字幕',
          '中文字幕',
          () => setState(() {
            _cnOnly = false;
            _cacheKey = '';
          }),
        ),
      );
    }
    for (final d in _directorFilters.toList()..sort()) {
      summary.add(
        _FilterChip(
          '导演',
          d,
          () => setState(() {
            _directorFilters.remove(d);
            _cacheKey = '';
          }),
        ),
      );
    }
    for (final s in _studioFilters.toList()..sort()) {
      summary.add(
        _FilterChip(
          '制造商',
          s,
          () => setState(() {
            _studioFilters.remove(s);
            _cacheKey = '';
          }),
        ),
      );
    }
    for (final t in _tagFilters.toList()..sort()) {
      summary.add(
        _FilterChip(
          '标签',
          t,
          () => setState(() {
            _tagFilters.remove(t);
            _cacheKey = '';
          }),
        ),
      );
    }
    for (final s in _seriesFilters.toList()..sort()) {
      summary.add(
        _FilterChip(
          '系列',
          s,
          () => setState(() {
            _seriesFilters.remove(s);
            _cacheKey = '';
          }),
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: const Color(0xF2121828),
      onRefresh: _onRefresh,
      child: Container(
        color: AppColors.bg,
        child: CustomScrollView(
          // AlwaysScrollable：条目不足一屏时也能下拉刷新
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  wide ? 24 : 16,
                  top + 12,
                  wide ? 24 : 16,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.grid_view_rounded,
                          size: 20,
                          color: AppColors.ink,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '媒体库',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  color: AppColors.ink,
                                ),
                              ),
                              Text(
                                isVirtual
                                    ? '${isContinue ? '继续观看' : '最近添加'} · 虚拟媒体库 · ${shown.length} 项'
                                    : state.demoMode
                                    ? '演示数据'
                                    : '${state.sourceLabel} · ${shown.length} 项',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.muted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (state.loading || _viewLoading)
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          )
                        else ...[
                          // 排序 + 筛选共用一个入口（公共组件：媒体库 / 演员页 /
                          // 收藏夹三处必须是同一个控件）
                          MediaFilterButton(
                            filter: _asFilter,
                            onTap: _openSheet,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    LibraryIndexSegment(
                      tab: LibraryIndexTab.movies,
                      onChanged: _setIndexTab,
                    ),
                    const SizedBox(height: 12),
                    // 媒体库分组（v2.0.103）：
                    //   「全部 + 2 虚拟 + 最多 6 个真实库（可横滑） + ⊞ 全部媒体库」
                    // 常用库直接可点换库，末尾按钮看总数 / 搜索 / 分类。
                    if (state.views.isNotEmpty || isVirtual)
                      SizedBox(
                        height: 34,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            // 全部
                            _chipPad(
                              _Chip(
                                label: '全部',
                                selected: state.selectedViewId == null,
                                icon: Icons.movie_outlined,
                                onTap: () => _selectView(null),
                              ),
                            ),
                            // 虚拟库 ×2（虚线胶囊，明确区别于服务器库）
                            _chipPad(
                              _VirtualChip(
                                selected: isRecent,
                                onTap: () => _selectView(kRecentViewId),
                              ),
                            ),
                            _chipPad(
                              _VirtualChip(
                                selected: isContinue,
                                label: '继续观看',
                                icon: Icons.play_circle_outline_rounded,
                                color: AppColors.cyan,
                                onTap: () => _selectView(kContinueViewId),
                              ),
                            ),
                            // 真实库：最多 6 个可横滑，选中项一定在这一批里
                            ..._realChips(state),
                            // 更多：打开 2 列分类弹窗（看总数 / 搜索 / 分组）
                            _chipPad(
                              _Chip(
                                label: '全部媒体库',
                                selected: false,
                                icon: Icons.grid_view_rounded,
                                onTap: _openLibraryPicker,
                              ),
                            ),
                          ],
                        ),
                      ),
                    // 摘要条：有激活筛选才出现，单条可移除
                    if (summary.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 26,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            ...summary.map(
                              (w) => Padding(
                                padding: const EdgeInsets.only(right: 7),
                                child: w,
                              ),
                            ),
                            const SizedBox(width: 2),
                            LiquidPress(
                              radius: 13,
                              onTap: () => setState(() {
                                _clearFilters();
                                _cacheKey = '';
                              }),
                              child: Container(
                                height: 26,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(
                                    color: AppColors.w.withValues(alpha: 0.22),
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    '清空',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                  ],
                ),
              ),
            ),
            // v2.0.64：首屏 / 切库先画出「要出现的内容形状」，而不是一个
            // 居中小转圈 + 大片空白。骨架高度固定，不参与滚动路径上的动画。
            if (state.loading || _viewLoading)
              const SliverToBoxAdapter(
                child: SizedBox(height: 470, child: LibrarySkeleton()),
              )
            else if (shown.isEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 370,
                  child: EmptyState(
                    icon: Icons.movie_outlined,
                    title: '该筛选条件下没有条目',
                    reason: _asFilter.activeCount > 0
                        ? '当前 ${_asFilter.activeCount} 个筛选条件组合后没有匹配影片。'
                              '清掉条件就能看到完整媒体库。'
                        : isRecent
                        ? '「最近添加」是 Camby 按入库时间生成的虚拟媒体库，'
                              '同步到影片后这里就会列出全部条目。'
                        : isContinue
                        ? '「继续观看」列出所有没看完的影片与剧集，'
                              '播放任意一部后这里就会出现。'
                        : (state.server == null
                              ? '还没有连接服务器。到「我的 → 我的服务器」添加后即可同步媒体库。'
                              : '服务器暂时没有返回影片，可以下拉刷新重试一次。'),
                    primaryLabel: _asFilter.activeCount > 0
                        ? '清除筛选'
                        : isVirtual
                        ? '刷新媒体库'
                        : (state.server == null ? '去连接服务器' : '刷新媒体库'),
                    onPrimary: () {
                      if (_asFilter.activeCount > 0) {
                        setState(() {
                          _clearFilters();
                          _cacheKey = '';
                        });
                      } else if (isVirtual) {
                        _onRefresh();
                      } else if (state.server == null) {
                        widget.onGoSettings?.call();
                      } else {
                        _onRefresh();
                      }
                    },
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  wide ? 24 : 16,
                  0,
                  wide ? 24 : 16,
                  120,
                ),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: context.mediaGridColumns,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 14,
                    childAspectRatio: 0.55,
                  ),
                  itemCount: shown.length,
                  itemBuilder: (c, i) {
                    final e = shown[i];
                    return PosterCard(
                      item: e,
                      width: double.infinity,
                      heroTag: 'lib-${e.id}',
                      onTap: () =>
                          widget.onOpenDetail(e, heroTag: 'lib-${e.id}'),
                      showProgress: true,
                      showResBadge: true,
                      showCnBadge: true,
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

/// 摘要条中的条件 chip：组名 + 值 + ✕
class _FilterChip extends StatelessWidget {
  const _FilterChip(this.group, this.value, this.onRemove);
  final String group;
  final String value;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return LiquidPress(
      onTap: onRemove,
      radius: 13,
      scale: 0.95,
      semanticLabel: '移除条件 $group $value',
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          color: const Color(0x334F8CFF),
          border: Border.all(color: const Color(0x874F8CFF)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              group,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFA9C4FF).withOpacity(0.55),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              value,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFFA9C4FF),
              ),
            ),
            const SizedBox(width: 5),
            Icon(
              Icons.close_rounded,
              size: 11,
              color: const Color(0xFFA9C4FF).withOpacity(0.7),
            ),
          ],
        ),
      ),
    );
  }
}

/// v2.0.86：虚拟媒体库 chip。紫色虚线 + 时钟图标，和真实 Emby UserView
/// 的实线灰胶囊明确区分；不引入 dotted_border 之类的新依赖，虚线用
/// `Path.computeMetrics()` 自己切段画。
class _VirtualChip extends StatelessWidget {
  _VirtualChip({
    required this.selected,
    required this.onTap,
    this.label = '最近添加',
    this.icon = Icons.schedule_rounded,
    Color? color,
  }) : color = color ?? AppColors.secondary;
  final bool selected;
  final VoidCallback onTap;
  final String label;
  final IconData icon;

  /// v2.0.98：默认色改成构造期解析 —— 调色板不再是编译期常量，
  /// 没法继续写在可选参数的默认值里。
  final Color color;

  @override
  Widget build(BuildContext context) {
    final line = selected ? color : color.withValues(alpha: 0.62);
    return LiquidPress(
      radius: 17,
      scale: 0.95,
      semanticLabel: '$label虚拟媒体库',
      onTap: onTap,
      child: _paint(line),
    );
  }

  Widget _paint(Color line) {
    return CustomPaint(
      painter: _DashedOvalPainter(line),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: selected
              ? color.withValues(alpha: 0.26)
              : color.withValues(alpha: 0.08),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: line),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : color.withOpacity(0.82),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '虚拟',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: line.withOpacity(0.85),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedOvalPainter extends CustomPainter {
  const _DashedOvalPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromLTRBR(
          0.8,
          0.8,
          size.width - 0.8,
          size.height - 0.8,
          Radius.circular(size.height / 2),
        ),
      );
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.1
      ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
        d += 7;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOvalPainter old) => old.color != color;
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return LiquidPress(
      radius: 17,
      scale: 0.95,
      semanticLabel: label,
      onTap: onTap,
      child: _paint(),
    );
  }

  Widget _paint() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: selected
            ? LinearGradient(colors: [AppColors.primary, AppColors.secondary])
            : null,
        color: selected ? null : AppColors.w.withValues(alpha: 0.07),
        border: Border.all(
          color: selected
              ? Colors.transparent
              : AppColors.w.withValues(alpha: 0.12),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 12,
              color: selected ? Colors.white : AppColors.muted,
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}
