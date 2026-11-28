// 统计口径「?」说明按钮（v2.0.131）
//
// 观影月报 / 年度偏好影片标题行共用：一个圆形问号，点开走全站同款
// [showAppDialog] 玻璃弹窗，文案由调用方传入（本月 / 全年口径各自一份）。
import 'package:flutter/material.dart';

import '../theme.dart';
import 'glass_sheet.dart';

/// 标题行的圆形「?」按钮：点击弹出统计口径说明。
class ExplainButton extends StatelessWidget {
  const ExplainButton({
    super.key,
    required this.title,
    required this.message,
    this.color,
  });

  final String title;
  final String message;

  /// 问号与边框颜色。深色卡上可传 [Colors.white] 提亮。
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.w.withValues(alpha: 0.45);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showAppDialog<void>(
        context: context,
        title: title,
        message: message,
        actions: const [AppDialogAction(label: '知道了')],
      ),
      child: SizedBox(
        width: 20,
        height: 20,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: c, width: 1),
          ),
          child: Text(
            '?',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              height: 1,
              leadingDistribution: TextLeadingDistribution.even,
              fontWeight: FontWeight.w800,
              color: c,
            ),
          ),
        ),
      ),
    );
  }
}

/// 观影月报 / 日历的通俗口径说明。
const String kMonthlyExplain = '''一张海报就是你在服务器上的一次播放记录：点开一部片、看了一会儿、退出，算「看了一次」。

· 看了多久：按这次播放的开始和结束时间算，暂停的时间不算。
· 看了几部：同一部片这个月不管看几次，月报里只算「1 部」。
· 角标看次数+时长：海报右上角显示「X次·N分」——次数为主，后面附上这部片这个月累计看了多久；时长读不到时只显示次数（与另两处偏好影片口径统一）。
· 海报挑哪些：先按这个月看的次数排，次数相同时看累计时长，取前 12 部。
· 库外影片：服务器上看过、但现在媒体库里找不到的片子，会按片Id补一张海报；实在取不到才用占位色块。
· 只看当前范围：切到某个媒体库后，日历和月报就只统计这个库里的观看。''';

/// 年度偏好影片的通俗口径说明。
const String kYearTopExplain = '''年度偏好影片按「今年看的次数」从多到少排，取前 12 部，排版与本月海报墙一致（4 列 × 3 行）。

· 次数怎么算：每部片今年每看完一次播放就记一次，同一片多次观看会累加。
· 角标看次数+时长：海报右上角显示「X次·N分」——次数为主，后面附上今年累计看了多久；时长读不到时只显示次数。只看得到最后观看日期的历史记录也算一次。
· 去重口径：同一部片全年只占一个位置，按片名归堆；不同版本算不同片。
· 只看当前范围：切到某个媒体库后，年报只统计这个库里的观看。''';
