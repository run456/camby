// v2.0.147 回归：AppState 备份导出/导入闭环（mock SharedPreferences）。
import 'dart:convert';

import 'package:camby/app_state.dart';
import 'package:camby/storage/data_backup.dart';
import 'package:camby/watch_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppState.disablePersistence = false;
  });

  test('exportBackup 不含服务器地址与密码', () async {
    SharedPreferences.setMockInitialValues({
      'servers_json': '[{"name":"my-nas","password":"secret"}]',
      'emby_host': '192.168.1.10',
      'emby_pwd': 'secret',
      'active_server': 's1',
      'set_play_engine': 1,
      'camby_sub_size': 1.3,
    });
    final st = AppState();
    final payload = await st.exportBackup();
    final json = jsonEncode(payload.toJson());
    expect(json.contains('servers_json'), isFalse);
    expect(json.contains('emby_host'), isFalse);
    expect(json.contains('emby_pwd'), isFalse);
    expect(json.contains('secret'), isFalse);
    expect(json.contains('active_server'), isFalse);
    // 偏好保留
    expect(payload.settings['set_play_engine'], 1);
    expect(payload.settings['camby_sub_size'], 1.3);
  });

  test('importBackup 从零导入并写回偏好与次数', () async {
    SharedPreferences.setMockInitialValues({
      'set_hw_decode': false,
      'play_count_json': jsonEncode({'a': 2}),
    });
    final st = AppState();
    final backup = BackupPayload(
      watchEvents: [
        WatchEvent(itemId: 'a', name: 'a', date: '2026-11-28', minutes: 20,
            startAt: DateTime.fromMillisecondsSinceEpoch(100)),
        WatchEvent(itemId: 'b', name: 'b', date: '2026-11-29', minutes: 30),
      ],
      playCount: {'a': 5, 'b': 1},
      settings: {'set_hw_decode': true},
    );
    final added = await st.importBackup(jsonEncode(backup.toJson()));

    expect(added, 2);
    expect(st.localWatchEvents.length, 2);
    expect(st.localWatchEvents.firstWhere((e) => e.itemId == 'a').minutes, 20);
    expect(st.localPlayCountOf('a'), 5); // 与本机 max 合并
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('set_hw_decode'), true);
    expect(jsonDecode(prefs.getString('play_count_json')!)['b'], 1);
    expect(jsonDecode(prefs.getString('watch_events_json')!).length, 2);
  });

  test('importBackup 非法格式不改动本机数据', () async {
    final st = AppState();
    var notified = false;
    st.addListener(() => notified = true);
    expect(() => st.importBackup('bad json'), throwsA(anything));
    expect(st.localWatchEvents, isEmpty);
    expect(notified, isFalse);
  });
}
