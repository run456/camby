import 'package:camby/app_state.dart';
import 'package:camby/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// v2.0.135：本机播放次数补写服务器——「只增不减」候选筛选守卫。
void main() {
  MediaItem _mk(String id, {required int playCount}) => MediaItem(
    id: id,
    name: '片$id',
    overview: '',
    colors: const [Color(0xFF101820), Color(0xFF203040)],
    type: MediaType.movie,
    userPlayCount: playCount,
  );

  test('只挑「本机 > 服务器」的条目，服务器更高/相等一律跳过', () {
    // a：本机 12 > 服务器 1  → 候选
    // b：本机 3 < 服务器 8   → 跳过（绝不写低）
    // c：本机 5 = 服务器 5   → 跳过
    final items = [
      _mk('a', playCount: 1),
      _mk('b', playCount: 8),
      _mk('c', playCount: 5),
    ];
    final local = {'a': 12, 'b': 3, 'c': 5};
    final pending = AppState.resolveSyncCandidates(local, items);
    expect(pending.map((e) => e.key).toList(), ['a']);
    expect(pending.first.value, 12, reason: '写本机值即 max');
  });

  test('库中已不存在的条目（本机仍留次数）跳过', () {
    final items = [_mk('a', playCount: 0)];
    final pending = AppState.resolveSyncCandidates(
      {'a': 4, 'deleted': 9},
      items,
    );
    expect(pending.map((e) => e.key).toList(), ['a']);
    expect(pending, isNot(contains(contains('deleted'))));
  });

  test('本机次数 <= 0 的条目跳过', () {
    final items = [_mk('a', playCount: 0), _mk('b', playCount: 0)];
    final pending = AppState.resolveSyncCandidates(
      {'a': 0, 'b': -2, 'c': 3},
      items,
    );
    expect(pending, isEmpty, reason: 'c 不在库中，a/b 次数非正');
  });

  test('无候选时返回空，避免无谓的服务器写请求', () {
    final items = [_mk('a', playCount: 10), _mk('b', playCount: 3)];
    expect(AppState.resolveSyncCandidates({'a': 2, 'b': 3}, items), isEmpty);
  });
}
