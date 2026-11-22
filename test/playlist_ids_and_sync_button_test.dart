// 守卫测试（v1.7.66）：
// 1. Emby 播放列表 API 的 `Ids` 必须是逗号分隔字符串（v1.7.65 传 JSON 数组被
//    服务端 400 拒绝且静默吞掉，导致收藏夹映射到播放列表全部失败）；
// 2. 收藏页标题行必须有「与服务器同步」按钮；
// 3. 封面堆叠必须贴底对齐（收紧标题与封面间距）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final clientSrc = File('lib/emby_client.dart').readAsStringSync();
  final pageSrc = File('lib/pages/favorites_page.dart').readAsStringSync();

  group('Playlist Ids 序列化（v1.7.66 回归守卫）', () {
    final createIdx = clientSrc.indexOf('Future<String?> createPlaylist');
    final addIdx = clientSrc.indexOf('Future<bool> addToPlaylist');

    test('createPlaylist 必须用 join(\',\') 序列化 Ids', () {
      expect(createIdx, greaterThanOrEqualTo(0));
      final seg = clientSrc.substring(createIdx, createIdx + 1600);
      expect(
        seg.contains("'Ids'] = itemIds.join(',')"),
        isTrue,
        reason: "Ids 应为逗号分隔字符串：body['Ids'] = itemIds.join(',')",
      );
      expect(
        seg.contains("'Ids': itemIds,"),
        isFalse,
        reason: '禁止把 Ids 作为 JSON 数组发送（Emby 400）',
      );
    });

    test('addToPlaylist 必须用 join(\',\') 序列化 Ids', () {
      expect(addIdx, greaterThan(createIdx));
      final seg = clientSrc.substring(addIdx, addIdx + 900);
      expect(seg.contains("itemIds.join(',')"), isTrue);
      expect(seg.contains("'Ids': itemIds}"), isFalse);
    });

    test('空列表时不得发送 Ids 字段', () {
      final seg = clientSrc.substring(createIdx, createIdx + 1600);
      expect(seg.contains('if (itemIds.isNotEmpty)'), isTrue);
    });
  });

  group('收藏页同步入口与布局（v1.7.66）', () {
    test('v2.0.107：标题行必须有上传/下载双按钮（取代旧的单向同步按钮）', () {
      expect(pageSrc.contains('class _SyncButtons'), isTrue);
      expect(pageSrc.contains('_SyncButtons(state: state)'), isTrue);
      expect(pageSrc.contains("ValueKey('fav-upload')"), isTrue);
      expect(pageSrc.contains("ValueKey('fav-download')"), isTrue);
      expect(pageSrc.contains('class _SyncButton '), isFalse);
    });

    test('上传/下载各自调用对应入口，且先问覆盖/合并', () {
      final idx = pageSrc.indexOf('class _SyncButtons');
      final seg = pageSrc.substring(idx);
      expect(seg.contains('uploadFoldersToServer('), isTrue);
      expect(seg.contains('downloadFoldersFromServer('), isTrue);
      expect(seg.contains("'覆盖'"), isTrue);
      expect(seg.contains("'合并'"), isTrue);
      expect(seg.contains('showToast'), isTrue);
    });

    test('v2.0.120：封面改宽幅拼接缩略图，扇形扑克旧实现全部移除', () {
      // 旧的整张 cover + 二次裁切实现（_layer）不得复辟
      expect(
        pageSrc.contains('Widget _layer(int depth'),
        isFalse,
        reason: '旧 _layer 会互相遮挡并二次裁切封面',
      );
      final idx = pageSrc.indexOf('class _StackTile');
      expect(idx, greaterThanOrEqualTo(0));
      final end = pageSrc.indexOf('Widget get _placeholder', idx);
      final seg = pageSrc.substring(idx, end);
      // 拼接缩略图：v2.0.124 固定 3 格等宽并排 + 格间分隔线，cover 取中段。
      expect(seg.contains('_posterStrip('), isTrue);
      expect(seg.contains('List<MediaItem?>.generate(3,'), isTrue,
          reason: '固定 3 格，不随影片数变化');
      expect(seg.contains('Container(width: 1,'), isTrue,
          reason: '格间分隔线');
      expect(seg.contains('BoxFit.cover'), isTrue);
      expect(seg.contains('Expanded('), isTrue);
      // v2.0.122：去掉倒影，改细描边
      expect(seg.contains('Matrix4.diagonal3Values(1, -1, 1)'), isFalse,
          reason: '倒影已移除');
      expect(seg.contains('Border.all('), isTrue, reason: '细描边');
      // 扇形扑克旧实现不得残留
      expect(seg.contains('_pokerLayer('), isFalse);
      expect(seg.contains('Transform.rotate('), isFalse);
      expect(seg.contains('BoxFit.contain'), isFalse);
    });

    test('v2.0.122：新建收藏夹卡与收藏夹同款缩略图卡（非虚线框）', () {
      final newIdx = pageSrc.indexOf('class _NewFolderTile');
      final seg = pageSrc.substring(newIdx);
      final m = RegExp(r'width: (\d+),\s*\n\s*height: \d+,').firstMatch(seg);
      expect(m, isNotNull);
      expect(int.parse(m!.group(1)!), 40, reason: '中间加号按钮 40 尺寸');
      expect(seg.contains('ColorFiltered('), isTrue, reason: '置灰封面预览');
      expect(seg.contains('_stripFrom('), isTrue, reason: '同款拼接缩略图');
      expect(seg.contains('Icons.add_rounded'), isTrue);
      expect(
        seg.contains('FractionallySizedBox'),
        isFalse,
        reason: '旧虚线框已移除',
      );
      expect(seg.contains('heightFactor: 0.85'), isFalse);
    });
  });
}
