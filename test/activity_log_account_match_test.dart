import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camby/emby_client.dart';
import 'package:camby/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// v2.0：活动日志「本账号」归属判定回归测试。
///
/// 背景：1.7.72 用严格 `UserId == _userId` 过滤，把本账号网页/TV 的播放也一并
/// 丢弃（Emby 同一账号在不同接口里 GUID 可能带/不带连字符，播放事件还可能
/// 不带 UserId），导致统计页三条卡片全空。这里用本地 mock 服务器还原该场景。
Future<HttpServer> _startServer(
  FutureOr<void> Function(HttpRequest) handler,
) async {
  final s = await HttpServer.bind('127.0.0.1', 0);
  s.listen((req) async {
    try {
      await handler(req);
    } catch (_) {
      try {
        req.response.statusCode = 500;
        await req.response.close();
      } catch (_) {}
    }
  });
  return s;
}

const _myId = 'a1b2c3d4-0000-0000-0000-000000000001';

EmbyServer _client(int port) => EmbyServer(
  host: '127.0.0.1',
  port: port,
  secure: false,
  username: 'u',
  password: 'p',
  kind: ServerKind.emby,
);

void main() {
  test('本账号播放不被误杀：GUID 带/不带连字符、大小写、空 UserId 都算本人', () async {
    final srv = await _startServer((req) async {
      if (req.uri.path.contains('AuthenticateByName')) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'AccessToken': 'tok',
              'User': {'Id': _myId},
            }),
          );
        await req.response.close();
        return;
      }
      if (req.uri.path.contains('ActivityLog/Entries')) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'Items': [
                // 本人：带连字符、大写
                {
                  'Type': 'PlaybackStart',
                  'Date': '2026-10-30T10:00:00.0000000Z',
                  'ItemId': 'itemA',
                  'UserId': _myId.toUpperCase(),
                },
                // 本人：不带连字符、小写（同一账号的另一种写法）
                {
                  'Type': 'PlaybackStop',
                  'Date': '2026-10-30T11:00:00.0000000Z',
                  'ItemId': 'itemA',
                  'UserId': _myId.replaceAll('-', '').toLowerCase(),
                },
                // 本人：播放事件没带 UserId（单账号服务器常态）
                {
                  'Type': 'PlaybackStart',
                  'Date': '2026-10-30T12:00:00.0000000Z',
                  'ItemId': 'itemB',
                },
                // 别人的播放：必须排除
                {
                  'Type': 'PlaybackStart',
                  'Date': '2026-10-30T13:00:00.0000000Z',
                  'ItemId': 'itemC',
                  'UserId': 'ffffffff-0000-0000-0000-000000000009',
                },
              ],
            }),
          );
        await req.response.close();
        return;
      }
      req.response.statusCode = 200;
      await req.response.close();
    });

    final emby = _client(srv.port);
    await emby.authenticate();
    final summary = await emby.activityLog();

    expect(summary, isNotNull);
    // itemA（本人）+ itemB（空 UserId 视为本人）= 2，itemC 排除
    expect(summary!.total, 2);
    expect(summary.itemPlays.containsKey('itemA'), isTrue);
    expect(summary.itemPlays.containsKey('itemB'), isTrue);
    expect(summary.itemPlays.containsKey('itemC'), isFalse);
    // itemA 10:00→11:00 配对出 60 分钟
    expect(summary.totalMinutes, closeTo(60, 0.001));
    await srv.close();
  });

  test('v2.0.12：全是他人账号（ID 体系对不上）→ 回退为全部播放统计，诊断说明口径', () async {
    final srv = await _startServer((req) async {
      if (req.uri.path.contains('AuthenticateByName')) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'AccessToken': 'tok',
              'User': {'Id': _myId},
            }),
          );
        await req.response.close();
        return;
      }
      if (req.uri.path.contains('ActivityLog/Entries')) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'Items': [
                {
                  'Type': 'PlaybackStart',
                  'Date': '2026-10-30T10:00:00.0000000Z',
                  'ItemId': 'itemX',
                  'UserId': 'ffffffff-0000-0000-0000-000000000009',
                },
                {
                  'Type': 'PlaybackStart',
                  'Date': '2026-10-30T11:00:00.0000000Z',
                  'ItemId': 'itemY',
                  // 部分服务器日志里是另一套内部 Id（如纯数字）
                  'UserId': '1',
                },
              ],
            }),
          );
        await req.response.close();
        return;
      }
      req.response.statusCode = 200;
      await req.response.close();
    });

    final emby = _client(srv.port);
    await emby.authenticate();
    final summary = await emby.activityLog();
    // 不再把「ID 对不上」当成没有数据：单账号服务器回退为全部播放
    expect(summary, isNotNull);
    expect(summary!.total, 2);
    expect(summary.itemPlays.containsKey('itemX'), isTrue);
    expect(summary.itemPlays.containsKey('itemY'), isTrue);
    expect(emby.lastActivityDiag, contains('账号匹配 0 条'));
    expect(emby.lastActivityDiag, contains('已按全部播放统计'));
    await srv.close();
  });

  // v2.0.129：活动日志 Date 是 UTC，必须转本地时区再归日，否则本地早上看的片
  // 会被记到前一天（用户「今日观影记录为空」但服务器明明有记录）。
  test('v2.0.129：UTC 播放事件按本地时区归日（非 UTC 时区下跨日不丢）', () async {
    // 22:08Z 在东八区是次日 06:08；在 UTC 区仍是当天。用时间源 .toLocal()
    // 作为期望，保证测试在任何时区都能表达「按本地归日」这一语义。
    const utcStart = '2026-11-17T22:08:00.0000000Z';
    const utcStop = '2026-11-17T22:10:00.0000000Z';
    final srv = await _startServer((req) async {
      if (req.uri.path.contains('AuthenticateByName')) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'AccessToken': 'tok',
            'User': {'Id': _myId},
          }));
        await req.response.close();
        return;
      }
      if (req.uri.path.contains('ActivityLog/Entries')) {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'Items': [
              {
                'Type': 'PlaybackStart',
                'Date': utcStart,
                'ItemId': 'itemLate',
              },
              {
                'Type': 'PlaybackStop',
                'Date': utcStop,
                'ItemId': 'itemLate',
              },
            ],
          }));
        await req.response.close();
        return;
      }
      req.response.statusCode = 200;
      await req.response.close();
    });

    final emby = _client(srv.port);
    await emby.authenticate();
    final summary = await emby.activityLog();

    expect(summary, isNotNull);
    expect(summary!.events, hasLength(1));
    final localStart = DateTime.parse(utcStart).toLocal();
    final expectedDay =
        '${localStart.year}-${localStart.month.toString().padLeft(2, '0')}-'
        '${localStart.day.toString().padLeft(2, '0')}';
    expect(summary.events.single.date, expectedDay,
        reason: '事件日期必须按本地时区归日，而非 UTC 的 2026-11-17');
    expect(summary.events.single.startAt?.isUtc, isFalse,
        reason: 'startAt 必须是本地时间，供日历展示/排序用');
    // 同一时刻的 dailyMinutes key 也必须用本地日期
    expect(summary.dailyMinutes.containsKey(expectedDay), isTrue);
    expect(summary.dailyMinutes.containsKey('2026-11-17'),
        localStart.day == 17 ? isTrue : isFalse,
        reason: '东八区下 22:08Z 归到次日，绝不能落在 UTC 当天');
    await srv.close();
  });

  test('v2.0.129：源码守卫——活动日志解析转本地 + _dayKey 复用 watchDayKey', () {
    final src = File('lib/emby_client.dart').readAsStringSync();
    expect(src.contains("DateTime.tryParse((r['Date'] ?? '').toString())?.toLocal()"),
        isTrue,
        reason: '活动日志 Date 解析后必须 .toLocal()');
    expect(src.contains('static String _dayKey(DateTime d) => watchDayKey(d)'),
        isTrue,
        reason: '归日 key 必须与 WatchCalendar 一致（含补零）');
  });
}
