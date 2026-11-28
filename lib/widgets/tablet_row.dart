// 平板「数据」tab 统一布局行组件（v2.0.104）
//
// 背景：数据洞察页（stats_page）与观影日历页（watch_calendar_page）此前各用
// 一套互不相同、彼此错位的分栏逻辑——洞察页把卡片左右交替塞进两条独立流式
// Column，日历页手写 Row + 两列 Column，列高都由数据决定，结果同行卡片底边
// 与下一张起点必然错位。用户明确选择「等宽双列 · 按行对齐 · 等高拉伸填满」。
//
// 本文件提供两个子页共用的唯一排布原语 [equalHeightRow] 与两个共享常量，
// 保证两页在平板（≥840dp）上视觉一致；手机端两页仍走各自单列，不受影响。

import 'package:flutter/material.dart';

/// 平板双栏列间距（两个子页共用）。
const double kTabletColumnGap = 14.0;

/// 底部悬浮导航留白：页面 ListView 的 padding.bottom 统一引用此值。
///
/// 导航条位于 `MediaQuery.padding.bottom + 20`、高 `AppNav.barHeight=56`，
/// 合计约 76dp；150 留出充足呼吸空间，深/浅色、全面屏/非全面屏都不遮挡。
const double kFloatingNavInset = 150.0;

/// 一行两卡：等宽、顶部对齐、等高拉伸填满。
///
/// [IntrinsicHeight] 先把整行高度定为两张卡中较高者，[Row] 的
/// `CrossAxisAlignment.stretch` 再把较矮的一张拉到同高。两张卡各占一个
/// [Expanded]，宽度始终相等。行数有界、且作为列表项懒构造时才 build，
/// 额外一次 intrinsic 测量的开销可接受；不使用 GridView/shrinkWrap/
/// crossAxisCount，不触 `tools/perf_audit.py` 任何红线。
///
/// [left]/[right] 若为 `null`，该侧仍占位（空 [SizedBox.expand]），保证另一半
/// 不会被拉满整行——奇数尾卡需要这种"半幅留白"行为。
Widget equalHeightRow(
  BuildContext context,
  Widget? left,
  Widget? right, {
  double gap = kTabletColumnGap,
}) {
  return IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: left ?? const SizedBox.expand()),
        SizedBox(width: gap),
        Expanded(child: right ?? const SizedBox.expand()),
      ],
    ),
  );
}

/// v2.0.130 平板重排：比例分栏 + 各卡自然高度（不强制拉伸填满）。
///
/// 与 [equalHeightRow] 的区别：
///  · 列宽按 [leftFlex]:[rightFlex] 比例（如 7:5、6:6），不再固定 1:1；
///  · `crossAxisAlignment.start` + IntrinsicHeight 只把行高定到「较高那张卡」，
///    较矮的卡按自身内容高度显示、顶部对齐，不再被拉伸出大片空白。
/// IntrinsicHeight 仍给子卡一个受限的最大高度，避免卡内 Expanded 失去边界。
/// 仅平板分支调用，手机端不受影响。
Widget proportionalRow(
  BuildContext context,
  Widget? left,
  Widget? right, {
  int leftFlex = 1,
  int rightFlex = 1,
  double gap = kTabletColumnGap,
}) {
  return IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: leftFlex, child: left ?? const SizedBox.shrink()),
        SizedBox(width: gap),
        Expanded(flex: rightFlex, child: right ?? const SizedBox.shrink()),
      ],
    ),
  );
}

/// v2.0.151 平板「数据」tab 三列等高布局行组件。
///
/// 背景：用户反馈双列（两卡一行）在 1194+dp 横屏上每张卡被拉到 ~500dp 宽、
/// 内容却只占半屏，浪费横向空间；改为 4+4+4 三列，一屏看三块信息。
/// 同时明确要求「三个卡片在一起时每个卡片高度固定/保持一致」——
/// 仍用 [IntrinsicHeight] + Row(stretch) 让同行三卡等高，视觉上高度一致。
///
/// 三张卡各占一个等宽 [Expanded]；不足三张时缺席的列用 [SizedBox.expand]
/// 占位，保证另外的列不会被拉满整行（奇数尾卡保持 1/3 宽）。
/// 仅平板分支调用，手机端不受影响。
Widget tripleColumnRow(
  BuildContext context,
  Widget? first,
  Widget? second,
  Widget? third, {
  double gap = kTabletColumnGap,
}) {
  return IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: first ?? const SizedBox.expand()),
        SizedBox(width: gap),
        Expanded(child: second ?? const SizedBox.expand()),
        SizedBox(width: gap),
        Expanded(child: third ?? const SizedBox.expand()),
      ],
    ),
  );
}

/// 平板内容区最大宽度（居中）。宽屏上卡片不再被拉到 1600+dp 那么扁。
const double kTabletContentMaxWidth = 1240.0;
