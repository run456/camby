import 'package:camby/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// v2.0.26：偏好演员并入「完成观看」；v2.0.27：偏好影片改用服务器播放次数（userPlayCount）
void main() {
  MediaItem _mk(
    String id, {
    bool played = false,
    double progress = 0,
    List<CastMember> people = const [],
    MediaType type = MediaType.movie,
    int playCount = 0,
  }) =>
      MediaItem(
        id: id,
        name: '片$id',
        overview: '',
        colors: const [Color(0xFF101820), Color(0xFF203040)],
        type: type,
        userPlayed: played,
        resumeProgress: progress,
        userPlayCount: playCount,
        people: people,
      );

  test('偏好演员：完成观看影片的演员也计入（不再只算继续观看）', () {
    // 「继续观看」影片：进度 0.5，演员 A
    final cont = _mk('c1', progress: 0.5, people: const [CastMember(name: 'A')]);
    // 「完成观看」影片：userPlayed 标记，演员 B
    final done = _mk('d1', played: true, people: const [CastMember(name: 'B')]);
    // 仅进度 0 的影片：演员 C 不应计入
    final none = _mk('n1', progress: 0, people: const [CastMember(name: 'C')]);

    final stats = LibraryStats.compute([cont, done, none]);
    final names = stats.topPeople.map((e) => e['name'] as String).toList();
    expect(names, contains('A'));
    expect(names, contains('B'));
    expect(names, isNot(contains('C')));
  });

  test('偏好影片：按服务器播放次数取前 12 部，且只收电影', () {
    // 12 部电影，播放次数 1..12（4×3 海报墙）
    final movies = List.generate(
      12,
      (i) => _mk('m$i', people: const [CastMember(name: 'X')], playCount: i + 1),
    );
    // 一部剧（非电影）播放 999 次，应当被排除
    final series = _mk(
      's1',
      type: MediaType.series,
      people: const [CastMember(name: 'Y')],
      playCount: 999,
    );
    final items = [...movies, series];

    final stats = LibraryStats.compute(items);

    expect(stats.topMovies.length, 12);
    // 第一名应是播放 12 次的 m11
    expect((stats.topMovies.first['item'] as MediaItem).id, 'm11');
    // 榜内不应出现非电影的 series
    final ids = stats.topMovies.map((e) => (e['item'] as MediaItem).id);
    expect(ids, isNot(contains('s1')));
  });

  test('偏好影片：v2.0.136 有效次数取 max(服务器, 本机)，纯本机观看也有数据', () {
    // m1：服务器 PlayCount=0，本机看过 5 次 → 进榜，按 5 计（修复「只认服务器全空」）
    final localOnly = _mk('m1', playCount: 0);
    // m2：服务器 8 > 本机 3 → 按 8 计
    final both = _mk('m2', playCount: 8);
    // m3：服务器 0 且本机也没看 → 不进榜
    final none = _mk('m3', playCount: 0);
    // m4：本机 12 > 服务器 4 → 按 12 计（手机 ipzz-037 的场景）
    final localWins = _mk('m4', playCount: 4);

    final stats = LibraryStats.compute(
      [localOnly, both, none, localWins],
      {localOnly.id: 5, both.id: 3, localWins.id: 12},
    );

    final byId = {
      for (final e in stats.topMovies) (e['item'] as MediaItem).id: e['count'] as int,
    };
    // 纯本机看过的 m1 进榜（v2.0.134 曾错误地排除它导致全空）
    expect(byId['m1'], 5);
    // 服务器更高的 m2 按 8
    expect(byId['m2'], 8);
    // 本机更高的 m4 按 12
    expect(byId['m4'], 12);
    // 都没看过的 m3 不进榜
    expect(byId, isNot(contains('m3')));
    // 第一名是本机的 m4（12 次）
    expect((stats.topMovies.first['item'] as MediaItem).id, 'm4');
  });

  test('偏好影片：次数相同时按条目 id 稳定排序（手机/平板顺序一致）', () {
    // 3 部都是 5 次，故意乱序传入；榜单应按 id 字典序稳定
    final items = [
      _mk('z', playCount: 5),
      _mk('a', playCount: 5),
      _mk('m', playCount: 5),
    ];
    final stats = LibraryStats.compute(items);
    final ids = stats.topMovies.map((e) => (e['item'] as MediaItem).id).toList();
    expect(ids, ['a', 'm', 'z']);
  });
}
