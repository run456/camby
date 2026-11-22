import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// v2.0.122：收藏夹封面「横向拼接缩略图 + 细描边 + 无倒影」的守卫。
///
/// 沿革：
///  - v1.7.63 三张真实海报扇形扑克；v2.0.118 恢复扇形并修掉裁切；
///  - v2.0.120 用户反馈扇形「文字与封面距离太大、效果不好」，参考图改为
///    多张海报横向拼成宽幅缩略图 + 底部倒影 + 标题紧贴；
///  - v2.0.122 用户反馈「不需要阴影倒影，有描边框就好，文字贴合预览图」，
///    去掉镜像倒影与渐隐遮罩，改细描边压在封面上，标题进一步贴紧封面；
///    封面取自当前收藏夹成员（coverCandidates），成员变动即自动刷新。
void main() {
  final src = File('lib/pages/favorites_page.dart').readAsStringSync();

  String stackSegment() {
    final idx = src.indexOf('class _StackTile');
    expect(idx, greaterThanOrEqualTo(0), reason: '找不到 _StackTile');
    final end = src.indexOf('Widget get _placeholder', idx);
    expect(end, greaterThan(idx), reason: '找不到 _StackTile 结束位置');
    return src.substring(idx, end);
  }

  test('v2.0.124：固定 3 格宽幅拼接缩略图 + 格间分隔线 + 细描边、无倒影', () {
    final seg = stackSegment();
    expect(seg.contains('_posterStrip('), isTrue, reason: '必须有横向拼接函数');
    // v2.0.124：参考图一——每张卡固定 3 格，不再随实际影片数变成 1/2/3 条。
    expect(seg.contains('List<MediaItem?>.generate(3,'), isTrue,
        reason: '固定 3 格，不足占位、超出取前 4');
    expect(seg.contains('Container(width: 1,'), isTrue,
        reason: '格间 1px 亮色分隔线');
    expect(seg.contains('alpha: 0.42'), isTrue, reason: '分隔线强度');
    expect(seg.contains('Expanded('), isTrue, reason: '海报等宽平分整条宽度');
    expect(seg.contains('fit: BoxFit.cover'), isTrue,
        reason: '窄条里用 cover 取海报中段，形成拼贴切片');
    // 描边单独叠一层压在封面上（不要倒影、不要投影/阴影）。
    expect(seg.contains('Border.all('), isTrue, reason: '圆角细描边');
    expect(seg.contains('alpha: 0.24'), isTrue, reason: '描边强度');
    expect(seg.contains('Matrix4.diagonal3Values(1, -1, 1)'), isFalse,
        reason: 'v2.0.122 去掉镜像倒影');
    expect(seg.contains('Opacity('), isFalse, reason: '倒影透明度层已移除');
    expect(seg.contains('boxShadow'), isFalse, reason: '不要投影/阴影');
    // v2.0.123：封面纵向撑满内容区，不再中间一条上下留黑。
    expect(seg.contains('CrossAxisAlignment.stretch'), isTrue,
        reason: '封面须 stretch 撑满 imgH，填充卡片内容区');
  });

  test('拼接图高度是宽幅横条（无倒影加高），标题紧贴（距离小）', () {
    final seg = stackSegment();
    expect(seg.contains('imgH = w * 0.62'), isTrue,
        reason: '主图是 1.6:1 宽幅，不再是 2:3 竖版');
    expect(seg.contains('height: imgH,'), isTrue, reason: '卡片高度就是主图高，不含倒影');
    expect(seg.contains('reflectionH'), isFalse, reason: '倒影高度已移除');
    expect(seg.contains('const SizedBox(height: 5)'), isTrue,
        reason: '标题与缩略图距离收紧到 5px');
    expect(seg.contains('const SizedBox(height: 1)'), isTrue,
        reason: '标题两行距离 1px');
  });

  test('v2.0.122：新建收藏夹卡与收藏夹同款缩略图样式', () {
    final idx = src.indexOf('class _NewFolderTile');
    expect(idx, greaterThanOrEqualTo(0));
    final end = src.indexOf('class _ActorTile', idx);
    final seg = src.substring(idx, end > 0 ? end : idx + 2500);
    expect(seg.contains('ColorFiltered('), isTrue, reason: '封面置灰作预览');
    expect(seg.contains('ColorFilter.matrix'), isTrue);
    expect(seg.contains('Icons.add_rounded'), isTrue, reason: '中间加号新建入口');
    expect(seg.contains('Border.all('), isTrue, reason: '圆角细描边');
    expect(seg.contains('_stripFrom('), isTrue, reason: '同款拼接缩略图');
    expect(seg.contains('List<MediaItem?>.generate(3,'), isTrue,
        reason: '新建卡同款固定 3 格');
    expect(seg.contains('Container(width: 1,'), isTrue,
        reason: '新建卡同款格间分隔线');
    expect(seg.contains('imgH = w * 0.62'), isTrue, reason: '同款宽幅比例');
    // 旧虚线框实现不得残留。
    expect(seg.contains('_DashedRRectPainter'), isFalse);
    expect(seg.contains('FractionallySizedBox'), isFalse);
    expect(seg.contains('heightFactor: 0.85'), isFalse);
  });

  test('封面来自当前收藏夹成员，成员变动自动刷新', () {
    // 网格里用 coverCandidates 动态取 4 张；AppState 变动会 rebuild。
    expect(src.contains('covers: widget.state.coverCandidates(f, 3)'), isTrue,
        reason: '缩略图必须取自当前收藏夹成员，才会随增删自动刷新');
    final state = File('lib/app_state.dart').readAsStringSync();
    final idx = state.indexOf('List<MediaItem> coverCandidates(');
    expect(idx, greaterThanOrEqualTo(0));
    expect(state.substring(idx, idx + 400).contains('f.itemIds.reversed'), isTrue,
        reason: '按加入顺序取最新海报');
  });

  test('扇形扑克旧实现已移除', () {
    expect(src.contains('_pokerLayer('), isFalse, reason: '不得再残留扇形扑克');
    expect(src.contains('Transform.rotate('), isFalse,
        reason: '封面区不再旋转');
    expect(src.contains('const scale = 0.82'), isFalse);
    expect(src.contains('maxDepth'), isFalse);
    expect(src.contains('depth % covers.length'), isFalse);
  });

  test('收藏夹改 2 列网格，不再无限横滑', () {
    expect(src.contains("ValueKey('folder-grid')"), isTrue);
    expect(src.contains("ValueKey('folder-rail')"), isFalse);
    expect(src.contains('_kMaxFolderTiles'), isTrue);
    expect(src.contains('final cols = context.isTablet ? 3 : 2;'), isTrue);
    expect(src.contains('folders.take(_kMaxFolderTiles - 2)'), isTrue);
    expect(src.contains('查看全部收藏夹'), isTrue);
  });

  test('「管理」弹窗整行点进收藏夹，… 才进重命名 / 删除', () {
    final idx = src.indexOf('void _folderMenu(');
    expect(idx, greaterThan(0));
    final end = src.indexOf('Widget _folderLeading(', idx);
    expect(end, greaterThan(idx));
    final seg = src.substring(idx, end);
    expect(seg.contains('isScrollControlled: true'), isTrue);
    expect(seg.contains('点开即进入'), isTrue);
    expect(seg.contains("_openFolder(f.id, f.name)"), isTrue);
    expect(seg.contains("_openFolder(null, '全部收藏')"), isTrue);
    expect(seg.contains('IconButton('), isTrue, reason: '… 独立成按钮');
    expect(seg.contains('_manageFolder(f)'), isTrue);
    expect(seg.contains('ListView('), isTrue, reason: '夹子多时弹窗可滚动');
  });
}
