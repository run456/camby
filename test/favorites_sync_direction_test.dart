import 'dart:io';

import 'package:camby/app_state.dart';
import 'package:camby/emby_client.dart';
import 'package:camby/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// v2.0.105：收藏同步拆成「上传 / 下载」两个显式方向，各自可选
/// 「覆盖 / 合并」。本文件锁住四种组合的语义，防止再出现「平板旧数据
/// 反向覆盖手机新数据」的串台。
class _FakeServer extends EmbyServer {
  _FakeServer()
    : super(
        host: 'h',
        port: 80,
        secure: false,
        username: 'u',
        password: 'p',
        kind: ServerKind.emby,
      );

  final List<String> createdNames = [];
  final List<(String, List<String>)> createdWithIds = [];
  final Map<String, String> renamed = {};
  final List<(String, List<String>)> added = [];
  final List<(String, List<String>)> removed = [];
  final List<String> deleted = [];
  List<ServerPlaylist> playlists = const [];

  @override
  Future<String?> createPlaylist(String name, List<String> ids) async {
    createdNames.add(name);
    createdWithIds.add((name, List<String>.from(ids)));
    return 'pl_$name';
  }

  @override
  Future<String?> renamePlaylist(
    String id,
    String name, {
    List<String>? itemIds,
  }) async {
    renamed[id] = name;
    return id;
  }

  @override
  Future<bool> addToPlaylist(String id, List<String> ids) async {
    added.add((id, List<String>.from(ids)));
    return true;
  }

  @override
  Future<bool> removeFromPlaylist(String id, List<String> ids) async {
    removed.add((id, List<String>.from(ids)));
    return true;
  }

  @override
  Future<bool> deletePlaylist(String id) async {
    deleted.add(id);
    return true;
  }

  @override
  Future<List<ServerPlaylist>> listPlaylists() async => playlists;
}

AppState _state(_FakeServer s, List<FavoriteFolder> folders) {
  AppState.disablePersistence = true;
  final st = AppState();
  st.installTestServer(s, 's1', folders);
  return st;
}

bool _addedContains(_FakeServer s, String pid, String item) =>
    s.added.any((e) => e.$1 == pid && e.$2.contains(item));

bool _removedContains(_FakeServer s, String pid, String item) =>
    s.removed.any((e) => e.$1 == pid && e.$2.contains(item));

void main() {
  group('下载（服务端 → 本地）', () {
    test('覆盖：名称与片单都以服务端为准，本机独有夹被移除，跨服夹保留', () async {
      final s = _FakeServer()
        ..playlists = [ServerPlaylist('p1', '云端', ['m1', 'm2'])];
      final st = _state(s, [
        FavoriteFolder(
          id: 'fLocal',
          name: '本机独有',
          itemIds: ['x'],
          serverId: 's1',
        ), // 未上云
        FavoriteFolder(
          id: 'fSame',
          name: '旧名',
          itemIds: ['m1', 'm9'],
          serverId: 's1',
          playlistId: 'p1',
        ),
        FavoriteFolder(
          id: 'fOther',
          name: '别服夹',
          itemIds: ['o'],
          serverId: 's2',
          playlistId: 'pOther',
        ),
      ]);
      final n = await st.downloadFoldersFromServer(overwrite: true);
      expect(n, 1, reason: '当前服务器只剩服务端那一个夹');
      final f = st.folders.firstWhere((e) => e.playlistId == 'p1');
      expect(f.name, '云端');
      expect(f.itemIds, ['m1', 'm2'], reason: '覆盖 = 服务端快照，本机多出的 m9 被移除');
      expect(st.folders.any((e) => e.id == 'fLocal'), isFalse);
      expect(
        st.folders.any((e) => e.id == 'fOther'),
        isTrue,
        reason: '其它服务器的收藏夹不受影响',
      );
    });

    test('合并：两端取并集，本机未上云的夹也保留', () async {
      final s = _FakeServer()
        ..playlists = [ServerPlaylist('p1', '云端', ['m1', 'm2'])];
      final st = _state(s, [
        FavoriteFolder(
          id: 'fLocal',
          name: '本机独有',
          itemIds: ['x'],
          serverId: 's1',
        ),
        FavoriteFolder(
          id: 'fSame',
          name: '旧名',
          itemIds: ['m1', 'm9'],
          serverId: 's1',
          playlistId: 'p1',
        ),
      ]);
      await st.downloadFoldersFromServer(overwrite: false);
      final f = st.folders.firstWhere((e) => e.playlistId == 'p1');
      expect(f.itemIds, containsAll(<String>['m1', 'm2', 'm9']));
      expect(st.folders.any((e) => e.id == 'fLocal'), isTrue);
    });

    test('下载绝不写回服务端（无 create/rename/add/remove/delete）', () async {
      final s = _FakeServer()
        ..playlists = [ServerPlaylist('p1', '云端', ['m1'])];
      final st = _state(s, [
        FavoriteFolder(
          id: 'f1',
          name: '本机',
          itemIds: ['m1', 'm9'],
          serverId: 's1',
          playlistId: 'p1',
        ),
      ]);
      await st.downloadFoldersFromServer(overwrite: true);
      expect(s.createdNames, isEmpty);
      expect(s.renamed, isEmpty);
      expect(s.added, isEmpty);
      expect(s.removed, isEmpty);
      expect(s.deleted, isEmpty);
    });
  });

  group('上传（本地 → 服务端）', () {
    test('覆盖：服务端以本机为准，删旧夹重建 + 删多余夹（v2.0.128 根治重复）', () async {
      final s = _FakeServer()
        ..playlists = [
          ServerPlaylist('p1', '云端旧名', ['m1', 'm3']),
          ServerPlaylist('pOther', '别设备', ['z']),
        ];
      final st = _state(s, [
        FavoriteFolder(
          id: 'f1',
          name: '本机名',
          itemIds: ['m1', 'm2'],
          serverId: 's1',
          playlistId: 'p1',
        ),
      ]);
      await st.uploadFoldersToServer(overwrite: true);
      // v2.0.128：覆盖走「删旧夹 + 按本机片单重建」，不再增量 rename/add/remove
      expect(s.deleted, contains('p1'), reason: '覆盖先删旧播放列表');
      expect(s.deleted, contains('pOther'), reason: '覆盖会删服务端独有的夹');
      expect(s.renamed, isEmpty, reason: '覆盖不再走改名');
      expect(s.added, isEmpty, reason: '覆盖不再走增量追加（重复累积的根因）');
      expect(s.removed, isEmpty, reason: '覆盖不再走增量移片');
      final rebuilt = s.createdWithIds.where((e) => e.$1 == '本机名').toList();
      expect(rebuilt, hasLength(1), reason: '用本机片单重建一次');
      expect(rebuilt.single.$2, ['m1', 'm2'], reason: '新片单严格等于本机片单、无重复');
      expect(st.folders.length, 1);
      expect(st.folders.single.playlistId, 'pl_本机名', reason: 'playlistId 换绑到重建后的新夹');
      expect(st.folders.single.itemIds, ['m1', 'm2']);
    });

    test('覆盖：重复上传不再累积重复影片（每次都重建为新片单）', () async {
      // 模拟用户反复点「覆盖上传」：旧实现每次把本机片单追加一遍，
      // 服务器片单会从 [m1,m2] → [m1,m2,m1,m2] → ...；重建实现恒等于本机片单。
      final s = _FakeServer()
        ..playlists = [ServerPlaylist('p1', '教师', ['m1', 'm2', 'm1', 'm2', 'm1'])];
      final st = _state(s, [
        FavoriteFolder(
          id: 'f1',
          name: '教师',
          itemIds: ['m1', 'm2'],
          serverId: 's1',
          playlistId: 'p1',
        ),
      ]);
      await st.uploadFoldersToServer(overwrite: true);
      // 第一次：删掉含重复的旧夹，重建为干净的 [m1,m2]
      final first = s.createdWithIds.where((e) => e.$1 == '教师').toList();
      expect(first.single.$2, ['m1', 'm2']);
      expect(_addedContains(s, 'p1', 'm1'), isFalse, reason: '绝不增量追加');

      // 第二次：即便远端 mock 仍是脏数据，重建结果依旧干净、不累积
      await st.uploadFoldersToServer(overwrite: true);
      final all = s.createdWithIds.where((e) => e.$1 == '教师').toList();
      expect(all, hasLength(2));
      for (final c in all) {
        expect(c.$2, ['m1', 'm2'], reason: '每次重建片单都严格等于本机，不重复');
      }
    });

    test('合并：保留服务端独有夹与影片，并把它们带回本机', () async {
      final s = _FakeServer()
        ..playlists = [
          ServerPlaylist('p1', '云端旧名', ['m1', 'm3']),
          ServerPlaylist('pOther', '别设备', ['z']),
        ];
      final st = _state(s, [
        FavoriteFolder(
          id: 'f1',
          name: '本机名',
          itemIds: ['m1', 'm2'],
          serverId: 's1',
          playlistId: 'p1',
        ),
      ]);
      await st.uploadFoldersToServer(overwrite: false);
      expect(_addedContains(s, 'p1', 'm2'), isTrue);
      expect(_removedContains(s, 'p1', 'm3'), isFalse, reason: '合并不删服务端影片');
      expect(s.deleted, isNot(contains('pOther')), reason: '合并不删服务端独有的夹');
      final f = st.folders.firstWhere((e) => e.playlistId == 'p1');
      expect(f.itemIds, containsAll(<String>['m1', 'm2', 'm3']));
      expect(
        st.folders.any((e) => e.playlistId == 'pOther' && e.name == '别设备'),
        isTrue,
        reason: '服务端独有的夹被拉回本机',
      );
    });
  });

  group('入口与 UI 守卫', () {
    test('连接服务器与设置页恢复都只走下行，不再自动上行覆盖', () {
      final app = File('lib/app_state.dart').readAsStringSync();
      final connectAt = app.indexOf('Future<bool> connect(');
      final seg = app.substring(connectAt, connectAt + 6000);
      expect(
        seg.contains('downloadFoldersFromServer(overwrite: false)'),
        isTrue,
        reason: '连接时只能下行合并',
      );
      expect(
        seg.contains('await syncFoldersFromServer()'),
        isFalse,
        reason: '禁止连接时触发旧的上行覆盖',
      );
      final settings = File('lib/pages/settings_page.dart').readAsStringSync();
      expect(
        settings.contains('downloadFoldersFromServer(overwrite: false)'),
        isTrue,
      );
    });

    test('v2.0.128：覆盖上传走删旧夹重建，不再增量追加（根治重复累积）', () {
      final app = File('lib/app_state.dart').readAsStringSync();
      // 覆盖分支用 deletePlaylist + createPlaylist 重建
      expect(app.contains('if (overwrite) {'), isTrue);
      final at = app.indexOf('// v2.0.128 —— 覆盖模式');
      expect(at, greaterThan(0), reason: '覆盖重建逻辑存在');
      final mergeAt = app.indexOf('// 合并模式：保留两端各自的影片', at);
      final seg = app.substring(at, mergeAt);
      expect(seg.contains('await s.deletePlaylist(pid)'), isTrue,
          reason: '覆盖先删旧夹');
      expect(seg.contains('await s.createPlaylist(f.name, f.itemIds)'), isTrue,
          reason: '覆盖用本机片单一次性重建');
      expect(seg.contains('return f.copyWith(playlistId: newPid, pendingSync: false)'), isTrue,
          reason: 'playlistId 换绑新夹');
      // 覆盖分支内不得再有增量 addToPlaylist（重复累积的根因）
      expect(seg.contains('addToPlaylist'), isFalse,
          reason: '覆盖重建段内禁止增量追加');
    });

    test('收藏页提供上传/下载双按钮与覆盖/合并选项', () {
      final src = File('lib/pages/favorites_page.dart').readAsStringSync();
      expect(src.contains("ValueKey('fav-upload')"), isTrue);
      expect(src.contains("ValueKey('fav-download')"), isTrue);
      expect(src.contains("title: '覆盖'"), isTrue);
      expect(src.contains("title: '合并'"), isTrue);
      expect(src.contains('uploadFoldersToServer('), isTrue);
      expect(src.contains('downloadFoldersFromServer('), isTrue);
      expect(src.contains('class _SyncButton '), isFalse);
    });
  });
}
