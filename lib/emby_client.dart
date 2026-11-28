import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import 'player/playback_plan.dart';
import 'ugreen_resource.dart';
import 'watch_history.dart';

/// v2.0.147：把列表按固定大小切成若干批，保持原顺序。
/// 用于 `/Items?Ids=` 这类有单次数量上限的接口（Emby 约 50）。
List<List<T>> chunkIds<T>(List<T> items, int size) {
  if (size <= 0 || items.isEmpty) return const [];
  final out = <List<T>>[];
  for (var i = 0; i < items.length; i += size) {
    out.add(items.sublist(i, (i + size).clamp(0, items.length)));
  }
  return out;
}

/// Emby REST API 客户端
/// 文档：https://<host>:<port>/emby/<endpoint>?api_key=<key>
///
/// 本类只做「连接 + 拉取」，不引入第三方依赖。
/// 真实使用时：用户输入 服务器地址 / 端口 / 协议 / 账号密码 → authenticate() 换取 AccessToken → items()

/// 所有条目查询统一携带的字段
/// 注意：Emby 的 /Items 默认只返回精简字段，Overview / Tags 等必须显式声明
// Path 供播放信息与 NFO 兜底使用；v2.0.63 起「系列」主线改读服务端合集，
// 不再依赖影片文件路径。
const _kItemFields =
    'Genres,People,UserData,MediaStreams,MediaSources,Overview,DateCreated,'
    'CommunityRating,ProductionYear,RunTimeTicks,PremiereDate,OfficialRating,'
    'Tags,TagItems,Studios,SeriesName,Path,'
    // v2.0.96：显式要图片标签。绿联只在被点名时才回 ImageTags，不写进
    // Fields 就会整块缺失，列表封面因此退化成渐变块。
    'ImageTags,BackdropImageTags,PrimaryImageAspectRatio';

/// 拼一条把指定字幕轨**烧进画面**的 HLS 地址（v2.0.85 · DLNA 字幕兜底）。
///
/// DLNA 没有标准的「选字幕」动作，电视固件对 DIDL-Lite 外挂字幕的宽容度也
/// 参差不齐（内封 MKV 字幕电视自己会认，但不知道 App 里选了哪条；外挂
/// .ass/.srt 多数电视根本看不到）。最保底的路径是让 Emby 服务端把字幕
/// 编码进视频帧：任何能播 HLS 的 DMR 都会显示字幕，代价是实时转码、画质
/// 有损、服务器 CPU/GPU 开销高。
///
/// `SubtitleMethod=Encode` 是关键：只给 `SubtitleStreamIndex` 时，Emby /
/// Jellyfin 往往把字幕作为独立轨道列进 HLS，电视解码器不渲染，现象仍然是
/// 「没有字幕」。抽成顶层纯函数是为了能在 `flutter test` 里逐参数验证。
String buildBurnSubtitleUrl({
  required String baseUrl,
  required String itemId,
  required String apiKey,
  required int subtitleStreamIndex,
  required String playSessionId,
  String? mediaSourceId,
}) =>
    Uri.parse('$baseUrl/Videos/$itemId/master.m3u8')
        .replace(
          queryParameters: <String, String>{
            if (mediaSourceId != null && mediaSourceId.isNotEmpty)
              'MediaSourceId': mediaSourceId,
            'PlaySessionId': playSessionId,
            'SubtitleStreamIndex': '$subtitleStreamIndex',
            'SubtitleMethod': 'Encode',
            'api_key': apiKey,
          },
        )
        .toString();

/// 服务端「合集 / BoxSet」的精简信息（v2.0.63）。
///
/// Emby 把 NFO 的 `<set><name>` 建成独立的 BoxSet 对象，而不是 Movie 上的
/// 一个字段；电影的 `SeriesName` 因此永远为空。网页端详情页的「所属合集」
/// 区块展示的就是这类对象。
class BoxSetInfo {
  const BoxSetInfo({required this.id, required this.name, this.childCount = 0});

  final String id;
  final String name;
  final int childCount;
}

class EmbyServer {
  EmbyServer({
    required this.host,
    required this.port,
    required this.secure,
    required this.username,
    this.password = '',
    this.kind = ServerKind.emby,
    this.ignoreSsl = false,
  }) : _basePath = (kind == ServerKind.jellyfin ||
            kind == ServerKind.ugreen)
            ? ''
            : '/emby';

  final String host;
  final int port;
  final bool secure;
  final String username;
  final String password;

  /// Emby / Jellyfin：仅影响基础路径与少量接口差异
  final ServerKind kind;

  /// v2.0.87：跳过 TLS 证书校验。**默认 false**。
  ///
  /// 此前本文件 8 处 `HttpClient()` 全都无条件写了
  /// `badCertificateCallback = (_, __, ___) => true`，等于全站默认信任任意
  /// 证书且用户无从关闭。现在统一收口到 [_newClient]：只有用户在该服务器
  /// 配置里勾选「忽略 SSL 证书校验」才放行，并且由
  /// `NativeSsl.setIgnoreCertificateErrors` 同步到 Android 播放器原生栈。
  final bool ignoreSsl;

  /// 探测出的 API 前缀。标准 Emby 是 `/emby`，Jellyfin 与部分 Emby 兼容实现
  /// （绿联影视中心等）走根路径；登录遇到 404/405 时会自动切一次。
  String _basePath = '';

  String? _token;
  String? _userId;

  /// 本次会话的 PlayMethod（DirectPlay / DirectStream / Transcode）。
  /// v2.0.83：以前 /Sessions/Playing 恒报 DirectPlay，走 HLS 转码时
  /// 服务端仍以为客户端在直放，活动日志与转码会话都对不上。
  String _sessionPlayMethod = 'DirectPlay';

  /// 最近一次播放路由的诊断说明，播放信息面板展示（尽力而为文本）。
  String lastPlaybackDiagnostic = '';

  /// 首次拉库时留一条原始 Item JSON 片段（文档 5.3 第 3 条：诊断面板要能
  /// 区分「字段缺失」和「URL 拼错」）。只保留首条的前 1200 字符，不落盘。
  String _sampleItemJson = '';

  /// 播放 URL 与 /Sessions/* 上报必须共用同一个 PlaySessionId。
  /// v2.0.83 前这个字段只在上报里生成，播放 URL 完全没有带 ——
  /// Emby 官方把 PlaySessionId 列为 stream 端点必需参数。
  String ensurePlaySessionId() =>
      _playSessionId ??= 'camby_${DateTime.now().microsecondsSinceEpoch}';

  String? get playSessionId => _playSessionId;

  bool get isConnected => _token != null;

  /// 当前会话令牌；NFO / 字幕等走服务端代理端点时要用。
  String? get token => _token;

  /// 绿联接入诊断（文档 5.3 第 3 条 / 5.4 自检顺序）。
  ///
  /// 把「拼好的图片 URL / 播放 URL / API 前缀」原样列出来，用户可以直接
  /// 贴进浏览器或 Postman 逐条验证：能返回图片说明是 App 侧问题，403 是
  /// 账号没开直链，404 是路径拼接错。URL 含令牌，面板里已提醒勿外传。
  String diagnostics({String? sampleItemId, String? samplePosterUrl}) {
    final id = sampleItemId ?? '{itemId}';
    // v2.0.89：以前这里手拼了一条不带 tag 的 URL，和 App 实际用的
    // posterUrl 不是同一个（真实 URL 带 ImageTags.Primary 的 tag），
    // 用户拿去浏览器测 404 会误导排查。优先展示真实 URL。
    final pic = samplePosterUrl ??
        '$assetUrl/Items/$id/Images/Primary'
            '?maxWidth=400&tag={ImageTag}&api_key=${_token ?? ''}';
    final streams = streamUrlCandidates(streamUrl(id), enabled: isUgreen);
    final policy = ResourcePolicy.instance;
    return <String>[
      '服务器类型：${kind.name}${isUgreen ? '（绿联影视中心）' : ''}',
      '站点根地址：$rootUrl',
      'API 基址：$baseUrl',
      '资源基址：$assetUrl',
      'API 前缀：${_basePath.isEmpty ? '根路径' : _basePath}',
      '证书校验：${ignoreSsl ? '已跳过（仅限局域网）' : '系统默认'}',
      '登录状态：${_token == null ? '未登录' : '已取得令牌'}',
      '取流请求头：${streamHeaders.isEmpty ? '无（未登录）' : 'X-Emby-Token + X-Emby-Authorization'}',
      if (isUgreen && lastStreamCapability != null) ...[
        '取流协议：${lastStreamCapability!.protocols.isEmpty ? '服务端未声明' : lastStreamCapability!.protocols.join(' / ')}',
        '取流探测：${lastStreamCapability!.error ?? 'HTTP ${lastStreamCapability!.statusCode ?? '未探测'}'}',
        if (lastStreamCapability!.hasVerifiedUrl)
          '实测可用地址：${lastStreamCapability!.verifiedUrl}',
        '取流结论：${lastStreamCapability!.verdict}',
      ],
      if (isUgreen)
        '图片模板：${policy.preferredImageIndex == null ? '尚未自检出可用模板' : '候选 ${policy.preferredImageIndex! + 1}'}',
      '',
      '① 图片自检（App 内点「重新自检」最准）：',
      pic,
      if (isUgreen)
        '   浏览器直开只有在服务端接受 query api_key 时才出图；App 会额外带'
            ' X-Emby-Token 头，并自动尝试 /emby 前缀、无 tag 等候选。',
      '',
      '② 播放自检（**必须带请求头**，浏览器直接打开通常 403）：',
      for (var i = 0; i < streams.length; i++)
        '${streams.length > 1 ? '  ${i + 1}. ' : ''}${streams[i]}',
      if (isUgreen) ...[
        '   请求头：X-Emby-Token: ${_token ?? ''}',
        '   命令行验证（与手机同局域网的电脑上）：',
        '     curl -k -H "X-Emby-Token: ${_token ?? ''}" -H "Range: bytes=0-0" '
            '-o /dev/null -w "%{http_code}\\n" "<上面任一条地址>"',
        '   若全部 403：影视中心 → 设置 → 媒体服务器，确认媒体库账号已开'
            '「允许第三方软件访问 / 直链播放」。',
        '   若全部 404：把上面的路径发我，我按实际路径补候选。',
      ],
      '',
      '③ 首条 Item 原始 JSON 片段（看 ImageTags / MediaSources）：',
      _sampleItemJson.isEmpty ? '（尚未拉到条目）' : _sampleItemJson,
      '',
      '以上地址包含访问令牌，请勿外传。',
    ].join('\n');
  }

  String get rootUrl => '${secure ? 'https' : 'http'}://$host:$port';

  /// API 基址 = [rootUrl] + 探测出的 [_basePath]。
  /// v2.0.87：登录会把前缀结果定下来，全文件 60+ 处拼 URL 的地方自动跟随。
  String get baseUrl => '$rootUrl$_basePath';

  /// 绿联影视中心是**独立服务器类型**（v2.0.88）。它只实现 Emby 接口子集：
  /// 登录 / Items 查询可能兼容 `/emby` 前缀，但图片与流端点**只在站点根路径**。
  bool get isUgreen => kind == ServerKind.ugreen;

  /// 资源基址（图片 / 视频流 / 字幕 / HLS）。
  ///
  /// 这是 v2.0.88 修「只有简介正常、海报裂图、播放 403/404」的关键：
  /// 之前所有资源 URL 都拼 [baseUrl]，而登录探测一旦把 [_basePath] 定成
  /// `/emby`（绿联对 `/emby/Users/AuthenticateByName` 也会返回合法 token），
  /// 图片和流就全都打到不存在的 `/emby/Items/...` 上。文档第五节给的
  /// 绿联模板明确无前缀，故资源请求恒用 [rootUrl]，与 API 前缀解耦。
  String get assetUrl => isUgreen ? rootUrl : baseUrl;

  /// 本类唯一允许创建 [HttpClient] 的地方（v2.0.87）。
  ///
  /// 以前 8 处各自 `..badCertificateCallback = (_, __, ___) => true`，
  /// 证书校验被无条件关掉且无法关闭。现在只有 [ignoreSsl] 为真才放行。
  HttpClient _newClient({Duration? connectionTimeout}) {
    final c = HttpClient();
    if (connectionTimeout != null) c.connectionTimeout = connectionTimeout;
    if (ignoreSsl) c.badCertificateCallback = (_, __, ___) => true;
    return c;
  }

  /// 把服务器返回的相对地址补成绝对地址。
  ///
  /// Emby/Jellyfin 的 `DeliveryUrl` 有时是 `/Videos/...` 这样的站内相对路径，
  /// 直接交给下载器会解析失败，必须先拼上主机。
  String _absolutize(String u) {
    if (u.startsWith('http://') || u.startsWith('https://')) return u;
    final path = u.startsWith('/') ? u : '/$u';
    // 服务器已经带了 /emby 前缀时直接拼 origin，避免出现 /emby/emby
    if (path.startsWith('/emby/')) return '$rootUrl$path';
    // 绿联的相对资源地址一律落在根路径，不跟随 API 前缀。
    return isUgreen ? '$rootUrl$path' : '$rootUrl$_basePath$path';
  }

  /// 认证：POST /Users/AuthenticateByName
  ///
  /// 兼容性要点（缺任一都会报 400 "Value cannot be null. (Parameter 'name）"）：
  /// 1. 旧版 Emby 只认 X-Emby-Authorization 头
  /// 2. Jellyfin 12 / 新版 Emby 默认禁用旧头，只认标准 Authorization 头
  /// 3. 部分版本还会从 URL query 读取 X-Emby-Client 等参数
  /// 因此这里三种方式同时发送。
  ///
  /// v2.0.87：额外做 **API 前缀探测**。标准 Emby 用 `/emby`，Jellyfin 与绿联
  /// 影视中心这类兼容实现可能只认根路径。先试 `/emby`，404/405 或返回非 JSON
  /// 时自动用根路径再试一次；命中的前缀存进 [_basePath]，之后拉库、海报、
  /// 播放 URL 全部跟随。证书错误 / 超时 / 密码错不会被误判成路径问题，
  /// 直接抛给用户，避免重试之后给出误导性报错。
  Future<void> authenticate() async {
    final candidates = kind == ServerKind.emby
        ? const <String>['/emby', '']
        : const <String>['', '/emby'];
    Object? lastMiss;
    for (final prefix in candidates) {
      _basePath = prefix;
      try {
        await _authenticateOnce();
        return;
      } on _PathMiss catch (e) {
        lastMiss = e;
      }
    }
    throw EmbyException(
      '登录地址不可用（$lastMiss）：服务器既不响应 /emby 也不响应根路径，'
      '请检查协议与端口（绿联影视中心须为 HTTPS 9443）',
    );
  }

  Future<void> _authenticateOnce() async {
    final uri = Uri.parse('$baseUrl/Users/AuthenticateByName').replace(
      queryParameters: const {
        'X-Emby-Client': 'Camby',
        'X-Emby-Device-Name': 'Camby',
        'X-Emby-Device-Id': 'camby01',
        'X-Emby-Client-Version': '1.0.0',
      },
    );
    final client = _newClient();
    try {
      // 第一轮：JSON body（官方标准方式）
      var res = await _sendAuth(
        client,
        uri,
        jsonEncode({'Username': username, 'Pw': password}),
        ContentType.json,
      );
      // 兜底：部分 Emby 版本（如 4.9 beta）对 JSON body 解析异常，改用表单编码重试
      if (res.statusCode == 400) {
        res = await _sendAuth(
          client,
          uri,
          'Username=${Uri.encodeQueryComponent(username)}'
          '&Pw=${Uri.encodeQueryComponent(password)}',
          ContentType.parse('application/x-www-form-urlencoded'),
        );
      }
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404 || res.statusCode == 405) {
        throw _PathMiss(res.statusCode);
      }
      if (res.statusCode != 200) {
        throw EmbyException('登录失败 (${res.statusCode})：$body');
      }
      final Map<String, dynamic> json;
      try {
        json = jsonDecode(body) as Map<String, dynamic>;
      } on FormatException {
        // 反代把未知路径回落到 SPA 首页（200 + HTML）也说明前缀不对
        throw const _PathMiss(200);
      }
      _token = json['AccessToken'] as String?;
      _userId = (json['User'] as Map<String, dynamic>?)?['Id'] as String?;
      if (_token == null || _userId == null) {
        throw EmbyException('服务端未返回令牌');
      }
    } finally {
      client.close();
    }
  }

  Future<HttpClientResponse> _sendAuth(
    HttpClient client,
    Uri uri,
    String body,
    ContentType contentType,
  ) async {
    const auth =
        'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", '
        'Version="1.0.0"';
    final req = await client.postUrl(uri);
    req.headers.contentType = contentType;
    req.headers.set('X-Emby-Authorization', auth);
    req.headers.set('Authorization', auth);
    req.write(body);
    return req.close();
  }

  /// 拉取媒体库条目：GET /Users/{userId}/Items
  /// 分页拉取（每页 500）直到 TotalRecordCount 拉满，支持上千部影片的库
  Future<List<MediaItem>> items({
    List<String> types = const ['Movie', 'Series'],
  }) async {
    if (_token == null || _userId == null) {
      throw EmbyException('请先登录');
    }
    const pageSize = 500;
    final all = <MediaItem>[];
    var start = 0;
    var total = 1 << 30;
    while (start < total && start < 10000) {
      final json = await _getJson(
        '$baseUrl/Users/$_userId/Items',
        query: {
          'Recursive': 'true',
          'IncludeItemTypes': types.join(','),
          'Fields': _kItemFields,
          'SortBy': 'DateCreated,SortName',
          'SortOrder': 'Descending',
          'StartIndex': '$start',
          'Limit': '$pageSize',
        },
      );
      total = (json['TotalRecordCount'] as int?) ?? all.length;
      final list = (json['Items'] as List<dynamic>? ?? []);
      if (list.isEmpty) break;
      if (_sampleItemJson.isEmpty) {
        final raw = jsonEncode(list.first);
        _sampleItemJson = raw.length > 1200 ? raw.substring(0, 1200) : raw;
      }
      all.addAll(list.map((e) => _fromJson(e as Map<String, dynamic>)));
      start += list.length;
      if (list.length < pageSize) break;
    }
    return all;
  }

  /// 诊断用：返回**未解析**的原始条目 JSON（[items] 解析前的中间态）。
  ///
  /// 与 [items] 走同一套分页与鉴权，但**不调用 [_fromJson]**，保留服务端下发
  /// 的全部字段（Type / IndexNumber / ImageTags / BackdropImageTags / Path …），
  /// 供「导出原始条目 JSON」诊断页直接展示/复制，定位绿联兼容层字段差异。
  /// 默认把 `Season` 类型也拉进来（[items] 只拉 Movie/Series），
  /// 以便看到被登记成独立 Series 的每一季原始数据。
  Future<List<Map<String, dynamic>>> rawItemJsons({
    List<String> types = const ['Movie', 'Series', 'Season'],
  }) async {
    if (_token == null || _userId == null) {
      throw EmbyException('请先登录');
    }
    const pageSize = 500;
    final all = <Map<String, dynamic>>[];
    var start = 0;
    var total = 1 << 30;
    while (start < total && start < 10000) {
      final json = await _getJson(
        '$baseUrl/Users/$_userId/Items',
        query: {
          'Recursive': 'true',
          'IncludeItemTypes': types.join(','),
          'Fields': _kItemFields,
          'SortBy': 'DateCreated,SortName',
          'SortOrder': 'Descending',
          'StartIndex': '$start',
          'Limit': '$pageSize',
        },
      );
      total = (json['TotalRecordCount'] as int?) ?? all.length;
      final list = (json['Items'] as List<dynamic>? ?? []);
      if (list.isEmpty) break;
      all.addAll(list.cast<Map<String, dynamic>>());
      start += list.length;
      if (list.length < pageSize) break;
    }
    return all;
  }


  /// 播放内核（ExoPlayer / libmpv）取流时必须带上的鉴权头（v2.0.90）。
  ///
  /// 绿联兼容层只认 `X-Emby-Token` **请求头**，query 里的 `api_key` 仅作兜底；
  /// 标准 Emby / Jellyfin 同样接受该头，所以统一注入不改变原有行为。
  ///
  /// 这一步是「图片能出、视频放不了」的直接解药：海报走的是 App 自己的
  /// Dart HttpClient（v2.0.89 已补头），而取流走 ExoPlayer / libmpv 各自
  /// 独立的网络栈，之前只带了 UA，等于空手要片源。
  Map<String, String> get streamHeaders {
    final t = _token;
    if (t == null || t.isEmpty) return const <String, String>{};
    return <String, String>{
      'X-Emby-Token': t,
      'X-Emby-Authorization':
          'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", '
              'Version="$kClientVersion", Token="$t"',
    };
  }

  /// 按目标地址决定要不要带鉴权头（v2.0.90）。
  ///
  /// 只有取流地址落在**服务器自己**身上才注入 —— strm 片源普遍指向第三方
  /// CDN / 网盘反代，把 Emby 访问令牌递给外部域既无必要也不安全。
  Map<String, String> headersFor(String url) {
    if (!sameOrigin(url, rootUrl)) return const <String, String>{};
    return streamHeaders;
  }

  /// 取流能力探测（v2.0.91 引入，v2.0.94 改为留下实测地址）——解决
  /// 「点播放全部 404」。
  ///
  /// 绿联这类兼容实现**只在 Item 的 `MediaSources[].SupportedStreamingProtocols`
  /// 里登记了某协议时，才暴露对应的流端点**；没登记就直接 404，而不是 403。
  /// 所以「再猜几个 URL」是死路：得先问服务端「你给我的这个条目支持怎么取流」。
  ///
  /// 流程：
  ///  1. 单条查 `Users/{uid}/Items/{id}`，拿完整 `MediaSources`；
  ///  2. 解析 `SupportedStreamingProtocols`，并收集 `DirectStreamUrl` /
  ///     `TranscodingUrl` / `Url`（绿联常常不写协议字段，只把可直取地址
  ///     塞在这里）；
  ///  3. 按声明的协议拼端点，和上面收集到的服务端地址一起逐条发
  ///     `Range: bytes=0-0` 验证；
  ///  4. 把「声明了什么 + 实际返回什么 + **哪条地址真的回了 2xx**」一起交给
  ///     调用方。v2.0.94 之前只把状态码带走、把地址丢了，播放侧又重新拼了
  ///     一条 `/Videos/{id}/stream`，于是诊断显示 206、起播却全 404。
  Future<StreamCapability> probeStreamCapability(
    String itemId, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    List<String> protocols = const <String>[];
    var sourceCount = 0;
    // v2.0.94：不再只取第一条（serverUrl ??= ...）。绿联可能在
    // MediaSources 里同时给出多条候选，第一条恰好是探测不过的那条；
    // 全部收集、按优先级排好，逐条实测才知道哪条真能出数据。
    final serverUrls = <String>[];
    try {
      final item = await _getJson(
        '$baseUrl/Users/$_userId/Items/$itemId',
        query: {'Fields': 'MediaSources,MediaStreams,Path,RunTimeTicks'},
      );
      final sources = item['MediaSources'];
      sourceCount = sources is List ? sources.length : 0;
      protocols = parseStreamingProtocols(sources);
      // 部分固件把一个可直取地址直接塞进 MediaSources，优先用它
      if (sources is List) {
        for (final ms in sources) {
          if (ms is! Map) continue;
          for (final k in <String>[
            'DirectStreamUrl',
            'TranscodingUrl',
            'Url',
          ]) {
            final v = ms[k];
            if (v is String && v.isNotEmpty) {
              final abs = _ensurePlaybackAuth(v);
              if (!serverUrls.contains(abs)) serverUrls.add(abs);
            }
          }
        }
      }
    } catch (e) {
      return StreamCapability(
        error: '取 MediaSources 失败：${'$e'.replaceAll(RegExp(r'\s+'), ' ')}',
        reason: 'none',
      );
    }

    // 服务端自己给了地址就排前面，省得我们再猜；按声明协议拼的兜底在后。
    final urls = <String>[
      ...serverUrls,
      ...urlsForProtocols(
        protocols: protocols,
        rootUrl: assetUrl,
        itemId: itemId,
        apiKey: _token ?? '',
        fallback: streamUrl(itemId),
        enabled: true,
      ),
    ].toSet().toList();
    if (urls.isEmpty) {
      return StreamCapability(
        protocols: protocols,
        mediaSourceCount: sourceCount,
        reason: protocols.contains('file') ? 'file' : 'none',
      );
    }

    // v2.0.94：逐条实测，找到第一条真正返回 2xx 的地址并把它留住。
    // 旧实现只探 urls.first、还把地址丢了 —— 于是「探测 206」和
    // 「播放 404」可以同时出现在同一份诊断里，因为那根本是两条 URL。
    // 常见情况第一条就 206，短路后请求数与旧版一致，不拖慢起播。
    ResourceProbeResult? best;
    String? verifiedUrl;
    for (var i = 0; i < urls.length && i < 4; i++) {
      // 第一条用完整超时，后续候选只是兜底，给短超时避免最坏情况卡住。
      final t = i == 0 ? timeout : const Duration(seconds: 3);
      final r = await probeStream(urls[i], label: '', timeout: t);
      best ??= r;
      if (r.statusCode != null &&
          r.statusCode! >= 200 &&
          r.statusCode! < 300) {
        best = r;
        verifiedUrl = urls[i];
        break;
      }
      // 全部失败时，留一条「有明确 HTTP 状态」的用于诊断，别只留超时文本
      if (best.statusCode == null && r.statusCode != null) best = r;
    }
    final winner = best!;
    final reason = protocols.contains('http')
        ? 'direct'
        : protocols.contains('hls')
            ? 'hls'
            : 'file';
    final cap = StreamCapability(
      protocols: protocols,
      mediaSourceCount: sourceCount,
      statusCode: winner.statusCode,
      contentType: winner.contentType,
      error: winner.error,
      reason: reason,
      verifiedUrl: verifiedUrl,
    );
    lastStreamCapability = cap;
    return cap;
  }

  /// 最近一次 [probeStreamCapability] 的结论（播放诊断 / 设置页展示）。
  StreamCapability? lastStreamCapability;

  /// 按能力探测结论给出该条目的取流地址（v2.0.91 引入，v2.0.94 修正）。
  ///
  /// 绿联：先问服务端声明了哪些协议、并**逐条实测**候选地址；把真正返回
  /// 2xx 的那条原样排第一，后面才放按协议拼出的兜底端点。只有服务端
  /// **没声明 http** 且条目 Path 是 http(s)（strm 条目）时，原文地址才参与。
  /// 标准 Emby / Jellyfin 不探测，直接回 videoUrl，行为与旧版一致。
  ///
  /// v2.0.94 修复：旧实现把探测用的地址丢掉，只留状态码，播放侧于是拿
  /// 重新拼的 `/Videos/{id}/stream` 去起播 —— 这就是真机诊断里「服务端
  /// 取流能力 HTTP 206」与「取流预检 / 内核起播记录全部 404」并存的原因。
  Future<List<String>> resolveStreamUrls(MediaItem item) async {
    if (!isUgreen) {
      return <String>[
        if (item.videoUrl != null && item.videoUrl!.isNotEmpty) item.videoUrl!,
      ];
    }
    final cap = await probeStreamCapability(item.id);
    final declared = urlsForProtocols(
      protocols: cap.protocols,
      rootUrl: assetUrl,
      itemId: item.id,
      apiKey: _token ?? '',
      fallback: streamUrl(item.id),
      enabled: true,
    );
    final p = item.filePath.trim();
    final isHttpPath = p.startsWith('http://') || p.startsWith('https://');

    final out = <String>[];
    void add(String? u) {
      if (u == null || u.isEmpty || out.contains(u)) return;
      out.add(u);
    }

    // ① 实测能出数据的地址永远第一位，且**不做任何改写**：服务端可能带
    // 内部路径、签名参数或非标准端口，重新拼一次就又变回 404 了。
    add(cap.verifiedUrl);
    // ② strm 原文地址：只在服务端没声明 http 协议时才需要它
    if (isHttpPath && !cap.protocols.contains('http')) add(p);
    for (final u in declared) {
      add(u);
    }
    // v2.0.93 保留：端点实测 2xx 时补一条 Static 变体。部分固件对
    // `Static=true` 走另一套 handler（不校验 Range），Exo 用开放区间
    // 取流被拒时换这一条可能过。注意不能用 streamUrl(direct: true)，
    // 绿联下它与不带 Static 的完全同一条，拼不出差异。仅在已按协议拼出
    // 端点时追加，避免重复或凭空多一条 404 候选。
    if (cap.statusCode == 200 || cap.statusCode == 206) {
      final q = (_token ?? '').isEmpty ? '' : '&api_key=$_token';
      final staticAlt = '$assetUrl/Videos/${item.id}/stream?Static=true$q';
      if (declared.isNotEmpty) add(staticAlt);
    }
    if (out.isEmpty && isHttpPath) add(p);
    return out;
  }

  /// 取流预检（v2.0.90）：只读响应头，不下载画面。
  ///
  /// 绿联的 stream 端点如果没开「允许直链播放」，Exo / MPV 都会一路卡到
  /// 超时才报错，用户看到的是两分钟黑屏然后「播放失败」。这里用一条
  /// `Range: bytes=0-0` 请求把真实状态码先拿回来：
  ///  · 能用的地址排到最前面，少走冤枉路；
  ///  · 全部被拒时立刻给结论（403 = 后台权限，404 = 路径不对）。
  ///
  /// 证书策略与图片层一致（都走 [_newClient]），绿联自签证书不会在这里
  /// 假阴性。
  Future<ResourceProbeResult> probeStream(
    String url, {
    String label = '',
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final tag = label.isEmpty ? url : label;
    final client = _newClient(connectionTimeout: timeout);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      for (final e in headersFor(url).entries) {
        req.headers.set(e.key, e.value);
      }
      final res = await req.close().timeout(timeout);
      return ResourceProbeResult(
        label: tag,
        url: url,
        statusCode: res.statusCode,
        contentType: res.headers.contentType?.mimeType,
      );
    } catch (e) {
      final s = '$e'.replaceAll(RegExp(r'\s+'), ' ');
      return ResourceProbeResult(
        label: tag,
        url: url,
        error: s.length > 80 ? '${s.substring(0, 80)}…' : s,
      );
    } finally {
      client.close(force: true);
    }
  }

  /// 拼接图片地址
  String imageUrl(
    String itemId, {
    String type = 'Primary',
    int maxWidth = 400,
  }) =>
      '$assetUrl/Items/$itemId/Images/$type?maxWidth=$maxWidth&api_key=${_token ?? ''}';

  /// v2.0.100：本机字幕代理的取数口。
  ///
  /// 电视发 GET 拉字幕时不会带 `X-Emby-Token` 请求头，绿联兼容层会直接
  /// 401；且带 `?api_key=…` 的地址不以 `.srt` 结尾，部分电视按扩展名认
  /// 字幕、直接忽略。所以由手机用**完整鉴权 + 与 API 一致的证书策略**
  /// 把 SRT 拉成字节，再由本机 HTTP 服务匿名转发给电视（见
  /// `CastSubtitleProxy`）。
  ///
  /// 只对同源地址注入令牌 —— strm 片源的字幕可能指向第三方 CDN，
  /// 把访问令牌递过去既无必要也不安全。失败一律返回 null，由调用方
  /// 回退到原始 URL，绝不让原本能投的片变得不能投。
  Future<Uint8List?> fetchSubtitleBytes(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return null;
    final client = _newClient(
      connectionTimeout: const Duration(seconds: 8),
    );
    try {
      final req = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 12));
      if (sameOrigin(url, rootUrl)) {
        for (final e in streamHeaders.entries) {
          req.headers.set(e.key, e.value);
        }
      }
      req.headers.set(HttpHeaders.acceptHeader, '*/*');
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res) {
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 播放地址
  /// direct=true  → 直连原片（省服务端资源，适合客户端能解码的容器）
  /// direct=false → HLS 自适应流（兼容性最好）
  String streamUrl(String itemId, {String? mediaSourceId, bool direct = true}) {
    // 绿联：文档 5.2 给出的可用模板只有 api_key。MediaSources 被阉割，
    // Static=true / PlaySessionId / MediaSourceId 这些标准参数在部分固件上
    // 会直接 403/404，所以这里一律自行构造最简直链，不读服务端返回的 url。
    if (isUgreen) {
      return '$assetUrl/Videos/$itemId/stream?api_key=${_token ?? ''}';
    }
    final ms = mediaSourceId != null ? '&MediaSourceId=$mediaSourceId' : '';
    final sid = '&PlaySessionId=${ensurePlaySessionId()}';
    return direct
        ? '$assetUrl/Videos/$itemId/stream?Static=true$ms$sid&api_key=$_token'
        : '$assetUrl/Videos/$itemId/master.m3u8$ms$sid&api_key=$_token';
  }

  /// v2.0.85：投屏字幕烧录模式专用地址。字幕已经在画面里，投屏面板此时
  /// **不能再往 DIDL-Lite 塞外挂字幕**，否则电视会叠加出双份字幕。
  String burnSubtitleUrl(
    String itemId, {
    required int subtitleStreamIndex,
    String? mediaSourceId,
  }) =>
      buildBurnSubtitleUrl(
        baseUrl: assetUrl,
        itemId: itemId,
        apiKey: _token ?? '',
        subtitleStreamIndex: subtitleStreamIndex,
        playSessionId: ensurePlaySessionId(),
        mediaSourceId: mediaSourceId,
      );

  /// 拼一条带鉴权的播放 URL（统一走 Uri，避免手拼 & 时漏转义）。
  String _playbackUrl(String path, Map<String, String> params) =>
      Uri.parse('$assetUrl$path')
          .replace(queryParameters: {...params, 'api_key': _token ?? ''})
          .toString();

  /// PlaybackInfo 返回的 TranscodingUrl 可能是相对路径，也可能不带
  /// api_key（libmpv / Exo 只会带 UA 头，没有 Emby 鉴权头 → 直接 401）。
  String _ensurePlaybackAuth(String raw) {
    final abs = _absolutize(raw);
    final uri = Uri.parse(abs);
    if (uri.queryParameters.containsKey('api_key') ||
        uri.queryParameters.containsKey('X-Emby-Token')) {
      return abs;
    }
    return uri
        .replace(
          queryParameters: {...uri.queryParameters, 'api_key': _token ?? ''},
        )
        .toString();
  }

  /// v2.0.83：按客户端真实能力决定播放地址。
  ///
  /// 能解码 → 直连（不再等失败才回退）；音轨不支持 → 先走
  /// `POST PlaybackInfo` + DeviceProfile 让服务端给出「视频 copy + 音频
  /// 转 AAC」的 DirectStream URL，协商失败再退回显式 HLS 参数，最后才是
  /// 原片直连兜底。整条链路都不需要用户先熬过一段无声/黑屏。
  Future<PlaybackRoute> resolvePlayback({
    required MediaItem item,
    required PlaybackPlan plan,
    double startSeconds = 0,
    String? mediaSourceId,
  }) async {
    final sid = ensurePlaySessionId();
    final msId = mediaSourceId ?? item.mediaSourceId;
    final ticks = ticksFromSeconds(startSeconds);
    final direct = _playbackUrl(
      '/Videos/${item.id}/stream',
      directPlayParams(playSessionId: sid, mediaSourceId: msId),
    );
    lastPlaybackDiagnostic = '';
    // 绿联影视中心：文档 5.2 坑 3 指出 MediaSources 结构被阉割，
    // TranscodingUrl / DirectStreamUrl 往往为空，PlaybackInfo 协商没有意义。
    // 直接走根路径直链，避免协商失败后落到一个带 /emby 的兜底地址。
    if (isUgreen) {
      final u = streamUrl(item.id, mediaSourceId: msId);
      lastPlaybackDiagnostic = '绿联影视中心 · 根路径直链';
      return PlaybackRoute(
        url: u,
        fallbackUrl: u,
        playMethod: 'DirectPlay',
        playSessionId: sid,
        negotiated: false,
        diagnostic: lastPlaybackDiagnostic,
      );
    }
    if (plan.audioDelivery == AudioDelivery.direct) {
      return PlaybackRoute(
        url: direct,
        fallbackUrl: direct,
        playMethod: 'DirectPlay',
        playSessionId: sid,
        negotiated: false,
      );
    }

    // ① 正式能力协商
    try {
      final res = await _postJsonReturning(
        '$baseUrl/Items/${item.id}/PlaybackInfo',
        playbackInfoBody(
          userId: _userId ?? '',
          startTimeTicks: ticks,
          mediaSourceId: msId,
          audioStreamIndex: item.audioStreamIndex,
        ),
      );
      final serverSid = res['PlaySessionId'] as String?;
      if (serverSid != null && serverSid.isNotEmpty) {
        _playSessionId = serverSid;
      }
      final sources = (res['MediaSources'] as List? ?? const [])
          .whereType<Map<String, dynamic>>();
      for (final ms in sources) {
        final t = ms['TranscodingUrl'] as String?;
        if (t != null && t.isNotEmpty) {
          lastPlaybackDiagnostic = 'PlaybackInfo 协商';
          return PlaybackRoute(
            url: _ensurePlaybackAuth(t),
            fallbackUrl: direct,
            playMethod: plan.playMethod,
            playSessionId: _playSessionId ?? sid,
            negotiated: true,
            diagnostic: lastPlaybackDiagnostic,
          );
        }
      }
      lastPlaybackDiagnostic = 'PlaybackInfo 未给转码地址，回退显式参数';
    } catch (e) {
      lastPlaybackDiagnostic = 'PlaybackInfo 不可用（$e），回退显式参数';
    }

    // ② 显式 HLS 参数（协商失败时的确定性兜底）
    final explicit = _playbackUrl(
      '/Videos/${item.id}/master.m3u8',
      audioTranscodeParams(
        playSessionId: _playSessionId ?? sid,
        startTimeTicks: ticks,
        mediaSourceId: msId,
        audioStreamIndex: item.audioStreamIndex,
        videoTranscode: plan.audioDelivery == AudioDelivery.fullTranscode,
      ),
    );
    return PlaybackRoute(
      url: explicit,
      fallbackUrl: direct,
      playMethod: plan.playMethod,
      playSessionId: _playSessionId ?? sid,
      negotiated: false,
      diagnostic: lastPlaybackDiagnostic,
    );
  }

  /// 从文件名推断分辨率高度（2160 / 1080 / 720 / 576 / 480 …）。
  ///
  /// 部分自建库的 MediaStreams 缺失（刮削失败、strm、NFO 导入），Height 会
  /// 落到兜底值 1080，媒体库筛选「4K」就永远筛不到这些片。这里在读媒体流信息
  /// 之前先兜一遍文件名：只要名字里带 `Movie.2160p.WEB-DL` 这类标记就采信。
  /// 返回 null 表示名字里没有可靠标记，仍走 MediaStreams / 默认值。
  /// v2.0.69：实现抽到 [heightFromName]（models.dart）共享，避免与主条目解析漂移。
  static int? _heightFromName(String name) => heightFromName(name);

  /// 测试入口：文件名 → 分辨率兜底推断（实现见 [heightFromName]）
  @visibleForTesting
  static int? heightFromNameForTest(String name) => heightFromName(name);

  /// 写回播放进度（1.7.38 新增，1.7.65 强化）
  ///
  /// Emby 有两条写进度的官方路线：
  /// 1. `Sessions/Playing` + `/Progress` + `/Stopped` —— 会话型，需要维护
  ///    会话生命周期，顺便把播放状态挂到服务器 dashboard 上；
  /// 2. `/Users/{UserId}/Items/{ItemId}/UserData` —— 直接改条目的 UserData，
  ///    一次请求同时更新 PlaybackPositionTicks。
  ///
  /// APK 的 `libapp.so` 里只有 `/Users/` + `/Items/` + `/UserData` 这三个
  /// 插值片段、没有任何 `Sessions` / `Playing/` 字面量，因此 1.7.38 走的是
  /// 第 2 条。
  ///
  /// 1.7.65 升级：
  /// - [played] 为 true 时额外写 `Played` 字段，让服务端「已看完」状态与本地一致
  ///   （之前从不标 Played，导致「另一台手机看不到已看记录」）；
  /// - 瞬时网络错误（Wi-Fi/数据切换、锁屏唤醒）自动重试一次，不再被静默吞掉；
  /// - 返回是否成功，供调用方决定是否进入重试队列（跨会话兜底）。
  Future<bool> reportProgress(
    String itemId,
    int positionTicks, {
    bool played = false,
  }) async {
    final uid = _userId;
    if (_token == null || uid == null) return false;
    final body = <String, dynamic>{
      'ItemId': itemId,
      'PlaybackPositionTicks': positionTicks,
      if (played) 'Played': true,
    };
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _postJson('$baseUrl/Users/$uid/Items/$itemId/UserData', body);
        return true;
      } catch (e) {
        // 瞬时网络错误重试一次（GET 同样的处理），其余失败直接以 false 收场
        if (attempt == 0 && _isTransientNetworkError(e)) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        return false;
      }
    }
    return false;
  }

  /// 标记 / 取消标记「已看」（v2.0.12：详情页横幅的「已看」操作）。
  /// 走与 reportProgress 相同的 UserData 直写端点，只写 Played 字段。
  Future<bool> markPlayed(String itemId, {required bool played}) async {
    final uid = _userId;
    if (_token == null || uid == null) return false;
    final body = <String, dynamic>{'ItemId': itemId, 'Played': played};
    try {
      await _postJson('$baseUrl/Users/$uid/Items/$itemId/UserData', body);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 直接写服务器播放次数（v2.0.135：手动「本机次数补写服务器」）。
  ///
  /// 走与 reportProgress/markPlayed 相同的 UserData 直写端点，body 带
  /// `PlayCount`。Emby 官方开发者确认该端点可更新整个 UserData 对象，
  /// `UserItemDataDto.PlayCount` 是可写字段。调用方须自行保证传入的是
  /// `max(服务器值, 本机值)`——本方法不读服务器、不做比较，只按传入值写。
  ///
  /// 仅由用户手动触发的同步流程调用，不在播放/启动时自动写。
  Future<bool> setPlayCount(String itemId, int count) async {
    final uid = _userId;
    if (_token == null || uid == null || itemId.isEmpty || count < 0) {
      return false;
    }
    final body = <String, dynamic>{'ItemId': itemId, 'PlayCount': count};
    try {
      await _postJson('$baseUrl/Users/$uid/Items/$itemId/UserData', body);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 带鉴权头 + 忽略自签证书的 JSON POST（仅上报进度使用）
  ///
  /// 与旧实现的关键差异：**校验 HTTP 状态码**。旧版 `await res.drain()` 把
  /// 500/503 也当成「成功」，于是服务端实际没写进进度、App 却以为写好了 ——
  /// 正是「另一台手机没记录」的隐性根因之一。现在非 2xx 直接抛异常，让重试
  /// 与状态上报能真正生效。
  Future<void> _postJson(String url, Map<String, dynamic> body) async {
    final client = _newClient(
      connectionTimeout: const Duration(seconds: 6),
    );
    try {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.set(
        'Authorization',
        'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", Version="1.0.0", Token="$_token"',
      );
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        await res.drain();
        throw EmbyException('上报播放进度失败 (${res.statusCode})');
      }
      await res.drain();
    } finally {
      client.close();
    }
  }

  // ---------------- 会话型播放上报（v1.7.73） ----------------
  //
  // 统计页「每日观看时长 / 播放时段 / 常看作品」的数据源是服务器活动日志
  // （/System/ActivityLog/Entries），只有**会话型播放**（网页端、TV 端等）
  // 才会写入。此前本 APP 只走 UserData 直写，活动日志里根本没有本 APP 的
  // 播放事件 —— 1.7.72 按账号过滤后统计页全空，根因即此。
  //
  // 现在起播 / 心跳 / 退出时补发标准会话事件，APP 播放从此与其他客户端
  // 一样进入活动日志（带本账号 UserId），统计页数据真实且只属于本人。
  // 全部尽力而为（失败静默），不影响播放本身，也不进重试队列。

  /// 起播时上报（POST /Sessions/Playing）
  ///
  /// 必须带上 `PlaySessionId` 与**当前续播位置**：
  /// - 不带 PlaySessionId 时，部分 Emby 版本会直接 400（参数不能为空），
  ///   而旧实现把异常静默吞掉 → 活动日志里始终没有 APP 的记录；
  /// - 不带 PositionTicks 时按 0 处理，会把服务端已有续播位置**重置为 0**，
  ///   导致「继续观看」在别的设备上消失。
  Future<void> reportPlaybackStart(
    String itemId, {
    int positionTicks = 0,
    String? playMethod,
    String? mediaSourceId,
    int? audioStreamIndex,
  }) async {
    // 必须与播放 URL 用同一个 PlaySessionId，否则服务端把 Playing
    // 事件和转码会话当成两段独立播放。
    ensurePlaySessionId();
    _sessionItemId = itemId;
    _sessionPlayMethod = playMethod ?? _sessionPlayMethod;
    await _postSession(
      itemId,
      'Playing',
      label: '开始播放上报',
      extra: {
        'PositionTicks': positionTicks,
        'PlayMethod': _sessionPlayMethod,
        'CanSeek': true,
        if (mediaSourceId != null) 'MediaSourceId': mediaSourceId,
        if (audioStreamIndex != null) 'AudioStreamIndex': audioStreamIndex,
      },
    );
  }

  /// 播放中心跳（POST /Sessions/Playing/Progress）
  Future<void> reportPlaybackProgress(
    String itemId,
    int positionTicks, {
    bool paused = false,
  }) async {
    // 会话还没建立（例如起播事件丢失）时补发一次 Playing，避免服务端
    // 收到孤立心跳而忽略；PlaySessionId 保持一致才能算同一段播放。
    if (_playSessionId == null) {
      await reportPlaybackStart(itemId, positionTicks: positionTicks);
    }
    await _postSession(
      itemId,
      'Playing/Progress',
      label: '播放进度上报',
      extra: {
        'PositionTicks': positionTicks,
        'IsPaused': paused,
        'CanSeek': true,
        'PlayMethod': _sessionPlayMethod,
      },
    );
  }

  /// 退出播放时上报（POST /Sessions/Stopped）
  Future<void> reportPlaybackStop(
    String itemId,
    int positionTicks, {
    bool played = false,
  }) async {
    // 停止事件依赖已建立的会话：没有 PlaySessionId 时服务端会直接忽略，
    // 活动日志里就只剩「开始」没有「停止」，观看时长永远算不出来。
    if (_playSessionId == null) {
      await reportPlaybackStart(itemId, positionTicks: positionTicks);
    }
    await _postSession(
      itemId,
      'Stopped',
      label: '停止播放上报',
      extra: {
        'PositionTicks': positionTicks,
        'PlayMethod': _sessionPlayMethod,
        if (played) 'Played': true,
      },
    );
    _playSessionId = null;
    _sessionItemId = null;
  }

  /// 会话事件的统一发送：**先按 query 发，再按 JSON body 兜底**。
  ///
  /// v2.0.2：Emby 10.9 起这些接口用 `[FromQuery]` 绑定模型，只认 query 参数，
  /// body JSON 会被忽略 → ItemId 为空 → 大概率 400/204 但不落活动日志
  /// （和 addToPlaylist 踩的是同一个坑）。Jellyfin 与旧版 Emby 则习惯 body。
  /// 两种都试一遍，任一成功即算成功，并把失败原因写进 [lastSessionError]。
  Future<void> _postSession(
    String itemId,
    String action, {
    required String label,
    required Map<String, dynamic> extra,
  }) async {
    final path = '$baseUrl/Sessions/$action';
    final errors = <String>[];

    // ① query 形态（Emby 10.9+）
    try {
      await _postQueryReturning(path, {
        'ItemId': itemId,
        if (_playSessionId != null) 'PlaySessionId': _playSessionId!,
        ...extra.map((k, v) => MapEntry(k, '$v')),
      });
      lastSessionError = '';
      return;
    } catch (e) {
      errors.add('query: $e');
    }

    // ② body 形态（Jellyfin / 旧版 Emby）
    try {
      await _postJson(path, {
        'ItemId': itemId,
        if (_playSessionId != null) 'PlaySessionId': _playSessionId,
        ...extra,
      });
      lastSessionError = '';
      return;
    } catch (e) {
      errors.add('body: $e');
    }

    lastSessionError = '$label失败（${errors.join(' / ')}）';
    debugPrint('$label failed: ${errors.join(' / ')}');
  }

  /// 会话最后一拍的兜底：应用退出 / 播放页被系统回收时也要把 Stopped 发出去，
  /// 否则活动日志里只有「开始播放」，统计页的观看时长永远配不上对。
  Future<void> flushPlaybackStop(
    int positionTicks, {
    bool played = false,
  }) async {
    final id = _sessionItemId;
    if (id == null || _playSessionId == null) return;
    await reportPlaybackStop(id, positionTicks, played: played);
  }

  /// 带鉴权头的 JSON POST，并返回解码后的响应体（播放列表等写操作后拿回 Id）
  Future<Map<String, dynamic>> _postJsonReturning(
    String url,
    Map<String, dynamic> body,
  ) async {
    final client = _newClient(
      connectionTimeout: const Duration(seconds: 8),
    );
    try {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.set(
        'Authorization',
        'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", Version="1.0.0", Token="$_token"',
      );
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw EmbyException('请求失败 (${res.statusCode})');
      }
      if (text.isEmpty) return const {};
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  static String _overviewOf(Map<String, dynamic> j) {
    final raw = (j['Overview'] as String?)?.trim() ?? '';
    return raw.isEmpty ? '暂无简介' : raw;
  }

  MediaItem _fromJson(Map<String, dynamic> j) {
    final userData = (j['UserData'] as Map<String, dynamic>?) ?? {};
    final streams = (j['MediaStreams'] as List<dynamic>? ?? []);
    String videoCodec = 'H264';
    String audioCodec = 'AAC';
    int channels = 2;
    int height = 1080;
    bool heightFound = false;
    bool hdr = false;
    VideoRange range = VideoRange.unknown;
    int? audioStreamIndex;
    for (final s in streams) {
      final m = s as Map<String, dynamic>;
      final t = m['Type'] as String?;
      if (t == 'Video') {
        videoCodec = (m['Codec'] as String? ?? videoCodec).toUpperCase();
        final h = (m['Height'] as num?)?.toInt() ?? 0;
        if (h > 0) {
          height = h;
          heightFound = true;
        }
        // v2.0.83：动态范围只读视频流。以前 `hasDolbyVision` 竟是用
        // 音轨里的 TrueHD/ATMOS 推断的，导致 SDR 片误报 DV、真 HDR10
        // 片一律显示 SDR。旧版字段 VideoRange 也一并兼容。
        range = parseVideoRange(
          (m['VideoRangeType'] as String?) ?? (m['VideoRange'] as String?),
        );
        hdr = range.isHdr;
      } else if (t == 'Audio') {
        audioCodec = m['Codec'] as String? ?? audioCodec;
        channels = (m['Channels'] as int?) ?? channels;
        audioStreamIndex ??= (m['Index'] as num?)?.toInt();
      }
    }
    // MediaStreams 里没有有效 Height（刮削失败 / strm / NFO 导入的条目很常见）：
    // 退一步从文件名认 `xxx.2160p.WEB-DL` 这类标记。名字里也认不出才用兜底 1080，
    // 否则媒体库按 4K 筛选会永远漏掉这一批片子。
    if (!heightFound) {
      final h = _heightFromName(
        (j['Path'] as String?) ?? (j['Name'] as String?) ?? '',
      );
      if (h != null) {
        height = h;
        heightFound = true;
      }
    }
    final genres = (j['Genres'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    // 标签（对应 NFO 的 <tag></tag>）
    // Emby 部分版本 Fields=Tags 时 Tags 是空数组，真实数据放在 TagItems（对象数组 {Name}）
    final tags = <String>[];
    void addTag(Object? v) {
      final t = (v ?? '').toString().trim();
      if (t.isNotEmpty && !tags.contains(t)) tags.add(t);
    }

    for (final e in (j['Tags'] as List<dynamic>? ?? const [])) {
      addTag(e);
    }
    if (tags.isEmpty) {
      for (final e in (j['TagItems'] as List<dynamic>? ?? const [])) {
        if (e is Map) {
          addTag(e['Name']);
        } else {
          addTag(e);
        }
      }
    }
    final peopleRaw = (j['People'] as List<dynamic>? ?? []);
    final people = <CastMember>[];
    String director = '';
    for (final p in peopleRaw.take(12)) {
      final m = p as Map<String, dynamic>;
      final role = m['Type'] as String?;
      final name = m['Name'] as String? ?? '';
      if (role == 'Director') {
        director = name;
        continue;
      }
      if (role == 'Actor' || role == 'GuestStar') {
        people.add(
          CastMember(
            name: name,
            role: m['Role'] as String? ?? '',
            id: m['Id'] as String?,
            imageTag: m['PrimaryImageTag'] as String?,
            // G4：标准 Emby 无性别字段，只有服务端明确给了 Gender/Sex 才认，
            // 归一不了就是 null，UI 走中性，绝不猜。
            gender: normalizeGender(m['Gender'] ?? m['Sex']),
          ),
        );
      }
    }
    final studios = (j['Studios'] as List<dynamic>? ?? []);
    final studio = studios.isEmpty
        ? ''
        : (((studios.first as Map<String, dynamic>)['Name'] as String?) ?? '');
    final id = j['Id'] as String? ?? '';

    // 字幕轨：Type=Subtitle 的媒体流
    final subtitles = <SubtitleTrackInfo>[];
    // Emby 的 MediaSourceId：字幕路由带上它才算「精确指定来源」，
    // 无此参数的部分服务器版本会直接 404
    final sourceId =
        (j['MediaSources'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map((e) => e['Id'] as String?)
            .firstWhere((e) => e != null && e.isNotEmpty, orElse: () => null) ??
        id;
    for (final s in streams) {
      final m = s as Map<String, dynamic>;
      if (m['Type'] != 'Subtitle') continue;
      final idx = (m['Index'] as num?)?.toInt() ?? 0;
      final codec = ((m['Codec'] as String?) ?? 'srt').toLowerCase();
      final fmt = (codec.contains('ass') || codec.contains('ssa'))
          ? 'ass'
          : (codec.contains('vtt') ? 'vtt' : 'srt');

      // ---- 字幕地址五级候选（v1.7.22 起草，v1.7.25 补齐） ----
      // 各版本 Emby 的字幕提取路由不统一，而且 strm 片源经常只有其中一条能通，
      // 所以这里一次性把所有能想到的路径按可靠性排序列出来，交给 Subtitles.load 逐个试。
      //   1) DeliveryUrl —— 服务器自己给的，最权威
      //   2) /Videos/{id}/{srcId}/Subtitles/{idx}/0/Stream.ext —— 标准路由（带 0 段）
      //   3) 同上去掉 0 段 —— 少数 Emby 版本只认这条
      //   4) /Videos/{id}/Subtitles/{idx}/Stream.ext —— 旧路由
      //   5) /Items/{id}/File?Path=… —— 文件直取，strm 的保底路径
      final delivery =
          ((m['DeliveryUrl'] as String?) ??
                  (m['SubtitleDeliveryUrl'] as String?) ??
                  '')
              .trim();
      final subPath = ((m['Path'] as String?) ?? '').trim();
      final stdRoute =
          '$assetUrl/Videos/$id/$sourceId/Subtitles/$idx/'
          '0/Stream.$fmt?api_key=$_token';
      final noZeroRoute =
          '$assetUrl/Videos/$id/$sourceId/Subtitles/$idx/'
          'Stream.$fmt?api_key=$_token';
      final oldRoute =
          '$assetUrl/Videos/$id/Subtitles/$idx/'
          'Stream.$fmt?api_key=$_token';
      final fileRoute = subPath.isEmpty
          ? ''
          : '$assetUrl/Items/$id/File'
                '?Path=${Uri.encodeQueryComponent(subPath)}&api_key=$_token';

      final ordered = <String>[
        if (delivery.isNotEmpty) _absolutize(delivery),
        stdRoute,
        noZeroRoute,
        oldRoute,
        if (fileRoute.isNotEmpty) fileRoute,
      ];
      // 去重但保持优先级：Set 会打乱顺序，这里手工过滤
      final seen = <String>{};
      final uniq = <String>[
        for (final u in ordered)
          if (u.isNotEmpty && seen.add(u)) u,
      ];
      subtitles.add(
        SubtitleTrackInfo(
          index: idx,
          language: ((m['Language'] as String?) ?? '').trim(),
          displayTitle: ((m['DisplayTitle'] ?? m['Title'] ?? '') as String)
              .trim(),
          codec: codec,
          isDefault: m['IsDefault'] as bool? ?? false,
          isForced: m['IsForced'] as bool? ?? false,
          url: uniq.first,
          altUrls: uniq.skip(1).toList(growable: false),
          sourcePath: subPath,
        ),
      );
    }

    final imageData = (j['ImageTags'] as Map<String, dynamic>?) ?? {};
    final backdropTags = (j['BackdropImageTags'] as List<dynamic>? ?? []);
    // 文件信息：MediaSources[0] 的路径/大小/封装格式（服务器未开放 Path 时为空）
    final sources = (j['MediaSources'] as List<dynamic>? ?? const []);
    final ms0 = sources.isNotEmpty
        ? sources.first as Map<String, dynamic>
        : <String, dynamic>{};
    final msPath = (ms0['Path'] as String?) ?? '';
    // v2.0.62：顶层 Path 与 MediaSources[0].Path 都试一遍。Emby 对非管理员
    // 常隐藏后者但保留前者；两者都空时 NFO 候选为空，系列只能停在「无」。
    final itemPath = (j['Path'] as String?) ?? '';
    final effectivePath = itemPath.trim().isNotEmpty ? itemPath : msPath;
    final msSize = (ms0['Size'] as num?)?.toInt() ?? 0;
    final msContainer =
        ((ms0['Container'] as String?) ?? (j['Container'] as String?) ?? '')
            .trim();
    final String? posterTag = imageData['Primary'] as String?;
    // v2.0.96：绿联的**列表**接口经常整块不下发 `ImageTags`（详情接口才给），
    // 旧实现因此把 posterUrl 判成 null，首页推荐 / 继续观看的封面全是渐变块，
    // 点进详情再返回才有图。判定逻辑见 [primaryImageUrl]。
    final String? posterUrl = primaryImageUrl(
      assetUrl: assetUrl,
      token: _token,
      id: id,
      tag: posterTag,
      tagMapPresent: imageData.isNotEmpty,
    );
    final backdrops = <String>[
      for (var i = 0; i < backdropTags.length; i++)
        '$assetUrl/Items/$id/Images/Backdrop/$i?maxWidth=1280&api_key=$_token&tag=${backdropTags[i]}',
    ];
    // 远程预告片（Emby RemoteTrailers，多为 YouTube 外链）
    final remoteTrailers = (j['RemoteTrailers'] as List<dynamic>? ?? const []);
    final trailerUrls = <String>[
      for (final t in remoteTrailers)
        if (t is Map && (t['Url'] as String?)?.isNotEmpty == true)
          t['Url'] as String,
    ];
    // 额外部分：同一影片的其余 MediaSource（-Cd1/-Cd2 分段、多版本等）。
    // Emby 网页版把「主版本以外的来源」列成「额外部分」。批量 /Items 列表
    // 常只回主版本，详情页会再用 mediaSources() 补一次单条详情，这里先按
    // 列表已带的数据解析（没有就不加）。解析逻辑见 [_extraPartsFromSources]。
    final extraParts = _extraPartsFromSources(sources);
    return MediaItem(
      id: id,
      name: j['Name'] as String? ?? '未命名',
      type: switch (j['Type'] as String?) {
        'Series' => MediaType.series,
        'Season' => MediaType.season,
        'Episode' => MediaType.episode,
        _ => MediaType.movie,
      },
      overview: _overviewOf(j),
      colors: _colorsFor(id),
      year: j['ProductionYear'] as int? ?? 0,
      rating: ((j['CommunityRating'] as num?) ?? 0).toDouble(),
      runtimeMin: (((j['RunTimeTicks'] as int?) ?? 0) / 600000000).round(),
      genres: genres,
      people: people,
      tags: tags,
      subtitles: subtitles,
      studio: studio,
      director: director,
      videoHeight: height,
      videoCodec: videoCodec,
      audioCodec: audioCodec,
      audioChannels: channels,
      container: msContainer.isNotEmpty ? msContainer.toUpperCase() : 'MKV',
      isHdr: hdr,
      hasDolbyVision: range.isDolbyVision,
      videoRange: range,
      audioStreamIndex: audioStreamIndex,
      mediaSourceId: sourceId,
      seriesId: j['SeriesId'] as String?,
      // 分集的 ParentIndexNumber 是「第几季」，Season 条自身的季号在
      // IndexNumber 里；两者取到同一个字段，面板才能统一按 seasonNumber 分组。
      seasonNumber: (j['ParentIndexNumber'] as int?) ??
          (j['Type'] == 'Season' ? (j['IndexNumber'] as int?) : null),
      // Episode 条自身的 IndexNumber 是「第几集」；Season 条的 IndexNumber
      // 已经当成季号用了，不能再当集号。
      episodeNumber:
          j['Type'] == 'Season' ? null : (j['IndexNumber'] as int?),
      parentId: j['ParentId'] as String?,
      childCount: (j['ChildCount'] as num?)?.toInt() ?? 0,
      posterAspect:
          (j['PrimaryImageAspectRatio'] as num?)?.toDouble() ?? 0.6667,
      posterUrl: posterUrl,
      backdropUrl: backdrops.isNotEmpty ? backdrops.first : null,
      backdrops: backdrops,
      trailerUrls: trailerUrls,
      extraParts: extraParts,
      resolutionKnown: heightFound,
      videoUrl: isUgreen
          ? streamUrl(id)
          : '$assetUrl/Videos/$id/stream?Static=true&api_key=$_token',
      addedDaysAgo: _addedDays(j['DateCreated'] as String?),
      filePath: effectivePath,
      fileSizeBytes: msSize,
      dateCreatedMs: DateTime.tryParse(j['DateCreated'] as String? ?? '')
          ?.millisecondsSinceEpoch,
      // 发行日期：Emby 给 ISO8601（2021-12-23T00:00:00.0000000Z），
      // 这里只截到「YYYY-MM-DD」供详情页信息区展示
      premiereDate: _dateOnly(j['PremiereDate'] as String?),
      seriesName: (j['SeriesName'] as String?) ?? '',
      userPlayCount: (userData['PlayCount'] as int?) ?? 0,
      userPlayed: userData['Played'] == true,
      userFavorite: userData['IsFavorite'] == true,
      lastPlayedAt: _parseDate(userData['LastPlayedDate'] as String?),
      resumeProgress: _resumeProgress(
        userData,
        (j['RunTimeTicks'] as int?) ?? 0,
      ),
      resumeSeconds: _resumeSeconds(userData),
    );
  }

  /// 把 Emby 的 ISO8601 日期截成 `YYYY-MM-DD`。
  ///
  /// Emby 常见形态：`2021-12-23T00:00:00.0000000Z`。直接 `substring(0,10)`
  /// 比 `DateTime.parse` 稳（后者遇到 7 位小数秒会抛异常）。形态不对时原样返回。
  static String _dateOnly(String? iso) {
    final s = (iso ?? '').trim();
    if (s.length < 10) return '';
    final head = s.substring(0, 10);
    // 只接受 2021-12-23 这种形态，防止把别的字符串误截
    return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(head) ? head : '';
  }

  /// 上次播放位置（秒）：PlaybackPositionTicks 以 100ns 为单位
  static double? _resumeSeconds(Map<String, dynamic> userData) {
    final pos = (userData['PlaybackPositionTicks'] as int?) ?? 0;
    if (pos <= 0) return null;
    final sec = pos / 10000000.0;
    return sec < 5 ? null : sec;
  }

  static int? _parseDate(String? iso) {
    if (iso == null) return null;
    return DateTime.tryParse(iso)?.millisecondsSinceEpoch;
  }

  /// 媒体库列表：GET /Users/{id}/Views
  ///
  /// 「合集 / BoxSets」是虚拟聚合库，首页不展示。
  /// v2.0.21：收藏夹同步出的「播放列表」视图（collectionType=playlists）
  /// 同样不是媒体库，首页一并隐藏。
  /// 名称判断只对 collectionType 缺失的库生效，避免误伤名字里带「合集」的正常库。
  Future<List<LibraryView>> userViews() async {
    final json = await _getJson('$baseUrl/Users/$_userId/Views');
    final list = (json['Items'] as List<dynamic>? ?? []);
    return list
        .map((e) {
          final m = e as Map<String, dynamic>;
          final imageTags = (m['ImageTags'] as Map<String, dynamic>? ?? {});
          return LibraryView(
            id: m['Id'] as String? ?? '',
            name: m['Name'] as String? ?? '',
            collectionType: m['CollectionType'] as String?,
            imageTag: imageTags['Primary'] as String?,
          );
        })
        .where((v) {
          final t = (v.collectionType ?? '').toLowerCase();
          if (t == 'boxsets' || t == 'collections' || t == 'playlists') {
            return false;
          }
          if (v.collectionType == null || v.collectionType!.isEmpty) {
            final n = v.name.trim();
            final ln = n.toLowerCase();
            if (n == '合集' ||
                n.endsWith('合集') ||
                n == '播放列表' ||
                ln == 'collections' ||
                ln == 'boxsets' ||
                ln == 'box sets' ||
                ln == 'playlists') {
              return false;
            }
          }
          return true;
        })
        .toList();
  }

  /// 指定媒体库内的条目（分页拉全量）
  Future<List<MediaItem>> libraryItems(
    String viewId, {
    String sortBy = 'DateCreated',
  }) async {
    const pageSize = 500;
    final all = <MediaItem>[];
    var start = 0;
    var total = 1 << 30;
    while (start < total && start < 10000) {
      final json = await _getJson(
        '$baseUrl/Users/$_userId/Items',
        query: {
          'ParentId': viewId,
          'Recursive': 'true',
          'IncludeItemTypes': 'Movie,Series',
          'Fields': _kItemFields,
          'SortBy': sortBy,
          'SortOrder': 'Descending',
          'StartIndex': '$start',
          'Limit': '$pageSize',
        },
      );
      total = (json['TotalRecordCount'] as int?) ?? all.length;
      final list = (json['Items'] as List<dynamic>? ?? []);
      if (list.isEmpty) {
        // 兜底：文件夹/混合库里的条目可能不是 Movie/Series 类型，
        // 第一次（带 IncludeItemTypes）拉不到时，去掉类型过滤再拉一次
        if (start == 0 && all.isEmpty) {
          final retry = await _getJson(
            '$baseUrl/Users/$_userId/Items',
            query: {
              'ParentId': viewId,
              'Recursive': 'true',
              'ExcludeItemTypes': 'Folder,Year,Genre',
              'Fields': _kItemFields,
              'SortBy': sortBy,
              'SortOrder': 'Descending',
              'StartIndex': '$start',
              'Limit': '$pageSize',
            },
          );
          final rlist = (retry['Items'] as List<dynamic>? ?? []);
          if (rlist.isEmpty) break;
          all.addAll(_parseItems(retry));
          start += rlist.length;
          if (rlist.length < pageSize) break;
          continue;
        }
        break;
      }
      all.addAll(_parseItems(json));
      start += list.length;
      if (list.length < pageSize) break;
    }
    return all;
  }

  /// 媒体库预览（单页，供首页按库分组行使用，避免拉全量）
  Future<List<MediaItem>> libraryPreview(
    String viewId, {
    int limit = 12,
  }) async {
    Future<List<MediaItem>> fetch(Map<String, String> extra) async {
      final json = await _getJson(
        '$baseUrl/Users/$_userId/Items',
        query: {
          'ParentId': viewId,
          'Recursive': 'true',
          'Fields': _kItemFields,
          'SortBy': 'DateCreated',
          'SortOrder': 'Descending',
          'Limit': '$limit',
          ...extra,
        },
      );
      return _parseItems(json);
    }

    final list = await fetch(const {'IncludeItemTypes': 'Movie,Series'});
    if (list.isNotEmpty) return list;
    // 兜底：文件夹/混合库里的条目可能不是 Movie/Series 类型（如 Video/Folder），
    // 去掉类型过滤再试一次，避免首页整行「暂无内容」
    return fetch(const {'ExcludeItemTypes': 'Folder,Year,Genre'});
  }

  /// 相似推荐（服务端基于标签/演职员/类型关联）
  Future<List<MediaItem>> similar(String itemId) async {
    final json = await _getJson(
      '$baseUrl/Items/$itemId/Similar',
      query: {'UserId': _userId!, 'Limit': '12', 'Fields': _kItemFields},
    );
    return _parseItems(json);
  }

  /// 某演员的作品
  Future<List<MediaItem>> personItems(String personId) async {
    final json = await _getJson(
      '$baseUrl/Users/$_userId/Items',
      query: {
        'PersonIds': personId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Series',
        'Fields': _kItemFields,
        'SortBy': 'ProductionYear,SortName',
        'SortOrder': 'Descending',
        'Limit': '500',
      },
    );
    return _parseItems(json);
  }

  // ---------------------------------------------------------------------------
  // v2.0.63：服务端合集（BoxSet）—— 电影「系列」的真正来源
  //
  // 网页端影片详情「所属合集」用的就是 [boxSetNamesForItem] 里那条
  // `ListItemIds` 查询。前两版直读 .nfo 属于绕远路：服务器只有本地路径、
  // 没有可用的 sidecar 代理，候选必然全部超时。
  // ---------------------------------------------------------------------------

  /// 列出服务器上所有合集。
  Future<List<BoxSetInfo>> allBoxSets() async {
    final json = await _getJson(
      '$baseUrl/Users/$_userId/Items',
      query: {
        'IncludeItemTypes': 'BoxSet',
        'Recursive': 'true',
        'Fields': 'Name,ChildCount,RecursiveItemCount',
        'SortBy': 'SortName',
        'Limit': '2000',
      },
    );
    final items = json['Items'] as List<dynamic>? ?? const <dynamic>[];
    final out = <BoxSetInfo>[];
    for (final m in items) {
      if (m is! Map<String, dynamic>) continue;
      final id = m['Id']?.toString() ?? '';
      final name = (m['Name'] as String? ?? '').trim();
      if (id.isEmpty || name.isEmpty) continue;
      final count =
          (m['ChildCount'] as num?)?.toInt() ??
          (m['RecursiveItemCount'] as num?)?.toInt() ??
          0;
      out.add(BoxSetInfo(id: id, name: name, childCount: count));
    }
    return out;
  }

  /// 某个合集内的影片 Id（`ParentId` 查询）。
  ///
  /// 注意：部分 Emby 版本对 BoxSet 的 ParentId 查询不返回成员，此时
  /// [BoxSetSeriesSync] 会自动降级到 [boxSetNamesForItem] 逐条反查。
  Future<List<String>> boxSetMemberIds(String boxSetId) async {
    final json = await _getJson(
      '$baseUrl/Users/$_userId/Items',
      query: {
        'ParentId': boxSetId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Series',
        'Fields': 'Name',
        'Limit': '2000',
      },
    );
    final items = json['Items'] as List<dynamic>? ?? const <dynamic>[];
    return <String>[
      for (final m in items)
        if (m is Map<String, dynamic>) m['Id']?.toString() ?? '',
    ].where((s) => s.isNotEmpty).toList();
  }

  /// 反查单部影片所属的合集名。
  ///
  /// `ListItemIds` 是 Emby 网页客户端在「所属合集」区块使用的查询参数：
  /// `Users/{uid}/Items?IncludeItemTypes=BoxSet&Recursive=true&ListItemIds={id}`。
  /// 未加入任何合集、或服务端不支持该参数时返回空列表。
  Future<List<String>> boxSetNamesForItem(String itemId) async {
    final json = await _getJson(
      '$baseUrl/Users/$_userId/Items',
      query: {
        'IncludeItemTypes': 'BoxSet',
        'Recursive': 'true',
        'ListItemIds': itemId,
        'Fields': 'Name',
        'Limit': '50',
      },
    );
    final items = json['Items'] as List<dynamic>? ?? const <dynamic>[];
    final out = <String>[];
    for (final m in items) {
      if (m is! Map<String, dynamic>) continue;
      final n = (m['Name'] as String? ?? '').trim();
      if (n.isNotEmpty && !out.contains(n)) out.add(n);
    }
    return out;
  }

  /// 单条详情（详情页「刷新」用）
  Future<MediaItem?> itemDetail(String itemId) async {
    try {
      final json = await _getJson(
        '$baseUrl/Users/$_userId/Items/$itemId',
        query: {'Fields': _kItemFields},
      );
      return _fromJson(json);
    } catch (_) {
      return null;
    }
  }

  /// 演员详情（简介、出生日期），失败返回 null 不影响页面
  Future<Map<String, dynamic>?> personDetails(String personId) async {
    try {
      return await _getJson('$baseUrl/Users/$_userId/Items/$personId');
    } catch (_) {
      return null;
    }
  }

  /// 剧集的分集列表（v2.0.92：按季分组，见 [seasonGroups]）
  Future<List<MediaItem>> episodes(String seriesId) async {
    final json = await _getJson(
      '$baseUrl/Shows/$seriesId/Episodes',
      query: {'UserId': _userId!, 'Fields': _kItemFields},
    );
    final eps = _parseItems(json);
    final list = eps.map((e) {
      // 分集统一标记为 Episode 类型
      return MediaItem(
        id: e.id,
        name: e.name,
        type: MediaType.episode,
        overview: e.overview,
        colors: e.colors,
        year: e.year,
        rating: e.rating,
        runtimeMin: e.runtimeMin,
        genres: e.genres,
        people: e.people,
        tags: e.tags,
        director: e.director,
        videoHeight: e.videoHeight,
        videoCodec: e.videoCodec,
        audioCodec: e.audioCodec,
        audioChannels: e.audioChannels,
        container: e.container,
        isHdr: e.isHdr,
        hasDolbyVision: e.hasDolbyVision,
        videoRange: e.videoRange,
        audioStreamIndex: e.audioStreamIndex,
        mediaSourceId: e.mediaSourceId,
        resumeProgress: e.resumeProgress,
        resumeSeconds: e.resumeSeconds,
        episodeTitle: e.episodeTitle,
        seasonNumber: e.seasonNumber,
        episodeNumber: e.episodeNumber,
        parentId: e.parentId,
        seriesId: e.seriesId,
        videoUrl: e.videoUrl,
        posterUrl: e.posterUrl,
        backdropUrl: e.backdropUrl,
        addedDaysAgo: e.addedDaysAgo,
        userPlayCount: e.userPlayCount,
        userPlayed: e.userPlayed,
        userFavorite: e.userFavorite,
        lastPlayedAt: e.lastPlayedAt,
      );
    }).toList();
    // 服务端一般按 SxxExx 排好，但绿联这类子集实现会混序返回；
    // 分集面板按季分组展示，顺序错了「第 3 集」就会排在「第 1 集」前面。
    list.sort(compareEpisodes);
    return list;
  }

  /// 某一季的分集（v2.0.92）。
  ///
  /// `/Shows/{id}/Episodes?SeasonId=` 是标准 Emby / Jellyfin 的取法；缺
  /// `SeasonId` 的实现（绿联）会自动忽略该参数，于是回全剧 —— 这里按
  /// 季号再过滤一遍，保证「点第 2 季只看到第 2 季」。
  Future<List<MediaItem>> seasonEpisodes(
    String seriesId, {
    String? seasonId,
    required int seasonIndex,
  }) async {
    final json = await _getJson(
      '$baseUrl/Shows/$seriesId/Episodes',
      query: {
        'UserId': _userId!,
        'Fields': _kItemFields,
        if (seasonId != null) 'SeasonId': seasonId,
      },
    );
    final all = _parseItems(json);
    final list = all
        .where((e) => (e.seasonNumber ?? 1) == seasonIndex)
        .toList();
    // 过滤后为空说明这季确实没集，或服务端季号口径不同 —— 交给调用方兜底
    list.sort(compareEpisodes);
    return list;
  }

  /// 剧集的「季」列表（v2.0.92）。
  ///
  /// 标准 Emby / Jellyfin 走 `/Shows/{id}/Seasons`，回来的是 `Season` 条目，
  /// [MediaItem.isSeason] 为真、`seasonNumber` 取自 `IndexNumber`
  /// （特别篇 `Season 0` 也在其中）。部分固件（绿联影视中心）没有这个路由，
  /// 此时**不报错**，退回 `episodes()` 按 `ParentIndexNumber` 分组推导，
  /// 保证「选季 → 选集」这套面板在任何服务端上都有数据可点。
  Future<List<SeasonGroup>> seasons(String seriesId) async {
    var eps = <MediaItem>[];
    try {
      final json = await _getJson(
        '$baseUrl/Shows/$seriesId/Seasons',
        query: {'UserId': _userId!},
      );
      final list = _parseItems(json).where((s) => s.isSeason).toList();
      if (list.length > 1) {
        list.sort((a, b) => (a.seasonNumber ?? 0).compareTo(b.seasonNumber ?? 0));
        return [
          for (final s in list)
            SeasonGroup(
              index: s.seasonNumber ?? 0,
              name: s.name,
              id: s.id,
              posterUrl: s.posterUrl,
              episodeCount: s.childCount,
            ),
        ];
      }
    } catch (_) {
      // 路由不存在 / 只回一条（单季剧）——都落到下面用分集推导
    }
    eps = await episodes(seriesId);
    return seasonGroups(eps);
  }

  /// 主图（海报）地址（v2.0.96）。
  ///
  /// 三态规则：
  ///  · 有 `ImageTags.Primary` → 带 tag（同 tag 命中服务端缓存，最省事）；
  ///  · **整块 `ImageTags` 缺失** → 仍按 id 请求，绿联会现算并返回；
  ///  · 有 `ImageTags` 但没有 `Primary` → 确实没图，返回 null 不发无谓请求。
  ///
  /// 抽成静态方法便于单测：绿联列表接口「不下发 ImageTags」这一点很容易
  /// 被后续改动误伤，而它的症状（封面全空）在沙箱里看不出来。
  @visibleForTesting
  static String? primaryImageUrl({
    required String assetUrl,
    required String? token,
    required String id,
    required String? tag,
    required bool tagMapPresent,
  }) {
    if (id.isEmpty || assetUrl.isEmpty) return null;
    if (tag == null && tagMapPresent) return null;
    final base = '$assetUrl/Items/$id/Images/Primary?maxWidth=800'
        '&api_key=$token';
    return tag != null ? '$base&tag=$tag' : base;
  }

  /// 构造请求 URI：**保留 path 里已内嵌的查询参数**，再叠加显式 [query]，
  /// 最后补 token。
  ///
  /// 旧实现用 `Uri.parse(path).replace(queryParameters: qp)`，会把内嵌的
  /// `?ParentId=..&Recursive=true` 整体覆盖掉，导致过滤条件静默失效
  /// （v2.0.34 修正）。抽成方法便于单测回归。
  @visibleForTesting
  static Uri buildRequestUri(
    String path,
    Map<String, String>? query,
    String token,
  ) {
    final base = Uri.parse(path);
    final qp = <String, String>{
      ...base.queryParameters,
      ...?query,
      'X-Emby-Token': token,
    };
    return base.replace(queryParameters: qp);
  }

  /// 判断一个子条目是否是「本地预告片」。
  ///
  /// Emby 对本地 trailer 文件的识别结果有两种形态：`Type=Trailer`，或
  /// `Type=Video` + `ExtraType=Trailer`；放在 `trailer/` 子目录时路径里也带
  /// `trailer`。任一命中即视为预告片。抽成静态方法便于单测。
  @visibleForTesting
  static bool looksLikeTrailer(Map<String, dynamic> j) {
    final type = ((j['Type'] as String?) ?? '').toLowerCase();
    final extra = ((j['ExtraType'] as String?) ?? '').toLowerCase();
    if (extra == 'trailer' || type == 'trailer') return true;
    // 路径 / 名称 / 媒体源路径任一含 trailer（覆盖 trailer(s)/ 子目录、
    // 以及服务端不回 Path 但 Name 或 MediaSources.Path 带 trailer 的情况）
    final path = ((j['Path'] as String?) ?? '').toLowerCase();
    final name = ((j['Name'] as String?) ?? '').toLowerCase();
    if (path.contains('trailer') || name.contains('trailer')) return true;
    final sources = j['MediaSources'];
    if (sources is List) {
      for (final s in sources) {
        if (s is Map) {
          final p = ((s['Path'] as String?) ?? '').toLowerCase();
          if (p.contains('trailer')) return true;
        }
      }
    }
    return false;
  }

  /// 把 Emby 的 `MediaSources` 列表解析为「非主版本的额外分段」。
  ///
  /// 规律：第一条（或 `Index` 最小、`Id` 与 `MediaSources[0]` 相同）是主版本，
  /// 其余（`-Cd2`、`-Cd3`、另一个分辨率版本…）才是「额外部分」。列表不足 2
  /// 条视为「没有分段」，返回空。抽成静态方法便于 [_fromJson] 与
  /// [mediaSources] / 诊断共用，避免三处逻辑漂移。
  static List<MediaExtraPart> _extraPartsFromSources(dynamic raw) {
    final sources = raw is List ? raw : const <dynamic>[];
    if (sources.length <= 1) return const [];
    final list = sources.whereType<Map<String, dynamic>>().toList()
      ..sort(
        (a, b) => ((a['Index'] as num?)?.toInt() ?? 0).compareTo(
          (b['Index'] as num?)?.toInt() ?? 0,
        ),
      );
    final primaryId = (list.first['Id'] as String?) ?? '';
    final out = <MediaExtraPart>[];
    for (final s in list) {
      final sid = (s['Id'] as String?) ?? '';
      if (sid == primaryId) continue; // 主版本
      final part = MediaExtraPart.fromJson(s);
      if (part != null) out.add(part);
    }
    return out;
  }

  /// 预告片候选入口清单。
  ///
  /// 服务端实现差异极大：标准 Emby、Jellyfin，以及各种兼容实现（会出现纯数字
  /// 条目 id、`/emby` 前缀只转发部分路由等情况）。与其猜哪条路通，不如把所有
  /// 「可能取到预告片」的入口都列出来逐个试，命中即用：
  /// 1. `/Items/{id}/LocalTrailers`、`/Items/{id}/Trailer`、`/Items/{id}/SpecialFeatures`
  /// 2. 老版本 Emby 的用户级路径 `/Users/{uid}/Items/{id}/LocalTrailers`
  /// 3. 子项查询（`ParentId` × `Recursive=false/true`），`/Users/{uid}/Items`
  ///    与 `/Items` 两种写法都试
  ///
  /// 每条都同时试「带 /emby 前缀」与「站点根路径」——不少服务端的 `/emby`
  /// 只是部分路由的别名，专用端点只在根路径下通。
  List<_TrailerProbe> _trailerProbes(String itemId) {
    final origin = '${secure ? 'https' : 'http'}://$host:$port';
    final bases = <String>[baseUrl];
    if (origin != baseUrl) bases.add(origin);
    // v2.0.139：显式要 Path / MediaSources / Container。
    // 否则预告片条目的 filePath 为空、container 落默认 MKV，isStrm 判成
    // false —— v2.0.138 的「strm 强制 MPV / 不回退 Exo」对 strm 预告片
    // 全部落空，表现就是「strm 预告片依旧不出来」。
    const childFields =
        'Path,ExtraType,MediaSources,MediaStreams,Container,Overview,RunTimeTicks';
    final probeQuery = <String, String>{'Fields': childFields};
    final probes = <_TrailerProbe>[];
    for (final b in bases) {
      final tag = b == baseUrl ? '' : '[根] ';
      probes
        ..add(
          _TrailerProbe(
            '${tag}Items/{id}/LocalTrailers',
            '$b/Items/$itemId/LocalTrailers',
            query: probeQuery,
          ),
        )
        ..add(
          _TrailerProbe(
            '${tag}Items/{id}/Trailer',
            '$b/Items/$itemId/Trailer',
            query: probeQuery,
          ),
        )
        ..add(
          _TrailerProbe(
            '${tag}Items/{id}/SpecialFeatures',
            '$b/Items/$itemId/SpecialFeatures',
            query: probeQuery,
            filter: true,
          ),
        )
        ..add(
          _TrailerProbe(
            '${tag}Users/{uid}/Items/{id}/LocalTrailers',
            '$b/Users/$_userId/Items/$itemId/LocalTrailers',
            query: probeQuery,
          ),
        )
        ..add(
          _TrailerProbe(
            '${tag}Users/{uid}/Items/{id}/SpecialFeatures',
            '$b/Users/$_userId/Items/$itemId/SpecialFeatures',
            query: probeQuery,
            filter: true,
          ),
        );
      for (final rec in const ['false', 'true']) {
        probes
          ..add(
            _TrailerProbe(
              '${tag}子项 Users/Items Recursive=$rec',
              '$b/Users/$_userId/Items',
              query: {
                'ParentId': itemId,
                'Recursive': rec,
                'Fields': childFields,
              },
              filter: true,
            ),
          )
          ..add(
            _TrailerProbe(
              '${tag}子项 Items Recursive=$rec',
              '$b/Items',
              query: {
                'ParentId': itemId,
                'Recursive': rec,
                'userId': _userId!,
                'Fields': childFields,
              },
              filter: true,
            ),
          );
      }
    }
    return probes;
  }

  /// 容错解析任意形态的响应：裸数组 / `{Items:[...]}` / 单个条目 DTO。
  ///
  /// [filterTrailer] 为 true 时只保留「看起来像预告片」的条目（花絮集合与
  /// 子项查询用；专用 Trailer/LocalTrailers 端点则整批信任）。
  List<MediaItem> _parseAnyItems(
    dynamic resp, {
    bool filterTrailer = false,
    bool excludeTrailer = false,
    String excludeId = '',
  }) {
    final res = <MediaItem>[];
    for (final e in _rawItems(resp)) {
      if (excludeId.isNotEmpty && (e['Id'] as String?) == excludeId) continue;
      final isTrailer = looksLikeTrailer(e);
      if (filterTrailer && !isTrailer) continue;
      if (excludeTrailer && isTrailer) continue;
      try {
        res.add(_fromJson(e));
      } catch (_) {
        /* 跳过脏数据 */
      }
    }
    return res;
  }

  /// 把任意形态的响应摊平成条目 Map 列表（裸数组 / `{Items:[...]}` / 单条目）。
  List<Map<String, dynamic>> _rawItems(dynamic resp) {
    final List<dynamic> raw = resp is List
        ? resp
        : resp is Map
        ? ((resp['Items'] as List<dynamic>?) ??
              (resp['Id'] == null ? const [] : [resp]))
        : const [];
    return raw.whereType<Map<String, dynamic>>().toList();
  }

  /// 跑单个候选入口。任何异常（404 / 超时 / 脏数据）都退化为空列表。
  ///
  /// 单条 3s 硬超时：候选入口有十几条，若某条把连接挂住，不能让它把详情页
  /// 的预告片区块一起拖住。
  Future<List<MediaItem>> _runProbe(
    _TrailerProbe p, {
    String excludeId = '',
  }) async {
    try {
      final resp = await _getJsonAny(
        p.path,
        query: {...?p.query, 'api_key': _token!},
      ).timeout(const Duration(seconds: 3));
      return _parseAnyItems(
        resp,
        filterTrailer: p.filter,
        excludeTrailer: p.excludeTrailer,
        excludeId: excludeId,
      );
    } catch (_) {
      return const <MediaItem>[];
    }
  }

  /// 全库扫 `Trailer` / `Video`，按影片所在目录前缀过滤。
  ///
  /// Emby 的 `/Items` **忽略 `PathStartsWith`**（实测传了仍返回全库），所以只能
  /// 把库里的 Trailer（通常很少）拉回来在客户端比路径；没有再退回 Video。
  Future<List<MediaItem>> _libraryTrailers(String movieDir) async {
    if (movieDir.isEmpty) return const <MediaItem>[];
    final prefix = movieDir.toLowerCase();
    for (final types in const ['Trailer', 'Video']) {
      try {
        final resp = await _getJsonAny(
          '$baseUrl/Items',
          query: {
            'userId': _userId!,
            'Recursive': 'true',
            'IncludeItemTypes': types,
            // v2.0.139：补 MediaSources / Container，让 strm 预告片也能
            // 被 isStrm 识别（Path 后缀或容器名任一命中即可）。
            'Fields': 'Path,ExtraType,MediaSources,Container',
          },
        );
        final hits = _parseAnyItems(
          resp,
          filterTrailer: true,
        ).where((e) => e.filePath.toLowerCase().startsWith(prefix)).toList();
        if (hits.isNotEmpty) return hits;
      } catch (_) {
        /* 该类型查询失败，退下一个 */
      }
    }
    return const <MediaItem>[];
  }

  /// 影片的预告片（本地文件 / 远程外链来源均可）。
  ///
  /// 策略：按 [_trailerProbes] 逐个入口探测，命中即停；全部落空且服务端自称
  /// `LocalTrailerCount > 0` 时，退化为「全库扫 Trailer/Video + 按影片目录
  /// 前缀筛」。任何一步失败都只退化为空，绝不抛异常。
  Future<List<MediaItem>> trailers(
    String itemId, {
    bool includeLocalChildren = true,
  }) async {
    final out = <MediaItem>[];
    final seen = <String>{};

    // 详情一次取回：Path（推导目录）+ LocalTrailerCount（权威信号）。
    // 同时试 `Fields=LocalTrailers`：部分服务端会把预告片子条目直接内嵌在
    // 条目 DTO 里，这是唯一「不用额外端点」就能拿到 id 的途径。
    var localTrailerCount = 0;
    var movieDir = '';
    try {
      final item = await _getJson(
        '$baseUrl/Users/$_userId/Items/$itemId',
        query: {
          'Fields':
              'Path,ParentId,LocalTrailerCount,LocalTrailers,RemoteTrailers',
        },
      );
      localTrailerCount = (item['LocalTrailerCount'] as num?)?.toInt() ?? 0;
      final path = (item['Path'] as String?) ?? '';
      final sep = path.contains('\\') ? '\\' : '/';
      final idx = path.lastIndexOf(sep);
      // 保留结尾分隔符，避免 ABP-01 误配 ABP-018
      if (idx > 0) movieDir = path.substring(0, idx + 1);
      // 内嵌的预告片 DTO（有就先用，id 直接可播）
      final embedded = item['LocalTrailers'];
      if (embedded is List) {
        for (final e in embedded) {
          if (e is Map<String, dynamic>) {
            try {
              final m = _fromJson(e);
              if (m.id.isNotEmpty && seen.add(m.id)) out.add(m);
            } catch (_) {
              /* 跳过脏数据 */
            }
          }
        }
      }
    } catch (_) {
      /* 详情拿不到就只靠入口探测 */
    }
    if (out.isNotEmpty) return out;

    for (final p in _trailerProbes(itemId)) {
      if (!includeLocalChildren && p.filter) continue;
      for (final e in await _runProbe(p)) {
        if (e.id.isNotEmpty && seen.add(e.id)) out.add(e);
      }
      if (out.isNotEmpty) break; // 命中即停，不再浪费请求
    }

    if (out.isEmpty && includeLocalChildren && localTrailerCount > 0) {
      for (final e in await _libraryTrailers(movieDir)) {
        if (e.id.isNotEmpty && seen.add(e.id)) out.add(e);
      }
    }
    return out;
  }

  /// 「额外部分」候选入口。
  ///
  /// Emby 的「额外部分」有两种来源，两种都要覆盖：
  /// 1. **同一影片的多个 MediaSource**（`-Cd1/-Cd2` 被识别成同一部的分段）——
  ///    由 `MediaItem.extraParts` 承载，不在这里查；
  /// 2. **独立子条目**（分段/花絮被扫成 Extra，`ParentId` 指向本片）——
  ///    网页版的「额外部分」就是列这些，走 `/Items/{id}/SpecialFeatures`
  ///    或子项查询。
  ///
  /// 端点与 `/emby` 前缀的差异和预告片一样大，所以同样两套 baseUrl 都试。
  List<_TrailerProbe> _extraProbes(String itemId) {
    final origin = '${secure ? 'https' : 'http'}://$host:$port';
    final bases = <String>[baseUrl];
    if (origin != baseUrl) bases.add(origin);
    const childFields =
        'Path,ExtraType,MediaSources,MediaStreams,'
        'Overview,RunTimeTicks';
    final probes = <_TrailerProbe>[];
    for (final b in bases) {
      final tag = b == baseUrl ? '' : '[根] ';
      probes
        // Emby 官方的「附加内容」接口：网页版详情页「附加媒体」就是取它。
        // 分段（-cd1/-cd2）若被服务端登记成 AdditionalPart，只有这里能拿到，
        // 而 MediaSources / SpecialFeatures 都可能是空的。
        ..add(
          _TrailerProbe(
            '${tag}Videos/{id}/AdditionalParts',
            '$b/Videos/$itemId/AdditionalParts',
            query: {'Fields': childFields},
            excludeTrailer: true,
          ),
        )
        ..add(
          _TrailerProbe(
            '${tag}Items/{id}/AdditionalParts',
            '$b/Items/$itemId/AdditionalParts',
            query: {'Fields': childFields},
            excludeTrailer: true,
          ),
        )
        ..add(
          _TrailerProbe(
            '${tag}Items/{id}/SpecialFeatures',
            '$b/Items/$itemId/SpecialFeatures',
            excludeTrailer: true,
          ),
        )
        ..add(
          _TrailerProbe(
            '${tag}Users/{uid}/Items/{id}/SpecialFeatures',
            '$b/Users/$_userId/Items/$itemId/SpecialFeatures',
            excludeTrailer: true,
          ),
        );
      for (final rec in const ['false', 'true']) {
        probes
          ..add(
            _TrailerProbe(
              '${tag}子项 Users/Items Recursive=$rec',
              '$b/Users/$_userId/Items',
              query: {
                'ParentId': itemId,
                'Recursive': rec,
                'Fields': childFields,
              },
              excludeTrailer: true,
            ),
          )
          ..add(
            _TrailerProbe(
              '${tag}子项 Items Recursive=$rec',
              '$b/Items',
              query: {
                'ParentId': itemId,
                'Recursive': rec,
                'userId': _userId!,
                'Fields': childFields,
              },
              excludeTrailer: true,
            ),
          );
      }
    }
    return probes;
  }

  /// 影片的「额外部分」：分段 / 花絮等**独立子条目**。
  ///
  /// 只负责第 2 类来源；第 1 类（同一条目的多个 MediaSource）由
  /// `MediaItem.extraParts` 承载，详情页会把两者合并展示。
  /// 预告片会被排除（它们出现在「预告片」栏目）。
  Future<List<MediaItem>> extraParts(String itemId) async {
    final out = <MediaItem>[];
    final seen = <String>{};
    for (final p in _extraProbes(itemId)) {
      for (final e in await _runProbe(p, excludeId: itemId)) {
        if (e.id.isNotEmpty && seen.add(e.id)) out.add(e);
      }
      if (out.isNotEmpty) break; // 命中即停
    }
    if (out.isNotEmpty) return out;

    // 兜底：按影片所在目录前缀全库反查。
    // 这条路不依赖「子条目关系」——只要文件被扫进库，且物理上跟正片同目录，
    // 就能捞到（跳过影片自身与预告片，预告片归「预告片」栏目）。
    //
    // ⚠️ 不能用 `ChildCount == 0` 当闸门：`-cd1`/`-cd2` 这种分段影片，两个文件
    // 属于**同一个条目**，ChildCount 天然就是 0，闸门一卡整条兜底永远不跑——
    // 这正是 15607 一直取不到 cd2 的原因。改为只看目录前缀（精确到影片所在
    // 文件夹，前缀命中率极低，全库扫一次开销可接受），且仅在没有其它来源时跑。
    final (dir, _) = await _movieDirInfo(itemId);
    if (dir.isEmpty) return out;
    final prefix = dir.toLowerCase();
    try {
      final resp = await _getJsonAny(
        '$baseUrl/Items',
        query: {
          'userId': _userId!,
          'Recursive': 'true',
          'IncludeItemTypes': 'Video,Movie,Episode,MusicVideo',
          'Fields': 'Path,ExtraType,MediaSources,MediaStreams,RunTimeTicks',
        },
      ).timeout(const Duration(seconds: 10));
      for (final e in _rawItems(resp)) {
        if (looksLikeTrailer(e)) continue;
        final id = (e['Id'] as String?) ?? '';
        if (id.isEmpty || id == itemId || seen.contains(id)) continue;
        // 路径必须落在**同一个影片文件夹**里（前缀含结尾分隔符），
        // 防止 ABP-01 误配 ABP-018 之类的同级串味
        final p = ((e['Path'] as String?) ?? '').toLowerCase();
        if (!p.startsWith(prefix)) continue;
        try {
          final m = _fromJson(e);
          if (seen.add(m.id)) out.add(m);
        } catch (_) {
          /* 跳过脏数据 */
        }
      }
    } catch (_) {
      /* 全库扫描不可用，返回已拿到的 */
    }
    return out;
  }

  /// 影片的「分段」（同一影片的多个 MediaSource，`-Cd1`/`-Cd2`）。
  ///
  /// 与 [extraParts]（独立子条目）是一条影片「额外部分」的两类互补来源：
  /// 分段是**同一个 Emby 条目**下的多个媒体源；子条目是被扫成独立 Extra 的
  /// 分段/花絮（走 [extraParts]）。
  ///
  /// Emby 在批量 `/Items` 列表查询里常常只回「主版本」那一条 MediaSource，
  /// 完整的多分段只有单条详情 `/Users/{uid}/Items/{id}` 才给全。详情页用这条
  /// 方法补一次单条详情，保证能列出 cd2 及后续分段（网页版能切、App 之前不显
  /// 示的根因即此）。任何失败都退化为空列表。
  Future<List<MediaExtraPart>> mediaSources(String itemId) async {
    try {
      final item = await _getJson(
        '$baseUrl/Users/$_userId/Items/$itemId',
        query: {'Fields': 'MediaSources,MediaStreams,RunTimeTicks'},
      );
      return _extraPartsFromSources(item['MediaSources']);
    } catch (_) {
      return const [];
    }
  }

  /// 把 Emby `MediaSources` **完整**解析为版本列表（含主版本，v2.0.65）。
  ///
  /// 与 [_extraPartsFromSources] 的区别：那个只给「额外部分」（跳过主版本），
  /// 这个按 `Index` 排序后全量返回，并把第一条标记为 `isPrimary`。
  /// 抽成公开静态方法是为了让守卫测试能直接喂 JSON，不依赖网络。
  static List<MediaExtraPart> versionsFromSources(dynamic raw) {
    final sources = raw is List ? raw : const <dynamic>[];
    final list = sources.whereType<Map<String, dynamic>>().toList()
      ..sort(
        (a, b) => ((a['Index'] as num?)?.toInt() ?? 0).compareTo(
          (b['Index'] as num?)?.toInt() ?? 0,
        ),
      );
    final out = <MediaExtraPart>[];
    for (var i = 0; i < list.length; i++) {
      final part = MediaExtraPart.fromJson(list[i]);
      if (part != null) out.add(part.copyWith(isPrimary: i == 0));
    }
    return out;
  }

  /// 影片的「版本」列表（Emby 网页端详情页那个 `版本 UHD · 20.31 GB` 下拉）。
  ///
  /// Emby 把同一部片的多个文件（4K / 1080p / 不同压制）合并成**一个 Item
  /// 下的多个 MediaSource**；批量 `/Items` 查询往往只回主版本，完整列表必须
  /// 走单条详情。这里一次请求同时供「版本选择器」与「额外部分」使用：
  /// 详情页拿到结果后按 `isPrimary` 拆成两份，避免为同一份数据发两次请求。
  ///
  /// 少于 2 条时调用方不渲染选择器（单版本没有可切换的东西）。
  /// 任何失败静默返回空列表，不影响原有详情页。
  Future<List<MediaExtraPart>> mediaVersions(String itemId) async {
    try {
      final item = await _getJson(
        '$baseUrl/Users/$_userId/Items/$itemId',
        query: {'Fields': 'MediaSources,MediaStreams,RunTimeTicks,Path'},
      );
      return versionsFromSources(item['MediaSources']);
    } catch (_) {
      return const <MediaExtraPart>[];
    }
  }

  /// 影片所在目录（**带结尾分隔符**，避免 ABP-01 误配 ABP-018）+ 子条目数。
  ///
  /// `childCount` 为 0 表示服务端明确说「没有子条目」；拿不到详情时返回
  /// `('', 0)`，调用方据此跳过全库扫描。
  Future<(String, int)> _movieDirInfo(String itemId) async {
    try {
      final item = await _getJson(
        '$baseUrl/Users/$_userId/Items/$itemId',
        query: {'Fields': 'Path,ChildCount'},
      );
      final path = (item['Path'] as String?) ?? '';
      final sep = path.contains('\\') ? '\\' : '/';
      final idx = path.lastIndexOf(sep);
      final dir = idx > 0 ? path.substring(0, idx + 1) : '';
      // ChildCount 缺省时按 -1（未知）处理，避免误判成「没有子条目」
      final cc = (item['ChildCount'] as num?)?.toInt() ?? -1;
      return (dir, cc);
    } catch (_) {
      /* 读不到就当没有 */
    }
    return ('', 0);
  }

  /// 预告片抓取诊断：逐条列出每个候选入口的真实结果，供详情页展示。
  Future<List<String>> trailerDiag(String itemId) async {
    final log = <String>[];
    // ── 分段（同一影片的 MediaSources：-Cd1/-Cd2）──
    // 放在最前面：这是「额外部分」最常见的一类来源，而且只依赖单条详情，
    // 不受下面 SpecialFeatures/子项一堆 404 的干扰。若这里是 0 条，说明服务端
    // 根本没把 cd2 作为 MediaSource 返回，App 侧无从显示，需另找入口。
    try {
      final item = await _getJson(
        '$baseUrl/Users/$_userId/Items/$itemId',
        query: {'Fields': 'MediaSources,MediaStreams,RunTimeTicks,Path'},
      ).timeout(const Duration(seconds: 4));
      final raws = (item['MediaSources'] as List<dynamic>?) ?? const [];
      final parts = _extraPartsFromSources(raws);
      log.add('[分段] MediaSources=${raws.length} 条 · 额外分段 ${parts.length} 个');
      for (final p in parts.take(6)) {
        log.add('    • ${p.name} | ${p.path}');
      }
    } on EmbyException catch (e) {
      log.add('[分段] 读取失败: ${e.message}');
    } catch (e) {
      log.add('[分段] 读取失败: $e');
    }

    try {
      final item = await _getJson(
        '$baseUrl/Users/$_userId/Items/$itemId',
        query: {
          'Fields':
              'Path,LocalTrailerCount,RemoteTrailerCount,RemoteTrailers,'
              'LocalTrailers',
        },
      );
      log.add(
        'LocalTrailerCount=${item['LocalTrailerCount'] ?? '-'} · '
        'RemoteTrailerCount=${item['RemoteTrailerCount'] ?? '-'}\n'
        '内嵌 LocalTrailers=${(item['LocalTrailers'] as List?)?.length ?? 0} 条\n'
        'Path=${item['Path'] ?? '-'}',
      );
    } catch (e) {
      log.add('详情读取失败: $e');
    }

    var hitLabel = '';
    for (final p in _trailerProbes(itemId)) {
      try {
        final resp = await _getJsonAny(
          p.path,
          query: {...?p.query, 'api_key': _token!},
        ).timeout(const Duration(seconds: 4));
        final int total = resp is List
            ? resp.length
            : resp is Map
            ? ((resp['Items'] as List<dynamic>?)?.length ??
                  (resp['Id'] == null ? 0 : 1))
            : 0;
        final items = _parseAnyItems(resp, filterTrailer: p.filter);
        log.add(
          '${items.isNotEmpty ? '✅' : '·'} ${p.label} · $total 项 · 命中 ${items.length}',
        );
        if (items.isNotEmpty) {
          if (hitLabel.isEmpty) hitLabel = p.label;
          for (final e in items.take(2)) {
            log.add('    • ${e.name} | ${e.filePath}');
          }
        }
      } on EmbyException catch (e) {
        log.add('· ${p.label} · ${e.message}');
      } catch (e) {
        log.add('· ${p.label} · ${e.runtimeType}');
      }
    }
    log.add(hitLabel.isEmpty ? '❌ 所有入口均未取到预告片' : '✅ 可用入口: $hitLabel');

    // 额外部分（分段/花絮）探测：与预告片同一套思路，单独一段
    var extraLabel = '';
    for (final p in _extraProbes(itemId)) {
      try {
        final resp = await _getJsonAny(
          p.path,
          query: {...?p.query, 'api_key': _token!},
        ).timeout(const Duration(seconds: 4));
        final raws = _rawItems(resp)
            .where((e) => (e['Id'] as String?) != itemId)
            .toList();
        final got = _parseAnyItems(
          resp,
          excludeTrailer: true,
          excludeId: itemId,
        );
        log.add(
          '${got.isNotEmpty ? '✅' : '·'} [额外] ${p.label} · ${raws.length} 项 · 命中 ${got.length}',
        );
        if (got.isNotEmpty) {
          if (extraLabel.isEmpty) extraLabel = p.label;
          for (final e in got.take(2)) {
            log.add('    • ${e.name} | ${e.filePath}');
          }
        }
      } on EmbyException catch (e) {
        log.add('· [额外] ${p.label} · ${e.message}');
      } catch (e) {
        log.add('· [额外] ${p.label} · ${e.runtimeType}');
      }
    }
    log.add(extraLabel.isEmpty ? '❌ 额外部分：所有入口均未取到' : '✅ 额外部分可用入口: $extraLabel');

    // ── [同目录] 全库反查：和正片同一个文件夹里的其它视频 ──
    // 分段（-cd2）无论被服务端存成 AdditionalPart、Extra 还是独立条目，
    // 只要文件进了库就一定落在这里。这一段最能一锤定音。
    try {
      final (dir, _) = await _movieDirInfo(itemId)
          .timeout(const Duration(seconds: 4));
      if (dir.isEmpty) {
        log.add('[同目录] 读取影片路径失败，跳过');
      } else {
        final resp = await _getJsonAny(
          '$baseUrl/Items',
          query: {
            'userId': _userId!,
            'Recursive': 'true',
            'IncludeItemTypes': 'Video,Movie,Episode,MusicVideo',
            'Fields': 'Path,ExtraType,Name',
          },
        ).timeout(const Duration(seconds: 12));
        final prefix = dir.toLowerCase();
        final sibs = _rawItems(resp).where((e) {
          final id = (e['Id'] as String?) ?? '';
          if (id.isEmpty || id == itemId) return false;
          final p = ((e['Path'] as String?) ?? '').toLowerCase();
          return p.startsWith(prefix);
        }).toList();
        log.add('[同目录] $dir → 其它视频 ${sibs.length} 个');
        for (final e in sibs.take(8)) {
          final type = (e['Type'] as String?) ?? '-';
          final extra = (e['ExtraType'] as String?) ?? '';
          log.add(
            '    • ${e['Name'] ?? '-'} [$type${extra.isEmpty ? '' : '/$extra'}] '
            '| ${e['Path'] ?? '-'}',
          );
        }
      }
    } on EmbyException catch (e) {
      log.add('[同目录] 读取失败: ${e.message}');
    } catch (e) {
      log.add('[同目录] 读取失败: $e');
    }
    return log;
  }

  /// 收藏 / 取消收藏
  Future<bool> toggleFavorite(String itemId, bool favorite) async {
    final path = favorite ? 'FavoriteItems' : 'FavoriteItems/Delete';
    final method = favorite ? 'POST' : 'DELETE';
    await _request(
      '$baseUrl/Users/$_userId/$path/$itemId?X-Emby-Token=$_token',
      method: method,
    );
    return favorite;
  }

  /// 收藏的演员（Emby 中 Person 也可被收藏）
  /// 不同 Emby 版本参数支持不一致，做两次探测：
  /// 1) Filters=IsFavorite  2) IsFavorite=true
  Future<List<CastMember>> favoritePersons() async {
    Future<List<CastMember>> query(Map<String, String> extra) async {
      final json = await _getJson(
        '$baseUrl/Users/$_userId/Items',
        query: {
          'Recursive': 'true',
          'IncludeItemTypes': 'Person',
          'Fields': 'PrimaryImageAspectRatio',
          'Limit': '300',
          ...extra,
        },
      );
      final raw = json['Items'] as List? ?? const [];
      return raw
          .map((e) {
            final m = e as Map<String, dynamic>;
            final tags = m['ImageTags'] as Map<String, dynamic>?;
            return CastMember(
              name: m['Name'] as String? ?? '',
              role: m['Role'] as String? ?? '',
              id: m['Id'] as String?,
              imageTag: tags?['Primary'] as String?,
              gender: normalizeGender(m['Gender'] ?? m['Sex']),
            );
          })
          .where((e) => e.id != null && e.name.isNotEmpty)
          .toList();
    }

    try {
      var list = await query({'Filters': 'IsFavorite'});
      if (list.isEmpty) list = await query({'IsFavorite': 'true'});
      return list;
    } catch (_) {
      return const [];
    }
  }

  // ---------------- 收藏夹 ↔ 服务端播放列表（v1.7.65） ----------------
  //
  // Emby 没有「收藏夹」概念，最接近的是 **Playlist（播放列表）**：网页端可见、
  // 可重命名、随账号存在于服务端，换设备/重装登录后自动回来。因此 App 把自建
  // 收藏夹映射到服务端 Playlist，实现多设备同步 + 自动恢复。
  //
  // 各版本 Emby 的播放列表路由不完全一致（/Playlists 与 /Users/{uid}/Playlists
  // 两种基址、/Items 与 /Items/Add 两种追加路由），这里逐个端点探测，任一环节
  // 失败都**静默回退为「仅本地收藏夹」**，绝不影响正常播放。

  /// 最近一次播放列表操作（创建/改名/增删条目）的失败原因。
  /// 空字符串 = 没有失败或未发生过操作。同步流程读取它给用户提示（v1.7.69）。
  String lastPlaylistError = '';

  /// 最近一次活动日志统计的账号匹配诊断（v2.0）。
  /// 形如「日志播放 128 条，本账号 128 条」；匹配为 0 时统计页空态会原样展示，
  /// 便于确认是权限、日志保留期还是账号格式问题。
  String lastActivityDiag = '';

  /// 最近一次会话型播放上报的失败原因（v2.0.1）。
  /// 空字符串 = 没有失败。会话事件是尽力而为的，但失败要让用户看得见，
  /// 否则又会出现「活动日志里没有 APP 记录」却无从排查的情况。
  String lastSessionError = '';

  /// 本次播放的会话 Id（Emby 用它把 Start/Progress/Stop 串成同一次播放）
  String? _playSessionId;

  /// 当前会话正在播的条目 Id（Stopped 事件与应用退出时的兜底上报用）
  String? _sessionItemId;

  /// 创建播放列表，返回服务端 Id（失败返回 null，具体原因见 [lastPlaylistError]）
  ///
  /// v1.7.68 关键修正：**Emby 创建播放列表的参数在 URL query 上，不在 JSON body**。
  /// 之前把 `Name`/`Ids` 放进 body，服务端读不到 → 创建出"成功但空名空片"的播放列表，
  /// 并返合法 Id，最终把本地好名字用空壳覆盖掉（v1.7.67 事故根因）。
  /// 现在改为 `POST /Playlists?Name=..&Ids=..&UserId=..`（body 留空）。
  ///
  /// v1.7.69：① 补 `MediaType=Video`；② 部分 Emby 版本 2xx 但**空 body 不回 Id**——
  /// 此时重新拉播放列表按名字匹配兜底；③ 失败原因写入 [lastPlaylistError]，
  /// 不再"静默失败只说待重试"。
  Future<String?> createPlaylist(String name, List<String> itemIds) async {
    final uid = _userId;
    if (_token == null || uid == null) {
      lastPlaylistError = '未登录';
      return null;
    }
    lastPlaylistError = '';
    final query = <String, String>{
      'Name': name,
      'UserId': uid,
      'MediaType': 'Video',
    };
    if (itemIds.isNotEmpty) query['Ids'] = itemIds.join(',');
    Object? lastErr;
    for (final path in [
      '$baseUrl/Users/$uid/Playlists',
      '$baseUrl/Playlists',
    ]) {
      try {
        final json = await _postQueryReturning(path, query);
        final id = (json['Id'] ?? json['ItemId'])?.toString();
        if (id != null && id.isNotEmpty) return id;
        // 2xx 但没回 Id：可能已创建（空 body 版本），按名字找一遍
        final byName = await _findPlaylistIdByName(name);
        if (byName != null) return byName;
        lastErr = EmbyException('服务端已响应但未返回播放列表 Id');
      } catch (e) {
        lastErr = e;
      }
    }
    lastPlaylistError = lastErr?.toString() ?? '未知错误';
    return null;
  }

  /// 按名字查找服务端播放列表 Id（找不到返回 null）
  Future<String?> _findPlaylistIdByName(String name) async {
    try {
      for (final p in await listPlaylists()) {
        if (p.name == name) return p.id;
      }
    } catch (_) {}
    return null;
  }

  /// POST 带 query 参数、body 留空（Emby 部分端点如创建播放列表只认 query）。
  Future<Map<String, dynamic>> _postQueryReturning(
    String path,
    Map<String, String> query,
  ) async {
    final qp = <String, String>{...query, 'X-Emby-Token': _token!};
    final uri = Uri.parse(path).replace(queryParameters: qp);
    final client = _newClient(
      connectionTimeout: const Duration(seconds: 8),
    );
    try {
      final req = await client.postUrl(uri);
      req.headers.set(
        'Authorization',
        'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", Version="1.0.0", Token="$_token"',
      );
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw EmbyException('请求失败 (${res.statusCode})');
      }
      if (text.isEmpty) return const {};
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  /// 向播放列表追加条目（失败返回 false，原因见 [lastPlaylistError]）
  ///
  /// v2.0.1 关键修正：Emby 的加片接口 `POST /Playlists/{id}/Items` 只认
  /// **query 参数**（`Ids` / `UserId`），旧实现把 `Ids` 放在 JSON body 里，
  /// 服务端照样返回 2xx 但一条都没加 —— 表现就是「播放列表建出来了、片单
  /// 却是空的」。与 v1.7.68 修 `createPlaylist` 是同一类问题。
  Future<bool> addToPlaylist(String playlistId, List<String> itemIds) async {
    if (_token == null || itemIds.isEmpty) return false;
    final query = <String, String>{
      'Ids': itemIds.join(','),
      if (_userId != null) 'UserId': _userId!,
    };
    // 标准端点优先；/Items/Add 是部分版本的别名，留作兜底
    for (final path in [
      '$baseUrl/Playlists/$playlistId/Items',
      '$baseUrl/Playlists/$playlistId/Items/Add',
    ]) {
      try {
        await _postQueryReturning(path, query);
        lastPlaylistError = '';
        return true;
      } catch (e) {
        lastPlaylistError = '加片失败: $e';
      }
    }
    return false;
  }

  /// 从播放列表移除条目
  Future<bool> removeFromPlaylist(
    String playlistId,
    List<String> itemIds,
  ) async {
    if (_token == null || itemIds.isEmpty) return false;
    try {
      final ids = itemIds.map(Uri.encodeQueryComponent).join(',');
      await _request(
        '$baseUrl/Playlists/$playlistId/Items?Ids=$ids',
        method: 'DELETE',
      );
      return true;
    } catch (e) {
      lastPlaylistError = '移片失败: $e';
      return false;
    }
  }

  /// 重命名播放列表（Emby 把播放列表当 Item）
  ///
  /// v1.7.68：先 `GET /Users/{uid}/Items/{id}` 取完整对象，只改 `Name` 再
  /// `POST /Items/{id}` 写回——避免只发 `{Id,Name}` 把其它字段（如
  /// PlaylistItems 的引用）整包覆盖导致丢片。
  ///
  /// v2.0.4 修复：Emby 的 `ItemUpdateService.UpdateItem` 会对
  /// `request.ProviderIds` 直接 `.ToList()`，而 GET 默认不返回 `ProviderIds`
  /// → null → 400。补空字典/空集合。
  /// v2.0.16 兜底：最小 body 重试。
  /// v2.0.20：用户服务器对 `POST /Items/{id}` 两种 body 都仍 400（实测
  /// 「人妻」改名永远失败）。补两层：
  /// ③ **完整字段回传** —— GET 带 `Fields=ProviderIds,PlaylistItems,…`
  ///    （引用/集合字段给真实值而非补空，部分 Emby 版本只认这个）；
  /// ④ **重建式改名**（终极兜底，必成）—— 用创建/删除接口（实测可用）
  ///    新建目标名列表（片单按 [itemIds]，即本地片单）→ 删除旧列表。
  ///    播放列表 Id 会变，调用方（_reconcileUpload）拿到返回的新 Id 换绑。
  ///    若服务端已有目标名残留列表（上轮删旧失败）则复用它并补差集，幂等。
  ///
  /// 成功返回（可能变化的）播放列表 Id；失败返回 null（原因见
  /// [lastPlaylistError]）。
  Future<String?> renamePlaylist(
    String playlistId,
    String name, {
    List<String>? itemIds,
  }) async {
    if (_token == null) return null;
    Object? lastErr;
    // ① 整包回传（保其它元数据字段原样）
    try {
      final m = await _getJson('$baseUrl/Users/$_userId/Items/$playlistId');
      m['Name'] = name;
      // Emby 的 UpdateItem 对集合字段直接解引用，DTO 缺省为 null 即 400：
      // 补空值保证形态完整（播放列表无这些元数据，补空不会丢数据）
      m['ProviderIds'] ??= <String, String>{};
      for (final f in const [
        'Genres',
        'Tags',
        'Studios',
        'People',
        'GenreItems',
        'ArtistItems',
        'AlbumArtists',
        'AirDays',
        'LockedFields',
        'ProductionLocations',
        'Taglines',
      ]) {
        m[f] ??= const [];
      }
      await _postJsonReturning('$baseUrl/Items/$playlistId', m);
      return playlistId;
    } catch (e) {
      lastErr = e;
    }
    // ② 最小 body 重试（仅名字 + 空集合）
    try {
      await _postJsonReturning('$baseUrl/Items/$playlistId', {
        'Id': playlistId,
        'Name': name,
        'ProviderIds': <String, String>{},
        'LockedFields': const [],
        'Genres': const [],
        'Tags': const [],
        'Studios': const [],
        'People': const [],
      });
      return playlistId;
    } catch (e) {
      lastErr = e;
    }
    // ③ 完整字段回传：GET 带 Fields 让服务端吐出真实的集合/引用值
    //   （PlaylistItems 引用原样带回，UpdateItem 才不挑刺）
    try {
      final m = await _getJson(
        '$baseUrl/Users/$_userId/Items/$playlistId',
        query: const {
          'Fields':
              'ProviderIds,Genres,Tags,Studios,People,GenreItems,'
              'ArtistItems,AlbumArtists,PlaylistItems',
        },
      );
      m['Name'] = name;
      m['ProviderIds'] ??= <String, String>{};
      await _postJsonReturning('$baseUrl/Items/$playlistId', m);
      return playlistId;
    } catch (e) {
      lastErr = e;
    }
    // ④ 重建式改名：绕开 UpdateItem 端点（该服务器上永远 400）。
    //    创建/删除/加片接口均为独立端点，实测可用。
    try {
      final lists = await listPlaylists();
      final old = lists.where((p) => p.id == playlistId).toList();
      final oldItems = old.isEmpty ? const <String>[] : old.first.itemIds;
      // 上轮「新列表已建但删旧失败」的残留 → 复用，防止每次重试都新建
      String? target;
      for (final p in lists) {
        if (p.name == name && p.id != playlistId) {
          target = p.id;
          break;
        }
      }
      if (target != null) {
        final have = Set<String>.from(
          lists.firstWhere((p) => p.id == target).itemIds,
        );
        final missing = (itemIds ?? oldItems)
            .where((e) => !have.contains(e))
            .toList();
        if (missing.isNotEmpty) await addToPlaylist(target, missing);
      } else {
        target = await createPlaylist(name, itemIds ?? oldItems);
      }
      if (target == null) {
        lastPlaylistError = '改名失败: 重建播放列表失败（$lastErr / $lastPlaylistError）';
        return null;
      }
      if (!await deletePlaylist(playlistId)) {
        lastPlaylistError =
            '改名失败: 新列表已建但删除旧列表失败（$lastPlaylistError），'
            '下轮同步自动重试';
        return null;
      }
      return target;
    } catch (e) {
      lastPlaylistError = '改名失败: $lastErr / $e';
      return null;
    }
  }

  /// 删除播放列表
  Future<bool> deletePlaylist(String playlistId) async {
    if (_token == null) return false;
    try {
      await _request('$baseUrl/Items/$playlistId', method: 'DELETE');
      return true;
    } catch (e) {
      lastPlaylistError = '删除失败: $e';
      return false;
    }
  }

  /// 拉取服务端所有播放列表（含其子条目 Id）。失败返回空列表。
  Future<List<ServerPlaylist>> listPlaylists() async {
    final uid = _userId;
    if (_token == null || uid == null) return const [];
    try {
      final json = await _getJson(
        '$baseUrl/Users/$uid/Items',
        query: {
          'IncludeItemTypes': 'Playlist',
          'Fields': 'PlaylistItems,ChildCount',
          'Recursive': 'true',
          'Limit': '100',
        },
      );
      final out = <ServerPlaylist>[];
      for (final e in (json['Items'] as List? ?? const [])) {
        final m = e as Map<String, dynamic>;
        final id = (m['Id'] as String?) ?? '';
        if (id.isEmpty) continue;
        final name = (m['Name'] as String?) ?? '';
        // 优先读 PlaylistItems 内联字段；部分版本不返回则逐个回拉（更可靠）
        final ids = <String>[];
        final rawItems = m['PlaylistItems'];
        if (rawItems is List) {
          for (final it in rawItems) {
            if (it is Map && it['Id'] != null) ids.add(it['Id'].toString());
          }
        }
        if (ids.isEmpty && (m['ChildCount'] as int? ?? 0) > 0) {
          try {
            final pj = await _getJson('$baseUrl/Playlists/$id/Items');
            for (final it in (pj['Items'] as List? ?? const [])) {
              if (it is Map && it['Id'] != null) ids.add(it['Id'].toString());
            }
          } catch (_) {}
        }
        out.add(ServerPlaylist(id, name, ids));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// 演员头像地址。
  /// [maxWidth] 按使用场景给：网格 / 小头像沿用默认 200；演员详情资料卡把
  /// 头像框成 82×102 卡片后需要更清晰的图，传 400（v2.0.61）。此前详情页
  /// 把 200px 缩略图放大铺成满幅 340dp banner，既发糊又构图被切。
  String personImageUrl(String personId, String? tag, {int maxWidth = 200}) {
    final t = tag != null ? '&tag=$tag' : '';
    return '$assetUrl/Items/$personId/Images/Primary?maxWidth=$maxWidth&api_key=$_token$t';
  }

  /// 是否为可自动重试的网络瞬断。
  /// Android 上 Wi-Fi/移动数据切换、锁屏唤醒、服务器重启瞬间，dart:io 常抛
  /// ECONNABORTED("Software caused connection abort") / ECONNRESET，
  /// GET 幂等，稍候重试一次通常即可恢复，不必直接把错误甩给用户。
  bool _isTransientNetworkError(Object e) {
    if (e is SocketException || e is HttpException) {
      final m = e.toString().toLowerCase();
      return m.contains('connection abort') ||
          m.contains('connection reset') ||
          m.contains('connection closed') ||
          m.contains('broken pipe') ||
          m.contains('network is unreachable');
    }
    return false;
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, String>? query,
  }) async {
    final d = await _getJsonAny(path, query: query);
    return d as Map<String, dynamic>;
  }

  /// 与 [_getJson] 同款（鉴权 + 超时 + 瞬断重试），但**不强制返回 Map**：
  /// 有些 Emby 端点（如 `/Items/{id}/Trailer`）直接返回 JSON 数组，
  /// 强行 `as Map` 会抛错被上层吞掉，这里原样返回 `dynamic`。
  Future<dynamic> _getJsonAny(String path, {Map<String, String>? query}) async {
    if (_token == null || _userId == null) throw EmbyException('请先登录');
    final uri = buildRequestUri(path, query, _token!);
    for (var attempt = 0; ; attempt++) {
      // 连接超时：避免某个库的请求挂起把首页其它行的加载一起堵住
      final client = _newClient(
        connectionTimeout: const Duration(seconds: 10),
      );
      try {
        final req = await client.getUrl(uri);
        req.headers.set('X-Emby-Token', _token!);
        // 部分服务端只认 `X-Emby-Authorization`（而非 `Authorization`），
        // 缺这个头时中间件会直接 404 隐藏路由。两个都带上最稳。
        const authHdr =
            'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", Version="1.0.0"';
        req.headers.set('X-Emby-Authorization', '$authHdr, Token="$_token"');
        req.headers.set(
          'Authorization',
          'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", Version="1.0.0", Token="$_token"',
        );
        final res = await req.close();
        final body = await res.transform(utf8.decoder).join();
        if (res.statusCode != 200) {
          throw EmbyException('请求失败 (${res.statusCode})');
        }
        return jsonDecode(body);
      } catch (e) {
        // 网络瞬断自动重试一次（GET 幂等，安全）
        if (attempt == 0 && _isTransientNetworkError(e)) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        rethrow;
      } finally {
        client.close();
      }
    }
  }

  /// 下载原始字节（外挂字幕 / 图片等）。与 _getJson 同款鉴权头 + 忽略自签证书，
  /// 让字幕叠加层等非 video_player 通道的下载，与视频一样能过 LAN 证书与头鉴权。
  /// 字幕响应的体积上限（v1.7.28）。
  ///
  /// 8MB 对任何文本字幕都绰绰有余（一集 45 分钟的对白 SRT 通常 50–80KB），
  /// 而 `/Items/{id}/File` 这类端点在 strm 片源上偶尔会**直接返回视频本体**，
  /// 几 GB 一次性读进内存就是 OOM 闪退。这里把上限当硬闸门。
  static const int kMaxSubtitleBytes = 8 * 1024 * 1024;

  /// 最近一次字幕下载的诊断信息，供播放页提示「字幕：xx（失败原因）」
  String subtitleDiag = '';

  Future<List<int>?> fetchBytes(String url) async {
    subtitleDiag = '';
    var r = await _fetchBytesOnce(url);
    if (r == null) {
      // 偶发失败（连接被复用到已关闭的 socket、服务器瞬时 5xx）
      // 在 600ms 后重试一次 —— 对应「字幕有时加载不出来，重开 App 才好」
      await Future<void>.delayed(const Duration(milliseconds: 600));
      r = await _fetchBytesOnce(url);
      if (r != null) subtitleDiag = '';
    }
    return r;
  }

  Future<List<int>?> _fetchBytesOnce(String url) async {
    if (_token == null) return null;
    final client = _newClient(
      connectionTimeout: const Duration(seconds: 10),
    );
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('X-Emby-Token', _token!);
      req.headers.set(
        'Authorization',
        'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", '
            'Version="1.0.0", Token="$_token"',
      );
      req.headers.set(HttpHeaders.acceptHeader, '*/*');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        subtitleDiag = 'HTTP ${res.statusCode}';
        return null;
      }

      // ① 先看声明长度，超限一个字节都不收
      final declared = res.contentLength;
      if (declared > kMaxSubtitleBytes) {
        subtitleDiag = '响应 ${_mb(declared)} 超过上限，判定不是字幕';
        return null;
      }

      // ② 流式读取，边读边查上限
      final buf = <int>[];
      var over = false;
      await for (final chunk in res.timeout(const Duration(seconds: 15))) {
        buf.addAll(chunk);
        if (buf.length > kMaxSubtitleBytes) {
          over = true;
          break;
        }
      }
      if (over) {
        subtitleDiag = '响应超过 ${_mb(kMaxSubtitleBytes)} 上限，判定不是字幕';
        return null;
      }

      // ③ 视频魔数嗅探：MKV 的 EBML 头 / MP4 的 ftyp box
      final magic = _videoMagic(buf);
      if (magic != null) {
        subtitleDiag = '服务器返回的是 $magic 视频本体，不是字幕';
        return null;
      }
      return buf;
    } catch (e) {
      subtitleDiag = '下载失败：$e';
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static String _mb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';

  /// 返回命中的视频格式名，不是视频则返回 null
  static String? _videoMagic(List<int> b) {
    if (b.length >= 4 &&
        b[0] == 0x1A &&
        b[1] == 0x45 &&
        b[2] == 0xDF &&
        b[3] == 0xA3) {
      return 'MKV/WebM';
    }
    // MP4/MOV：offset 4 起是 "ftyp"
    if (b.length >= 8 &&
        b[4] == 0x66 && // f
        b[5] == 0x74 && // t
        b[6] == 0x79 && // y
        b[7] == 0x70) {
      return 'MP4';
    }
    // AVI: "RIFF" + "AVI "
    if (b.length >= 12 &&
        b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x41 &&
        b[9] == 0x56 &&
        b[10] == 0x49) {
      return 'AVI';
    }
    return null;
  }

  /// 下载文本（字幕叠加层用），自动处理 UTF-8 / GBK 容错
  Future<String?> fetchText(String url) async {
    final bytes = await fetchBytes(url);
    if (bytes == null) return null;
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  /// 最近播放的条目（按 DatePlayed 倒序，普通用户权限即可）
  Future<List<MediaItem>> recentPlayed({int limit = 10}) async {
    final json = await _getJson(
      '$baseUrl/Users/$_userId/Items',
      query: {
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Series',
        'Fields': _kItemFields,
        'SortBy': 'DatePlayed',
        'SortOrder': 'Descending',
        'Limit': '$limit',
        'Filters': 'IsPlayed',
      },
    );
    return _parseItems(json);
  }

  /// 服务器「已看」历史（v2.0.2）
  ///
  /// `GET /Users/{UserId}/Items?Filters=IsPlayed&SortBy=DatePlayed` —— 各客户端
  /// 通用的已看标记，**不依赖活动日志权限**（普通用户也能读），用于在活动日志
  /// 不可用时给「继续观看 / 播放记录」兜底。
  Future<List<MediaItem>> playedHistory({int limit = 30}) async {
    final json = await _getJson(
      '$baseUrl/Users/$_userId/Items',
      query: {
        'Recursive': 'true',
        'IncludeItemTypes': 'Movie,Episode,Video',
        'Fields': _kItemFields,
        'SortBy': 'DatePlayed',
        'SortOrder': 'Descending',
        'Limit': '$limit',
        'Filters': 'IsPlayed',
      },
    );
    return _parseItems(json);
  }

  /// 按 Id 批量反查片名（活动日志里的条目不在当前库列表时兜底显示用）。
  ///
  /// 返回 {id → name}；已从服务器删除的条目不会出现在结果里。
  /// v1.7.72：修「常看作品 Top 显示裸 Id（如 34847）」——那些 Id 对应的影片
  /// 多半已被删除或不在 APP 拉取的库范围内，原来直接把 Id 当名字显示。
  Future<Map<String, String>> itemNamesByIds(List<String> ids) async {
    if (_token == null || _userId == null || ids.isEmpty) return const {};
    // v2.0.147：服务端 `/Items?Ids=` 单次上限约 50，原来 take(50) 会让
    // 活动日志里第 51 个之后的不同影片补不到片名（进而补不到海报）。
    // 分批查询再合并，覆盖活动日志上限 800 条的全部条目。
    final out = <String, String>{};
    for (final batch in chunkIds(ids, 50)) {
      try {
        final json = await _getJson(
          '$baseUrl/Users/$_userId/Items',
          query: {
            'Ids': batch.join(','),
            'Fields': 'Name',
            'Limit': '${batch.length}',
          },
        );
        final rawItems = (json as Map)['Items'];
        if (rawItems is List) {
          for (final it in rawItems) {
            if (it is Map) {
              final id = it['Id']?.toString();
              final nm = it['Name']?.toString();
              if (id != null && id.isNotEmpty && nm != null && nm.isNotEmpty) {
                out[id] = nm;
              }
            }
          }
        }
      } catch (_) {
        // 单批失败不影响其它批，保持已有的结果（静默降级）
      }
    }
    return out;
  }

  /// 播放报告（需 Playback Reporting 插件）
  ///
  /// GET /emby/user_usage_stats/PlayActivity?days=&end_date=&data_type=time|count
  /// 插件不存在时该端点返回 404，此处静默回退（返回 null，UI 显示近似口径）
  Future<PlaybackReport?> playbackReport({int days = 30}) async {
    try {
      final now = DateTime.now();
      final end =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final timeRaw = await _playActivityRaw(days, end, 'time');
      var timeMap = _dailyFromPlayActivity(timeRaw);
      var countMap = <String, double>{};
      try {
        final countRaw = await _playActivityRaw(days, end, 'count');
        countMap = _dailyFromPlayActivity(countRaw);
      } catch (_) {
        /* count 失败不影响时长 */
      }
      if (timeMap.isEmpty && countMap.isEmpty) return null;

      // 单位自适应：data_type=time 多数插件版本返回「小时」，部分返回「分钟」
      // 用「每次播放平均时长」反推：按小时算若 > 10 小时/次，则真实单位是分钟
      final rawTotal = timeMap.values.fold<double>(0, (a, b) => a + b);
      final rawPlays = countMap.values.fold<double>(0, (a, b) => a + b);
      final perPlayIfHours = rawPlays > 0 ? rawTotal * 60 / rawPlays : 0;
      final toHours = perPlayIfHours > 600 ? (1 / 60) : 1.0;

      final keys = <String>{...timeMap.keys, ...countMap.keys}.toList()..sort();
      final daily = <DailyPlayback>[];
      for (final k in keys) {
        final d = DateTime.tryParse(k);
        if (d == null) continue;
        daily.add(
          DailyPlayback(
            date: d,
            minutes: (timeMap[k] ?? 0) * toHours * 60,
            plays: (countMap[k] ?? 0).round(),
          ),
        );
      }
      final totalMin = rawTotal * toHours * 60;
      final totalPlays = rawPlays.round();
      return PlaybackReport(
        totalMinutes: totalMin,
        totalPlays: totalPlays,
        daily: daily,
      );
    } catch (e) {
      debugPrint('PlaybackReport unavailable: $e');
      return null;
    }
  }

  /// 请求 PlayActivity，兼容「必须带 filter 才返回数据」的插件版本
  Future<dynamic> _playActivityRaw(
    int days,
    String end,
    String dataType,
  ) async {
    final base = {'days': '$days', 'end_date': end, 'data_type': dataType};
    try {
      final raw = await _getAny(
        '$baseUrl/user_usage_stats/PlayActivity',
        query: base,
      );
      if (raw is Map &&
          ((raw['categories'] is List &&
                  (raw['categories'] as List).isNotEmpty) ||
              (raw['series'] is List && (raw['series'] as List).isNotEmpty))) {
        return raw;
      }
      if (raw is List && raw.isNotEmpty) return raw;
    } catch (_) {
      /* 继续尝试带 filter */
    }
    try {
      return await _getAny(
        '$baseUrl/user_usage_stats/PlayActivity',
        query: {...base, 'filter': 'Movie,Episode'},
      );
    } catch (_) {
      return null;
    }
  }

  /// 解析 PlayActivity 返回值，兼容两种已知结构：
  /// A. {"categories":["2024-01-01",…],"series":[{"name":…,"data":[…]}]}（图表聚合）
  /// B. [{"Date":"2024-01-01","PlayDuration":123,…}, …]（逐条记录）
  Map<String, double> _dailyFromPlayActivity(dynamic json) {
    final out = <String, double>{};
    if (json is Map) {
      final cats = json['categories'];
      final series = json['series'];
      if (cats is List && series is List) {
        for (var i = 0; i < cats.length; i++) {
          double sum = 0;
          for (final s in series) {
            if (s is! Map) continue;
            final data = s['data'];
            if (data is List && i < data.length && data[i] is num) {
              sum += (data[i] as num).toDouble();
            }
          }
          out[cats[i].toString()] = sum;
        }
        return out;
      }
    }
    if (json is List) {
      for (final r in json) {
        if (r is! Map) continue;
        final raw = (r['Date'] ?? r['date'] ?? r['PlaybackStartDateTime'] ?? '')
            .toString();
        if (raw.isEmpty) continue;
        final key = raw.length >= 10 ? raw.substring(0, 10) : raw;
        final v =
            r['PlayDuration'] ??
            r['Duration'] ??
            r['Count'] ??
            r['PlayCount'] ??
            0;
        if (v is num) out[key] = (out[key] ?? 0) + v.toDouble();
      }
      return out;
    }
    return out;
  }

  /// Emby 内置活动日志（无需插件）
  /// GET /emby/System/ActivityLog/Entries?HasUserId=true&Limit=N
  /// 普通用户可能无权限，失败返回 null
  ///
  /// 账号归属判定（v2.0 修正）：Emby 在日志里写入的 `UserId` 与登录返回的
  /// `User.Id` 可能存在**格式差异**（是否带连字符、大小写不同），而且播放类
  /// 事件常常**根本不带 UserId 字段**（空字符串）。严格 `==` 会把本账号的
  /// 网页/TV 播放全部误判为「非本人」而丢弃 —— 这正是 1.7.72 之后统计页
  /// 三条卡片全空的根因。这里用 `_normId` 归一化后比较，并把空 UserId 视为
  /// 本人（单账号服务器里播放事件没有 UserId 是常态）。
  Future<ActivitySummary?> activityLog({int limit = 800}) async {
    try {
      // v2.0.11：不再传 HasUserId=true —— 部分服务器版本加了该参数后
      // 日志直接为空（实测「统计页又没数据」），且客户端本就自行按
      // UserId 归一化过滤，服务端过滤并非必需
      final json = await _getAny(
        '$baseUrl/System/ActivityLog/Entries',
        query: {'Limit': '$limit'},
      );
      if (json is! Map) return null;
      final list = json['Items'];
      if (list is! List) return null;

      final myId = _userId == null ? null : _normId(_userId!);

      // 解析一轮日志。[mineOnly] = false 时不过滤账号（v2.0.12 兜底通道）。
      ActivitySummary? parse({required bool mineOnly}) {
        final plays = <String, int>{};
        final hours = List<int>.filled(24, 0);
        final starts = <String, List<DateTime>>{};
        final stops = <String, List<DateTime>>{};
        var total = 0;
        var rawPlayback = 0; // 日志里播放类条目总数（不论归属）
        var matched = 0; // 判为本人（归一化匹配或空 UserId）的条目数
        final sampleUserIds = <String>{};
        for (final r in list) {
          if (r is! Map) continue;
          final type = (r['Type'] ?? '').toString().toLowerCase();
          if (!type.contains('playback')) continue;
          rawPlayback++;
          // v1.7.72：只统计本人账号的播放；v2.0 修正匹配口径（见上方注释）
          final uid = (r['UserId'] ?? '').toString();
          if (uid.isNotEmpty) sampleUserIds.add(uid);
          final uidNorm = uid.isEmpty ? null : _normId(uid);
          // 归一化后相等视为本人；日志未带 UserId 也视为本人（单账号服务器常态）
          final mine =
              !mineOnly || myId == null || uidNorm == null || uidNorm == myId;
          if (!mine) continue;
          matched++;
          // v2.0.129：活动日志 Date 是服务器 UTC（如 2026-11-17T22:08:00Z，
          // 对应北京时间 11/18 06:08）。DateTime.tryParse 得到的是 UTC DateTime，
          // 若直接用于 _dayKey / hours 会按 UTC 归到「前一天」，导致本地当天
          // 早上看的片被记到昨天——用户看到「今日观影记录为空」但服务器有记录。
          // 统一转本地时区后再计次、算时段、配对、归日。
          final d = DateTime.tryParse((r['Date'] ?? '').toString())?.toLocal();
          final itemId = (r['ItemId'] ?? '').toString();
          if (type.contains('start')) {
            // 只按开始事件计次，避免 Start/Stop 翻倍
            total++;
            if (d != null) hours[d.hour]++;
            if (itemId.isNotEmpty) {
              plays[itemId] = (plays[itemId] ?? 0) + 1;
              starts.putIfAbsent(itemId, () => []).add(d ?? DateTime.now());
            }
          } else if (type.contains('stop') && itemId.isNotEmpty && d != null) {
            stops.putIfAbsent(itemId, () => []).add(d);
          }
        }
        if (total == 0) return null;
        lastActivityDiag = mineOnly
            ? _activityDiag(rawPlayback, matched, sampleUserIds, myId)
            // v2.0.12：账号一条都没匹配上但日志里有播放（部分服务器的日志
            // UserId 是另一套内部 Id，如纯数字，与登录返回的 GUID 对不上）——
            // 单账号家用服务器直接按全部播放统计，并在诊断里说明口径
            : '日志播放 $rawPlayback 条，账号匹配 0 条（已按全部播放统计）';
        // 配对 Start→Stop 推算观看时长（跳过异常间隔），并按日聚合。
        // v2.0.86：同时把每次观看留成一条 WatchEvent —— 以前这份明细
        // 算完 dailyMinutes 就丢了，日历页因此回答不了「那天看了什么」。
        double minutes = 0;
        final dailyMinutes = <String, double>{};
        final events = <WatchEvent>[];
        // v2.0.121：改用时间线配对（pairPlaybackSessions），不再把
        // starts/stops 各自排序后按索引配。索引配对在事件缺失/乱序时会把
        // 很早的 Start 配给很晚的 Stop，算出「263 分钟」的假时长；
        // 新函数秒级计时、丢孤立 Stop、异常会话记 0。
        for (final id in starts.keys) {
          final sessions = pairPlaybackSessions(starts[id]!, stops[id] ?? const []);
          for (final sess in sessions) {
            final k = _dayKey(sess.start);
            if (sess.minutes > 0) {
              minutes += sess.minutes;
              dailyMinutes[k] = (dailyMinutes[k] ?? 0) + sess.minutes;
            }
            // 只起播、没配上 Stop 的会话也留一条 0 分钟事件，
            // 让日历上「那天看了什么」不空白（时长未知，不凭空估算）。
            events.add(
              WatchEvent(
                itemId: id,
                name: '', // 片名由 AppState 用库条目 / 反查表补全
                date: k,
                minutes: sess.minutes,
                startAt: sess.start,
                source: WatchSource.activity,
              ),
            );
          }
        }
        return ActivitySummary(
          itemPlays: plays,
          hourHist: hours,
          total: total,
          totalMinutes: minutes,
          dailyMinutes: dailyMinutes,
          events: events,
        );
      }

      // 第一轮：只统计本账号；一条都没匹配上时回退为全部播放，
      // 不再把「ID 体系对不上」当成「没有数据」丢给用户
      return parse(mineOnly: true) ?? parse(mineOnly: false);
    } catch (e) {
      debugPrint('ActivityLog unavailable: $e');
      return null;
    }
  }

  // v2.0.129：复用 watchDayKey，保证 yyyy-MM-dd 补零格式与 WatchCalendar 的
  // isWatchDayKey / eventsOn 完全一致（旧实现月不补零，1~9 月的事件会被当非法
  // key 丢弃，同样表现为「某天没有观影记录」）。
  static String _dayKey(DateTime d) => watchDayKey(d);

  /// GUID / Id 归一化：去掉连字符等非十六进制字符并转小写（v2.0）。
  /// Emby 同一个账号在不同接口里可能返回「带连字符」与「不带连字符」两种写法，
  /// 严格字符串比较会把本账号的播放误判成别人的。
  static String _normId(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^0-9a-z]'), '');

  String _activityDiag(
    int rawPlayback,
    int matched,
    Set<String> sampleUserIds,
    String? myId,
  ) {
    final buf = StringBuffer('日志播放 $rawPlayback 条，本账号 $matched 条');
    if (rawPlayback > 0 && matched == 0) {
      buf.write('（本账号 Id: ${myId ?? '未知'}');
      if (sampleUserIds.isNotEmpty) {
        // 最多展示 2 个样本，避免空态提示过长
        buf.write('；日志账号样本: ${sampleUserIds.take(2).join(' / ')}');
      }
      buf.write('）');
    }
    return buf.toString();
  }

  Future<dynamic> _getAny(String path, {Map<String, String>? query}) async {
    if (_token == null || _userId == null) throw EmbyException('请先登录');
    final uri = buildRequestUri(path, query, _token!);
    for (var attempt = 0; ; attempt++) {
      final client = _newClient(
        connectionTimeout: const Duration(seconds: 10),
      );
      try {
        final req = await client.getUrl(uri);
        req.headers.set('X-Emby-Token', _token!);
        req.headers.set(
          'Authorization',
          'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", Version="1.0.0", Token="$_token"',
        );
        final res = await req.close();
        final body = await res.transform(utf8.decoder).join();
        if (res.statusCode != 200) {
          throw EmbyException('播放报告请求失败 (${res.statusCode})');
        }
        return jsonDecode(body);
      } catch (e) {
        if (attempt == 0 && _isTransientNetworkError(e)) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        rethrow;
      } finally {
        client.close();
      }
    }
  }

  Future<void> _request(String url, {String method = 'GET'}) async {
    final client = _newClient();
    try {
      final req = await client.openUrl(method, Uri.parse(url));
      req.headers.set(
        'Authorization',
        'MediaBrowser Client="Camby", Device="Camby", DeviceId="camby01", Version="1.0.0", Token="$_token"',
      );
      final res = await req.close();
      await res.drain();
    } finally {
      client.close();
    }
  }

  List<MediaItem> _parseItems(Map<String, dynamic> json) {
    final list = (json['Items'] as List<dynamic>? ?? []);
    return list.map((e) => _fromJson(e as Map<String, dynamic>)).toList();
  }

  static int _addedDays(String? iso) {
    if (iso == null) return 999;
    final t = DateTime.tryParse(iso);
    if (t == null) return 999;
    return DateTime.now().difference(t).inDays;
  }

  static double? _resumeProgress(
    Map<String, dynamic> userData,
    int runtimeTicks,
  ) {
    final pct = (userData['PlayedPercentage'] as num?)?.toDouble();
    if (pct != null && pct > 0 && pct < 100) return pct / 100;
    final pos = (userData['PlaybackPositionTicks'] as int?) ?? 0;
    if (pos > 0 && runtimeTicks > 0)
      return (pos / runtimeTicks).clamp(0.0, 0.99);
    return null;
  }

  /// 暂无真实图片时代替海报的渐变配色（按 id 稳定散列）
  static List<Color> _colorsFor(String id) {
    const palette = [
      [Color(0xFF3A5BD9), Color(0xFF111A3A)],
      [Color(0xFF1F8F7A), Color(0xFF07241F)],
      [Color(0xFFA03B6D), Color(0xFF241033)],
      [Color(0xFF5B3BD9), Color(0xFF170F3A)],
      [Color(0xFF2F9E5E), Color(0xFF06241A)],
      [Color(0xFF8A2F4A), Color(0xFF2B0A18)],
      [Color(0xFFD97A2B), Color(0xFF3A1A06)],
      [Color(0xFF2B86D9), Color(0xFF071A2E)],
    ];
    final h = id.isEmpty ? 0 : id.codeUnits.fold(0, (a, b) => a + b);
    return palette[h % palette.length];
  }
}

/// 登录端点路径不匹配（404/405 或反代回落的 HTML 页面）。
/// 只用于 [EmbyServer.authenticate] 内部决定是否换 API 前缀重试，
/// 不会当成账号/证书错误暴露给用户。
class _PathMiss implements Exception {
  const _PathMiss(this.status);
  final int status;

  @override
  String toString() => 'HTTP $status';
}

class EmbyException implements Exception {
  EmbyException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 服务端播放列表（精简视图，供 reconcile 合并使用）
class ServerPlaylist {
  const ServerPlaylist(this.id, this.name, [this.itemIds = const []]);

  final String id;
  final String name;
  final List<String> itemIds;
}

/// 预告片候选入口（单条探测项）。
///
/// 见 `EmbyClient._trailerProbes`：把「可能取到预告片」的 URL 与查询参数
/// 描述成数据，`trailers()` 与诊断共用同一份清单，避免两边逻辑漂移。
class _TrailerProbe {
  const _TrailerProbe(
    this.label,
    this.path, {
    this.query,
    this.filter = false,
    this.excludeTrailer = false,
  });

  /// 诊断里展示的可读名称（不含 host，方便一行显示）。
  final String label;

  /// 完整 URL（不含鉴权参数）。
  final String path;

  /// 附加查询参数。
  final Map<String, String>? query;

  /// 是否只保留「像预告片」的条目（花絮集合 / 子项查询查预告片时用）。
  final bool filter;

  /// 是否**排除**「像预告片」的条目（查「额外部分」时用，避免与预告片栏目重复）。
  final bool excludeTrailer;
}
