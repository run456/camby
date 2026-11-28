// v2.0.147 回归：活动日志补名分批查询 —— 超过 50 部不同影片也能补全片名/海报。
import 'dart:io';

import 'package:camby/emby_client.dart';
import 'package:flutter_test/flutter_test.dart';

String src(String rel) => File(rel).readAsStringSync();

void main() {
  group('chunkIds 分批', () {
    test('按大小切分且保持顺序，末批不足也保留', () {
      expect(chunkIds(List.generate(120, (i) => i), 50).map((b) => b.length),
          [50, 50, 20]);
      expect(chunkIds([1, 2, 3], 50), [[1, 2, 3]]);
      expect(chunkIds([], 50), isEmpty);
      expect(chunkIds([1, 2, 3], 0), isEmpty);
    });

    test('120 个 id 拼回去仍是原序列，无丢失无重复', () {
      final ids = List.generate(120, (i) => 'id$i');
      final flat = chunkIds(ids, 50).expand((b) => b).toList();
      expect(flat, ids);
    });
  });

  group('itemNamesByIds 分批实现守卫', () {
    final s = src('lib/emby_client.dart');
    test('不再使用 take(50) 截断，改为遍历 chunkIds 批次', () {
      final body = s.substring(
        s.indexOf('Future<Map<String, String>> itemNamesByIds'),
        s.indexOf('/// 播放报告', s.indexOf('Future<Map<String, String>> itemNamesByIds')),
      );
      expect(body.contains('ids.take(50)'), isFalse);
      expect(body.contains('chunkIds(ids, 50)'), isTrue);
      expect(body.contains("'Ids': batch.join(',')"), isTrue);
      expect(body.contains("batch.length"), isTrue);
    });
  });
}
