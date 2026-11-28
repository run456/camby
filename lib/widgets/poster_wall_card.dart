// 公共海报墙卡片（v2.0.132）
//
// 以「观影月报 · 本月海报墙」的深色分享卡为唯一视觉基准：深色渐变底、
// 标题 + 副标题、4 列 × 3 行海报、右上角角标、底部渐变片名、品牌落款。
// 月报、洞察页偏好影片、年报年度偏好影片三处共用这一份实现，避免样式漂移。
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';
import '../ugreen_resource.dart';
import 'cached_image.dart';
import 'glass_toast.dart';
import 'liquid_press.dart';

/// v2.0.141：大屏（平板）上海报墙卡片的最大宽度。
///
/// 手机端屏宽远小于该值，等于不限制。v2.0.133 起平板限宽 720 居中，但那样
/// 6 列海报会被压得太窄；v2.0.141 平板卡片改为 6×2 后把上限放宽到 1160，
/// 让每列海报有足够宽度，又不至于在超大屏上无限拉伸。分享图截的是
/// RepaintBoundary 内的卡片本身（不含两侧留白），不受此宽度影响。
const double kPosterWallWideMaxWidth = 1160.0;

/// 判定「大屏走 6×2」的断点，与 layout.dart 的 kTabletBreakpoint 一致。
/// 抽成常量供 [PosterWallCard] 与 [PosterWallSection] 共用，避免两处漂移。
const double kPosterWallTabletBreakpoint = 840.0;

/// 一张海报的数据。角标文字由调用方决定（v2.0.133 起三处统一为观看次数），
/// 但角标的位置、配色、字体与片名叠加全部由 [PosterWallCard] 统一渲染。
class PosterWallItem {
  const PosterWallItem({
    required this.name,
    required this.posterUrl,
    required this.badge,
    this.minutes = 0,
  });

  final String name;
  final String? posterUrl;
  final String badge;

  /// v2.0.148：本月/本年观看时长（分钟）。拼贴版主块按它取最大值，
  /// 网格版不用。角标仍用 [badge]（次数为主·时长为辅），口径不变。
  final double minutes;
}

/// v2.0.148：海报墙展示样式。三处共用同一个持久化开关。
enum PosterWallStyle { grid, mosaic }

/// v2.0.148：三处海报墙共用的样式开关（持久化）。
///
/// 模仿 [AppHaptics] 的静态门面：main() 启动时 [load] 一次读进内存，
/// 点开关时 [set] 立即通知监听者并写回磁盘。三处页面都通过
/// [PosterWallSection] 间接监听 [_style]，因此一处切换三处同步生效，
/// 分享图也跟随当前样式生成。读写都做静默兜底，插件不可用时不影响业务。
class PosterWallStyleStore {
  PosterWallStyleStore._();

  static final ValueNotifier<PosterWallStyle> _style =
      ValueNotifier<PosterWallStyle>(PosterWallStyle.grid);

  static ValueListenable<PosterWallStyle> get listenable => _style;
  static PosterWallStyle get style => _style.value;

  static const String _prefKey = 'set_poster_wall_style';

  /// 在 main() 启动补丁里 await 一次，把上次的选择读进内存。
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _style.value =
          prefs.getString(_prefKey) == 'mosaic'
              ? PosterWallStyle.mosaic
              : PosterWallStyle.grid;
    } catch (_) {
      // 测试宿主 / 插件未注册：保持默认网格，不影响启动。
    }
  }

  /// 开关点击时调用：立即生效 + 持久化。写失败不影响内存值。
  static Future<void> set(PosterWallStyle value) async {
    _style.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, value.name);
    } catch (_) {
      // 持久化失败不该让开关点不动，内存值已经生效。
    }
  }
}

/// v2.0.148：拼贴版主块（左侧全高）的索引——取观看时长最高的一部。
/// 时长相同则取传入顺序靠前者（三处调用方都已按次数降序，等价于次数高优先）。
/// 抽成纯函数便于单测。
int mosaicLeadIndex(List<PosterWallItem> items) {
  if (items.isEmpty) return -1;
  var best = 0;
  for (var i = 1; i < items.length; i++) {
    if (items[i].minutes > items[best].minutes) best = i;
  }
  return best;
}

/// v2.0.148：拼贴版的重新排序——主块（时长最高）提到最前，其余保持原顺序。
List<PosterWallItem> mosaicOrdered(List<PosterWallItem> items) {
  final lead = mosaicLeadIndex(items);
  if (lead <= 0) return List.unmodifiable(items);
  final out = <PosterWallItem>[items[lead]];
  for (var i = 0; i < items.length; i++) {
    if (i != lead) out.add(items[i]);
  }
  return List.unmodifiable(out);
}

/// v2.0.148：拼贴版可展示的海报数（主块1+中块2+小块7），第 11 部起并入聚合块。
const int mosaicVisiblePosters = 10;

/// 月报同款深色海报墙卡。固定 4×3 = 12 部，不足时留占位但不改变列数。
class PosterWallCard extends StatelessWidget {
  const PosterWallCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.items,
    this.emptyText = '暂无观影记录',
    this.icon = Icons.calendar_month_outlined,
    this.style = PosterWallStyle.grid,
  });

  final String title;
  final String subtitle;
  final List<PosterWallItem> items;
  final String emptyText;
  final IconData icon;
  final PosterWallStyle style;

  /// 手机端列数（4×3）。平板由 [tabletColumns] 覆盖，总条目数不变。
  static const int columns = 4;
  static const int rows = 3;

  /// v2.0.141：平板（逻辑宽 ≥ 840dp）改为 6 列 × 2 行，一行能多放海报，
  /// 总数仍是 12 部，三处数据源与「前 12 部」口径不变。
  static const int tabletColumns = 6;
  static const int maxItems = columns * rows;
  static const double tileAspectRatio = 0.68;
  static const double tileRadius = 7;

  /// 按屏宽取实际列数：平板 6、手机 4。抽成纯函数便于单测。
  static int columnsForWidth(double width) =>
      width >= kPosterWallTabletBreakpoint ? tabletColumns : columns;

  /// v2.0.142：海报内存解码宽度（磁盘仍保留 maxWidth=1200 原图给分享用）。
  ///
  /// 分享图按 pixelRatio=3 光栅化：平板每列约 183dp×3≈550px、手机每列约
  /// 85dp×3≈255px。原先固定 1200px + high 采样，12 张图就吃掉近 100MB 解码
  /// 内存，低内存平板偶发 GC 抖动 / 未响应。按列数取「够分享用」的上限，
  /// 内存降到原来的 1/4，分享清晰度不变。纯函数便于单测。
  static int decodeWidthForColumns(int cols) => cols >= 6 ? 600 : 480;

  @override
  Widget build(BuildContext context) {
    final cols = columnsForWidth(MediaQuery.sizeOf(context).width);
    final shown = items.take(maxItems).toList(growable: false);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        // 浅色主题下也保持深色：分享出去的图片不跟着系统主题发白。
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF16223C), Color(0xFF0B1120)],
        ),
        border: Border.all(color: AppColors.w.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: AppColors.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: Color(0xFF9FB0CC)),
          ),
          const SizedBox(height: 12),
          if (shown.isEmpty)
            Container(
              height: 96,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: AppColors.w.withValues(alpha: 0.05),
              ),
              child: Text(
                emptyText,
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            )
          else if (style == PosterWallStyle.mosaic)
            _mosaicWall(shown, cols)
          else
            for (var row = 0; row < (shown.length / cols).ceil(); row++) ...[
              if (row > 0) const SizedBox(height: 7),
              Row(
                children: [
                  for (var c = 0; c < cols; c++) ...[
                    if (c > 0) const SizedBox(width: 7),
                    Expanded(
                      child: () {
                        final idx = row * cols + c;
                        if (idx >= shown.length) {
                          return const AspectRatio(
                            aspectRatio: tileAspectRatio,
                            child: SizedBox.shrink(),
                          );
                        }
                        return AspectRatio(
                          aspectRatio: tileAspectRatio,
                          child: _posterTile(shown[idx], cols),
                        );
                      }(),
                    ),
                  ],
                ],
              ),
            ],
          const SizedBox(height: 10),
          const Text(
            'Camby · 我的观影日历',
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 9, color: Color(0xFF9FB0CC)),
          ),
        ],
      ),
    );
  }

  /// v2.0.148：拼贴版海报墙。
  ///
  /// 6 列 × 4 行等分画面：
  ///  - 主块①：左侧 2 列 × 4 行全高，时长最高（由 [mosaicOrdered] 排到首位）；
  ///  - ②③：右上各 2 列 × 2 行；
  ///  - 右下 4 列 × 2 行：④–⑩ 共 7 个小块 + 1 个「其余 N 部」聚合块。
  /// 块间仅留 3px 缝、近乎无圆角，贴参考图的「整张画面」观感。
  /// 用 AspectRatio 固定整体比例，配合 Expanded(flex) 按格数分配，不依赖像素。
  Widget _mosaicWall(List<PosterWallItem> shown, int cols) {
    final ordered = mosaicOrdered(shown);
    // 主块 + ②③ + 7 小块 = 10 张，其余并入聚合块
    final posters = ordered.take(mosaicVisiblePosters).toList(growable: false);
    final restCount = shown.length - posters.length;
    final gap = 3.0;

    // v2.0.148：主块最大、②③常规、右下小块收小，贴近参考图的层级观感。
    Widget cell(PosterWallItem item, {double scale = 1.0}) =>
        _posterTile(item, cols, radius: 2, fontScale: scale);

    // v2.0.149：主块槽位约 0.33 宽高比，远瘦于竖版海报（约 0.67），
    // cover 会把海报左右各裁掉约 1/4。主块改用完整海报 + 暗化模糊底衬，
    // 既展示完整封面又不留空洞；其余块比例接近海报，仍用 cover。
    Widget? lead() =>
        posters.isNotEmpty ? _leadTile(posters[0], cols) : null;
    Widget? mid(int i) => i < posters.length ? cell(posters[i]) : null;
    Widget? small(int i) =>
        i < posters.length ? cell(posters[i], scale: 0.85) : null;

    // 右下 4 列 × 2 行 = 8 格：④–⑩(7) + 聚合(1)
    final bottom = <Widget>[];
    for (var i = 3; i < 10; i++) {
      final t = small(i);
      bottom.add(
        Expanded(
          child: t ??
              Container(
                color: AppColors.w.withValues(alpha: 0.05),
              ),
        ),
      );
    }
    bottom.add(
      Expanded(
        child: _restCell(restCount),
      ),
    );

    return AspectRatio(
      aspectRatio: 1.0,
      child: Row(
        children: [
          // 主块：2 列宽，全高
          Expanded(flex: 2, child: lead() ?? const SizedBox.shrink()),
          SizedBox(width: gap),
          // 右侧 4 列
          Expanded(
            flex: 4,
            child: Column(
              children: [
                // 上半：②③ 各 2 列 × 2 行
                Expanded(
                  flex: 2,
                  child: Row(
                    children: [
                      Expanded(child: mid(1) ?? const SizedBox.shrink()),
                      SizedBox(width: gap),
                      Expanded(child: mid(2) ?? const SizedBox.shrink()),
                    ],
                  ),
                ),
                SizedBox(height: gap),
                // 下半：4 列 × 2 行小块 + 聚合
                Expanded(
                  flex: 2,
                  child: Column(
                    children: [
                      Expanded(child: Row(children: _withGaps(bottom.sublist(0, 4), gap))),
                      SizedBox(height: gap),
                      Expanded(child: Row(children: _withGaps(bottom.sublist(4, 8), gap))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 给一行 widget 之间插入等宽间隙（拼贴专用）。
  List<Widget> _withGaps(List<Widget> children, double gap) {
    final out = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) out.add(SizedBox(width: gap));
      out.add(children[i]);
    }
    return out;
  }

  /// 聚合块：「其余 N 部」，无多余条目时显示「更多」。
  Widget _restCell(int restCount) {
    return Container(
      color: const Color(0xFF1B2030),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            restCount > 0 ? '$restCount 部' : '更多',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF9FB0CC),
            ),
          ),
          const Text(
            '其余',
            style: TextStyle(fontSize: 8.5, color: Color(0xFF7C8AA8)),
          ),
        ],
      ),
    );
  }

  Widget _posterTile(
    PosterWallItem item,
    int cols, {
    double? radius,
    double fontScale = 1.0,
  }) {
    // 磁盘仍按 1200px 要图并保留原图（fullResDiskCache），分享放大不糊；
    // v2.0.142：内存解码宽度按列数收紧（平板 600 / 手机 480），12 张图内存
    // 降到原来的约 1/4，解决低内存平板偶发未响应。
    final url = posterUrlAtWidth(item.posterUrl, 1200);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius ?? tileRadius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CachedImage(
            url: url,
            memWidth: decodeWidthForColumns(cols),
            fullResDiskCache: true,
            filterQuality: FilterQuality.medium,
            fallbackLabel: item.name,
            errorWidget: Container(color: const Color(0xFF243352)),
          ),
          _caption(item, fontScale),
        ],
      ),
    );
  }

  /// v2.0.149：拼贴主块。槽位约 0.33 宽高比，竖版海报（约 0.67）用 cover
  /// 会左右大幅裁切。这里改为：
  ///  ① 底层同图 cover + 高斯模糊 + 压暗，填满瘦长槽位；
  ///  ② 上层同图 contain，完整展示海报本体（左右留白透出模糊底衬）；
  ///  ③ 底部片名/角标条（与其它块同款）。
  /// 只多解码一张小尺寸模糊底图（memWidth 减半、不保留磁盘原图），
  /// 且只有主块 1 张，不会重现 v2.0.142 那种 12 张大图爆内存的问题。
  Widget _leadTile(PosterWallItem item, int cols) {
    final url = posterUrlAtWidth(item.posterUrl, 1200);
    final hasPoster = item.posterUrl != null && item.posterUrl!.isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // ① 模糊底衬：同图 cover 填满 + 压暗，让 contain 的留白不空洞。
          if (hasPoster)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: CachedImage(
                url: url,
                memWidth: (decodeWidthForColumns(cols) / 2).round(),
                fullResDiskCache: false,
                filterQuality: FilterQuality.low,
                errorWidget: const SizedBox.shrink(),
              ),
            )
          else
            Container(color: const Color(0xFF243352)),
          // 压暗遮罩，保证上层海报与底部文字的对比度。
          const DecoratedBox(
            decoration: BoxDecoration(color: Color(0x9906080E)),
          ),
          // ② 完整海报本体：contain 不裁切。
          CachedImage(
            url: url,
            memWidth: decodeWidthForColumns(cols),
            fullResDiskCache: true,
            filterQuality: FilterQuality.medium,
            fit: BoxFit.contain,
            fallbackLabel: item.name,
            errorWidget: const SizedBox.shrink(),
          ),
          // ③ 底部片名/角标（主块字体更大）。
          _caption(item, 1.25),
        ],
      ),
    );
  }

  /// v2.0.144：角标移到底部片名区，不再盖住海报画面。
  /// 底部渐变片名条 + 次数/时长角标；三处海报墙同款，分享图同样清爽。
  Widget _caption(PosterWallItem item, double fontScale) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(5, 14, 5, 5),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Color(0xEE06080E)],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item.badge.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                decoration: BoxDecoration(
                  color: const Color(0xCC06080E),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0x33FFFFFF)),
                ),
                child: Text(
                  item.badge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 8 * fontScale,
                    height: 1.1,
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            const SizedBox(height: 3),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 8.5 * fontScale,
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 三处共用的分享按钮：同样位置、同样文案风格、同样 CTA 渐变。
class PosterWallShareButton extends StatelessWidget {
  const PosterWallShareButton({
    super.key,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.icon = Icons.ios_share_rounded,
  });

  final String label;
  final VoidCallback onTap;
  final bool busy;

  /// 图标可替换（默认分享）；v2.0.135 曾供「同步本机次数」按钮复用同款
  /// CTA 样式，v2.0.137 同步按钮移除后默认分享图标仍用此参数，保留兼容。
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return LiquidPress(
      radius: 14,
      onTap: busy ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: AppColors.ctaGradient,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            busy
                ? const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    icon,
                    size: 12,
                    color: Colors.white,
                  ),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// v2.0.148：三处共用的「网格 / 拼贴」样式切换按钮。
///
/// 紧凑图标按钮，和「分享」按钮并排放在标题行右侧。点击切换全局样式，
/// [PosterWallSection] 监听同一个 store，三处海报墙同步重绘。
class PosterWallStyleSwitch extends StatelessWidget {
  const PosterWallStyleSwitch({super.key, this.color});

  /// 图标颜色。年报等深色页可传浅色；不传则用 [AppColors.muted]。
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PosterWallStyle>(
      valueListenable: PosterWallStyleStore.listenable,
      builder: (context, style, _) {
        final isMosaic = style == PosterWallStyle.mosaic;
        return LiquidPress(
          radius: 12,
          onTap: () => PosterWallStyleStore.set(
            isMosaic ? PosterWallStyle.grid : PosterWallStyle.mosaic,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.w.withValues(alpha: 0.22),
              ),
            ),
            child: Icon(
              isMosaic ? Icons.grid_view_rounded : Icons.dashboard_rounded,
              size: 13,
              color: color ?? AppColors.muted,
            ),
          ),
        );
      },
    );
  }
}

/// 把已经挂在屏幕上的海报墙卡按 3 倍光栅化并调用系统分享。
/// 三处共用同一套文件名/清晰度，保证分享出去的 PNG 完全一致。
Future<void> sharePosterWallImage(
  BuildContext context, {
  required GlobalKey boundaryKey,
  required String fileName,
  required String subject,
}) async {
  try {
    final obj = boundaryKey.currentContext?.findRenderObject();
    if (obj is! RenderRepaintBoundary) {
      if (context.mounted) showToast(context, '海报卡还没准备好，稍后再试');
      return;
    }
    final image = await obj.toImage(pixelRatio: 3.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) {
      if (context.mounted) showToast(context, '海报生成失败');
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            data.buffer.asUint8List(),
            name: fileName,
            mimeType: 'image/png',
          ),
        ],
        subject: subject,
      ),
    );
  } catch (e) {
    if (context.mounted) showToast(context, '分享失败：$e');
  }
}

/// v2.0.133：三处海报墙共用的「整行区块」外壳。
///
/// 负责把海报卡在平板通栏整行时**限宽居中**（[kPosterWallWideMaxWidth]），
/// 手机端宽度不足上限等于不限制。结构自内向外：
///   PosterWallCard → RepaintBoundary → Center + ConstrainedBox(限宽)
///
/// 限宽放在 [RepaintBoundary] 外层是关键：分享截图只截到卡片本身，不含
/// 大屏两侧的留白，因此手机与平板分享出的 PNG 完全一致。
class PosterWallSection extends StatelessWidget {
  const PosterWallSection({
    super.key,
    required this.boundaryKey,
    required this.title,
    required this.subtitle,
    required this.items,
    this.emptyText = '暂无观影记录',
    this.icon = Icons.calendar_month_outlined,
  });

  final GlobalKey boundaryKey;
  final String title;
  final String subtitle;
  final List<PosterWallItem> items;
  final String emptyText;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    // v2.0.148：监听共用样式开关，一处切换三处海报墙同步重绘，
    // 分享图（RepaintBoundary 内）也跟着当前样式生成。
    return ValueListenableBuilder<PosterWallStyle>(
      valueListenable: PosterWallStyleStore.listenable,
      builder: (context, style, _) {
        final card = RepaintBoundary(
          key: boundaryKey,
          child: PosterWallCard(
            title: title,
            subtitle: subtitle,
            items: items,
            emptyText: emptyText,
            icon: icon,
            style: style,
          ),
        );
        // 仅平板（逻辑宽 ≥ 840dp）限宽居中；手机端不限制，海报卡通栏铺满。
        // v2.0.141：断点抽成 [kPosterWallTabletBreakpoint]，与卡片列数共用。
        final screenW = MediaQuery.sizeOf(context).width;
        if (screenW < kPosterWallTabletBreakpoint) return card;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kPosterWallWideMaxWidth),
            child: card,
          ),
        );
      },
    );
  }
}
