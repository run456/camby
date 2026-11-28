# 更新日志（Changelog）

> Camby 历次发版记录。当前最新版本：**v2.0.145 (345)**。
> **2.x.x** 为 WorkBuddy 持续迭代线；**1.7.x** 为早期反编译重建与取证基线（重建取证过程见文末「源码重建说明」）。
> 源码仓库：[github.com/run456/camby](https://github.com/run456/camby)

## 发版记录

### v2.0.145 (345) 「每日·看了什么」改横向观影胶片 · 卡高不再随影片数增长

- **列表太长**：原「X 月 X 日 · 看了什么」一部一行（海报 + 片名 + 进度条 + 时长 + 来源，每行约 66px），当天看十几部就把卡片和整页撑得很长。现改为**横向观影胶片**：当天所有影片排成一条可横滑的迷你海报带，卡片高度恒定，看 1 部和看 30 部都只占这一行。
- **一行张数自适应**：按卡片自身可用宽度判定（手机 4 张 / 平板 dayCard 右栏 6 张），末尾常驻「查看全部 N 部」格；带内展示迷你海报 + 片名 + 次数 + 细进度条 + 时长角标，次数 >1 显示「×N」。
- **低频信息收进弹层**：点任意卡片弹出单片详情（时长 / 进度 / 来源 / 估算）；点「查看全部」进入原完整紧凑列表兜底，一条不漏。底层同片合并（`mergedEventsOn`）、次数 / 时长 / 进度口径全部不变。

### v2.0.144 (344) 角标移片名下方 · 按片名补库内封面 · 三处榜单剔除库外影片

- **角标不挡海报**：海报卡角标从海报右上角移到片名区（底部渐变条内、片名上方），分享图同步，海报画面不再被遮挡。
- **库内有封面却不显示**：观看事件的 itemId 有时与库条目 id 对不上，导致反查不到库内封面。新增归一化片名索引 `buildPosterByNameIndex` / `normalizeWatchName`，id 反查失败时按片名兜底取库内海报。
- **库外影片直接剔除**：偏好影片 / 月度观影 / 年度观影三处榜单先过滤掉媒体库里已不存在的 itemId，不再占 12 个格子、不进统计；byId 改用全量 items 反查（事件已按 scope 过滤），库内影片不再被误标「库外影片」。

### v2.0.143 (343) 统计角标叠加时长 · 库外影片按itemId补海报

- **统计叠加时长**：偏好影片 / 月度观影 / 年度观影三处海报墙，角标从「X 次」改为「X次·N分」（次数为主、时长为辅；时长读不到退化为「X次」）。排序仍是次数降序，次数相同时按累计时长降序。新增统一纯函数 `aggregateWatchStats` / `watchBadge`（三处共用、口径一致）。
- **库外影片补海报**：活动日志里已不在当前库的观看记录，原本因反查不到库条目而显示灰色占位。现在 `_resolveActivityNames` 反查片名的同时按 itemId 拼出海报地址（`imageUrl(id)`，绿联会现算、不依赖 ImageTags），watchEvents 与三处海报墙逐层兜底，取不到才用占位色块。

### v2.0.142 (342) 长按画面临时 2.5× · 图片缓存优化解决平板未响应

- **长按倍速**：播放器画面按住 500ms 临时切 2.5×，松手恢复原速；与横拖快进 / 纵拖亮度音量走系统手势竞技互不干扰。不污染用户选定的倍速档位（只调底层 setSpeed，松手恢复记录的原速）。
- **平板未响应**：排查为图片内存/磁盘缓存偏大——海报墙每图固定按 1200px + high 解码（12 张近 100MB）、磁盘缓存无上限、全局内存缓存 1200 张/192MB。优化：海报墙内存解码按列数收紧（平板 600 / 手机 480，磁盘仍留 1200 原图给分享）、采样降 medium、磁盘缓存限 400 对象/30 天、全局内存缓存降到 900 张/128MB。

### v2.0.141 (341) 平板海报墙 6×2 · 三处统计排除预告片

- **平板卡片**：偏好影片 / 月度观影 / 年度观影三处海报墙共用 `PosterWallCard`，原先写死 4 列 × 3 行、平板限宽 720dp，大屏上两侧大片留白。现按屏宽动态取列数：手机 4×3，平板（≥840dp）6×2，总数仍 12 部；平板限宽放宽到 1160dp。分享图截的就是卡片本身，故平板分享图为 6 列、手机仍 4 列。
- **预告片不算次数**：预告片每看一次也落一条 `WatchEvent`，被算进了「偏好影片 / 年度偏好 / 月度观影」次数榜（截图里的「预告片 4 次」）。现新增 `countableWatchEvents`（按条目名 / 活动反查名 / 事件名含「预告片」或 `trailer` 识别，老数据也能过滤），三处海报榜统一改用它；日历 / 概览仍用全量事件（确实看过，只是不参与偏好排名）。

### v2.0.140 (340) 修复首页「查看全部」进错媒体库 · 切库强制重载

- **问题**：从首页某媒体库的「查看全部」进入媒体库分类页，显示的却是上一个库的媒体，要手动下拉刷新才变正确。
- **根因**：首页入口 `_openLibrary` 只改 `AppState.selectedViewId` 并切 Tab；媒体库页 `LibraryPage` 保活不重建，其 `_onStateChanged` 收到通知后只调 `_loadView(reset: false)`，而该函数的 `if (!reset && _viewItems != null) return` 命中旧列表直接跳过加载 → 显示旧库内容。库内 chip 切换走 `_selectView`（显式清空 + reset:true）所以一直正常，两条路径行为不一致。
- **修复**（仅 `library_page.dart` 一处）：
  - 新增 `_appliedViewId` 记录已加载的库，`_onStateChanged` 用静态方法 `needsViewReload(applied, current)` 检测 viewId 变化，变化即清空 `_viewItems`/`_cacheKey` 并 `reset:true` 强制重载。
  - `_selectView` 的清空重载统一收敛到 `_onStateChanged`（setter 同步 notify），避免重复加载；虚拟库排序偏好仍在 `_selectView` 内调整。
  - `_loadView` 加竞态防护：await 期间 viewId 又变（跨入口 + chip 连点）则丢弃过期结果，并复位 `_viewLoading`，防止旧库列表覆盖新库。
- **验证**：静态分析 0 error / 0 warning；全量测试通过（新增切库重载判定单测 + 源码守卫）；aapt 校验 versionCode=344 / versionName=2.0.144。

### v2.0.139 (339) 修复预告片无法播放 · 弹窗分流 + MPV 起播确认 + 预告片字段补齐

- **问题**：两类预告片仍播不出来。① 本地 mp4 预告片弹出了写着「STRM 首次播放需要服务器探测」的弹窗、读到时长却不出画面，最终落到「无可用片源 · 模拟播放」，诊断显示 Exo 报 `Source error`；② strm 预告片依旧不出来。
- **根因**（三处叠加）：
  - 起播弹窗 `_bootOverlayVisible` 只看「是否出首帧」，不判断 `isStrm`，本地 mp4 首帧慢时也会盖上 STRM 专属弹窗和「切到 Exo」按钮。
  - `MpvController.open()` 是异步的（发下 loadfile 即返回）， `_start()` 误判起播成功，`_tryAll` 不再尝试 HLS 兜底地址；约 10 秒无首帧后自动切 Exo，Exo 用同一条 `Static=true` 地址报 `Source error` 后进入模拟播放。此前只对绿联等 900ms，比 `_captureMpvError` 的 1.2s 还短，普通 Emby 完全抓不到。
  - 预告片探测端点 `LocalTrailers` / `Trailer` / `SpecialFeatures` 没请求 `Fields=Path,MediaSources,Container`，预告片条目的 `filePath` 空、`container` 落默认 MKV，`isStrm` 判成 false —— v2.0.138 的 strm 强制 MPV / 不回退策略对 strm 预告片全部落空。
- **修复**：
  - `strm_boot_overlay.dart`：弹窗副文案与插件提示按 `isStrm` 分流，本地片显示「正在连接媒体服务器并读取视频信息」，不再误报 STRM。
  - `player_page.dart`：`_start()` 的 MPV 起播增加轮询确认（首帧或错误，最多 1.5s），读到错误即抛、让 `_tryAll` 继续试 direct / HLS 兜底；覆盖所有服务器，正常片源首帧出来即放行不拖慢。
  - `emby_client.dart`：`_trailerProbes` 全部端点补 `Fields=Path,ExtraType,MediaSources,MediaStreams,Container,Overview,RunTimeTicks`，`_libraryTrailers` 补 `MediaSources,Container`，修好 strm 预告片的 `isStrm` 识别。
- **验证**：静态分析 0 error / 0 warning；全量测试通过（新增预告片字段、弹窗分流、MPV 起播确认守卫）；APK 校验 versionCode=344 / versionName=2.0.144。

### v2.0.138 (338) strm 片源（含预告片）强制 MPV 内核 · 修复 Exo Source error

- **问题**：strm 文件的预告片在 App 里报「播放失败 · 取流失败」，诊断显示 `Exo · /Videos/{id}/stream?Static=true → Source error`，但媒体服务器网页端播放正常。
- **根因**：strm 只是指向第三方直链的占位文件，Emby 的 `Static=true` 端点会 302 到那条直链（网盘反代 / 短链），Exo 的 `DefaultHttpDataSource` 跨协议跳转 / 防盗链 UA 都拉不动；MPV 的 ffmpeg 能跟随 302 且能带自定义 UA。用户默认内核是 Exo，且这次连「Exo 失败自动切 MPV」的兜底都没触发，于是直接失败。（注：正片与预告片走同一套起播逻辑，差异只在内核。）
- **修复**：
  - `playback_plan.dart`：`resolvePlaybackPlan` 新增 `isStrm`（默认取 `item.isStrm`），strm 片源纳入 `forceMpv` —— 起播强制 MPV。
  - `boot_watch.dart`：`shouldFallback` / `showSwitchButton` 新增 `isStrm`，strm 时不自动回退 Exo、不显示「切到 Exo」按钮（切过去必然失败）。
  - `player_page.dart` / `strm_boot_overlay.dart`：两处调用传入 `item.isStrm`。用户仍可在顶栏手动切内核（尊重主动选择）。
- **验证**：静态分析 0 error / 0 warning；全量测试通过（新增 strm 强制 MPV、不回退守卫）；APK 校验 versionCode=344 / versionName=2.0.144。

### v2.0.137 (337) 三处海报墙口径统一到事件流 · 偏好影片≥年度≥月度

- **问题**：用户发现数据页三处口径对不上——观影月报与年度偏好影片的 IPZZ-037 都是 22 次，但「偏好影片」只有 12 次。按理说数据量应「偏好影片（全时段）≥年度偏好（今年）≥月度观影（本月）」，实际却相反。根因：月报/年度偏好都基于 `watchEvents`（服务器活动日志）按 itemId 聚合会话数，而偏好影片走的是 `max(服务器 PlayCount, 本机次数)` 这套完全不同的数据源——App 播放从不写服务器 PlayCount、本机又只记了 12 次，导致全时段口径反而最少、片单还与前两者大面积不重合。
- **修复**：偏好影片数据源改为与年度偏好/月报**同源**的 `watchEvents` 事件流，全时段不过滤、按 itemId 聚合次数降序取前 12。三处成为同一份数据的三个时间窗口，包含关系天然成立，IPZZ-037 回到 22 次、与年/月报一致。库外影片用活动日志片名兜底。
- **移除**：偏好影片的「同步次数」按钮（本机次数已不参与榜单，按钮留着只会误导）；后端 `setPlayCount` / `syncLocalPlayCountsToServer` 保留供 API/测试使用，无 UI 入口。
- **验证**：静态分析 0 error / 0 warning；全量测试通过；APK 校验 versionCode=337 / versionName=2.0.137。

### v2.0.136 (336) 修复偏好影片全空 · 恢复本机次数参与排名

- **问题**：v2.0.134 把偏好影片改成「只认服务器 PlayCount」，但 App 播放从不向服务器写 PlayCount（`reportProgress` 只写进度与已看标记），纯本机看过的影片服务器始终是 0 → 偏好影片**完全没数据**，手机 ipzz-037 的 12 次（本机记录）也消失。v2.0.135 虽加了手动「同步次数」按钮，但不点就回不来。
- **修复**：偏好影片有效次数恢复为 `max(服务器 userPlayCount, 本机次数)`。本机看过的影片一定有数据、手机第一部仍是 ipzz-037；次数相同按条目 id 稳定排序。保留 v2.0.135 的「同步次数」按钮：想把两端对齐时点一下把本机次数写服务器，写完后两端同账号读到同一份数据、自然一致。
- **文案**：偏好影片角标/空态/副标题由「服务器播放次数」改回「服务器+本机次数」，与实际口径一致。
- **验证**：静态分析 0 error / 0 warning；全量测试通过；APK 校验 versionCode=336 / versionName=2.0.136。

### v2.0.135 (335) 手动补写本机次数到服务器 · 两端榜单可主动对齐

- **新功能**：数据洞察「偏好影片」卡片新增「同步次数」按钮（带确认弹窗）。用户可主动把本机看过、但服务器次数较低的影片补写到服务器，让手机/平板偏好影片榜单对齐（v2.0.134 已把榜单口径统一为只认服务器，本功能解决「本机看过但服务器没记」的另一半场景）。
- **只增不减**：对每个条目取 `max(服务器 userPlayCount, 本机次数)`，仅当本机 > 服务器时写本机值，绝不把服务器已有更高次数写低；库中已不存在的条目跳过。写入走 Emby 的 `POST /Users/{uid}/Items/{id}/UserData`（`PlayCount` 字段，官方确认可写），不会被自动触发，只在用户确认后执行。
- **体验**：确认弹窗说明「只增不减、不伪造播放记录」；写完自动 `refresh()` 重拉全库，榜单即时重排；toast 反馈补写条数/无需同步/未连接。分享按钮保持同款 CTA 样式，同步按钮复用并支持自定义图标。
- **验证**：静态分析 0 error / 0 warning；全量测试通过；新增服务端写入与同步守卫；APK 校验 versionCode=335 / versionName=2.0.135。

### v2.0.134 (334) 偏好影片统一只认服务器次数 · 手机/平板榜单跨端一致

- **根因**：偏好影片旧的排名口径是 `max(服务器 PlayCount, 本机播放次数)`，而本机次数只在单台设备落盘、跨设备不共享。同一 Emby 账号手机看过 ipzz-037 12 次、平板只记 1 次，两端各算各的，导致「数据洞察-偏好影片」榜单对不上（手机第一部 ipzz-037，平板不是）。v2.0.133 只修了布局层的通栏，未触及数据源。
- **口径修正**：`LibraryStats.compute` 的 `topMovies` 改为**只认服务器 `userPlayCount`**，彻底剔除本机 `_playCount`；次数相同按条目 id 稳定排序，保证同账号两端顺序也完全一致。`localPlayCounts` 参数保留仅为兼容调用方，内部已不读取。
- **文案同步**：偏好影片卡片角标/空态/副标题由「服务器+本机次数」统一改为「服务器播放次数」，与新的真实口径一致。
- **验证**：静态分析 0 error / 0 warning；全量测试通过；新增「只认服务器 + 同次数按 id 稳定排序」测试守卫；APK 校验 versionCode=334 / versionName=2.0.134。

### v2.0.133 (333) 平板数据页三页重排 · 海报墙通栏限宽 · 角标统一次数

- **问题修复**：数据洞察「偏好影片」平板端此前被两两配对塞进半宽列、4×3 海报被压小，与手机端通栏大卡对不上；根因是它与其他信息卡一样标了 `isCard:true`。
- **通栏限宽**：新增公共 `PosterWallSection`（Center + `kPosterWallWideMaxWidth=720` + RepaintBoundary + Card），三处海报墙（本月 / 偏好影片 / 年度偏好）在平板**独占整行、限宽居中**，手机端宽度不足上限等于不限制；限宽在边界外层，分享 PNG 无两侧留白，与手机完全一致。
- **三页重排**：数据洞察的 `_tabletColumns` 改「顺序遍历 + 就地整行」（`flushCards`），整行项不再被提前到顶部；观影日历把「月度概览 / 本月海报墙」从 6:6 配对改为各自整行，消除概览下方大片留白；观影年报本就整行，统一走公共区块。
- **角标统一**：月报海报墙角标由「观看时长」改为「观看次数」，三处角标口径一致；月报统计口径「?」文案同步（新增角标看次数说明）。
- **验证**：静态分析 0 error / 0 warning；全量测试通过；平板截图自检三页通栏布局；APK 校验 versionCode=333 / versionName=2.0.133。

### v2.0.132 (332) 三处海报墙统一 4×3 · 公共深色卡与同款分享

- **统一范围**：观影月报「本月海报墙」、数据洞察「偏好影片」、观影年报「年度偏好影片」三处全部改为 **4 列 × 3 行 = 12 部**。
- **统一卡片**：抽出公共 `PosterWallCard`，三处共用月报同款深色渐变底、标题 + 副标题、右上角角标、底部渐变片名叠加、品牌落款；偏好影片角标显示**观看次数**。
- **统一分享**：三处分享图都按公共卡片 3 倍光栅化，深色底 + 标题 + 副标题 + 4×3 海报墙 + 落款完全一致；洞察页去掉单张海报分享按钮，年报年度偏好影片新增独立的同款分享入口。
- **数据供给**：`LibraryStats.topMovies` 从 Top10 扩到 Top12，年度偏好从 Top9 扩到 Top12；统计口径文案同步为「前 12 部 / 4 列 × 3 行」。
- **验证**：静态分析 0 error / 0 warning；全量测试与截图自检通过；APK 校验 versionCode=332 / versionName=2.0.132。

### v2.0.131 (331) 月报9部+问号口径 · 三页背景/宽度统一 · 年报3×3与分享图重做

- **观影月报**：海报墙 6→9 部（3×3）；标题行新增「?」按钮弹出通俗统计口径；底部口径文案改成大白话。
- **宽度统一**：去掉统计页 header 的双层 horizontal padding，观影日历 tab / 观影数据筛选栏 / 日历卡片三者同宽（以日历卡片为准），三 tab 切换不再忽宽忽窄；筛选栏手机端也通栏。
- **背景统一**：观影年报改用与观影日历、数据洞察同一层液态背景，不再自画静态渐变。
- **年报重做**：年度偏好影片改为 3×3（取观看次数前 9）；月度热力柱加间隔不再黏连；分享图自带深色底 + 标题 + 品牌落款，不再发白；标题行加「?」口径弹窗；底部口径改通俗描述。

### v2.0.130 (330) 观影年报 · 海报墙次数Top6 · 偏好影片高清分享 · 平板数据页重排

- **观影年报（第三 tab）**：新增 `YearSummary` + `WatchCalendar.year(year)`，统计当年 1/1–12/31（作品数全年去重、时长/次数累加），含年度总览、月度热力、年度偏好影片 TOP、成就徽章，可一键分享 PNG。
- **月报海报墙**：6 部影片从「事件顺序前 6」改为「本月观看次数最多前 6」（次数相同按时长/片名稳定排序）。
- **偏好影片**：缩略图请求 160→320px、内存解码 116→300 + 磁盘原图缓存；新增每张海报分享按钮 + 整张「分享 TOP 图」两种分享。
- **平板数据页重排**：内容限宽 1240dp 居中、概览整行单卡、卡片 7:5 / 6:6 比例分栏且各卡自然高度（不强制拉伸）、库筛选栏通栏与日历卡同宽；手机端布局不变。

### v2.0.129 (329) 修复活动日志 UTC 时间错记到前一天（今日观影记录为空）

- 根因：服务器活动日志 `Date` 是 UTC（如 `2026-11-17T22:08:00Z`，对应北京时间 11/18 06:08），解析后未转本地时区，`_dayKey` 直接取 UTC 年月日 → 本地当天早上的播放被归到前一天，表现为「服务器有播放记录、同步回来今日观影记录为空」；时段分布也整体偏 8 小时。
- 修复：`activityLog()` 解析后统一 `.toLocal()`，计次/时段/配对/归日全按本地时区；`_dayKey` 复用 `watchDayKey` 保证 `yyyy-MM-dd` 补零格式与 `WatchCalendar` 完全一致（顺带修复 1~9 月事件因月不补零被当非法 key 丢弃）。
- 测试：新增 UTC→本地跨日归日回归 + 源码守卫，UTC / 东八区两种时区下均通过。

### v2.0.128 (328) 修复覆盖上传导致服务器播放列表影片重复累积

**用户反馈**：收藏夹点击上传、选「覆盖 / 以本机为准」后，服务器播放列表的影片每上传一次就重复一次。

**根因**：覆盖模式走增量 `addToPlaylist`（纯追加），`toAdd` 依赖 `listPlaylists` 读回的 `existing.itemIds`；本机绿联/Emby 常读不到该字段 → `serverSet` 空 → `toAdd` 退化成「本机全部影片」→ 每次上传整个追加一遍；已存在的重复副本又因 id 在 `localSet` 内删不掉。

**改动**：覆盖模式改为「删旧播放列表 + 用本机片单一次性重建」（`_pushLocalFolders.upsert`），幂等、彻底去重、不依赖条目读取；playlistId 换绑新夹。合并模式保持原增量逻辑。

### v2.0.127 (327) 数据统计页新增「同步记录」按钮

**用户反馈**：数据统计加一个同步记录，现在看了什么关于月报的数据，没有自动刷新。

**改动**：
- `AppState.syncWatchData()`：公开同步方法，重拉服务器活动日志/播放报告/最近播放/已看历史，结束自动 `notifyListeners()` 触发统计页刷新。
- 统计页 header 标题行右侧加圆形同步按钮（转圈 + toast）；未连服务器/演示模式给提示。图标用主题自适应色，深浅色主题均可见。

### v2.0.126 (326) 统计页整体滚动（标题/tab 随页滚）

**用户反馈**：数据页滑动时应该整体页面滑动，跟其他页面一样的效果才对，现在标题和 tab 栏固定了。

**实现**：
- 撤销 v2.0.125 的「固定 header + Expanded 滚动 body」，改回 header 随页整体滚动。
- 关键：header 作为滚动内容**第一个 item** 放进同一个 ListView 流——洞察页用 `headerBuilder` 插到 `allRows` 首项；日历页给 `WatchCalendarView` 加 `header` 参数作为 sections 首项。这样标题与 tab 跟内容一起滚（手感与其他页面一致），又因同处一个列表、物理不重叠，不会像 v2.0.124 那样被内容盖住/切掉。
- 两 tab 仍共用同一个 `_statsHeader()`，文案一致不会乱跳；header 到内容保留 14px 统一间距。

详见 [VERIFICATION.md](./VERIFICATION.md) §136。

### v2.0.125 (325) 收藏三分栏 · 统计页 tab 不盖/间距统一 · 偏好影片铺满左对齐

**用户反馈**：
1. 收藏四分栏有点挤，改三分栏。
2. 观影日历 / 数据洞察 tab 和下面内容太近，做好间距管理、视觉上下一致。
3. 数据页滑动内容时 tab 被切了。
4. 偏好影片每行四个没问题，但右边留空应填满；末行要左对齐，不要左右留空。

**实现**：
- 收藏封面 `_posterStrip` / `_stripFrom` 从固定 4 格改 **3 格**（更宽更好认），`coverCandidates` 取 3。
- 统计页两个分支从 `Stack + Positioned header + Padding body` 改为 **`Column`（固定 header + 统一 14px 间距 + `Expanded` 滚动 body）**，根治滚动内容盖住/切掉 tab；两 tab 间距一致。
- 偏好影片 `_TopMovies` 用 `LayoutBuilder` 按可用宽度算每格宽度，4 格铺满整行、右侧不留空；末行不足 4 个用 `WrapAlignment.start` 左对齐。

详见 [VERIFICATION.md](./VERIFICATION.md) §135。

### v2.0.124 (324) 收藏封面固定四格 · 统计 tab 统一 · 版本选择前置 · 偏好影片居中

**用户反馈**（四条）：
1. 收藏页裁切方式怪：参考图一是固定 4 个影片、影片中间有分隔线，重新优化收藏封面（不用管倒影）。
2. 数据统计页「数据统计 / 观影日历」的 tab 乱跳，统一。
3. 影片详情页如有多版本选择，把版本选择放到剧情简介卡片上方（继续播放下面）。
4. 偏好影片布局再优化，当前右侧留空。

**实现**：
- 收藏封面 `_posterStrip` / `_stripFrom` 改为**固定 4 格**：不足 4 部渐变占位补齐、超过 4 部只取前 4，格间 1px 亮色分隔线；不再随影片数变成 1/2/3 条，视觉整齐。沿用 `stretch` 撑满内容区、圆角描边、无倒影。
- 统计页新增共用固定 header `_statsHeader`（标题「数据统计」+ 图标 + 副标题 + `StatsModeSegment`），钉在滚动区外；`WatchCalendarView` 加 `showHeader` / `embeddedTopPad`，日历与洞察两 tab 只换下方 body，标题与 tab 不再随切换/滚动跳动。洞察页原「数据总结」标题 cell 移除。
- 详情页手机端 `_phoneSections` / 平板端 `_tabletSections` 把 `..._versionSection()` 从剧情简介下方移到**上方（继续播放下面）**。
- 偏好影片 `_TopMovies` 的 `Wrap` 加 `alignment: WrapAlignment.center`，末行不足一行时左右留白均衡，不再右侧空一大块。

详见 [VERIFICATION.md](./VERIFICATION.md) §134。

### v2.0.123 (323) 收藏夹封面撑满内容区

**用户反馈**：收藏夹这里，里面的内容区放大填充，上下撑满会好一些（截图显示封面只在卡片中间一条，上下留黑）。

**实现**：
- `_StackTile._posterStrip` / `_NewFolderTile._stripFrom` 的拼接 `Row` 加 `crossAxisAlignment: CrossAxisAlignment.stretch`，让每张封面纵向撑满整个 `imgH`，`BoxFit.cover` 填满卡片内容区，消除上下黑边；空封面占位改 `SizedBox.expand` 同款撑满。
- 布局探针（本地纯色块复现 Row 约束）确认：`center` 时色块仅顶部一条、`stretch` 时完全撑满红框，修复有效。

详见 [VERIFICATION.md](./VERIFICATION.md) §133。

### v2.0.122 (322) 收藏夹卡片去倒影 + 描边 + 文字贴合

**用户反馈**：收藏夹不需要阴影倒影，有描边就好，文字要贴合预览图；新建收藏夹的图片也要和其他收藏夹一样。先出效果图确认后再改。

**实现**：
| 问题 | 修复 |
|---|---|
| 镜像倒影碍眼、把文字撑远 | `_StackTile` 去掉底部 Y 轴翻转倒影 + 渐隐遮罩，卡片高度从 `imgH + 0.28×imgH` 收为 `imgH`，整体变矮 |
| 需要描边不要阴影 | 圆角 12px + 细描边（白色约 24% 透明）单独叠一层压在封面上，无投影 |
| 文字离封面远 | 文件名与「N 部影片」间距收紧到 5px / 1px，紧贴封面 |
| 新建收藏夹卡突兀 | `_NewFolderTile` 由虚线加号框改为与收藏夹同款的宽幅拼接缩略图卡：最近影片封面置灰（空则用渐变占位）+ 中间加号入口 + 同款描边与文字排布；删除死代码 `_DashedRRectPainter` |
| 网格对齐 | `cardH` 与「查看全部」卡高度去掉倒影比例，标题区留 44px 防行高溢出 |

详见 [VERIFICATION.md](./VERIFICATION.md) §132。

### v2.0.121 (321) 观影日历时长与同片合并修复

**用户反馈**：「本日看过」数据有问题——每次只看几十秒却显示 263 分钟，而且同一部影片应该合并，不该刷出十几条。

**实现**：
| 问题 | 根因 | 修复 |
|---|---|---|
| 观看时长虚高（263 分钟） | 活动日志把 `PlaybackStart`/`Stop` 各自排序后**按索引配对**（start[i]↔stop[i]），事件缺失/乱序/数量不等时会把很早的 Start 配给很晚的 Stop，算出几百分钟 | 新增 `pairPlaybackSessions` 按**时间线顺序配对**：Start 开会话、Stop 闭会话，连续 Start 丢弃未闭合旧会话，落单 Stop 忽略；时长用秒级精度，单次超 6 小时记 0 防脏数据 |
| 详情文案重复 | 「看了 3 分钟 · 3 分钟」把时长写了两遍 | 有进度时只补一次时长；同片合并后附「共 N 次」 |
| 同一部片刷屏 | 单日明细逐条展示活动日志事件，一天看 N 次就 N 行 | `mergeDayEventsByItem` 按 itemId 在展示层合并：时长累加、进度取最大、次数入 `_EventRow`；月历/海报墙/统计口径不变 |

详见 [VERIFICATION.md](./VERIFICATION.md) §131。

### v2.0.120 (320) 收藏夹拼接缩略图 + MPV 起播定位 + GIF 三档

**用户反馈**：① 扇形扑克效果不好、文字与封面距离太大，改用收藏夹封面拼接缩略图（需自动刷新）；
② strm 文件 MPV 无法跳转续播；③ 切 exo/mpv 内核后从 00:00 重播；④ GIF 改三档；⑤ GIF 弹窗铺满屏幕要调小。

**实现**：
| 问题 | 修复 |
|---|---|
| 收藏夹效果 | `_StackTile` 由扇形扑克改为**宽幅拼接缩略图**：夹内多张海报等宽并排（cover 取中段）+ 底部倒影渐隐 + 标题紧贴（5px）。封面取自 `coverCandidates` 当前成员，增删即刻刷新 |
| strm MPV 跳转 | MPV `open()` 用 `Media.start` 在 demuxer 阶段直接定位到续播点，首帧即从该位置开始，绕开「open 后 seek 被丢弃」；手动 seek 校验窗口 1.2s→3.2s、补发 3 次 |
| 切内核从头播 | `_switchTo` 把切换前进度传给 `_start(startSeconds: pos)` → MPV 走 Media.start 定位；Exo 仍 open 后 seek |
| GIF 三档 | 480P/192色/18帧、540P/256色/18帧、720P/256色/20帧；芯片精简为纯参数、色数单独标注 |
| 弹窗铺满 | GIF 面板 `maxWidth: 440` + `maxHeightFactor: 0.82`，四周留白、超高内部滚动 |

详见 [VERIFICATION.md](./VERIFICATION.md) §130。

### v2.0.119 (319) GIF 选段弹窗完整显示 + 省空间档 540/18/192 + 切后台暂停

**用户反馈**：① 截图弹窗（截取 GIF）在横屏下显示不全，底部「开始导出」按钮被裁；
② 640px/256色/15帧的省空间档不流畅，想要另一个 540px/18帧、颜色适当压缩（但别用 128 色）的选项；
③ 播放器切到后台后声音不暂停。

**实现**：
| 问题 | 根因 | 修复 |
|---|---|---|
| 弹窗显示不全 | `AppSheet` 的 `compact` 分支用裸 `Column`（不可滚动），横屏可用高度仅 ~360px，内容超高被 `clip` 裁掉顶部标题与底部按钮 | `compact` 分支改用 `Flexible + SingleChildScrollView`，内容少按 `mainAxisSize.min` 收拢（外观不变）、超高可滚动；GIF 面板内部竖向间距同步收紧，尽量一屏放全 |
| 省空间档不流畅 | 640px/15fps 偏卡 | 省空间档改 **540px / 18fps / 192 色**：540px 比 640px 少约 29% 像素、18fps 更顺滑，综合体积不升反降；192 色比 256 色省一档索引熵、体积略降，又明显好于 128 色的色带 |
| 切后台声音不停 | `didChangeAppLifecycleState` 只上报观看统计，从未调用播放器 `pause()` | 在 `hidden/paused` 时若正在播放则 `pause()` 并用 `_pausedByLifecycle` 标记；`resumed` 时只恢复被后台暂停的，绝不误恢复用户进后台前主动暂停的播放 |

- 高清档保持 720px / 20fps / 256 色不变；档位文案同步为「高清 · 720P 20帧」「省空间 · 540P 18帧」；
- 编译后已用镜像 widget 截图自检 GIF 面板：三档芯片、时长芯片、底部按钮完整可见。

详见 [VERIFICATION.md](./VERIFICATION.md) §129。

### v2.0.118 (318) 收藏夹封面恢复扇形扑克 + 修复封面/文字被切

**用户反馈**：v2.0.114 的「完整主封面 + 背景整张旋转」效果不对——封面上半部分被切、看不出扇形，
「X 部影片」文字也被切；用户明确要求恢复以前某个版本的扇形扑克收藏封面样式。

**实现**：按历史 v1.7.63 的标准扇形扑克样式重做 `_StackTile`，并修掉老问题：
| 问题 | 根因 | 修复 |
|---|---|---|
| 封面上半部分被切 | 背景整张 `BoxFit.cover` 旋转后被外层 `ClipRRect` 裁成斜边 | 每张海报改用 `BoxFit.contain` 完整显示，只裁单卡自己的圆角 |
| 扇形不明显/不对 | 背景压在主封面下层、探出量被外层裁掉 | 三张真实海报各自旋转 ±3°、左右错开 9%，主封面 depth=0 压最上层 |
| 「X 部影片」文字被切 | 文字在 `LiquidPress clip:true` 的裁剪区内 | 文字移到裁剪区外的独立 Column，`clip:false` + `StackFit.none` 让扇形探出 |
| 卡片高度不一致 | 层叠卡与新建卡高度算法不同 | 统一 `SizedBox(w, min(w*1.5,320))` 海报区 + 文字区 |

- 层数跟随夹内影片数：1 部单张、2 部一张背景、3+ 部两张背景；
- 后用真实海报（第 2、3 部）并压暗 30%，视觉重心落回主封面；
- 截图自检：注入带标记图片渲染，确认封面完整（顶部/底部标记都在）、两侧海报露出、文字完整未被裁。

### v2.0.117 (317) GIF 导出双档位：高清 / 省空间

**用户反馈**：15 帧嫌卡、18 帧又觉得没更顺；与其反复猜参数，不如把选择权交给用户。
最终定为两档，均 256 色保证画质。

**实现**：选段面板新增「画质」档位芯片：
| 档位 | 参数 | 适用 |
|---|---|---|
| 高清 | 720px / 20fps / 256 色 | 投屏、放大看、追求清晰流畅 |
| 省空间 | 640px / 15fps / 256 色 | 手机本地看、体积/解码压力优先 |

- 新增 `GifQuality` 枚举 + `GifClipRange.quality`，档位随选段结果一路透传到 FFmpeg 命令；
- 参数从全局常量改为按档生成（`gifScaleFilter(q)` / `gifPaletteFilter(q)` / `gifUseFilter(q)`），
  进度文案同步显示所选档位的分辨率与帧率；
- 会话内记住上次档位，重开面板默认沿用。

详见 [VERIFICATION.md](./VERIFICATION.md) §127。

### v2.0.116 (316) GIF 参数微调：18fps + 720px + 128 色

**用户反馈**：15fps 偏卡，想提到 18fps；宽度要回到 720px；画质可以再压一点控体积。

**修复**：三个参数一起调，兼顾流畅、清晰与体积：
| 项 | v2.0.114 | v2.0.115 | v2.0.116 |
|---|---|---|---|
| 帧率 | 25fps | 15fps（偏卡） | **18fps**（+20%，GIF 里属流畅档） |
| 宽度 | 720px | 640px（偏糊） | **720px**（恢复清晰度） |
| 色数 | 256 | 256 | **128**（GIF 用 LZW，色数减半实打实压体积，配 bayer 抖动损失小） |

帧率和宽度回升带来的体积，靠色数减半抵消。进度文案继续由 `gifWidth` / `gifFps` /
`gifColors` 常量驱动，不会脱节。

详见 [VERIFICATION.md](./VERIFICATION.md) §126。

### v2.0.115 (315) GIF 体积压缩 + 导出面板统一主题色

**用户反馈**：6～8 秒 GIF 宽 720px 时要近 30MB，问能否降到 640px 缩小体积；
另外导出进度面板的"取消导出"等按钮是深紫色，应统一成主题色。

**修复**：
| 项 | v2.0.114 | v2.0.115 |
|---|---|---|
| GIF 宽度 | 720px | 640px（像素数 -21%） |
| GIF 帧率 | 25fps | 15fps（帧数 -40%，体积大头） |
| 参数管理 | 硬编码在 filter 里 | 抽成 `gifWidth` / `gifFps` 常量，进度文案同步 |
| 进度面板按钮 | `FilledButton.tonal` 默认取 secondary 紫色 | `_themedTonalButtonStyle()` 用主题主色蓝，保留主次层次 |
| 结果面板"复制路径" | 同上紫色 | 同上统一主题蓝 |

25→15fps 配合 720→640，6～8 秒片段体积可降到原来约一半。`bayer` dither、
256 色、无限循环等画质策略保持不变。

详见 [VERIFICATION.md](./VERIFICATION.md) §125。

### v2.0.114 (314) 收藏夹多影片重做层叠封面

**用户反馈**：v2.0.112 的「右下角小卡片角标」几乎看不出来，用户要的是参考图那种
**多部影片封面叠加、从边缘露出后面海报**的层叠效果，让人一眼知道夹内还有影片。

**修复**：`_StackTile` 重做层叠背景 —— 取夹内第 2、3 部真实海报，用 `Transform.rotate`
轻微倾斜、相互错开，从主封面四周露出边缘，越外层压得越暗形成前后层次。主封面仍取
`covers.first`、按 2:3 `contain` 完整显示、始终绘制在最上层不被遮挡或裁切（规避 v2.0.103
移除旧扇形时的「封面显示不完整」老问题）。外层统一裁剪到 14 圆角。旧的
`_StackHintPainter` 右下角小角标已删除。

详见 [VERIFICATION.md](./VERIFICATION.md) §124。

### v2.0.113 (313) 修复 GIF 选段总从片头开始

**用户反馈**：GIF 已能截取，但无论本地影片还是网络影片，截取起点都从 `00:00` 开始，
而不是打开 GIF 面板时的当前观看进度。

**根因**：播放器 `_openGifClipSheet()` 已经把 `initialStart: _positionSeconds` 传给
`GifClipSheet`，但选段面板计算滑块最大起点时写成
`(_total - _duration).clamp(0.0, maxLen)`。这里把 **8 秒单段时长上限**误当成了
**起点上界**，长片中任意进度都会被夹回 8 秒以内，观感上就像从片头截取。

**修复**：新增 `gifMaxStart(totalDuration, clipDuration)`，上界只由片长减去选段时长决定；
`GifClipSheet._maxStart` 改用该函数。本地与网络片源都沿用同一个起点逻辑。

详见 [VERIFICATION.md](./VERIFICATION.md) §123。

### v2.0.112 (312) 修复网络流 GIF 导出 + 日志公共目录 + 收藏页圆角/层叠提示

**用户反馈**：① 网络流 GIF 导出报 `缓存片段失败：Option tls_verify not found.`；② 完整日志仍在
`/data/user/0/cn.camby.camby/...`，普通文件管理器打不开；③ 收藏页圆角被切；④ 多部影片的收藏夹
希望能有一点扇形提示，表示后面还有影片。

**修复**：
| 项 | v2.0.111 | v2.0.112 |
|---|---|---|
| GIF 缓存片段 | 传全局 `-tls_verify 0`，full/gnutls 变体不识别，首步失败 | 只带同源鉴权头，自签证书跳过校验改走 URL 查询参数 `tls_verify=0` |
| 导出日志 | App 私有 `app_flutter/Camby/GIF/last_export.log` | 公共 `Download/Camby/GIF/last_export_*.log`，公共目录不可用时才降级到 App 外部私有目录 |
| 收藏夹圆角 | `LiquidPress(clip:false)` 残留，内容不裁进圆角 | 外层统一 `clip:true`，海报与角标都裁进 14px 圆角 |
| 多影片提示 | 单张完整封面，无数量感 | 右下角 2～3 张小卡片轻量错开的层叠角标，不遮挡封面 |

详见 [VERIFICATION.md](./VERIFICATION.md) §122。

### v2.0.111 (311) GIF/字幕存公共下载目录 + 选段 UI 重做 + 结果弹窗缩小

**用户反馈**：① GIF 虽能导出但落在 App 私有 `/data/...`，文件管理器访问不了，要求存到公共
`Download/Camby`，字幕导出也一起放;② GIF 成功弹窗预览图太大;③ 双手柄选段在平板上难点。

**三项改动**：
| 项 | v2.0.110 | v2.0.111 |
|---|---|---|
| GIF / 字幕保存位置 | App 私有 `/data/...` 或 `Android/data/...` | 公共 `Download/Camby`（MediaStore.Downloads，免存储权限、不弹授权框），失败自动降级到 App 可写目录 |
| 选段 UI | 双手柄 RangeSlider | 单滑块选起点 + 2/4/6/8 秒时长芯片 + ±0.5s 微调 |
| 成功弹窗 | 预览图 `maxHeight 260` | `maxHeight 150` + 弹窗收窄到 420，整体更紧凑 |

**实现要点**：新增 `PublicDownloads.kt`（`cn.camby.camby/storage` channel，API 29+ MediaStore
两段式写入，只传路径不传字节）与 Dart `lib/storage/public_downloads.dart`（统一封装，异常一律
fallback 不崩）；GIF 结果新增 `previewPath` 走 cache 文件预览/分享，绕开 Android 11+ 无法用
`File` 读公共路径的限制；API 28 及更早不申请权限，直接降级。

详见 [VERIFICATION.md](./VERIFICATION.md) §121。

### v2.0.110 (310) GIF 导出失败时可见详细原因并落盘日志

**用户反馈**：v2.0.109 仍是「导出失败」，且问「日志信息在哪看」。

**根因**：`player_page.dart` 的 `catchError` 在导出失败瞬间直接 `Navigator.pop()`
关闭进度面板，导致 `GifExportController` 已写入 `stage=失败 / detail=具体原因`
的详细原因用户根本看不到；App 也没有把 FFmpeg 日志落盘，只剩一句笼统 toast。

**修复**：
| 项 | v2.0.109 | v2.0.110 |
|---|---|---|
| 失败面板 | 立即关闭，只剩 toast | 保留面板，显示「导出失败原因」+ 一键复制 |
| 详细日志 | 仅在内存，随面板消失 | 落盘 `Camby/GIF/last_export.log` |
| 安全 | — | 日志命令中 `-headers` 值脱敏为 `***`，不泄露 token |
| 版本号 | 2.0.109+309 | 2.0.110+310 |

详见 [VERIFICATION.md](./VERIFICATION.md) §120。

### v2.0.109 (309) 修复 GIF 导出失败（本地 / 网络全失败）

**用户反馈**：GIF 导出失败，本地视频和在线流两种都试过、都不行。

**根因（两处叠加）**：
1. **共性根因**：临时目录用了 `Directory.systemTemp.createTemp()`。Android 上它指向
   `/data/local/tmp`，普通 App 没有写权限，`createTemp` 一上来就抛
   `FileSystemException` —— 所以本地和网络**第一阶段就全挂**。
2. **网络专属**：`ffmpeg_kit_flutter_new_video` 变体编译参数带 `--disable-openssl`，
   没有 TLS 后端，https 取流直接 `Protocol not found`。

**修复**：
| 项 | v2.0.108 | v2.0.109 |
|---|---|---|
| 临时目录 | `Directory.systemTemp`（无权限） | `getTemporaryDirectory()`（App 私有 cache，可写） |
| FFmpegKit | `ffmpeg_kit_flutter_new_video`（无 TLS） | `ffmpeg_kit_flutter_new_full`（LGPL、含 gnutls，支持 https） |
| 版本号 | 2.0.108+308 | 2.0.109+309 |

**验证**：`flutter analyze` 无 error/warning；`flutter test` 全绿；`palettegen/paletteuse`
滤镜与 arm64 原生库打包校验通过。详见 [VERIFICATION.md](./VERIFICATION.md) §119。

### v2.0.108 (308) 播放器新增 GIF 截取（双手柄选段 + 调色板编码）

**用户确认的设计**：底部工具条加 GIF chip、双手柄时间轴选段、网络流先缓存片段再编码、先验证 FFmpegKit 可用后再接主项目。

| 项 | 内容 |
|---|---|
| 入口 | 播放器底栏新增 `✂ GIF` chip，最多选 8 秒、最少 0.5 秒 |
| 导出 | FFmpegKit 先把所选片段缓存为本地 MKV，再走 `palettegen + paletteuse` 两阶段编码，720px / 25fps / bayer dither |
| 网络流 | 复用播放器 `_currentUrl` 与 `headersFor()`，只对同源地址注入 `X-Emby-Token`；自签证书走 `-tls_verify 0`；第三方 CDN/strm 不带 token |
| 结果 | GIF 落到 App 文档目录 `Camby/GIF`，成功后可预览、系统分享、复制路径；导出中可取消 |
| 依赖 | `ffmpeg_kit_flutter_new_video 2.5.8`（video AAR，LGPL-3.0），避免默认 full-gpl 包的 GPL 义务与体积 |

**验证**：最小验证工程已确认 AAR 构建、arm64 原生库打包、`palettegen/paletteuse/testsrc` 滤镜存在且命令可生成 GIF；全量门禁与 APK 校验见 [VERIFICATION.md](./VERIFICATION.md) §118。

### v2.0.107 (307) 观影数据改为服务器为准，手机 / 平板自动统一

**用户反馈**：手机看一部、平板看一部，两端「本月观看 / 看了什么」对不上——
手机 7.1 小时 12 部、平板 0.2 小时 21 部。根因是观影日历旧口径以本机精确事件
为主（各设备一份 JSON、从不共享），服务器数据只做补漏，于是每台设备各算各的。

**改动**（用户选「服务器为准 · 自动统一」）：

| 项 | 内容 |
|---|---|
| 取数口径 | `watchEvents` 改为三级：① 服务器活动日志逐条明细（精确时长+片名，跨端同一份）→ ② 服务器「已看历史」近 30 天按片长估算（活动日志不可用时兜底）→ ③ 服务器两项皆空才退回本机事件（避免空窗，仍标「本机记录」） |
| 关键效果 | 两端连同一服务器/账号即读同一份服务器数据，本机各自看的片不再决定统计；手机改、平板刷新即可见 |
| 隔离保留 | 服务器 + 媒体库双重隔离、片名/poster 反查补全全部保留，不回滚串台修复 |
| 兼容 | `localWatchEvents` / `backfillWatchHistory` / 首次回填 CTA 保留；本机事件仍落盘（断网可记） |

**验证**：`flutter analyze` 0 error / 0 warning；`flutter test` 全过（新增 3 例锁定
「活动日志优先 / 已看历史兜底 / 服务器全空才用本机」语义）；`perf_audit` 无红线。
APK `aapt` 校验 versionCode=307 / versionName=2.0.107。

**代价**：时长口径以服务器为准——活动日志可读时为配对真实时长，不可读时为按片长
估算（标「历史估算」），不再是本机秒级精确；本机独有、服务端无记录的片在服务器有数据时不再进全局统计。

### v2.0.106 (306) 平板观影日历页双分段改满宽，与数据洞察页一致

**用户反馈**：平板侧两个子页的 tab 切换样式不一致——「数据洞察」页的分段控件
是满宽通栏，而「观影日历」页被限死成左侧一条 320px 窄条，切来切去样式跳变。

**根因**：`watch_calendar_page.dart` 的 `_header()` 把 `StatsModeSegment` 包在
`SizedBox(width: wide ? 320 : double.infinity)` 里，平板（`wide`）被限死 320px；
而 `stats_page.dart` 里的同款控件随卡片铺满整行。父 `Column` 是 `crossAxisAlignment.start`，
给了固定宽度就成左对齐窄条。

**改动**：观影日历页分段控件统一改 `width: double.infinity` 满宽通栏，与数据洞察页同款；
移除 `_header` 不再使用的 `wide` 参数。手机端本来就是满宽，零漂移。
补源码守卫：断言满宽且不再有 `wide ? 320` 限制。静态分析 0 error/0 warning。

### v2.0.105 (305) 收藏同步拆成「上传 / 下载」+「覆盖 / 合并」，根治多设备互相覆盖

**用户反馈**：手机端收藏影片后点同步收藏，换到平板端再点同步，平板没拉下手机的收藏，
反而把平板本地的旧收藏夹推上服务端；下次手机同步又反过来把平板的旧数据拉回来——
两端来回互相覆盖。

**根因**：旧的 `syncFoldersFromServer()` 是「本地对该服务器有收藏夹 → 一律以本地为准
上行」：把本地名称/片单推上去，并**删除服务端多出的条目**。于是任何一台设备点同步，
都是用它自己的本地状态覆盖服务端；而 `connect` 时又自动跑这套双向同步，平板一登录
就把旧收藏推上去了。Emby 播放列表 API 不返回可靠修改时间，无法自动判断「谁更新」。

**本次改动**（用户选择「上传/下载双按钮」方案）：

- 收藏页标题行的单个同步按钮换成**上传 / 下载两个按钮**（`fav-upload` / `fav-download`），
  点任一按钮先弹「**覆盖 / 合并**」确认，文案说明各自会删什么、保留什么。四语义：
  | 操作 | 覆盖 | 合并 |
  |---|---|---|
  | 上传（本地→服务端） | 服务端以本机为准，删服务端多余的夹/影片 | 两端取并集，服务端独有的夹/影片都保留并拉回本机 |
  | 下载（服务端→本机） | 本机以服务端为准，删本机多余的夹/影片（跨服夹保留） | 两端取并集，本机未上云的夹也保留 |
- `AppState` 新增 `uploadFoldersToServer({required bool overwrite})` /
  `downloadFoldersFromServer({required bool overwrite})` 两个显式入口，各自独立实现，
  不再共用会隐式覆盖的旧上行路径；新增纯函数 `reconcileFoldersOverwrite` 供下载覆盖使用。
- **连接服务器 / 设置页「从服务器恢复收藏夹」改为只做下行合并**（`downloadFoldersFromServer`），
  彻底杜绝平板登录时用旧数据覆盖服务端。手机有改动需在手机点「上传」。
- 旧的 `syncFoldersFromServer()` 保留向后兼容（历史测试/入口仍可调），但 UI 与登录链路已不再走它。
- **回归**：新增 `favorites_sync_direction_test.dart` 锁定四种组合语义 + 入口守卫；
  更新 `playlist_ids_and_sync_button_test.dart` 的双按钮守卫；重录收藏页深色/浅色金色图。
  测试 **908/908**、静态分析 0 error/0 warning。

### v2.0.104 (304) 平板「数据」tab 统一布局：等宽双列 · 按行对齐 · 等高拉伸

**用户反馈**（两张平板截图）：平板的数据 tab 布局不对，要求重新修改、统一布局。
截图里「数据洞察」页卡片左右错位、概览的完成率卡内容挤在左上角大片留白；
「观影日历」页右列上卡比左列矮、海报墙起点偏高，底部内容还被悬浮导航遮挡。

用户明确选择：布局形态 = **等宽双列 · 按行对齐**；高度处理 = **等高拉伸填满**
（同行矮卡拉到与高卡同高，接受矮卡内部留白）。

**根因**：两个子页各用一套互不相同的分栏逻辑——

| 页面 | 旧实现 | 问题 |
|---|---|---|
| 数据洞察 | `_tabletColumns` 把卡片左右交替塞进两条**独立流式 Column**，各列高度由数据决定 | 同行卡片底边与下一张起点必然错位 |
| 观影日历 | 手写 `Row + 两列 Column`（左：月历+概览，右：当日+海报墙） | 右列上卡常比左列矮，海报墙起点偏高 |
| 概览网格 | 整行铺满约 1552px，却固定 **4 列 × 2 行、卡高仅 58px** | 每格 380×58，数字挤在左上、大片留白 |
| 底部留白 | stats=150，日历=`0` + 末尾 `SizedBox(140)` | 口径不一、非共享常量 |

**本次改动**：

- 新增 `lib/widgets/tablet_row.dart`：共享 `equalHeightRow`（`IntrinsicHeight` +
  `Row(stretch)` + 两 `Expanded`）—— 行高取最高卡、矮卡拉伸填满，两列始终等宽；
  共享 `kTabletColumnGap=14` / `kFloatingNavInset=150`。
- `stats_page.dart`：`_tabletColumns` 保留 WidgetBuilder 懒构造骨架，内部由
  "两条独立 Column" 改成"卡片两两打包成等高行"；概览平板下拆成**两张半幅组卡**
  （各 2×2、卡高 58→78、内层轻量底避免 Glass 套 Glass），作为双栏第一行；
  手机仍是原 4×2 整卡，零漂移；padding.bottom 改用 `kFloatingNavInset`。
- `watch_calendar_page.dart`：wide 分支由"两列各两张"改成**两行按行配对**
  （日历+当日 / 概览+海报墙），每行 `equalHeightRow`；卡内实现
  （`RepaintBoundary`、`toImage(pixelRatio: 3.0)`、`memWidth: 1200`、3 列海报）
  一律不动；删末尾 `SizedBox(140)`，padding.bottom 统一 `kFloatingNavInset`。

**验证**：新增 `test/tablet_data_layout_test.dart`（行组件结构 + 源码守卫 + 横屏
1600×1000 两模式渲染无溢出）；用 `--update-goldens` 临时渲染两张平板截图人工
确认（概览=两张独立 2×2 组卡、下方两两等高对齐、无错位溢出，临时测试已删除）。
`flutter test` 全量通过，`flutter analyze` 0 error / 0 warning，
`tools/perf_audit.py` 无红线。

**真机待确认**：① 同行卡片是否顶点/底边齐、矮卡是否拉伸；② 概览两张组卡
数字是否居中铺开、不再挤在左上；③ 底部悬浮导航是否不再遮挡内容；④ 手机端无回归。

### v2.0.103 (303) 收藏夹改成网格 + 媒体库 chip 横滑 6 个 + 弹窗换真实影片封面

**用户反馈**（三张截图）：① 收藏影片封面显示不完整，收藏夹一多横滑体验差，
「管理」弹窗希望能直接点进对应收藏夹；② 媒体库页应该给可横滑的 6 个选项，
再放「全部媒体库」按钮；③ 媒体库弹窗里那些「本 / 在」大字图标应该用最近的
影片封面展示。

| 问题 | 根因 | 本次改动 |
|---|---|---|
| 收藏封面显示不完整 | `_StackTile` 三张海报扇形叠放 + 0.85 缩放 + `BoxFit.cover`，后层互相压盖且被二次裁切 | 移除 `_layer` 扇形叠放，改**单张完整海报**：按 2:3 原生比例铺满卡片宽、`BoxFit.contain`、`memWidth: 600` |
| 收藏夹多要来回甩 | 「我的收藏夹」是一条无上限的横滑 `ListView` | 改成 **2 列（平板 3 列）`Wrap` 网格**，最多 6 个 tile，超出给「查看全部收藏夹」入口 |
| 「管理」弹窗进不去夹子 | 弹窗整行 `onTap` 只触发 `_manageFolder()`（重命名 / 删除） | 整行改为**进入该收藏夹**，右侧「…」独立 `IconButton` 才进管理；弹窗可滚动，另加「全部收藏」「新建」 |
| chip 行只显示 1 个真实库 | `_currentRealChip()` 刻意只留当前选中库，换库每次都要开弹窗 | 改 `_realChips()`：平铺最多 **6 个真实库**可横滑切换，选中项保证在这批里；末尾保留「全部媒体库」 |
| 弹窗卡片是「本 / 在」首字 | `posterPreviews()` 只认 `parentId == viewId`；标准 Emby 的条目 `ParentId` 常指向库内文件夹而非 UserView，一律匹配不上，退化成库名首字 | 复用首页已有的 `previewForView()` 缓存（`SortBy=DateCreated` 倒序 = **最近入库的影片**）：新增 `prewarmViewPreviews()` / `viewPosterUrls()` / `viewCountFor()`，打开弹窗前并发预热（带 3s 超时），海报以 `posters` 传入；`_Collage` 换成**一张完整 2:3 海报**（`BoxFit.contain`），兜底才用首字 |

**零新增接口**：封面走的是首页按库预览那套 `libraryPreview(viewId, limit)` 单页请求，
不拉全库、不新增服务端端点；已缓存的库不会重复请求。

**验证**：新增 `test/library_folder_ui_test.dart`，重写 `test/favorites_fan_test.dart`
为新行为守卫，更新 `favorites_wall_test.dart` 与浅色收藏 golden；
`flutter test` 全量通过，`flutter analyze` 0 error / 0 warning，
`tools/perf_audit.py` 无红线。

**真机待确认**：① 收藏页封面是否整张可见、2 列网格是否顺手；② 顶部 chip 行
能否横滑切换 6 个库；③ 媒体库弹窗里每个库是否都显示最近影片封面（首次打开
会并发预热，网络慢时最多等 3 秒）。

### v2.0.102 (302) 观影数据按媒体库隔离 · 海报墙彻底去掉降采样

**用户反馈**：「海报还是被压缩，然后现在的观看数据还是没有做隔离，现在把两个
媒体库的信息都显示了」。截图里 11 月 15 日的列表同时出现两个库的片子，月报
海报墙右上角也没有时长角标。

**为什么 v2.0.99 的「按服务器隔离」没解决问题**：

| 数据源 | 作用域 | 结果 |
|---|---|---|
| 本机播放事件 | 全服务器共用一份 JSON | 已按 `serverId` 过滤 |
| 活动日志 `ActivityLog` | **整个服务器** | 所有媒体库的播放记录一起返回 |
| 已看历史 `PlayedItems` | **整个服务器** | 同上 |
| 概览 `LibraryStats` | 全库 `_items` | 「影片 121 部」是两库合计 |

也就是说「两个媒体库」若挂在同一台 Emby 服务器下，服务器维度的过滤一道也
挡不住。本次补齐**媒体库维度**：

- `WatchEvent` / `HistorySeed` 增加 `libraryId`（JSON `lid`），本机事件、
  活动日志、历史回填统一写入归属；去重键刻意**不加** libraryId，避免升级
  前后同一条记录去不掉重；
- `AppState` 建立 `itemId → LibraryView.id` 索引（条目 ParentId + 已加载的
  库缓存），老事件没有 `lid` 时用 `libraryIdFor()` 现场反查，升级不丢数据；
- 新增 `watchScopeId`：`null` 跟随媒体库页选择 / `kWatchScopeAll` 全部影片 /
  指定库 id，持久化在 `watch_scope_view`；`selectedViewId` 也补上持久化；
- 日历、单日明细、月报、海报墙、概览统计全部按生效范围取数；虚拟库
  （最近添加 / 继续观看）按「全部」处理；
- 多库服务器首次启动默认选中第一个真实库，装上就隔离；日历页顶部新增
  **「观影数据：XXX」** 入口，随时切回「全部影片」。
- 无法归类的「库外影片」只在「全部影片」范围出现，不假装属于某个库。

**海报为什么改了 480 还是糊**：`CachedImage` 把同一个 `memWidth` **同时**
传给 `memCacheWidth` 与 `maxWidthDiskCache`。给 480 等于把 800px 的原图
重新降采样并二次编码存盘，分享图放大后依旧发虚。本次：

- `CachedImage` 新增 `fullResDiskCache`：内存仍按 `memWidth: 1200` 解码
  （受控、不爆内存），磁盘缓存不再跟着降采样二次编码；海报墙向服务端要
  `maxWidth=1200` 原图 + `FilterQuality.high`；`imageCacheKey` 保留
  maxWidth，1200 版落到独立缓存项，不会被列表小图污染；
- 分享图 `toImage(pixelRatio)` 从 2.0 提到 3.0；
- 单日列表缩略图从 68 提到 200；
- 时长角标改为无条件出现：聚合为 0 时显示「时长未记」，不再整片消失。

**验收**：新增 `test/watch_scope_test.dart` 18 例（JSON 往返、范围过滤、
老事件反查、端到端 A/B 两库切换、大图独立缓存、源码守卫）；
`flutter test` 全量通过，`flutter analyze` 0 error / 0 warning，
`tools/perf_audit.py` 无红线。交付 `camby-2.0.102-release-arm64.apk`
（versionCode 302）。

### v2.0.101 (301) 取流鉴权如实显示 · 海报墙清晰度与时长 · 投屏 HLS 风险提示

**用户需求**：「跟这个问题一起改，我现在是 emby strm 播放的，但是取流鉴权
是 X-Emby-Token 这个对吗？还有数据的海报墙的照片是模糊的，应该在影片上面
再加上观看时长数」。

**① 取流鉴权（答案：标准 Emby + strm 显示「已注入」是对的）**

strm 在 Emby 里只是一行 URL 的占位文件，但 Camby 取流的**第一跳**仍是
Emby 服务器自己的 `/Videos/{id}/stream?Static=true&api_key=…`，属于同源，
`headersFor` 注入 `X-Emby-Token` 既必要也正确；服务端随后才去读 strm 指向
的第三方直链，那一步由服务端发起，令牌不会外泄。

不过弹窗原来只看「服务器有没有配置 streamHeaders」，与本次实际取流地址
无关：一旦能力探测或回退把第三方直链排到第一位，明明一个头都没带仍显示
「X-Emby-Token 已注入」。现改为按 `_currentUrl` 经 `sameOrigin` 判定，
新增 `describeStreamAuth()`，会如实显示「外部直链 · 不注入令牌」。
标准 Emby 这个场景的显示不变。

**② 海报墙**

| 问题 | 原因与修法 |
|---|---|
| 照片模糊 | `memWidth: 120` 同时传给 `memCacheWidth` 与 `maxWidthDiskCache`，把磁盘缓存里的海报直接压成 120px，在 3 列格子里放大就糊。改为向服务端要 `maxWidth=800`、本地按 480 解码并用 `FilterQuality.medium`。`imageCacheKey` 保留 `maxWidth`，大图落到独立缓存项，不会被列表里的小图抢先写入污染 |
| 加观看时长 | 海报右上角加半透明角标，显示**本月该片累计观看时长**（不是海报对应那一条事件的时长）。新增 `aggregateMonthWatchMinutes()` 在完整月事件上按 itemId 聚合，避免「取满 6 张就 break」漏算；`formatWatchMinutes()` 处理 0 / NaN / 整点，混入历史估算时加 `~` 前缀 |

**③ 投屏两个开关的通用警示**

v2.0.100 只按 `isUgreenServer` 禁用烧录 / 兼容模式，标准 Emby 上它们仍亮着，
而两条路都指向 `master.m3u8`：DLNA 电视普遍不支持持续更新的 HLS 分片，
表现就是「一直缓冲 / 无法播放」。现保留绿联禁用，其余情况在面板写明 HLS
风险并建议保持关闭；两个开关默认值仍是关（不持久化）。少数 Android TV
DMR 能播 HLS，所以不一刀切禁用。

**验收**：新增 `test/stream_auth_poster_test.dart` 14 例（鉴权文案 4 种情况、
时长聚合与格式化、海报 URL 宽度与独立 cacheKey、3 条源码守卫）。
`flutter test` 全量通过，`flutter analyze` 0 error / 0 warning，
`tools/perf_audit.py` 无红线。交付 `camby-2.0.101-release-arm64.apk`
（versionCode 301）。

### v2.0.100 (300) 投屏字幕改走手机本地代理 · 修绿联无效开关

用户反馈：「使用投屏功能时，如果选择字幕烧录，那么电视一直在缓冲，
选择兼容模式，则无法播放，还有什么办法可以让投屏显示字幕？」

**先诊断，别再试服务端转码**

投屏是 DMR 模式 —— 电视自己拉流，手机只作遥控。三个开关都建立在
「服务器有可靠实时转码」这个前提上，而绿联影视中心的兼容层没有：

| 开关 | 为什么必然失败 |
|---|---|
| 字幕烧录 | 走 `master.m3u8?SubtitleMethod=Encode`，要服务器实时把字幕编进 HLS 分片。绿联 `MediaSources` 被阉割、只给了 `api_key` 直链模板，NAS 也扛不住实时转码 → 电视等不到分片，一直缓冲 |
| 兼容模式 | **App 的 bug**：`streamUrl` 在绿联分支直接忽略 `direct` 参数，两个模式给的是同一个原片直连地址；面板却把 DIDL-Lite 的 MIME 改成 `application/vnd.apple.mpegurl`。电视按 HLS 解析一个直连流 → 播不了 |
| 外挂 SRT | 绿联只认 `X-Emby-Token` 请求头，电视发 GET 不会带，字幕请求 401；且 `Stream.srt?api_key=…` 不以 `.srt` 结尾，部分电视按扩展名认字幕、直接忽略 |

**第三条路：手机本地字幕代理**

不碰 DIDL-Lite 的字段结构（三星 `sec:CaptionInfoEx` / LG 松下
`pv:subtitleFileUri` 已经全塞了），只把**字幕 URL**换掉：

- 新增 `dlna/cast_subtitle_proxy.dart`：手机上起一个极轻量 HTTP 服务，
  对外暴露 `http://<局域网IP>:<端口>/sub/<id>.srt` —— 无鉴权、无 query、
  以 `.srt` 结尾、纯 UTF-8（自动剥 BOM）；支持 GET / HEAD / Range；
- 手机用**完整鉴权**（`X-Emby-Token` + 与 API 一致的证书策略，绿联自签
  HTTPS 也能取）把 SRT 拉成字节再发布，电视只要肯读字幕地址就一定拿得到；
- 只转发几十 KB 文本，视频仍由电视直连服务器，不转码、不缓冲、手机不当中转；
- 任何一步失败（拿不到局域网 IP、字幕请求失败）都回退原 URL，不让原本
  能投的片退化。

**顺手修掉的坑**：投屏面板新增 `transcodeAvailable`，绿联传 false，
「字幕烧录」与「兼容模式」两个开关灰掉并写明原因；折算逻辑抽成纯函数
`resolveCastTranscode` / `castMimeType`，锁死「无转码能力时 MIME 必须是
`video/mp4`」。标准 Emby / Jellyfin 行为完全不变。

**局限（写在面板里）**：这仍依赖电视肯解析 DIDL-Lite 的外挂字幕字段。
如果雷鸟这一端压根不认，最稳的办法是在电视上装 Kodi / VLC / 播放器
直接播（字幕由电视端加载），或离线把字幕固化进一份副本。另外路由器
开了「AP 隔离」时电视访问不到手机 IP，需要关掉。

**验收**：新增 `test/cast_subtitle_proxy_test.dart` 8 例（URL 格式、BOM、
HEAD、Range、404、多轨独立、重启复用、代理地址进 DIDL-Lite）与
`resolveCastTranscode` 折算单测；源码守卫锁住代理接入与绿联开关失活。

### v2.0.99 (299) 观影日历按服务器隔离

用户反馈「观影日历串台了，应该一个服务器对应一个观影数据，现在多个服务器数据在一起了」。
根因有两层，缺一不可：

1. `WatchEvent` **没有服务器归属字段**。所有服务器的本机播放事件共用一份
   `watch_events_json`，起播/退出配对落库时不记「这是哪台服务器的」；
2. 日历页唯一取数口 `state.watchEvents` 把「全量本机事件」与「当前服务器活动日志」
   合并。于是切到 B 服务器后，A 服务器攒的本机记录仍原样出现在 B 的日历里 ——
   活动日志换了，本机那份没换。

**修复**

- `WatchEvent` / `HistorySeed` 增加 `serverId`（JSON key `sid`），序列化、`copyWith`
  一并同步；空值只用于演示模式与升级前的老记录；
- 本机事件落库时写入 `_activeServerId`；历史回填、活动日志事件同样打上当前服务器归属；
- `watchEvents` getter **按当前服务器过滤本机事件**；去重键从「日期|条目 Id」
  改成「服务器|日期|条目 Id」，A/B 两台服务器同日看同一部片不再互相吞掉；
- 切换服务器时清空上一台的活动日志、最近播放、已看历史与**未配对的起播会话**。
  前几项是防止旧数据在 `_loadPlayback()` 异步回来前顶着新 serverId 混进日历，
  后者是防止「在 A 起播、切到 B 后退出」被记到 B 头上；
- 日历页头部明确标「仅当前服务器 · 多台服务器的记录互不混算」，脚注写明切换入口。

**老数据怎么办**

v2.0.98 及以前的事件没有归属，已经无法追溯是哪台服务器看的。升级时统一归给
**当时激活的那台服务器**（`assignServerToOrphans`），不做丢弃 ——
这样至少不再继续串台；如果主要记录其实来自另一台服务器，切到那台之后用
日历页的「同步历史」重新回填即可。

**验收**：`test/watch_calendar_test.dart` 新增 5 例 —— JSON 往返保留 sid、
老缓存降级为 null、跨服务器去重、老数据只补无归属的、以及端到端
「A 看一部 → 切 B 消失 → B 看一部 → 切回来各归各」。源码守卫锁住四道过滤，
防止后续改动把其中一道拆掉。

### v2.0.98 (298) 浅色玻璃主题 · 设置页亮暗开关（设计稿 P1 + P2）

设计稿的三批改动里，v2.0.97 做了 P0（弹窗与收藏页），这一版把 **P1（主题基建）
与 P2（逐页校色）一次做完**，深色仍是默认值，浅色是可选项。

**① 主题基建：调色板从「常量表」变成「可切换的门面」**

`AppColors` 原本是一组 `static const Color`，39 个页面里 390 处引用。做成
`ThemeExtension` 要把这 390 处全改成 `context.colors.xxx`，改动面远大于收益。
这里改成门面转发：

- 新增 `AppPalette` 抽象 + `_DarkPalette` / `_LightPalette` 两套实现，
  深色沿用 v2.0.75 起的原配色（一个色值都没动），浅色是新增的冷调灰白；
- `AppColors.xxx` 变成 `static Color get`，**引用点一个字都不用改**；
- 代价是它不再是编译期常量，全项目 205 处 `const` 上下文随之清掉
  （`const TextStyle(color: AppColors.muted)` → `TextStyle(...)`）。

**② 主题状态：深色 / 浅色 / 跟随系统**

- 新增 `ThemeController`（ChangeNotifier 单例），持久化 key `theme_mode`；
- **默认深色** —— App 从 1.x 起一直是深色，老用户升级不该突然变白；
- `main.dart` 的 `CambyApp` 改成 Stateful + `WidgetsBindingObserver`，
  同时听「用户选择」与「系统亮暗」两条来源；
- 状态栏 / 导航栏图标按亮度反色（浅色底上必须是深色图标，否则整条看不见）。

**③ 设置页「外观」**

- 「深色模式」开关：一拨即切，立即生效；
- 「跟随系统」开关：打开后深色开关的值跟着系统走；此时再拨深色开关 =
  把当前亮度**固化**下来（不会出现「开关是关的但界面是黑的」）；
- 两项都在 `我的 → 外观`，与播放设置同一排卡片，不放二级页面。

**④ 逐页校色（P2）**

浅色主题最难的不是「换底色」，而是满地的
`Colors.white.withOpacity(0.06)` —— 在深色下它是「往上提亮一档」，
在浅色下白叠白等于**什么都没画**。全站 296 处这类叠加层统一改成
`AppColors.w`：深色主题给白色、浅色主题给黑色，层级关系原样保留。

- 页面背景 / 卡片 / 分隔线 / 骨架屏全部走 token；
- 硬编码的深色页面底（设置页、观影日历、筛选面板）改成 `bgTop/bg`；
- `Glass` 出浅色配方：底板白 82%（深色 66%）、描边淡墨、投影更淡更散 ——
  白玻璃如果太透，会从「磨砂玻璃」滑向「脏抹布」；
- 顺手修掉 `MediaPoster` 里一处 `Spacer` 之后的定宽文本，
  窄卡片（手机 3 列）会撑出 RenderFlex overflow。

**刻意保持深色的三处**（不是漏改）：

| 区域 | 原因 |
|---|---|
| 详情页整页 | 结构是「模糊海报 + 黑 30~55% 遮罩」，白标题压在上面。跟着主题变亮会直接糊掉，所以背景、封面兜底渐变全部恒深 |
| 播放器 | 同上，且控件压在逐帧视频上 |
| 海报 / 剧照 / 头图上的白字与黑遮罩 | 内容本身就是图片，与主题无关 |

**验收方式**：新增 `test/light_theme_golden_test.dart`，把首页 / 媒体库 /
收藏 / 详情 / 我的五页在浅色下各截一张图。这套图不是「好看」的验收，
而是**漏改检测** —— 任何没跟着主题走的硬编码，都会在图上暴露成一块看不见的东西。
已逐张肉眼过：背景浅灰、卡片纯白、文字墨黑、层级靠淡墨描边而不是白雾。

### v2.0.97 (297) 媒体库选择弹窗 · 收藏页重做（设计稿 P0）

按《Camby 媒体库选择器 / 收藏页 / 浅色玻璃主题设计稿》的 **P0** 落地。设计稿共三批
（P0 弹窗与收藏页 / P1 浅色 token 与主题状态 / P2 逐页校色），本版**只做 P0**，
浅色主题尚未接入，配色与主题入口一律未动。

**① 媒体库选择器：从「横滑 chip」到「2 列分类弹窗」**

旧 chip 行把所有 UserView 平铺：库一多就成了没有尽头的横滑带 —— 看不到总数、
不知道划到哪、想找第 8 个库要反复来回甩，而且**选中的 chip 会被滑出视野**。

- 新增 `widgets/library_picker_sheet.dart`：占屏 88%、2 列网格；首行跨 2 列
  「全部影片」，下面是「虚拟媒体库（最近添加 / 继续观看）」与「服务器媒体库」
  两个分组；库数 > 12 时顶部才出现搜索框；
- 顶部 chip 行收成「全部 + 最近添加 + 继续观看 + 当前库 + ⊞ 全部媒体库」，
  当前选中的真实库**永远在视野里**，其余收进弹窗；
- **零新增请求**：每个库的海报取自 `state.items` 里该库前 3 张（已缓存地址），
  数量按 `parentId` 本地统计；没有海报就用「按库名哈希的双色渐变 + 库名首字」，
  同一个库永远同一个主色，不会退化成灰方块；
- 选中即切换并关闭（与旧 chip 一致），返回 / 下拉手势取消。

**② 收藏页：把「空」变成「有话可说」**

旧页面层级重复（「影片/演员/系列/收藏」和「影片收藏/演员收藏」两排分段说的是同一
组维度），内容区只有 2 张卡 + 60% 纯黑留白，0 收藏时也不告诉用户该做什么。

- 两排分段合并：删掉 34dp 次级分段行，把「影片 / 演员」做成统计条右侧的紧凑切换
  （22dp），省出约 44dp；切到演员仍会自动拉一次收藏演员；
- 新增三格统计条：收藏影片 / 收藏夹 / 近 7 天新增 —— 全是 0 也把结构撑起来；
- 收藏夹从网格小卡改成**横滑大卡**（沿用 `_StackTile` 的海报扇形堆叠），尾部保留
  「新建收藏夹」虚线卡；
- 有数据时下方补「最近收藏」横排（12 张，带观看进度）；
- 空态换成插画（品牌蓝紫径向光晕 + 线性图标）+ 双 CTA（去挑几部片 / 新建收藏夹）
  + 一句「收藏夹会同步到服务器，换设备也在」；
- 「管理」收进收藏夹区右上角，列出现有夹并可重命名 / 删除。

刻意不做：不动底部一级 Tab、不动播放器与详情页头图、不改收藏夹数据模型、
不改 `syncFoldersFromServer` 同步逻辑。

### v2.0.96 (296) 同名兄弟季的季选择 · 观看时长不再被续播点污染 · 封面在列表就有

真机反馈三点（第四点用户未写完）：

**① 合并后没有季选择**：「瑞克和莫蒂有几季的，不显示季集选择了」。v2.0.95 把同基名的
多条 Series 折成一张卡，但季号是靠**名字里的「第N季」后缀**取的。绿联有一种登记方式
是把每季都命名成同一个剧名（`瑞克和莫蒂`），季号只存在于分集的 `ParentIndexNumber`
里 —— 名字里取不到季号，兄弟季一个都并不进来，点进去就只剩当前一季的 10 集。

- 新增 `siblingSeriesCandidates()`：只按基名找同族条目，不要求名字带季号；
- 详情页新增 `_mergeUnknownSeasonSiblings()`：对这类兄弟条目各拉一次分集，用**分集
  自带的季号**反推，再并入季列表（并发 4 条）；
- 只在「确实存在无季号同族条目」时才发请求，标准 Emby / Jellyfin 零额外开销；
- 名字带季号的老路（`siblingSeasonGroups`）完全不动，已有行为不受影响。

**② 只看 1 分钟却记成 12 分钟**：`resolveWatchMinutes()` 用「结束位置 − 起播位置」，
而起播位置取的是「内核刚 open 时播放器报的位置」——那时常常还是 0，于是从 12:00 续播、
只看 1 分钟，位置差就是 12 分钟，观影日历直接记成「看了 12 分钟」。

- 起播上报改用**用户选择的续播点**（`widget.startSeconds`），不再赌播放器刚起来时的读数；
- 播放页在 300ms ticker 里累加**本次真正播放的秒数**（只计正向 ≤1.5s 的小步进，
  拖动 / 续播定位 / 跳集的大跳变一律不计），退出时作为 `watchedSeconds` 落库；
- `resolveWatchMinutes()` 优先用这个实测值；拿不到时仍按 tick 差，但加**墙钟封顶**
  （+1 分钟抖动），续播或拖动造成的虚高不会再被当真。

**③ 封面要点进详情再返回才出现**：绿联的**列表**接口经常整块不下发 `ImageTags`
（详情接口才给），旧实现于是把 `posterUrl` 判成 null —— 首页「每日推荐」「继续观看」
全是渐变块，进一次详情拿到单条数据再返回才有图。

- `Fields` 显式点名 `ImageTags,BackdropImageTags,PrimaryImageAspectRatio`；
- 新增 `primaryImageUrl()` 三态规则：有 tag 带 tag；**整块 ImageTags 缺失**时仍按 id
  请求（服务端会现算返回）；有 `ImageTags` 但没有 `Primary` 才判定「确实没图」；
- `MediaPoster` 在 `backdrop:true` 且没有剧照地址时**退回海报**，继续观看不再整排空块。

### v2.0.95 (295) PGS 内封字幕走 MPV · 列表/搜索合并同剧多季 · 条目 JSON 诊断导出

真机反馈四点：①「内置的 pgs 字幕加载失败，mpv 内核也不行」；②「每日推荐 / 继续播放
的图片没出来」；③「媒体页的剧集没合在一起，还是显示多剧集」；④「傲骨贤妻只识别 6 部，
绿联媒体中心有 7 部，第一季没识别出来」。

**① PGS 内封字幕加载失败**：`MediaStreams` 里 `Codec=pgs` 被 codec→扩展名映射当成
文本字幕，拼出 `xxx.srt` 去请求，服务端没有这个文件 → 恒 404；同时播放器闸门把
「有字幕 URL 就走路文本叠加层」，PGS 是**图像字幕**（Exo 根本不支持），于是 Exo/MPV
两条路都撞在同一处 404 上。

- `SubtitleTrackInfo.isImage`：按 codec 判定图像字幕（pgs / dvd_sub / vobsub，以及
  非 subrip/subst 的 sub 家族）；图像轨的 `textUrl`/`textCandidates` 一律返回空，
  从源头掐掉 `.srt` 请求；
- `PlaybackController` 新增 `setEmbeddedSubtitle({language, streamIndex})`：Exo 恒
  返回 false（不支持）；MPV 在 `open` 后等内封轨就绪，按语言匹配、序号兜底、最后
  `SubtitleTrack.auto()`，并显式 `sub-visibility=yes`；
- `player_page` 选到图像轨时：非 MPV 自动**切到 MPV 内核**（toast「已切 MPV 渲染内封
  字幕」），已 MPV 则直接挂内封轨；起播时预选的图像轨同样走内封轨，不再进文本叠加层。

**② 列表 / 搜索合并同剧多季**：绿联把每一季登记成独立的 `Series` 条目，详情页早就有
合并逻辑，但列表页与搜索页渲染的是原始条目，所以看着像多部剧。

- 新增 `mergeSiblingSeriesItems()`：按 `seriesBaseName()` 归组，同组的多个 Series 折叠
  成一条（名字取基础名、`childCount` 累加、封面取组内首个有图的）；
- `library_page` 网格、`search_page` 结果、`series_index_page` 的「系列」tab 都改用
  合并后的列表，条目数文案同步；`MediaItem.copyWith` 补 `name` / `childCount` 参数。

**③ 诊断：条目原始 JSON 导出**：绿联返回的字段名与 Emby 有出入，光看客户端解析结果
判断不了②③④。设置页新增「诊断 · 导出条目 JSON」入口（`diagnostics_dump_page.dart`），
可按类型（含 `Season`）拉取接口原始 JSON、单条查看并一键复制到剪贴板，方便贴回定位。

**④ 宿主机历史修复（v2.0.94 回溯）**：本条同时保留了 v2.0.94 的两处修复说明——播放
取流地址在能力探测后丢失、添加服务器弹窗切换绿联时高度跳变。

**① 播放失败（核心回归）**：v2.0.93 的诊断里出现一个自相矛盾的现象——能力探测
拿到 **HTTP 206 + video/x-matroska**，但取流预检与内核起播记录全是 404。根因是
`probeStreamCapability()` 用服务端 `MediaSources` 给的直取地址做了探测（拿到 206），
却只把状态码存进 `StreamCapability`，**没把这条地址往下传**；`resolveStreamUrls()`
又按空的 `SupportedStreamingProtocols` 重新拼出 `/Videos/{id}/stream` 交给播放器，
于是探测和播放用的是两条不同的 URL。v2.0.93 据此把结论误判为「内核取流方式问题」，
方向完全错了。

- `StreamCapability` 新增 `verifiedUrl` / `hasVerifiedUrl` / `verifiedUrlLabel`（脱敏标签）；
- `probeStreamCapability()` 改为**收集服务端给的全部候选地址 + 按协议拼的端点**，逐条
  实测（带超时），把第一条真正返回 2xx 的地址留住，不再只探 `urls.first`；
- `resolveStreamUrls()` 把实测地址**原样排第一、不做任何改写**（服务端可能带内部路径 /
  签名 / 非标端口，重拼一次就又变回 404），后面才跟按协议拼的兜底与 Static 变体；
- 播放诊断与连接诊断都新增「实测可用地址」一行，便于复制核对；`verdict` 改为直指
  「地址没传下去」；Exo 失败记忆只在「已确认地址可用、Exo 仍拉不动」时才写，不再被
  404 误触发。

**② 弹窗高度跳变**：绿联分支在表单里额外叠了三段条件文字（证书未开警告 / 协议警告 /
「不广播发现包」说明），加上标题、SSL、底部说明在窄屏折行，比 Emby 多出 4~5 行，
弹窗（`SingleChildScrollView` + `mainAxisSize.min`）被撑高。修法是不硬编码高度、让
**表单行数与类型无关**——可变文案统一 `maxLines: 1` 省略，三段条件提示合并进底部本来
就有的单行说明槽（`serverSheetNote()`）；Emby 高度严格保持原样。

### v2.0.93 (293) 同剧多季合并 · 端点通但内核拉不动的定性

真机反馈：「选集有了，但是同一部剧还是没有合起来，你看绿联的图，它是先选季
再选集，然后播放时，报错信息如图」。

**① 同一部剧没合起来**：绿联影视中心把**每一季登记成一条独立的 Series**
（`瑞克和莫蒂 第5季` 与 `瑞克和莫蒂 第7季` 各是一条），所以点进第 5 季的
详情页，季标签只有第 5 季。

- `seriesBaseName()` 剥掉 `第N季` / `第五季` / `Season N` / `Sxx` 后缀得基名；
  `seasonFromSeriesName()` 取季号（支持中文数字到 12）；
  `siblingSeasonGroups()` 在全库列表里找基名相同的其它 Series；
  `mergeSeasonGroups()` 按季号去重合并，同季号以带分集的那份为准。
- 基名归一化后**必须完全相等**才合并 —— 宁可漏合，也不能把《梦魇绝镇》和
  《梦魇绝镇：起源》错并成一部。
- `SeasonPicker` 增 `onLoadSeason`：切到没有分集的季才发请求，加载中显示
  「正在读取这一季…」，同一季不重复拉。一部剧常有 5~8 条 Series，一次进
  详情页全打一遍并不划算。

**② 播放 `Source error`**：诊断显示预检 **HTTP 206 · `video/x-matroska`**，
说明地址、鉴权、证书全对，服务端确实在吐 matroska 字节流。问题在 ExoPlayer
的取流方式：探测用闭合区间 `Range: bytes=0-0`，Exo 用开放区间 `bytes=0-`，
部分固件对后者直接断连 → `Source error`（IO 层，不是解析层）。

- 上一版「只留一条记录就哑火」的真因：libmpv 的 `open()` 是**异步**的，
  收下 `loadfile` 就返回，HTTP 失败要过一会儿才写进 `path` 属性；`_start()`
  当场判成功并清空 `_attempts`，用户对着黑屏。现在绿联 + MPV 下 `open()`
  后再等 900ms 回读，有错就当场判失败。
- `_attempts` 每条加内核标签（`Exo · …` / `MPV · …`），两条网络栈的失败
  不再混为一谈；`_shortErr()` 补 `416（不支持 Range）` 与 5xx 识别。
- `AppState.exoStreamUnavailable`：绿联下 Exo 失败一次就记住，下次开播直接
  走 MPV，不再每次陪它黑屏十几秒（连接/断开/演示模式三处重置）。
- 预检拿到 200/206 时追加 `?Static=true` 变体（部分固件对 Static 走另一套
  handler，不校验 Range），此时才有两条候选可试。
- `StreamCapability.verdict` 把结论从「需要抓一次播放请求」改成
  「地址和鉴权都没问题，问题在播放内核的取流方式，本机已自动改试 MPV」。

新增 `test/series_merge_test.dart`（25 条）。

### v2.0.92 (292) 剧集「选季 → 选集」重做，绿联入口并入统一添加服务器

真机反馈两条：

1. **剧集分集没被正确识别，只显示一个单集。** 剧集详情页原来只有一条
   横向分集带，把所有季混着铺开、按服务端返回顺序排列。集数一多就变成
   「一条划不到头的带子」，也分不清哪集属于哪季；服务端乱序时「第 3 集」
   甚至会排到「第 1 集」前面，看起来就像只识别出一个单集。
2. **绿联影视中心是设置页上一张独立卡片**，等于把同一套 Emby 接口拆成
   两个 App 两套入口。

本版改动：

- **选集面板**（`lib/widgets/season_picker.dart`）对齐绿联影视中心剧集页：
  标题行「选集 · 共 N 集」+ 季标签行（第1季 / 第2季 / 第3季 / 第4季）+
  当前季的集号网格。看过的集右上角打勾、看一半的集底部留进度条，右上角
  还有「续看 S3E4」一步跳到下一集。**只有一季时不显示季标签行**，省一行
  高度。
- **面板不认服务端类型**：Emby / Jellyfin / 绿联影视中心喂的都是同一份
  `List<SeasonGroup>`，哪家都用同一套交互。
- **服务端能力回落**：优先走标准 `/Shows/{id}/Seasons`；没有这个路由
  （绿联）或只回一条时，自动退回 `episodes()` 按 `ParentIndexNumber`
  分组推导。`seasonEpisodes()` 内部再按季号二次过滤，绿联不认 `SeasonId`
  也不会串季。
- **分集排序收口**：`compareEpisodes()` 统一按季号、集号升序，集号缺失时
  退到名字里的数字；`episodes()` 返回前就排好。
- **`MediaType` 补 `season`**：以前 Season 条目会被当成电影塞进列表，季
  和集分不开。现在按 `Type` 映射，季号取 `IndexNumber`、集号留空，并解析
  `ParentId` / `ChildCount`（季标签在分集未加载时也能先显示「10集」）。
- **手机上也有选集**：剧集区块从「只在平板出现」改成两端都渲染，且在手机
  上紧贴播放行 —— 这是剧集页的主操作，比简介更该先看到。
- **绿联并入统一入口**：设置页的独立绿联卡片去掉，「添加服务器」表单的
  类型分段扩到 `Emby / Jellyfin / 绿联`。切到绿联自动带好 HTTPS + 9443 +
  忽略证书，切回 Emby 时端口/协议/证书一并回落，不覆盖用户已填的备注名、
  地址与账号。
- 新增 `test/series_season_picker_test.dart`（24 条）：季分组、排序、
  续看顺延、集号角标、服务端回落、两端布局与设置页合并。

### v2.0.91 (291) 绿联播放全 404：改为按服务端声明的协议取流

v2.0.90 补上 `X-Emby-Token` 后，真机播放诊断仍然全 404：

```
✗ /Videos/9669/stream                  HTTP 404
✗ /Videos/9669/stream?Static=true      HTTP 404
✗ /emby/Videos/9669/stream             HTTP 404 · text/plain
✗ /emby/Videos/9669/stream?Static=true HTTP 404 · text/plain
```

而登录、拉库、海报一切正常——说明 404 不是鉴权问题，也不是我们把前缀拼错
（`/emby` 与根路径都试过，全挂）。真正的机制是：

> 绿联只在 Item 的 `MediaSources[].SupportedStreamingProtocols` 里**登记过**
> 某种流协议时，才暴露对应的端点；没登记就返回 **404**（不是 403）。

也就是说，「再枚举几个 URL」这条路本身就是死路——你永远猜不到服务端没给你
开哪个端点。v2.0.91 改成**先问、再取**：

- **读声明**：点播放前先单条查 `Users/{uid}/Items/{id}?Fields=MediaSources,…`，
  解析 `SupportedStreamingProtocols`（兼容逗号串 / 数组、大小写、重复与多条
  MediaSource 合并）。
- **按协议拼端点**：`http` → `/Videos/{id}/stream`（含 `Static=true`）；
  `hls` → `/Videos/{id}/master.m3u8`；**只声明 `file`** → `/Items/{id}/File`。
  一个都没声明时不造 URL，直接给结论。
- **不再无脑重试**：401/403/404 换路径没用（`shouldTryNextStream` 判定），
  只对 5xx / 416 / 超时继续试，起播更快。
- **诊断给出机制解释**：播放诊断最前面新增「服务端取流能力」——声明了哪些
  协议、探测结果、以及一句人话结论（未声明 → 换管理员账号；声明了却 404 →
  声明与实现不一致，可上报）。
- **设置页自检同步**：绿联不再拿一串 URL 白试，直接给能力结论 + 按协议探测。
- **MPV 错误可读**：打开失败后回读 libmpv `path` 属性，取 `#` 之后的
  ffmpeg 结论（如 `HTTP error 404 Not Found`），不再只剩「未知错误」。

### v2.0.90 (290) 绿联取流补鉴权头 + 播放内核自动回退

v2.0.89 之后海报恢复正常，但点播放仍然起不来。对照绿联兼容方案文档 6.4
「网络栈独立 client 大坑」，问题是把两套网络栈当成了一套：

| 链路 | 谁在发请求 | v2.0.89 是否带 `X-Emby-Token` |
|---|---|---|
| 登录 / 拉库 / 详情 | `EmbyServer` 的 Dart HttpClient | ✅ 一直带 |
| 海报 / 背景图 | `CachedNetworkImage` → 自定义 `ImageSsl.manager` | ✅ v2.0.89 补上 |
| **视频取流** | **ExoPlayer / libmpv 各自独立网络栈** | ❌ **完全没带** |

绿联只认 `X-Emby-Token` 请求头（query 的 `api_key` 仅兜底），所以登录、拉库、
海报全通，唯独取流 403 —— 现象就是「图片出来了，视频还不行」。

- **播放内核注入鉴权头**：`PlaybackController.open()` 新增 `headers` 参数，
  Exo 走 `VideoPlayerController.networkUrl(httpHeaders:)`，MPV 走
  `Media(httpHeaders:)`（media_kit 会转成 libmpv 的 `http-header-fields`）。
  仅当目标地址的主机/端口与服务器一致时才注入 —— strm 指向的第三方 CDN
  不该拿到访问令牌。
- **MPV 关掉 TLS 校验**：libmpv 的 TLS 由自带 ffmpeg 完成，v2.0.87 给
  `HttpsURLConnection` 换的 trust-all 对它完全无效。勾了「忽略 SSL」时
  额外下发 `tls-verify=no`，否则绿联自签证书下切 MPV 一样黑屏。
- **绿联取流候选**：STRM 原始地址（`Path` 是 http(s) 时）→ 根路径
  `/Videos/{id}/stream` → 加 `Static=true` → `/emby` 前缀两种 → HLS 兜底。
- **起播前预检**：绿联下并行发 `Range: bytes=0-0` 只读响应头，能用的地址
  排前面；全部 401/403/404 时只试一条就收尾，不再让 Exo、MPV 各自空转到
  超时。预检用与图片层相同的证书策略，不会假阴性。
- **Exo 全败自动切 MPV 重试一轮**：两者失败面不同（Android HttpURLConnection
  vs 自带 ffmpeg），任一侧走通就能播。
- **失败可见**：左上角角标从「无可用片源 · 模拟播放」变成
  「播放失败 · HTTP 403」这类可区分的原因，点击展开每条候选的真实报错与
  对应处置建议（403 → 开直链播放权限，404 → 路径不符）。
- **诊断面板补请求头说明**：明确写出「浏览器直接打开通常 403」，并给出带
  `X-Emby-Token` 的 `curl -k -H ... -H "Range: bytes=0-0"` 验证命令。
- 新增 `kClientVersion` 常量，鉴权字符串不再各处硬编码版本号。

### v2.0.89 (289) 绿联图片 / 播放资源候选自适应 + 一键自检

真机反馈：v2.0.88 仍拿不到图片与播放地址，但第三方播放器能拿到海报（同样播不了）。
诊断面板给出的关键事实是 **API 前缀被探测成 `/emby`**、首条 Item **没有 `MediaSources`**、
`ImageTags.Primary` 有值。核对代码后确认：v2.0.87 只修了 API 层证书、资源仍带 `/emby`
前缀；v2.0.88 修好了图片层证书却把资源固定成根路径，两次都可能只对了一半；此外
**`CachedNetworkImage` 发出的图片请求从来没带任何 Emby 鉴权头**——API 之所以能通，
是因为登录 / 拉库一直带 `X-Emby-Authorization`。

固件版本差异无法在 CI 里复现，所以本版不再猜单一模板，改成让 App 自己试：

- **候选生成**（新增 `lib/ugreen_resource.dart`，纯 Dart）：图片按
  「根路径 / `/emby` 前缀」×「`api_key` / `X-Emby-Token`」×「有 / 无 tag」派生 6 条候选，
  播放按「根路径 / `/emby`」×「`Static=true` 有无」派生 4 条。标准 Emby / Jellyfin
  关闭自适应，行为完全不变。
- **鉴权头注入**：`CachedNetworkImage` 增 `httpHeaders`，从 URL 的 `api_key` 提取 token，
  同时发 `X-Emby-Token` 与 `X-Emby-Authorization`，并补 `Accept: image/*`。
- **失败自动回退**：`CachedImage` 第一个候选失败就在下一帧切下一个；所有候选共用
  同一个 `cacheKey`（基于原始 URL、剔除会变的 `api_key`），任一候选成功后下次进页面
  直接命中缓存，不会重复走失败组合。
- **连接后自动自检**：`AppState.runResourceProbe()` 用**与图片组件完全相同**的
  `HttpClient` 证书策略与鉴权头逐个探测候选，只取响应头就取消 body（不下载海报、
  更不下载视频），把第一个真正返回图片的模板记进 `ResourcePolicy`；断开 / 切演示库复位。
- **诊断面板可复现**：v2.0.88 的图片自检 URL 是手拼的、不带 tag，和 App 实际用的
  `posterUrl` 不是同一条，用户拿去浏览器测 404 会误导排查。现在优先展示真实
  `posterUrl`，并列出全部播放候选、当前生效模板；新增「重新自检」按钮，直接列出每个
  候选的 **真实 HTTP 状态码 / content-type / TLS 握手错误**，按 403（账号权限）、
  404（路径）、TLS（证书）给出对应排查指引。
- **播放侧提示**：播放候选全部 403 时，诊断面板提示去影视中心 → 设置 → 媒体服务器
  检查媒体库账号的「允许第三方软件访问 / 直链播放」；第三方播放器同样播不了，
  说明这更可能是 NAS 侧权限或固件端点差异，不是 URL 拼接能单独解决的。

DLNA UA 同步 `Camby/2.0.89`。完整门禁与解包复核见 [VERIFICATION.md](./VERIFICATION.md) §103。

> 1/2/3 的媒体库选择弹窗 / 收藏页 / 浅色主题设计稿仍在等待确认，**本版未改这三处业务代码**。

### v2.0.88 (288) 绿联影视中心独立接入 + 继续观看虚拟库（附三份设计稿）

用户一次提了 6 项。**1 / 2 / 3 只出设计稿、等确认，本版未改一行业务代码**：
`/workspace/Camby媒体库选择器与浅色主题设计稿.html` 覆盖媒体库 2 列分类选择弹窗、
收藏页重做、浅色白色玻璃主题，§0 列了 5 件待拍板的事，§4 给了 P0/P1/P2 分期。
其中 §3 明确写清：Flutter 里做不出 iOS 那种真折射液态玻璃（v2.0.77～79 已完整试过
shader 折射 + 动态镜面 + 缩模糊，真机 `ImageFilter.shader` 不可用，v2.0.81 已全量
收敛为纯毛玻璃），所以浅色质感给的是**可落地的近似配方**（高饱和玻璃 + 弧形镜面
高光 + 边缘色散 + 厚度阴影），不是恢复已删除的 `liquid_glass.frag`。

**4 · 继续观看补「查看全部」**：`models.dart` 新增哨兵 `kContinueViewId =
'__camby_continue__'` 与 `kContinueView`，与「最近添加」并列为第二个虚拟媒体库。
`HomePage.onOpenContinue` → `main._openContinueLibrary()` 独立落点，不再复用
`_openAllLibrary()`；`LibraryPage._source` 直接返回本地派生的 `state.continueWatching`，
零网络请求；chip 行扩到 `state.views.length + 3`，青色虚线 chip + 播放图标，
副标题「继续观看 · 虚拟媒体库 · N 项」。删掉了已无用的 `onOpenAll` 链路。

**5 · 绿联影视中心独立服务器类型**：按用户要求不再和 Emby 混在一起。
`ServerKind { emby, jellyfin, ugreen }`，设置页「我的服务器」新增独立入口卡
「绿联影视中心 / UGOS Pro · HTTPS 9443 · 自签证书 · 不支持进度同步」；
进入后预设 9443 + HTTPS + 自动勾选忽略证书，协议区显示 `HTTPS · 强制` 且不允许切回
HTTP，账号 hint 改为「影视中心媒体服务器账号（非 NAS 管理员）」，表单不显示
Emby / Jellyfin 分段。`ServerProfile.fromJson()` 把 v2.0.87 存的旧形态
（`emby` + `ignore_ssl` + `secure` + `9443`）自动迁移为 `ugreen`，老用户不用重填。
进度降级判据从「猜端口」改成 `kind != ServerKind.ugreen`。

**6 · 修图片与播放地址（依据《绿联NAS媒体中心对接Emby兼容方案》第五点）**：
文档确认绿联不是完整 Emby，只实现接口子集——图片 / 视频流地址**不带 `/emby/` 前缀**
且必须带 `api_key`，`MediaSources` 被阉割，不能依赖 `TranscodingUrl` /
`DirectStreamUrl`。v2.0.87 只修了「能不能连上」，资源地址仍按标准 Emby 拼，
所以刷得到简介、拿不到图片和播放地址。

- **API 与资源基址分离**：`baseUrl = rootUrl + _basePath` 只管 API；新增
  `assetUrl => isUgreen ? rootUrl : baseUrl`，图片 / backdrop / poster / videoUrl /
  字幕候选 / 演员图 / HLS / 烧录 URL / `_absolutize()` 全部改走 `assetUrl`。
- **播放走最简直链**：`streamUrl()` 绿联专用
  `https://ip:9443/Videos/{id}/stream?api_key=...`；`resolvePlayback()` 绿联不做
  `PlaybackInfo` / `MediaSources` 协商，直接返回根路径直链并标注诊断。
- **前缀探测顺序反转**：绿联候选 `['', '/emby']`（先根路径），标准 Emby 仍 `['/emby', '']`。
- **图片网络层也要忽略证书**：v2.0.87 收口的 `EmbyServer._newClient()` 和 Kotlin
  `HttpsURLConnection` 默认值都管不到 `CachedNetworkImage` 背后那套
  `flutter_cache_manager → HttpFileService → dart:io HttpClient`。新增
  `lib/widgets/image_ssl.dart`，用 `CacheManager(Config(DefaultCacheManager.key,
  fileService: HttpFileService(httpClient: ...)))` 动态设置 `badCertificateCallback`；
  `cached_image.dart` 的 `_probeCache()` 与 `CachedNetworkImage` 统一改用
  `ImageSsl.manager`，切换 / 断开服务器时回调实时读取开关，不遗留全局信任。
- **连接诊断面板**：`EmbyServer.diagnostics()` 输出服务器类型、站点根地址、API 基址、
  资源基址、API 前缀、证书校验状态、图片自检 URL、播放自检 URL 与首条 Item 原始
  JSON 片段；`AppState.serverDiagnostics` + 设置页「连接诊断」入口用
  `SelectableText` 展示，并提示内容含令牌勿外传。

DLNA UA 同步 `Camby/2.0.88`。完整门禁与解包复核见 [VERIFICATION.md](./VERIFICATION.md) §102。

### v2.0.87 (287) 接入绿联 NAS 影视中心（方案 A：忽略 SSL 证书校验）

依据 [绿联社区 tid=6281](https://club.ugnas.com/forum.php?mod=viewthread&tid=6281)
与其引用的 [tid=6256](https://club.ugnas.com/forum.php?mod=viewthread&tid=6256)：
影视中心对外是 Emby 兼容接口，抓包可证，**必须 HTTPS**、**必须跳过 SSL 证书
验证**；不广播 Emby 发现包；楼主原话「现在没办法同步播放进度」。

采用**方案 A**（不新增服务器类型），原有「添加服务器」表单加一个
「忽略 SSL 证书校验」复选框，**默认关闭**。填 `https://nasip:9443`、勾上即可接入。

**代码里 4 个与建议冲突 / 会直接导致连不上的现状，一并修掉：**

1. **证书校验原本是「隐式全局开启」**：`emby_client.dart` 里 8 处
   `HttpClient()` 全写了 `badCertificateCallback = (_, __, ___) => true`，
   用户根本无从关闭。现在收口到唯一工厂 `_newClient()`，只有该服务器
   配置 `ignoreSsl == true` 才放行；字幕下载的兜底直连通道同样接上开关，
   不留后门。旧配置缺这个键时默认 false。
2. **地址栏不认完整 URL**：旧 `_cleanHost()` 只剥 `://` 和路径，用户按建议
   粘贴 `https://192.168.1.24:9443` 会拼成 `https://ip:9443:8096/emby`。
   新增 `lib/server_address.dart` 的 `parseServerAddress()`，粘贴后自动把
   协议 / 端口 / 主机拆到对应控件，IPv6 也不会被误拆。
3. **ExoPlayer 不走 Dart 的 TLS 栈**：`video_player` 基于 Android
   `HttpsURLConnection`，Dart 层忽略证书管不到它，自签 HTTPS 片源会
   「列表海报正常、点播放黑屏」。`MainActivity.kt` 新增 `setIgnoreSsl`
   通道，开关打开时换默认 `SSLSocketFactory` / `HostnameVerifier`，
   切回普通服务器或断开时恢复系统默认；MPV 走 libmpv 自带网络栈，不受影响。
4. **API 前缀**：Camby 的 Emby 模式固定拼 `/emby`，兼容实现可能只认根路径。
   `authenticate()` 现在先试 `/emby`，遇 404/405 或反代回落的 HTML 自动用
   根路径重试，命中结果记进 `_basePath`，后续拉库 / 海报 / 播放 URL 全跟随；
   证书、超时、密码错误不会被误判成路径问题。

**另外两条按建议处理：**

- **自动发现**：Camby 本来就没有 Emby discovery（只有 DLNA 的 SSDP），
  天然只能手动填地址，无需改动；表单检测到 9443 时给出对应提示。
- **进度上报降级**（最大坑）：`isUgreenCompatSource(HTTPS + 9443)` 命中后，
  `AppState.progressSyncSupported = false`，跳过 `/Sessions/*` 会话上报与
  UserData 进度重试队列，避免无效请求和队列堆积；设置页明确显示
  「当前服务器不支持进度同步」，观影日历仍照常记录**本机**观看事件。

**安全**：开关默认关闭；勾选后若主机不是局域网地址（`10.x` / `192.168.x` /
`172.16-31.x` / `.local` 等），表单直接显示「外网穿透 + 自签证书 +
关闭校验有中间人风险」警告；证书失败的错误文案也会提示去勾开关。

**用户操作**：我的 → 我的服务器 → 添加服务器 → 地址栏粘贴
`https://<NAS 局域网 IP>:9443`（协议自动切 HTTPS、端口自动填 9443）→
类型选 Emby → 用户名/密码填**影视中心里设置的账号**（即 Emby 管理员账号）
→ 勾选「忽略 SSL 证书校验」→ 保存并连接。

**边界**：帖子实测「播放本地视频、strm 直连正常」，外网需公网 IP /
端口映射，`ugreen link` 不可用；音乐库当前版本没有对外服务器；
绿联未开放进度接口，观看记录只在本机，换设备不同步。
`nfo_reader.dart` 的 NFO 代理走 `package:http`、未纳管证书开关，
绿联下该兜底元数据可能取不到（不影响刷库与播放）。

### v2.0.86 (286) 最近添加虚拟媒体库 + 观影日历

用户两项需求，先出 [设计稿](../Camby观影日历与虚拟媒体库设计稿.html) 确认，再按建议落地。

**① 首页「最近添加」不再等于「全部」**

以前首页「最近添加 → 更多」和「继续观看 → 更多」共用同一个
`_openAllLibrary()`，点进去是「全部」媒体库，用户要找的「按入库时间排的那一坨」
根本不存在。本版新增一个**虚拟媒体库**：

- 哨兵 ID `__camby_recent__`（Emby UserView 的 Id 全是 GUID / 数字，不会冲突），
  刻意**不进** `AppState.views`，不污染服务端视图列表；
- 媒体库 chip 行固定为 `全部 | 最近添加·虚拟 | 电影 | 剧集 | …`，虚拟项用
  紫色虚线胶囊 + 时钟图标，与真实库的实线灰胶囊明确区分；
- 取数直接走本地 `AppState.recentlyAdded`（按 `addedDaysAgo` 升序），
  **零网络请求**；切进去默认按「创建日期」从新到旧，与首页顺序一致；
- 刷新后 `_recentCache` 失效，虚拟库跟着更新；有专属空态文案与副标题
  「最近添加 · 虚拟媒体库 · N 项」；
- 「继续观看 → 更多」仍跳「全部」，两个入口不再混用。

**② 数据总结改成「观影日历 / 数据洞察」双视图**

参考小红书笔记「轻易不开摆：10 月我看了什么？」（HamHub 日历）重新设计。
题眼不是再加几张统计图，而是**把时间变成可回看的界面**；原 14 张统计卡片
整体收进「数据洞察」，默认落「观影日历」，底部一级 Tab 一个像素没动。

- 数据层新增 `lib/watch_history.dart`：`WatchEvent`（一次观看 = 一条带日期事件）、
  `WatchCalendar`（按月/按日聚合）、`MonthSummary` + 月度徽章；
- 四级口径：本机精确事件 → 服务器活动日志明细 → 历史回填估算 → 已看历史兜底。
  关键修正是 `activityLog()` **以前解析了 `starts` / `stops` 却只用来算日级分钟数，
  配对完就把明细丢了**，现在把逐次观看保留成 `ActivitySummary.events`；
- 本机事件在起播 / 退出上报处配对，用播放器 tick 差推算真实观看时长，带观看进度，
  落 `SharedPreferences`（上限 2000 条），断网看片也留记录，演示条目不写；
- 日历页：月历格子按当天时长着色、可点选看「那天看了什么、看到哪里」、
  月度概览（时长 / 天数 / 电影 / 剧集）+ 徽章、平板双栏；
- 首次同步 CTA：读服务器「已看」历史**最近一年**，按片长估算时长并统一标
  「估算」，逐条按「日期 + 条目 Id」去重，不覆盖本机精确记录；
- 月度分享 P0 只做「海报墙」：页面里可见的月报卡片用 `RepaintBoundary.toImage()`
  截 PNG，走已有的 `share_plus`；分享按钮就在卡片上，点得到时必然已绘制。

**明确不抄的部分**：追剧播出更新（那是片源排播信息，不代表入库，改为
「未看剧集」仍由现有完成率 / 继续观看卡片承担）、iOS / iPad / Mac 桌面小组件与
iCloud 同步、三种分享版式（P0 只做海报墙）。

**验证**：`flutter test` 全绿、`flutter analyze` 0 error / 0 warning、
`perf_audit.py` 0 命中、`aapt` 复核 `versionCode=286 / versionName=2.0.86`。
本地提交 + tag `v2.0.86`，未推 GitHub。

### v2.0.85 (285) 投屏字幕随片发送

承接上一版「App 内手选的字幕不随投屏传递」的限制。用户追问「这个到了电视
投屏端会怎么处理？我希望有字幕的，也把字幕投屏」。

**先说清楚电视端原来发生了什么**：DLNA 是 DMR 模式，手机只调
`SetAVTransportURI` 把一个 Emby 流地址交给电视，电视自己 HTTP GET 拉流。
v2.0.84 那份 DIDL-Lite 只有标题、class 和一个 `<res>`，于是：

- MKV 内封字幕：电视固件能自己识别、用遥控器切换，但它不知道 App 里选的
  是哪条，默认语言由电视固件决定；
- 外挂 `.srt` / `.ass`：电视完全看不到，就是「无字幕」；
- ASS 特效 / PGS 图形字幕：多数电视不渲染。
- UPnP 标准里**没有**通用的「选字幕」动作，起播后再补一条指令是行不通的。

这一版做了两条互补路径，默认走无损那条：

1. **起播 metadata 带外挂字幕（默认开，无损、不转码）**
   `buildDidlLite()` 新增 `subtitleUrl`，一次写全各厂商私有字段：三星
   `sec:CaptionInfoEx` / `sec:CaptionInfo`，LG / 松下 / 部分安卓电视
   `pv:subtitleFileUri` + 第二个 `text/srt` 的 `<res>`；根节点补
   `dlna` / `sec` / `pv` 三个命名空间。字幕地址统一取
   `SubtitleTrackInfo.textCandidates` 里的 `Stream.srt` —— DLNA 电视基本
   只认 SubRip，Emby 会按扩展名把 ASS / VTT / SMI 转成文本流。URL 里的
   `&` 逐字段转义一次，整段 metadata 作为 SOAP 参数再转义一次。
   详情页手选的字幕轨优先，没手选就取默认轨（通常中文字幕）而不是留空。
2. **服务端字幕烧录（兜底，有损但任何电视都认）**
   `EmbyServer.burnSubtitleUrl()` 走
   `master.m3u8?SubtitleStreamIndex=N&SubtitleMethod=Encode`，让 Emby 把
   字幕编进视频帧。只给 `SubtitleStreamIndex` 不给 `Encode` 时，服务端通常
   把字幕当独立轨道列进 HLS，电视不渲染，现象依然是「没有字幕」。
   烧录时**不再**往 DIDL-Lite 塞外挂字幕，否则电视会叠加出双份；同时
   mimeType 切成 HLS。代价是服务端实时转码、画质有损、CPU/GPU 开销高。

- **控制器**：`lib/dlna/dlna_controller.dart` 新增 `CastSubtitle`、
  `configureSubtitles()`（带 itemId scope，避免字幕 index 在不同影片间重复
  导致选错轨）、`selectSubtitle()` / `setSendSubtitle()` /
  `setBurnSubtitle()` / `effectiveSubtitle` / `isSubtitleSelected()`。
- **面板**：`lib/dlna/dlna_sheet.dart` 顶部新增「投屏字幕」区 —— 横向 chip
  选轨（含「不带字幕」）、图形字幕告警、「字幕烧录」开关，播放状态卡显示
  当前字幕。改字幕 / 烧录 / 兼容模式时若正在投屏会自动用新地址重投，不用
  先断开再点一次。设备列表高度上限从 0.36 收到 0.26，给字幕区腾位置。
- **详情页**：`_castSubtitles()` 把字幕轨转成可发送候选（过滤非绝对地址、
  把 PGS/SUP/DVBSub 标成图形字幕）；`_castUrl` 增加 burn / subtitleIndex
  两个维度。
- **协议层**：三处散落的 `USER-AGENT` 收敛成 `dlnaUserAgent` 常量，
  升版本不会再漏改。

不动：播放链路、HDR/DV 处理、毛玻璃、动效、既有弹窗样式、SSDP 发现与
组播锁。

**边界**：DLNA 外挂字幕是厂商私有扩展，没有任何协议保证电视一定认；三星
部分机型还会对视频 URL 发 HEAD 读 `CaptionInfo.sec` 响应头，本项目直接给
Emby 地址、无法控制该响应头 —— 这类设备必须开「字幕烧录」。MKV 内封字幕
即使带外挂字段，电视也可能优先用自己的轨道，属于固件行为。

验证（`flutter test` 588 全过、`flutter analyze` 0 error / 0 warning、
`perf_audit.py` 0 命中、`aapt` 复核 `versionCode=285 / versionName=2.0.85`）
与完整发版记录见 [VERIFICATION.md](./VERIFICATION.md) §99。

### v2.0.84 (284) 影片详情页新增 DLNA 投屏

用户要求「播放按钮旁边加一个投屏按钮」。实现为完整 DLNA/UPnP DMR 控制点，
而不是只放一个跳转系统的图标：手机把 Emby 流地址交给电视，由电视自己拉流，
手机只作遥控、不解码不转发。

- **入口**：影片详情页横幅主播放按钮右侧新增「投屏」幽灵按钮；手机端
  播放行同步新增 46×46 方形投屏按钮（字幕胶囊收窄到 96，窄屏不换行）。
  投屏中按钮变蓝并显示「投屏中」，由 `ListenableBuilder` 局部刷新，
  不触发整页 `setState`。
- **发现**：`lib/dlna/dlna_discovery.dart` 用 `RawDatagramSocket` 发 SSDP
  M-SEARCH（MediaRenderer / AVTransport / ssdp:all 三类目标、700ms 补发一轮），
  收设备单播响应并按 LOCATION 去重；再并行 GET 描述 XML，只保留带
  `AVTransport` 服务的 DMR。刻意不 `joinMulticast`（Android 上不指定
  NetworkInterface 会抛异常），接收靠单播应答。
  **Android 组播锁**：`MainActivity.kt` 新增 `setMulticastLock` 通道，发现期间
  短暂持有 `WifiManager.MulticastLock`、结束立即释放；Manifest 补
  `ACCESS_WIFI_STATE` / `CHANGE_WIFI_MULTICAST_STATE`。不持锁时 Wi-Fi 驱动
  会过滤 M-SEARCH，现象是「一台设备都搜不到」。
- **协议**：`lib/dlna/dlna_protocol.dart` 全为可单测纯函数 —— SSDP 头解析、
  描述 XML 解析（命名空间前缀 / URLBase / 相对 controlURL / serviceId 兜底）、
  SOAP envelope、DIDL-Lite metadata、UPnP 时长、SOAP Fault 与状态解析。
  DIDL-Lite 内部先逐字段转义，整段 metadata 再随 SOAP 参数转义一次；
  Emby 流地址里的 `&` 不处理好会直接表现为「电视毫无反应」。
- **控制**：`lib/dlna/dlna_controller.dart` 状态机覆盖
  `SetAVTransportURI → Play → Pause / Stop / Seek / 音量`，每 3 秒轮询
  `GetPositionInfo` + `GetTransportInfo` 同步进度与状态；进度轮询用
  `Timer.periodic`，断开时必定 cancel。投屏 URL 由详情页按**当前选中版本**
  的 `MediaSourceId` 现算，兼容模式切到 Emby HLS 转码流并自动重投。
- **面板**：`lib/dlna/dlna_sheet.dart` 复用「选择字幕」同款 `Glass` 底部抽屉，
  标题白粗、正文 `#9FB0CC`、动作文字统一 `AppColors.accent`（v2.0.82 规范）。
  含扫描中 / 空态 / 设备列表 / 投屏控制、兼容模式开关，以及「服务器地址须为
  局域网 IP」提示与回环地址告警。
- **边界**：投屏依赖电视能直接访问 Emby 地址；`localhost` / `127.0.0.1`
  会在面板里告警。字幕由电视端自行选择，App 内手选字幕不随投屏传递。
  真机表现仍需在具体电视 / 盒子上验证（不同厂商对 DIDL-Lite 的宽容度不同）。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` 全过（含新增
`test/dlna_cast_test.dart` 协议与源码守卫）；`perf_audit.py` 0 命中；
`aapt` 复核 `versionCode=284 / versionName=2.0.84`。本地提交 + tag
`v2.0.84`，未推 GitHub。

### v2.0.83 (283) 修正 HDR / DV 显示与音频转码

真机反馈 HDR 片**发绿发紫**，另有 TrueHD / DTS-HD 无声、HLS 回退不可控。
根因是两处结构性错误：动态范围竟由音轨推断，客户端从不向 Emby 声明能力。

- **A · 元数据**：新增 `VideoRange` 枚举与 `parseVideoRange()`，兼容 Emby
  的 `VideoRangeType`（SDR / HDR10 / HDR10+ / HLG / DOVI / DOVIWithHDR10…）
  与旧 `VideoRange` 字段。`hasDolbyVision` 改为只读**视频流**，不再用
  `audioCodec.contains('TrueHD') || contains('ATMOS')` 猜。播放信息、
  规格角标、推荐权重、统计占比随之全部变准；老缓存按 `isHdr` /
  `hasDolbyVision` 降级映射，不会一夜之间全变 SDR。
- **B · 画面**：HDR / DV 片源自动切 MPV（Exo 没有任何色调映射入口）。
  DV 用 `vo=gpu-next` 让 libplacebo 读 RPU 完成 IPTPQc2 → BT.2020 转换，
  这是发绿发紫的正解；`MpvController.open()` 按片源下发
  `target-prim=bt.709` / `target-trc=bt.1886` / `tone-mapping`（spline，
  老 vo 回退 hable）/ `hdr-compute-peak` / `hdr10-opt`，把 HDR 正确
  tone-map 到 SDR。SDR 片一个参数都不碰。全部属性写后回读、失败静默。
  **平台限制**：Flutter texture 不支持 HDR 直通，目标是「正确映射到 SDR」
  而非真 10-bit PQ 输出；设置页新增「DV 片源保底转码」用于设备实在
  处理不了时让服务端转成 SDR（有损画质，默认关）。
- **C · 音频转码**：新增播放决策层 `lib/player/playback_plan.dart`。
  可解码音轨保持原直连；TrueHD / DTS-HD MA / DTS:X / DTS / 多声道
  FLAC / LPCM / ≥8 声道**主动**走转码，不再等无声十几秒才回退。
  起播先 `POST /Items/{Id}/PlaybackInfo` + `DeviceProfile`（视频全放行、
  音频只声明 AAC/AC3/EAC3，字幕全外挂）拿到「视频 copy + 音频转 AAC」
  的 DirectStream 地址；协商失败回退显式 HLS 参数，再失败才回原片直连。
  URL 补齐全 `MediaSourceId` / `PlaySessionId` / `AudioStreamIndex` /
  `StartTimeTicks`（转码流不支持客户端 seek）；`PlayMethod` 按实际上报，
  不再恒报 `DirectPlay`。`audio-channels=stereo` 保留为直连兜底并补齐
  编码集合。切内核改用实际起播 URL，不会把用户打回原片直连。
- **诊断**：原生层读 `Display.getHdrCapabilities()`，播放信息面板展示
  设备 HDR 能力 / 画面处理方式 / 播放方式；HDR 片手动切回 Exo 时提示风险。

**验证**：`flutter analyze` 0 error / 0 warning；`flutter test` 全过；
`perf_audit.py` 0 命中；`aapt` 复核 `versionCode=283 / versionName=2.0.83`。
本地提交，不推 GitHub。**待实机验证**：DV P5 是否因捆绑 libmpv 不含
gpu-next 仍偏色，如是则打开「DV 片源保底转码」。

### v2.0.82 (282) 统一所有弹窗样式（以「选择字幕」为标准）+ 动作文字统一蓝字

真机截图对比：诊断 / 说明弹窗是另一套 `Dialog + Glass` 亮蓝玻璃，动作文字
还有青绿「知道了」、灰色「取消」、红色「删除」三种；「选择字幕」面板则是
深色磨砂卡 + 白粗标题 + 圆形关闭 + 圆角行卡。本版全站收成一套。

- 把播放页私有 `_Sheet` 原样上提为公共 `AppSheet`（`widgets/glass_sheet.dart`），
  新增 `showAppDialog` / `AppDialogAction`：容器与「选择字幕」完全同款
  （`GlassPanel(blur:true)` 圆角 24 + 白 18% 细边 + 圆形关闭 + 淡入缩放 +
  返回手势），标题白粗、正文蓝灰 `#9FB0CC`、**所有动作文字统一
  `AppColors.accent` 蓝**。
- 7 处居中弹窗全部改走 `showAppDialog`：系列来源诊断、预告片 / 额外部分诊断、
  同步服务端合集、系列从哪里来、删除服务器确认、统计口径 / 计算说明、
  新建 / 重命名收藏夹。删除确认的「删除」也按统一蓝色，不再用红色区分。
- 标准面板自身（播放速度 / 选择字幕 / 字幕已保存 / 播放信息）改用 `AppSheet`，
  视觉与交互零变化；`SheetRow` 选中态本来就是蓝色，保持一致。
- 剧照全屏查看器不是卡片弹窗（点空白关闭、无标题栏），保持不动；
  底部抽屉是表单 / 筛选面板，形态不同，结构不动。

**验证**：`flutter analyze` 0 error / 0 warning（399 项全为 info 级既有弃用）；
`flutter test` 全过；`perf_audit.py` 0 命中；`aapt` 复核
`versionCode=282 / versionName=2.0.82`。本地提交，不推 GitHub。


### v2.0.81 (281) 全站统一毛玻璃 + 移除液态玻璃链路 + P0/P1/P2 性能优化

承接 v2.0.80（回滚到 76 代码基线、更换启动图标）。真机反馈 80 版卡片
「四周泛白」，且「液态玻璃」开关拨了没有变化，确认放弃真折射方向。

**P0 · 视觉与链路收敛**：删除 `lib/liquid_glass.dart`、`shaders/liquid_glass.frag`、
`GlassConfig` / `LiquidGlass.ensureLoaded()` / `set_liquid_glass` 偏好、设置页开关，
以及 `_vibrancy` 色彩矩阵、`_innerGlow`、`_specular` 三层白色高光与青品红分色边。
`Glass` 重写为单层 `ImageFilter.blur` + 深色半透底 + 白 9% 极细边 + 弱化阴影；
`ImageFilter` 按 sigma 缓存复用，每块卡从约 5 个合成层降到 1 个。

**P1 · 降低逐帧开销（动效不变）**：数据页 4 个光晕 blob 提为只构建一次的静态子树
并各自 `RepaintBoundary`（26s 公转周期与 sin/cos 轨迹不变）；导航条模糊 20 → 14、
静态 `_barBlur`、内层 `RepaintBoundary`；`StatusBarBlur` 评估后保持不动。

**P2 · 列表懒构造**：设置页、统计页两个页面级长列表改 `ListView.builder`，
把重型 `Glass` 卡片的构造延后到进入视口；统计页平板双栏改由 `_StatCell`
显式标记 `isCard` / `spacer` 分栏，不再依赖提前建好的 `_SectionCard` 类型。
其余 8 处非 builder 列表（空态、骨架、横向摘要、`shrinkWrap` 面板、
已有 `cacheExtent` + `RepaintBoundary` 的详情页）按实测收益保持原样。

**明确不动**：260ms 导航动画、90ms `LiquidPress` 按压、26s 背景光晕、
`Anim.fast/base/slow/exit`、页面转场与 `StatusBarBlur` 滚动降级。

**验证**：`flutter analyze` 0 error / 0 warning（411 项全为 info 级既有弃用）；
`flutter test` 全过；`perf_audit.py` 0 命中；`aapt` 复核
`versionCode=281 / versionName=2.0.81`。本地提交，不推 GitHub。


### v2.0.76 (276) 修「液态玻璃开关无效」+ 玻璃去脏（收回整面白纱）

**问题一：设置里的「液态玻璃」开关拨了没反应。**

- 根因：`GlassConfig.liquidEnabled` 是个裸 `static bool`。设置页 `setState` 只重建
  设置页自己；首页/数据页/收藏页被 `IndexedStack` 缓存着，不会跟着 rebuild，
  退回去还是原样 —— 看起来就像开关坏了。
- 修复：改成 `ValueNotifier<bool>`，每块 `Glass` 内部用 `ValueListenableBuilder`
  自己监听。拨动开关瞬间整站玻璃重绘，不再依赖父页面 setState（新增 2 条守卫测试）。
- 设置项描述直接回显「当前：液态（真折射）/ 凝态（柔和模糊）」，拨完立刻能确认。

**问题二：玻璃比 v2.0.72 更脏、更灰。**

- 主因：L2 把对角镜面光 `diag` 提到 0.42，渐变 `stops [0, 0.34, 0.66, 1]` 又让
  白光铺满整块卡面 —— 等于给每张卡蒙了一层白纱。再叠上数据页那几团彩色光球，
  模糊后混成一锅灰紫雾，就是真机看到的「脏」。
- 高光收口：`diag 0.42 → 0.18`、`top 0.24 → 0.11`，stops 改
  `[0, 0.07, 0.30, 0.70, 0.93, 1]`，白只剩贴着边缘的一道窄光。
- 内发光起亮位置 `0.72 → 0.88`，只在最外一圈留厚度，不再洗白卡面。
- 底板加深：`#0B111C → #070C15`，alpha `0.70 → 0.78`（soft `0.52 → 0.62`），
  背后的彩色光斑被压住，玻璃变「实」但不失透。
- 背景矩阵收敛：saturate `1.45 → 1.18`、contrast `1.06 → 1.03`、亮度 `-7.65 → -3.84`
  （仍是规范矩阵，主色 `#4F8CFF` 不动）。
- 色散描边 `0x55/0x3A → 0x2E/0x1F`，消掉卡面外圈那层绿粉脏边。
- 默认模糊 `26 → 20`，外阴影 `0x59/30 → 0x42/26`。
- 数据页背景：光球 `0.5 → 0.32`，黑遮罩 `0.2 → 0.34`，光晕只当「玻璃后面有点东西」。

**验证**：`flutter analyze` 0 error / 0 warning；`flutter test` 517 项全过。

### v2.0.75 (275) 配色回退到原来的蓝色系（保留玻璃加实底 + 偏色修复）

**结论先说**：v2.0.73 / v2.0.74 的方向错了。最早说的「主色调怎么不是蓝绿色了」
指的是**蓝青色（蓝→紫的那套原始配色）**，不是纯青绿；而真机对比 v2.0.22 截图确认，
目标就是 `#4F8CFF` 蓝紫主色 + 蓝→紫渐变按钮 + 亮蓝进度条。

- 全量回退 `lib/pages/**`、`lib/widgets/**` 到 v2.0.72 的配色（蓝 / 金徽章 /
  蓝色发光与按下态），撤销 v2.0.73 的青绿替换。
- `AppColors` 复位：`primary #4F8CFF`、`secondary #7B5CFF`、`accent #5B8CFF`、
  `ctaGradient #4F8CFF → #7B5CFF`（与 v2.0.22 一致）。
- `translate_sheet.dart` 的 `[primary, #7B6BF0]` 保持不变，主色回蓝后即
  蓝→紫，与 CTA 同族。

**保留 v2.0.73 的两项有效修复**（这两条是真 bug，与配色无关）：

1. `_vibrancy` 色彩矩阵换成规范 `saturate 1.45 + contrast 1.06`，并塞进
   `BackdropFilter` 的 `ImageFilter.compose`，只调背景、不调内容 —— 彻底消除
   「蓝紫被算成金黄」的偏色。
2. 玻璃加实底 `_base #0B111C`：`blurEnabled` 时 alpha 0.70（soft 0.52）、
   播放页 0.42，弹窗不再透得看见背后文字。

**验证**：`flutter analyze` 0 error / 0 warning；`flutter test` 全过；
`perf_audit.py` 0 命中；`verify_release.sh --build` 出包
`camby-2.0.75-release-arm64.apk`，aapt 确认 `versionCode=275 / versionName=2.0.75`。

### v2.0.74 (274) 主色定稿：青绿 → 紫蓝渐变（不再是纯绿）

v2.0.73 把 CTA 渐变两端都换成了青绿（`#19C7B0 → #3BE0C4`），真机看着像一整块绿色。
本次按「Lara 翻译」按钮的既有配方定稿：**左端青绿、右端紫蓝**，保留渐变过渡。

- `AppColors.ctaGradient` → `#35E0C4 → #7B6BF0`（与 `translate_sheet.dart` 里
  `[primary, 0xFF7B6BF0]` 完全同一条配方）。
- 各处独立渐变（媒体筛选「应用」、字幕样式选中胶囊）同步为同一对端色。
- 旧蓝色系发光 / 按下态 / 选中底色（`4F8CFF`、`7B5CFF`、`5F8CFF`、`2E6FE0`）
  统一迁移为 `35E0C4` / `7B6BF0` / `19B3A6`，消除青绿按钮背后冒蓝光。
- 单色场景仍保留青绿：开关轨道、选中标签、状态点（渐变在 48dp 小件上会发糊）。
- 顺手修正 `CHANGELOG.md` 结构：`v2.0.45` 之前被放在文件最顶部，已归位到
  `v2.0.46` 与 `v2.0.44` 之间。

**验证**：`flutter analyze` 0 error / 0 warning；`flutter test` 全过（golden 按新配色
重建）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包
`camby-2.0.74-release-arm64.apk`，aapt 确认 `versionCode=274 / versionName=2.0.74`。

### v2.0.73 (273) 修复全站「金黄」偏色 + 主色转青绿 + 玻璃加实底

**偏色根因（自 v2.0.70 引入的 bug）**：L1 的 `_vibrancy` 色彩矩阵系数写错，且被
`ColorFiltered` 套在玻璃 body **外层**——连玻璃内的按钮、文字、进度条一起调色。
把主色 `#4F8CFF` 代入错误矩阵算出 `#BA9246`，于是全站开关 / CTA 按钮 / 进度条 /
徽章全部「染成金黄」。这就是「所有颜色变金黄」的全部原因，与设计无关。

- **矩阵换成规范公式**：`saturate 1.45 + contrast 1.06`，按亮度权重
  `0.213/0.715/0.072` 推导，不再产生色相偏移。
- **只调背景，不调内容**：矩阵塞进 `BackdropFilter` 的 `ImageFilter.compose`
  （`inner: blur, outer: ColorFilter.matrix`），玻璃内部文字与品牌色保持原色。
- **主色切换青绿**：`primary 0xFF4F8CFF→0xFF3BE0C4`、`accent→0xFF5AF0D6`、
  `secondary→0xFF19B3A6`，`ctaGradient` 改深青→亮青绿；按钮/选中态/标签/
  进度条/徽章里的蓝紫与金色一并归到青绿族（`0xFF8FF5E2` / `0xFF19C7B0`）。
  语义色保留：`warn` 暖金（连接失败提示）、性别蓝（person/gender badge）。
- **玻璃加实底**：真机反馈弹窗过于通透，背后文字直接透上来影响阅读。新增
  `_base 0xFF0B111C` 底板，`blurEnabled` 时 alpha 0.70（`soft` 0.52），播放页
  0.42（无真实模糊，避免糊住画面）；模糊只负责边缘玻璃感。

**验证**：`flutter analyze` 0 error / 0 warning；`flutter test` 全过；
`perf_audit.py` 0 命中；`verify_release.sh --build` 出包
`camby-2.0.73-release-arm64.apk`，aapt 确认 `versionCode=273 / versionName=2.0.73`。

### v2.0.72 (272) 玻璃材质 L2 液态真落地：Impeller + 自定义 shader 真折射

v2.0.71 的 L2 上线后「看不出变化」，根因是 **Impeller 被关闭**——`ImageFilter.shader`
只在 Impeller 下可用（Skia 下 `isShaderFilterSupported=false`，直接抛 `UnsupportedError`），
于是每一处都静默降级回 L1。本次把 L2 真正跑起来，并补一层不依赖 shader 的可见保底。

| 项 | 实现 |
|---|---|
| 开启 Impeller | `AndroidManifest` 的 `EnableImpeller` 由 `false` 改回 `true`；Flutter 3.47 引擎已内置 GPU 黑名单自动回落 Skia |
| 真折射 shader | `shaders/liquid_glass.frag`：圆角矩形 SDF → 表面法线 → 边缘采样坐标偏移（真折射）→ RGB 不同折射率（色散）→ 固定光源 Fresnel 高光；严格遵循 `ImageFilter.shader` 契约（首个 uniform 为 vec2 由引擎注入、至少一个 sampler2D、GLES Y 轴翻转） |
| 修掉 71 的尺寸 bug | 71 把「整屏宽」当玻璃尺寸传给 shader，SDF 全算错位；现由引擎注入纹理尺寸，几何量统一用物理像素 |
| 可见保底层 | 即使某机型回退 Skia（shader 不可用），`Glass` 仍用**青/品红分色细边**模拟色散 + 加强内发光/斜向高光，保证肉眼可见地区别于 L1 |
| 开关 | 设置页新增「液态玻璃」开关（`set_liquid_glass`，默认开），一键退回 L1 凝态 |
| 降级链 | 非 Impeller / shader 加载失败 / 开关关闭 → 全回 L1；播放页 `blurEnabled:false` 天然不进滤镜 |

**关于主色调**：设置页/我的页的「金黄色」是**既有设计**（`AppColors.warn=0xFFFFC55A` 徽章 +
服务器卡片渐变），主强调色一直是蓝紫 `0xFF4F8CFF` / 亮蓝 `0xFF5B8CFF`，青绿 `0xFF38E8C8`
仅作局部点缀，70 / 71 / 72 均未改动主色。

### v2.0.70 (270) 玻璃材质 L1 凝态升级：色彩矩阵 + 内发光 + 亮边

按《玻璃材质升级可行性研究》的分级路线（L1 凝态 → L2 液态 → L3 原生）落地 **L1**。当前 `Glass` 之前是报告定义的「霜态」——只有高斯模糊 + 灰白 tint + 静态高光，背景被灰白稀释发闷、卡片与背景两张皮。L1 在对 `theme.dart` 单一组件改动内补齐三项光学，零新增依赖、约半天投入、可独立回滚：

- **色彩矩阵（核心）**：模糊后过 `ColorFiltered(ColorFilter.matrix(_vibrancy))`，矩阵合并 saturate 1.6 + contrast 1.1，把透出的背景「冻」住、提亮饱和，抵消灰白 tint 发闷。纯 CPU 参数，GPU 采样次数不增。
- **内发光（厚度）**：Flutter `BoxShadow` 无 `inset`，用边缘内渐变（`RadialGradient` 中心透明、边缘 `white .10`）近似玻璃内壁散射，制造厚度感。
- **亮边 + 高光提档**：边由 `white .18 / 1px` 改为更亮更细的 `white .22 / 0.9px`；对角高光 `.26 → .32`、顶部弧光 `.14 → .18`；tint 让出一档（×0.7）防过曝；外加深色投影托起体积。
- **保留降级**：`blurEnabled` 与滚动掉帧降级原样保留，播放页 `blurEnabled:false` 不受影响（仅保留半透明质感）；`GlassPanel` / `LiquidPress` / 各 `GlassIconButton` 等自动受益，全仓 ~26 处 `Glass` 调用整体从霜态跳到凝态。

设计稿与霜态/凝态对比可视化见 `GLASS_L1_DESIGN.md` 与 `glass_l1_compare.html`（仓库根）。L2 液态（真折射 shader，限详情页/弹窗）预留 `isShaderFilterSupported` 降级，本次未做。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **509 全过**（修正 `_specular` 内部 Stack 仅含定位子、无约束父级下断言崩溃的布局问题）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.70-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='270' versionName='2.0.70'`。

### v2.0.69 (269) 真机回归修复：键盘 / 导航条 / 弹窗玻璃 / 4K 版本联动

四处真机反馈逐条修复：

- **禁止页面自动弹键盘**：移除 `SearchPage` 的首次自动聚焦与 `folder_sheet` 的 `autofocus`，外壳 `Scaffold` 包一层 `GestureDetector`（`deferToChild`，点输入框本身不会误触 `unfocus`）在点空白 / 卡片 / 按钮时收起键盘；新增 `_FocusResetObserver`，任何路由出栈（详情页 pop 回首页等）一律清掉主焦点。结果：**只有主动点输入框才弹键盘，返回 / 切 Tab 不再凭空弹**。
- **底部导航条放大**：尺寸由 280×50 调到 **312×56**（选中 112 / 未选 48、图标 22 / 文字 13），保持白雾面低干扰与 260ms 切换动画不变；零余量公式同步 `312 − 2 描边 − 6 内距 = 304 = 112 + 4×48`。`blur` 模糊 20、`BackdropFilter` 仍只整条 bar 一个。
- **统一弹窗玻璃质感**：5 个纯色 `AlertDialog`（设置删除确认、`series_index` ×2、详情「系列来源诊断 / 预告片诊断」）+ 2 个纯色底部弹层（详情字幕选择 / 版本选择）全部改用 `Glass` / `GlassPanelRoute` 液态玻璃，与播放页面板一致；近全屏抽屉（`_ServerSheet` / 媒体筛选）沿用渐变（加玻璃模糊既浪费又看不出效果）。
- **4K 版本信息联动**：根因是 `MediaExtraPart.fromJson` 只从源/流读 `Width/Height`，**没像主条目那样从文件名兜底推断**——服务端不回版本源宽高时 height 恒 0，详情页与播放页全退回主版本 1080p。新增共享 `heightFromName()`（从 `emby_client._heightFromName` 抽出），版本解析在 height 为 0 时从名称/路径（`2160p`/`4K`/`UHD`）推断；`withMediaSource` 把推断出的规格带到播放页，选中 4K 不再显示 1080p。

回归：`nav_redesign_test.dart` / `global_search_test.dart` 同步尺寸与「无自动聚焦」断言；`media_version_test.dart` 新增「版本名推断分辨率 + 联动播放页」用例；`phone_regression_test.dart` 导航宽度断言 280 → 312。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` 全过（v2.0.68 为 505，净增若干条）；`perf_audit.py` 0 命中（弹窗只引用 `Glass` 本体，模糊层在已豁免的 `theme.dart`）；`verify_release.sh --build` 出包 `releases/camby-2.0.69-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='269' versionName='2.0.69'`。

### v2.0.68 (268) 低干扰导航 + 媒体库 4 类 + 搜索页升为一级 Tab

真机反馈：v2.0.67 的 Tab 切换动画很好要保留，但青蓝渐变胶囊底栏「有些抢镜、有些宽」，希望换成媒体库切换 tab 的背景和样式；同时收藏并入媒体库（顶部分段变 4 类），原收藏页换成搜索页，双击 Tab 唤出搜索取消。设计稿 `/workspace/低干扰导航设计稿.html` 确认后按推荐落地，并追加一条：**一级 Tab 图标全部换成设计稿里的空心线性款**（旧版实心 `*_rounded` 不好看）。

- **底栏降噪**：`GlassNavBar` 从「撑满 358dp × 62dp 玻璃条 + 108×48 青蓝渐变胶囊 + 青色外发光 + 顶部镜面高光线」改为「**280dp 居中 × 50dp 雾面分段条 + 96×42 白雾面药丸**」，直接复用 `LibraryIndexSegment` 的 token：白 6% 底 / 白 10% 描边 / 白 22%→8% 选中渐变 / 白 26% 内描边 / 圆角 999。模糊由 30 降到 20、投影由黑 40% blur36 降到黑 28% blur20，仍只挂 1 个 `BackdropFilter`。`280 − 2 描边 − 6 内距 = 272 = 96 + 4×44`，定宽 Row 零余量。
- **动画原样保留**：`AnimatedContainer` 宽度 + `AnimatedSize` 文字展开、260ms `easeOutCubic`、`LiquidPress` 按压、`AppHaptics.light()`、页面保活与转场一行不改，只换 `Decoration`。
- **手机 / 平板统一**：外壳删除 `context.isTablet` 分支，两端共用 280dp 居中悬浮条、离底统一 14dp；`AppNav` token 重设为 50 / 999 / 42 / 44 / 96 / 280 / 3。
- **收藏并入媒体库**：`LibraryIndexTab` 扩为 `movies / actors / series / favorites`，分段 4 等分；影片 / 演员 / 系列 / 收藏四个索引页顶部常驻同一控件，标题统一为「媒体库」，维度放副标题。收藏页新增 4 类主分段（36dp）+ 内部 28dp 次级「影片收藏 / 演员收藏」，空态 CTA 改走主分段切「影片」；海报堆叠墙、与服务器同步按钮、演员收藏网格全部保留。
- **搜索升为一级 Tab**：`pages[2]` 由 `FavoritesPage` 换成 `SearchPage`，`_items[2]` 换成 `search_outlined`；删除 `onSearch` / 双击 300ms 判定 / `_lastTap` / `_lastIndex` 以及两个搜索路由转场，「我的」页右上角重复搜索按钮同步移除。`SearchPage` 新增 `active` 参数，只在**首次进入**该 Tab 时自动聚焦，切走再切回保留查询与结果、不重复弹键盘；移除「取消 / pop」路由语义，三处滚动体底部给悬浮导航留 88dp 避让。
- **空心图标**：一级 5 项改为 `home_outlined / grid_view_outlined / search_outlined / insert_chart_outlined / person_outline_rounded`；媒体库第 4 类 `favorite_border_rounded`；收藏页次级 2 档与搜索框、热门演员图标一并换空心。圆形玻璃按钮（`Glass` / `GlassIconButton`）仍按 v2.0.67 结论**不更改**。
- **四项确认按推荐**：手机 / 平板统一 280dp；移除「我的」页右上角搜索按钮；收藏内保留次级 2 档；切回搜索 Tab 不自动弹键盘。
- **回归**：重写 `nav_redesign_test.dart` / `global_search_test.dart`，同步 `phone_regression_test.dart`、`library_index_test.dart`、版本断言与两幅收藏页 golden；`layout.dart` 的 `useRail` 恒 false 不变，系列仍走 Emby BoxSet、播放链路 `MediaSourceId` 不动。

验证：`flutter analyze` 0 error / 0 warning（419 项全为 info 级既有弃用，v2.0.67 为 425）；`flutter test` **505 全过**（v2.0.67 为 502，净增 3 条）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.68-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='268' versionName='2.0.68'`。

### v2.0.67 (267) 导航改造：手机方案 A + 平板方案 B

用户确认三条选择后的落地版：**圆钮保持现状不更改**（《圆形玻璃按钮设计稿》标记为已否决，本版不动 `Glass` / `GlassIconButton` / `LiquidPress` 任何按钮视觉）；**手机端采用设计稿方案 A**；**平板从方案 A（左侧可折叠 Rail）改为方案 B（底部居中悬浮条）**，理由是 Rail 在真机上显得被压缩。

- **手机方案 A**：`GlassNavBar` 从「5 等宽格 + 38dp 圆形玻璃高亮 + 每项常驻 9px 文字」改为「选中项 108×48 青蓝渐变胶囊（图标 + 12px 文字）、未选中项 48×48 纯线性图标」。切 Tab 时 `AnimatedContainer` 以 260ms `easeOutCubic` 改宽度，文字用 `AnimatedSize` 同曲线展开，全程内容比容器窄、不会溢出。未选中项没有文字，改由 `LiquidPress.semanticLabel` 提供读屏与自动化测试定位。
- **平板方案 B**：外壳删掉 `context.useRail` 分支、`_buildRail()` 与 `_RailButton`，平板与手机共用同一个 `GlassNavBar`，只在外层限宽 320dp 并居中、离底 14dp；手机仍左右留 16dp、离底 10dp。内容区不再被 96dp 轨道挤占，原先「减去轨道宽」的 `MediaQuery` 宽度注入一并取消，页面拿到整屏宽即真实可视宽。三档 breakpoint 保留，只用于页面内部分栏 / 列数与悬浮条宽度。
- **统一视觉 token**：`theme.dart` 新增 `AppNav`（胶囊渐变 `2FD8B6 → 33B6E8 → 4F8CFF`、轨道 62、胶囊 48 / 108×48、平板条宽 320、260ms 曲线、红点色），手机平板共用一份定义，不再有两套导航语言。
- **性能与兼容**：整条导航**只挂 1 个 `BackdropFilter(sigma 30)`**，选中胶囊用渐变 + 内高光 + 外发光表达厚度，不再给 5 个格子各嵌滤镜；双击当前 Tab 唤起搜索、`_visited` 懒加载、`_tabAnim` 转场、`AppHaptics.light()`、5 个 Tab 及顺序全部不变；红点按设计稿推荐默认关，本版未接更新源故不显示。
- **回归**：`layout.dart` 的 `useRail` 改为恒 false（保留 getter 给旧调用一个明确的「已关闭」答案），`kRailWidth` 留作历史常量；四个既有测试同步断言，新增 `test/nav_redesign_test.dart`（源码守卫 + 组件行为，含切 Tab 动画逐帧无溢出）。`底部导航设计稿.html` 的推荐状态更新为「手机 A / 平板 B 已确认」。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **502 全过**（原 493 + 新增 9 条）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.67-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='267' versionName='2.0.67'`。

### v2.0.66 (266) 描边回归 / 4K 版本播放信息联动 / 播放信息弹窗收紧

三处真机反馈，均为 v2.0.65 的收尾修正：

- **描边回归**：上一版按「去掉亮描边」把剧情简介 / 媒体信息改成 `AppSurface.soft()` 无描边纯填充，真机看反而和页面里有描边的小胶囊不像一套。`AppSurface.soft()` 现在带 **1px 白 16% 描边**（对齐 `ChipLabel` 的 `bd`），填充回到 6%，仍无阴影、无渐变。用户确认：统一质感靠的是描边，不是去掉描边。
- **4K 版本播放信息仍是 1080p**：根因是 `main._openPlayer` 只透传了 `MediaSourceId`，传给 `PlayerPage` 的 `item` 还是主版本，而顶栏副行与「播放信息」面板读的都是 item 级字段。新增 `MediaItem.withMediaSource(MediaExtraPart)`（扩展 `copyWith` 支持规格字段），起播前用选中版本覆盖分辨率 / 视频编码 / 音频编码 / 声道 / 封装 / 体积 / 路径；`onPlayVersion` 改为传整个 `MediaExtraPart` 而不只是 id 字符串。「额外部分 / 分段」播放也一并覆盖。服务端缺字段时逐项保留 item 原值，不会出现 `0p` / 空编码。动态范围（Dolby Vision / HDR）是 Item 级元数据，MediaSources 未提供，暂不联动。
- **播放信息弹窗太大**：根因是 `_Sheet` 的 `Flexible + SingleChildScrollView` 在 `Column(mainAxisSize: min)` 里把 viewport 拉到接近 `maxHeight`，横屏下撑成近满屏黑板，字段行距也偏松。`GlassPanel` 新增可选 `maxWidth` / `maxHeightFactor`，`_Sheet` 新增 `compact` 分支（固定字段直接按内容收拢、不滚动）；「播放信息」用 400 宽 + 90% 高上限，标题栏 / 分节 / 行距整体压紧，片名最多两行。字幕列表、在线字幕等长列表仍走原滚动分支，尺寸不变。
- **设计稿（本轮不做代码）**：`底部导航设计稿.html`（手机渐变胶囊 Tab + 平板 Rail 重设计）、`圆形玻璃按钮设计稿.html`（「所有液态玻璃按钮换成灰磨砂圆钮」可行性与三层分级方案），均待确认后排期。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **493 全过**（原 490 + 新增 3 条）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.66-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='266' versionName='2.0.66'`。

### v2.0.65 (265) 影片版本选择 + 详情页半透质感统一

两处真机反馈：剧情简介 / 媒体信息两块大卡片看着「带阴影」，和页面里平贴的小胶囊不统一；以及 Emby 网页端能切「版本」（4K / 1080p 等多个 MediaSource），App 里没有入口。

- **质感核实与统一**：代码层面 `boxShadow` 早在 v2.0.54 就删了，这两块剩下的只是 `6% 白填充 + 12% 白 1px 描边 + 14 圆角`；大面积半透明块压在全屏模糊背景上，亮描边会形成浮起感。新增 `theme.dart` 的 `AppSurface.soft()`（无描边 / 无阴影 / 无渐变，4.5% 纯填充），简介与媒体信息统一走它，只靠留白分区；可点小胶囊保持各自彩色配方。
- **版本数据**：`EmbyServer.mediaVersions()` 走单条详情 `/Users/{uid}/Items/{id}?Fields=MediaSources,MediaStreams,RunTimeTicks,Path`，按 `Index` 排序返回**含主版本**的完整列表。`versionsFromSources()` 为公开静态方法，便于纯 JSON 测试。详情页把原来只取「非主版本」的 `mediaSources()` 换成它，一次请求同时供版本下拉与「额外部分」，不再重复发请求。
- **模型**：`MediaExtraPart` 补 `width / audioChannels / audioLanguage / audioDefault / subtitleTracks`，以及 `sizeLabel / resolutionLabel / videoLabel / audioLabel / subtitleLabel / versionSubtitle` 展示文案；字幕轨去重、最多 4 条；服务端缺 `MediaStreams` 时退回源级字段。
- **版本板块**：≥2 个版本才显示（单版本不摆一个不能点的框）。`版本 共 N 个` 标题 + outlined 下拉（主行版本名、次行 `4K · MKV · 20.31 GB`）+ 底部玻璃单选单；下方视频 / 音频 / 字幕 / 时长规格胶囊随选择实时变化。手机与平板都插在「媒体信息」上方。
- **信息联动**：切换版本后媒体信息卡的文件路径、封装格式、体积改用该 MediaSource 的值（服务端没开放 Path / Size 时退回 item 主版本），头图的 4K / 视频编码 / 音频声道徽章也同步刷新，避免切到 4K 后顶部还挂着 H264；「添加于」是 Item 级属性，不跟着变。
- **播放联动**：新增可选 `DetailPage.onPlayVersion` 回调（刻意不扩 `onPlay` 签名，避免打断全部 widget 测试的 mock）。选中非主版本时用 `MediaSourceId` 起播，字幕传 null 让播放页按该源自动挑轨 —— item 级字幕 index 属于主版本，硬套到另一文件可能对不上。主版本 / 未接回调时行为完全不变。
- **测试**：新增 `test/media_version_test.dart` 10 条，覆盖排序与主版本标记、空 / 单版本兜底、规格文案、字幕轨去重、无描边守卫、数据与播放链路接线。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **490 全过**（原 480 + 新增 10 条）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.65-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='265' versionName='2.0.65'`。

### v2.0.64 (264) 质感包：图片过渡 / 触觉 / token 收敛 / 空态 CTA

按《质感包前后对比稿》确认的推荐项实施。结论是**功能不缺，缺的是状态切换的连续性**：这一版只处理内容出现、加载、点按、空态四个瞬间，不动业务逻辑、不碰数据层、不改导航结构、不动播放页控件层，也不掺优先级 ② 的本地库持久化。

- **图片过渡**：`CachedImage` 从「空占位 + 0ms 硬切」改为低饱和渐变骨架 → 180ms 淡入（`Anim.curve`）；渲染前用 `flutter_cache_manager` 探一次磁盘缓存，命中则 `fadeInDuration = 0`，断网二次进入瞬间出图；404 / 加载失败保留骨架 + 片名，卡片仍可点开详情。`pubspec.yaml` 把该包从传递依赖提为直接依赖（与 lock 一致，3.4.6）。
- **骨架组件**：新增 `lib/widgets/skeleton.dart`（`SkeletonBox` / `SkeletonCard` / `ShimmerScope` / `LibrarySkeleton` / `ListSkeleton`）。纯渐变、单个父级 `AnimationController` 驱动扫光、`RepaintBoundary` 隔离；覆盖媒体库首屏 / 切库、首页媒体库行、详情页分集与推荐首帧三处。缓存命中与列表分页加载不加任何动画。
- **触觉反馈**：新增 `lib/widgets/haptics.dart`，三档 `selectionClick` / `mediumImpact` / `heavyImpact`，接入底部 Tab、二级分段、排序 chip、海报按下、收藏切换、删除服务器与断开连接。设置页新增「触感反馈」开关（默认开、立即生效、跟随系统触感设置），关掉后所有调用直接 return。绝不用于图片淡入、骨架扫光、列表滚动、播放进度更新、toast。
- **token 收敛**：`theme.dart` 新增 `AppRadii`（6/12/20/999）、`AppType`（title / section / body / caption / micro + 卡片标题 / 元信息）、`AppMotion`（180/120/1500/90ms）、`SkeletonColors`；`TextTheme.bodySmall` 11、`labelSmall` 10；五页卡片标题统一 11、年份 / 计数统一 10；`ChipLabel` 圆角收进 pill 档。**不做 337 处全量替换**，只收同语义层级。
- **空态 CTA**：新增 `lib/widgets/empty_state.dart`（`EmptyState` / `EmptyHint`）。13 类空态逐处给真实动作：系列「同步合集」+「了解数据来源」、演员档切档 / 清搜索 / 刷新、收藏页「去影片详情收藏演员」/「去连接服务器」、收藏夹「去全部收藏」、标签页与搜索「清除搜索 / 返回媒体库」、演员详情「联网重试」、媒体库「清除筛选 / 刷新 / 去连接服务器」、统计页 9 处「了解统计口径」、字幕筛选「返回媒体库」、收藏夹弹层「新建收藏夹」聚焦输入框。跨页 CTA 统一走 `AppShell._goTab()`，不是摆设。
- **回归修复**：骨架卡片改用 `Expanded` 吃剩余高度，避免详情页矮卡（150dp）向下溢出；`ListSkeleton` 用固定 children 而非 builder，避免被详情页「横向 3 项 = 制作信息混排」守卫误判；收藏页两张 golden 随 UI 重做更新。

验证：`flutter analyze` 0 error / 0 warning（439 项全为 info 级既有弃用）；`flutter test` **480 全过**（原 461 + 新增 19 条 `quality_pack_test.dart`）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.64-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='264' versionName='2.0.64'`。

### v2.0.63 (263) 系列改读服务端「所属合集」（BoxSet）

真机反馈指出：影片详情里的「系列」对应 Emby 网页端的**「所属合集」**区块，前两版一直在直读 NFO 文件是走错了数据源。网页端截图里已有合集「罵倒女医のダメ男をわか…」，说明服务端已经把 `<set><name>` 建成了真正的 `BoxSet` 对象 —— 它**不是 Movie 上的一个字段**，所以 `SeriesName` 对电影永远为空，也不需要任何文件路径或 HTTP 直链就能通过 API 读到。此前「Emby 不解析 `<set>`」的结论只适用于原生 NFO 导入器，不适用于已生成合集的库。

- **端点对齐网页端**：`EmbyServer` 新增 `boxSetNamesForItem()`，用 `Users/{uid}/Items?IncludeItemTypes=BoxSet&Recursive=true&ListItemIds={影片Id}` 反查单部影片所属合集；另加 `allBoxSets()` 与 `boxSetMemberIds()`（`ParentId`）用于全库映射。
- **详情页优先级翻转**：打开影片详情先反查「所属合集」，命中即显示系列名并回填全库；只有未加入任何合集时才退回 NFO 直读。点「系列：无」弹出的诊断改为「系列来源诊断」，首行直接写明服务端合集查询结果，不再只列一堆 NFO 候选超时。
- **全库「同步合集」**：新增 `BoxSetSeriesSync`，列出全部合集 → 并发拉成员反建 `itemId → 合集名` → `replaceSeriesNames` 一次性写回。部分 Emby 版本的 `ParentId` 对 BoxSet 不返回成员，此时自动降级为 `ListItemIds` 逐条反查（单轮上限 400 部，再点一次继续）。系列总览右上角按钮由「补全系列」改为「**同步合集**」，结果面板显示合集数 / 待补 / 成功写入 / 未关联合集 / 是否启用反查兜底。
- **NFO 全库扫描下线**：`NfoSeriesBackfill` 不再被任何页面调用（文件与测试保留，作为最后的离线兜底实现）；`nfo_reader.dart` 仍供详情页使用。前两版「本地路径 + 不存在的 sidecar 代理 → 全部 `TimeoutException`」的问题从根上绕过。

已知边界：`ListItemIds` 是 Emby 网页客户端使用但未写进公开文档的参数；若某版本完全不支持，主路径的 `ParentId` 映射仍可工作，两者都不通时结果面板会明确给出「服务端没有返回任何合集 / 未关联合集」而不是静默失败。一部影片同属多个合集时只取第一个作为系列名。

验证：`flutter analyze` 0 error / 0 warning（439 项全为 info 级既有弃用）；`flutter test` **461 全过**（原 452 + 新增 9 条 `boxset_series_test.dart`）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.63-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='263' versionName='2.0.63'`。

### v2.0.62 (262) 系列 NFO 主动补全 + 演员页黑条修复

承接真机反馈「系列无论是否刷新都不加载，能不能直接从服务器读 NFO 解析 `<set><name>` 回填」与「演员页有黑条」。

**系列为什么一直读不出来**：解析 `<set><name>` 的代码从 v2.0.54 就有（`<series>` 优先、回退 `<set><name>`），问题从来不在解析，而在**取不到 NFO 文件**。Emby 官方也明确表示不会处理 NFO 的 `<set>` 标签，只把它原样留给 Kodi —— 也就是说服务端 API 里拿不到这个字段，只能直读 .nfo。旧链路有两处硬伤：`_kItemFields` 没请求 `Path`（非管理员账号的 `MediaSources[0].Path` 常被隐藏），路径一空就派生不出任何地址；即便有路径，候选也只有「同名 .nfo + Emby 代理 / 直链」两种，任一环失效就静默退化成「系列：无」。

- **补齐路径来源**：`_kItemFields` 增加 `Path`，`filePath` 改为优先取顶层 `Path`、回退 `MediaSources[0].Path`。
- **候选铺全**：新增 `buildNfoCandidates`，覆盖 Kodi 两种文件名约定（与视频同名 `.nfo` / `movie.nfo`）× 三种访问形态（直链保留 query、直链去掉签名 query、Emby 文件代理），最多 6 个候选并按可靠性排序去重。带签名的 AList 直链换扩展名后签名会失效，因此额外提供「去签名」候选。
- **一键全库回填**：新增 `NfoSeriesBackfill` 服务与系列总览页右上角「**补全系列**」按钮，主动遍历全库 `seriesName` 为空的电影，并发 6 直读 NFO 并批量写回 `AppState`（`replaceSeriesNames` 只通知一次、不覆盖服务端已有值）。带进度条；完成后展示「成功写入 / 无路径 / 取不到 NFO / NFO 无 `<set>`」统计与脱敏后的失败样例。**先试跑 3 部**：若环境根本取不到 NFO 就立即中止，避免上千部影片逐个耗满超时。
- **诊断可见**：详情页「系列：无」胶囊现在可点，弹出本次每个候选的结果（HTTP 状态 / 是否解析到 `<set>`），URL 已剔除 `api_key` / `sign`，不再只能靠猜。
- **演员页黑条**：吸顶筛选条原来是近乎不透明的冷蓝黑实色，夹在暖棕资料区与海报区之间形成一条割裂的黑带。改为与页面同色系的半透明暖色竖向渐变 + 上下细分隔线，海报滚到下面时被压暗但不再变色；刻意不用 `BackdropFilter`（吸顶 header 每帧参与滚动合成，与 v2.0.54 详情页去模糊的性能结论一致）。截图左下角的黑色圆钮是 **Android 系统的自动旋转悬浮按钮**，不属于 App，未改动。

已知边界：Emby 不解析 `<set><name>`，客户端必须能**直接 HTTP 访问 .nfo**。若直链带按路径校验的签名、NFO 不在可访问目录、或服务端未开放文件代理，仍需在服务端放开 `.nfo` 的匿名读取 —— 现在这类情况会在结果面板里直接给出具体失败原因，而不是静默显示「无」。

验证：`flutter analyze` 0 error / 0 warning（439 项全为 info 级既有弃用）；`flutter test` **452 全过**（原 436 + 新增 16 条 `nfo_series_backfill_test.dart`）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.62-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='262' versionName='2.0.62'`。

### v2.0.61 (261) 演员详情页重设计 + 头像变形 / 性别误标修复

落地 `演员详情页设计稿.html`，按用户确认实施：**页面结构 A / 头像框 A / 资料字段 S1 只用 Emby / 性别 G4 有则显示·无则中性 / 「女演员」档保留但标注按头像近似 / 总数放资料卡大数字 + 筛选条计数 / ①② 两个 bug 随本轮一并修**。本轮不动全局导航。

- **① 头像变形根治**。演员总览的 `ClipOval` 之前处在 `StackFit.loose` 的 `Stack` 里，没拿到 tight 正方形约束，竖版头像被裁成竖椭圆。现在 `actor_index_page.dart` 与 `favorites_page.dart` 外层 `Container` 显式给 `width: size, height: size`（`size = min(格宽 × 0.9, 手机 78 / 平板 104)`），图片层用 `SizedBox.expand` 撑满，`ClipOval` 的 RenderBox 恒为正方形。
- **② 性别误标根治**。旧版 `detail_page.dart` 把 `♀` 写死成所有演员胶囊的装饰符号，男优也一律显示女性符号。新增 `lib/widgets/gender_badge.dart` 收敛展示：`genderLeading()` 仅在明确性别时给 ♀/♂，否则用中性人物图标；`genderLabel()` 无性别时返回 null，字段格直接隐藏，不摆「未知 / —」。`CastMember` 增 `gender` 并纳入 `toJson/fromJson`；`normalizeGender()` 只识别显式值（female/f/woman/girl/女/女性/女优、male/m/man/boy/男/男性/男优），其余一律 null；`emby_client.dart` 解析 `People[]` 与 `favoritePersons()` 时读 `Gender ?? Sex`，标准 Emby 没给就是 null。**绝不按名字、角色名或头像猜性别**。
- **③ `PersonPage` 按方案 A 重做**。旧版用 `SizedBox(height: 340)` + `ShaderMask` 把 `maxWidth=200` 的小头像放大铺成满幅 banner，发糊又切构图，且整页没有参演总数。现在改为：资料卡内 82×102 圆角头像框（图片单独请求 `maxWidth=400`）→ S1 字段网格（生日 / 参演 / 最近 / 收藏 / 别名 / 性别 / 出生地，有值才渲染）→ 简介 → **吸顶筛选条**（`SliverPersistentHeader(pinned: true)`，保留原「全部 / 电影 / 剧集」分段与 `MediaFilterButton` 漏斗）→ 作品网格。资料卡一个大数字「N 部影片」，筛选条右侧显示「共 N 部」或筛选后「M / N 部」；≥840dp 平板为左资料卡 + 右独立作品区，列数仍走 `mediaGridColumns`。
- **「女演员」档保留并标注**。A2 名称不变，但页面明确写出「按头像近似筛选 · 服务端未提供性别，可能混入有头像的男优」；`_isLikelyFemale()` 优先用服务端 `gender`，仅无 gender 时才回退「有头像」，因此明确标为男性的演员不会再混入。
- **总数与作品网格数据源分离**。`_gridFilms` 只走服务端 `personItems()` 列表，`_localFilms`（本地按 `people` 聚合）只用于离线 / 加载中的总数、最近年份与空态提示，避免把本地条目塞进 `PosterCard` 在窄视口触发既有布局溢出。

已知边界：标准 Emby 的 `People[]` / Person item 不返回性别，若服务端从未给出，UI 显示中性图标且不显示性别字段，「真·按性别正确筛选」仍需服务端或外部数据源补字段；A2「女演员」仍是近似规则，可切「全部」兜底。

验证：`flutter analyze` 0 error / 0 warning（437 项全为 info 级既有弃用）；`flutter test` **436 全过**（原 421 + 新增 15 条 `person_page_redesign_test.dart`）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.61-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='261' versionName='2.0.61'`。

### v2.0.60 (260) 媒体库二级分段：演员总览 + 系列总览

落地 v2.0.59 交付的 `演员页导航设计稿.html`，按用户确认实施：**导航选 A / 女演员选 A1 + A2 / 加系列 / 其余按推荐**。

- **方案 A：媒体库内加二级分段，全局导航零改动**。新增 `LibraryIndexSegment`（影片 / 演员 / 系列）并接入 `LibraryPage` 顶部；底部 `GlassNavBar._items` 仍是 5 项，手机 Tab 与 ≥840dp 平板 Rail 共用的一份定义完全不动。切到演员 / 系列时返回独立索引页，影片分支沿用原有 `CustomScrollView`，布局零漂移。
- **演员总览（A1 + A2 同时提供）**。新增 `ActorIndexPage`，从 `state.items[*].people` 纯客户端内存聚合，按人物 id（无 id 按大写名字）去重，统计参演部数与最近参演时间，不打额外服务端请求。三档可随时切换：**全部**（A1，不过滤）/ **女演员**（A2，`imageTag != null` 近似）/ **已收藏**；支持按名字搜索，默认「参演最多」排序，另有「名字 A–Z」「最近参演」。点演员直接复用已有 `PersonPage`，不另建详情页。
- **系列总览**。新增 `SeriesIndexPage`，复用 `MediaFilter.seriesCountsOf` 聚合系列名与部数，取每系列首部影片作小封面；支持搜索、按部数 / 名字排序，系列名不限行完整显示。点击打开 `TagPage(mode: series)` 列出同系列影片。
- **设计取舍**：设计稿里的右侧 A–Z 字母索引未实现 —— 演员以日文名为主，绝大多数会落进 `#`，索引条几乎没有信息量，改用「搜索 + 三档排序」更实用。头像沿用 v2.0.59 的 `actorGridColumns`（手机 4 列）与 78dp / 104dp 尺寸上限。排序档位只有 2–3 个固定 chip，用 `SingleChildScrollView + Row` 实现，不为几个 chip 建 `ListView.builder` sliver，也避开性能审计对 `itemBuilder` 内 `setState` 的静态红线。

已知边界：Emby 的 People 不返回性别，A2 用「有头像」近似女演员，可能漏掉少数无头像女优，可随时切「全部」兜底；系列名仍依赖 Emby `SeriesName` 或详情页读 NFO 后的回填，列表随浏览过的影片逐步累积。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **421 全过**（原 412 + 新增 9 条）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.60-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='260' versionName='2.0.60'`。

### v2.0.59 (259) 系列名完整显示 + 收藏演员头像缩小 + 演员页导航设计稿

承接真机反馈：

- **系列名不再被切**：上一版用 `SizedBox(height: 40)` 固定盒 + `maxLines: 2` + `TextOverflow.ellipsis`，真机上第二行被垂直裁掉、行尾还带省略号。现在系列胶囊**不限行数、不省略、占满列宽自然换行**（`_Cap` 增 `fillWidth`、`maxLines` 改可空），三列靠「标签行 + 值起始线」顶部对齐，发行日期 / 时长改用 26px 盒垂直居中，基线仍对齐。
- **收藏演员头像缩小**：演员收藏网格由 `mediaGridColumns`（手机 3 列）改用新增的 `actorGridColumns`（手机 4 列 / 平板 6–8 列），头像由「撑满格宽」改为有尺寸上限（手机 78dp、平板 104dp）并居中，图片缓存分辨率同步降到 200。
- **演员页导航设计稿**：产出 `演员页导航设计稿.html`，对比 4 种导航方案并推荐「媒体库内加二级分段」，含演员总览页高保真 mockup、实现规格与「女演员」过滤规则待确认项。本轮**只出设计稿，不写实现**，待确认后做进 v2.0.60。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **412 全过**（原 410 + 新增 2 条源码守卫）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.59-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='259' versionName='2.0.59'`。

### v2.0.58 (258) 系列胶囊可点筛选 + 长系列名完整显示

承接真机反馈「系列标签还是无法点击筛选，另外文字被切了」：v2.0.57 只给普通「标签」行补了点击回归，橙色「系列」胶囊本身仍无点击入口；同时上一轮为做三列对齐用的 24px 等高盒 + 单行 `maxLines: 1` 把长系列名裁掉了。

- **系列胶囊可点筛选**：系列名非空时给胶囊挂 `onTap`，点击打开 `TagPage(mode: series)` 聚合页列出全库同系列影片，尾部加 `chevron_right` 箭头提示可点；「无」保持不可点。
- **新增 `TagPageMode.series`**：系列名 / 标签 / 类型 / 标题四路「去空白（含全角空格、不换行空格）后包含匹配」，规避 Emby 对 Movie 不返回 `SeriesName`、全库该字段多为空导致筛出空白页。
- **NFO 系列名回填全库**：`_loadNfoSeries` 成功后把读到的系列名写回 `AppState` 对应条目（`MediaItem.copyWith` 新增 `seriesName` 参数），当前影片与后续浏览过的同系列影片才能被筛选命中，媒体库「系列」分组数据也随之累积。
- **文字不再被切**：规格三列值盒由 24px 改为等高 40px，系列胶囊改 `maxLines: 2` 两行显示，长系列名完整可见，三列仍水平对齐。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **410 全过**（原 408 + 新增 2 条）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.58-release-arm64.apk`，`aapt dump badging` 确认 `versionCode='258' versionName='2.0.58'`。

### v2.0.57 (257) 标签可点筛选 + 规格三列对齐 + 系列筛选类别

承接真机反馈：

- **标签可点击筛选同类型影片**：详情页「标签」胶囊本就接了 `_openTag` → `TagPage`（与导演/制造商同款交互），本轮补了真实点击回归确认可用；点任意标签即列出全库同标签影片。
- **规格三列水平对齐**：「系列 / 发行日期 / 时长」三列的值统一收进等高盒、左对齐，修正「系列」彩色胶囊与右侧纯文本基线不齐的问题。
- **媒体库筛选新增「系列」类别**：公共 `MediaFilter` 增加 `series` 条件（来自 `seriesName`，组间且、组内或、trim + 忽略大小写）；媒体库 / 演员页 / 文件夹页共用抽屉自动生效，媒体库同步状态、缓存 key、摘要条。
- **屏蔽低频筛选项**：标签 / 系列这种自由文本、取值很多的分组，命中数 `< 8` 的选项直接不渲染（`kMinFilterCount = 8`），避免几十个低频标签把抽屉撑爆。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **408 全过**（原 404 + 新增 13 条）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.57-release-arm64.apk`。

### v2.0.56 (256) 系列仍显示「无」的二次修复（NFO 兜底加固）

承接真机反馈：v2.0.54 加的 NFO 系列名兜底在 AList 直链库（路径形如 `http://192.168.5.29:5445/d/...`）下仍不生效。两处根因：

- **① 只有一种取 NFO 方式**：v2.0.54 只试了「直链同目录 `.nfo` 的 GET」。AList `/d/` 直链不一定暴露 `.nfo`（或需登录返回 HTML），GET 静默失败。
- **② filePath 时序问题**：列表精简 item 通常不带回 `MediaSources`，进入详情页时 `filePath` 为空，`_loadNfoSeries` 只在 `initState` 跑一次（用空路径直接跳过），之后 item 被补全也不再重试。

修复：

- **双策略取 NFO**（`lib/metadata/nfo_reader.dart` 的 `buildNfoUrls`）：优先走 **Emby 服务端代理** `GET /Items/{id}/File?Path=...`——复用播放时 Emby 已能访问的同一 Path 取文件，不受直链是否暴露 `.nfo` 的限制；失败再回退直链 `GET`。新增 `nfoPathFromMediaPath`（不限 scheme，本地路径也能生成代理 Path）。
- **自动补全 + 重试**：`_loadNfoSeries` 在 `filePath` 缺失且已连 server 时，先用单条详情 `server.itemDetail` 补全 item（顺带也可能补全 `seriesName`），再派生 NFO URL；下拉刷新成功后也补一次重试。
- **不再永久缓存 null**：`loadNfoSeries` 只缓存命中值，网络抖动或 NFO 尚未补齐后恢复能重试；超时 3s → 5s（AList 首响偏慢），并限制只解析前 256KB，避免把登录页/HTML 当 NFO 整页塞进正则。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **404 全过**（原 395 + 新增 9 条 NFO 单测）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.56-release-arm64.apk`。

注意：NFO 须与视频**同目录同名**（Kodi/Emby 侧车约定，如 `IPZ-314-C.nfo`）。若媒体库关闭了 NFO 刮削、或 `strm` 指向另一域名而 NFO 不在该路径下，仍会显示「无」——这是服务端/刮削配置问题，客户端改不了。

### v2.0.55 (255) 导演 / 制造商独立成行 + 点击筛选 + 筛选面板分组

承接真机截图反馈：v2.0.54 把导演、制造商塞进了「演员」行，语义不对；要求两者单独一行、点名字能筛影片，并在媒体库、演员页等筛选面板里加上可筛选的导演与制造商标签。

- **① 详情页拆行**：`_InfoBlock` 新增独立的「导演 / 制造商」行（蓝 `导演 xxx` + 青 `制造商 xxx`，各自空值不渲染），演员行只放演员，仍是全量横滑。行顺序：规格三列 → 导演/制造商 → 演员 → 标签。
- **② 点名字筛影片**：两个胶囊改为可点，新增 `_openCredit(value, mode)`，复用 `TagPage` 的「按某个键列出全库影片」页面。`TagPage` 泛化成三种模式（`tag` / `director` / `studio`），导演模式匹配 `MediaItem.director`、制造商模式匹配 `MediaItem.studio`，标题分别为 `导演 · xxx` / `制造商 · xxx`，排序与海报网格沿用原实现。全库列表在 `emby_client.dart` 里已请求 `People` / `Studios` 字段，所以是**客户端过滤，不额外打服务端请求**；名字比较 trim + 忽略大小写。
- **③ 筛选面板加两组**：公共 `MediaFilter` 增加 `directors` / `studios` 两个 `Set<String>`，`keeps()` 里组间「且」、组内「或」，与分辨率/标签一致；`MediaFilterResult`、`applyResult`、`clearConditions`、`activeCount` 同步；新增 `directorCountsOf` / `studioCountsOf`（跳过空值）给抽屉 chip 计数。`showMediaFilterSheet` 增加「导演」「制造商」两个分组，可多选、带命中数、随重置/应用一起提交。因为媒体库 / 演员页 / 文件夹页共用这一份抽屉，三处自动同时生效；媒体库还同步了本地筛选状态、`_compute` 缓存 key、摘要条的单条移除 chip。
- **回归**：新增 `test/credit_filter_test.dart` 10 条（筛选模型、抽屉分组多选提交、`TagPage` 三种模式）；`test/detail_info_regression_test.dart` 把「演员行含导演/制造商」断言改成「两行独立 + 没有 3 项混排行」，并补 2 条真实点击（点导演/制造商胶囊后断言对应筛选页标题出现）。`AppState` 增加 `@visibleForTesting installTestItems` 便于注入全库测试数据。

验证：`flutter analyze` 0 error / 0 warning（仅 info 级既有弃用）；`flutter test` **395 全过**（原 383 + 新增 12 条）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.55-release-arm64.apk`。

### v2.0.54 (254) 剧照横滑性能 + 信息区四项优化（真机反馈）

承接真机反馈的 4 项：剧照滑动仍掉帧、标签过多看不到后面的、演员行缺导演/制造商、NFO 里明明有系列却显示「无」。

- **① 剧照横滑掉帧——三处一起治**：
  - 详情页 `_overviewCard` / `_mediaInfoCard` 原本用「线性渐变 + `BoxShadow(blurRadius: 18)`」模拟玻璃，滚动时每帧都要重新光栅化渐变与模糊阴影。改为**与标签胶囊同款的半透明纯色框**（`Colors.white.withValues(alpha: 0.06)` + 1px `0.12` 边框、圆角 14），可直接走图层缓存，合成开销显著降低；外观与同一屏的标签胶囊统一。
  - 主 `_scroll` 的 listener 只知道主列表，**内层横向 ListView（剧照 / 标签胶囊行）的滚动不会触发 `_degradedVN` 降级**，于是横滑时顶栏 `BackdropFilter` 一直逐帧重采样。在主列表外层加 `NotificationListener<ScrollNotification>` 接住所有后代滚动通知，复用既有「滚动期换静态渐变、停 180ms 恢复」机制，主 listener 里去掉重复调用。
  - 剧照缩略图显示宽 214，却按 `memWidth: 480` 解码，白白多花解码时间与内存；手机 / 平板两处一并降到 `320`。
- **② 标签过多可横滑查看**：旧 `_CapRow` 只渲染前 N 个、末尾补一个不可点的 `+N` 折叠，后面的标签永远看不到。改为 `ListView.builder(scrollDirection: Axis.horizontal, itemCount: count)` 全量懒构建 + `BouncingScrollPhysics`，屏外项不建、但全部可滑到。
- **③ 演员行加入导演 / 制造商标签**：在演员胶囊行最前面插 `导演 xxx`（蓝色 `Icons.movie_creation_outlined`）与 `制造商 xxx`（青色 `Icons.business`），各自空值不渲染；`item.people.length + extraCount` 统一计数，演员按 `i - extraCount` 取值。行高 28、可横滑，不挤压三列信息区。
- **④ NFO 系列名兜底 + 长名缩略**：Emby 对 Movie 不把电影 NFO 的 `<series>` / `<set><name>` 映射到 `SeriesName`，所以详情页系列恒为「无」。新增 `lib/metadata/nfo_reader.dart`：从 `MediaItem.filePath` 派生同目录 `.nfo` URL（仅 http/https 直链、保留 query、兼容 `.strm` / 无扩展名），GET 后 3s 超时静默失败，正则容错解析 `<series>` → 回退 `<set><name>`（支持 CDATA / 实体 / 嵌套标签 / 空白折叠），进程内缓存避免重复请求。详情页 `initState` 里 `_loadNfoSeries()` 异步回填 `_nfoSeries`，`_InfoBlock` 通过 `seriesNameOverride` 优先取它；长系列名沿用 `_Cap` 的 `maxLines: 1` + `TextOverflow.ellipsis` + `maxWidth` 缩略成 `...`。实测附件 `IPZZ-077-C.nfo` 的 `濃厚な接吻とSEX` 能正常显示。
- **回归**：新增 `test/detail_info_regression_test.dart` 13 条，覆盖 NFO 解析 / URL 派生（含中文路径百分号编码）、纯色框与滚动监听源码守卫、标签全量渲染无 `+N`、导演/制造商胶囊、长系列名省略号；v2.0.51–53 的 banner 几何、标题翻译按钮真实点击、翻译弹层高度、字幕弹窗 `blur` 回归一并复跑通过。

验证：`flutter analyze` 0 error / 0 warning（仅 info 级既有弃用）；`flutter test` 全过；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.54-release-arm64.apk`。

### v2.0.53 (253) 翻译弹层改为按内容自适应高度（下方留空过多）

承接 v2.0.52 真机反馈：翻译弹窗大小不太对，译文卡片下方留空比较多，且原文越短留白越大（两张截图对比可见）。

- **根因**：`_TranslateSheet` 用 `SizedBox(height: panelH)` 把玻璃面板**钉死在固定高度** `clamp(屏幕可用高 - 24, 300, 620)`（手机上恒为 620），而内容（原文卡片 / 风格选择 / 翻译按钮 / 译文卡片）按自然高度从上往下排，短原文或未翻译时译文卡片下方就空出一大截。原注释里「定高」是为了给弹层一个明确尺寸、避免长简介把译文挤出屏幕，但用固定高度实现过头了。
- **修复**：把「固定高度」改为「最大高度上限 + 按内容收缩」——外层 `ConstrainedBox(maxHeight: maxPanelH)`、`Column(mainAxisSize: MainAxisSize.min)`、滚动区由 `Expanded` 换成 `Flexible`。`Expanded` 会强制吃满剩余空间、把面板重新撑成固定高度；`Flexible` 只在内容超过上限时才压缩并让 `SingleChildScrollView` 滚动。于是短原文时面板贴合内容，长译文时自动长高到 620 上限后内部滚动，`blur: true` 的高斯磨砂区域也随卡片一起缩放。
- **实测（390×844）**：短原文面板高度 **620 → 472**，译文卡片底部到面板底部 **约 210px → 63px**（63 是译文卡片 padding 14 + 滚动区底部 padding 18 等正常内边距）；有译文时面板自动长高、超长译文时停在 620 且可滚动。
- **回归**：新增 `test/translate_sheet_height_test.dart` 3 条 `testWidgets`，直接 `showTranslateSheet` 渲染并测量 `BackdropFilter`（玻璃卡片本体）尺寸：短原文留白 < 90 且面板 < 560；有译文时面板 > 520 且 ≤ 620、操作按钮可见；超长译文时面板 ≤ 620 且存在可滚动视图。

验证：`flutter analyze` 0 error / 0 warning（仅 info 级既有弃用）；`flutter test` **370 全过**（原 367 + 新增 3 条弹层高度回归）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.53-release-arm64.apk`。

### v2.0.52 (252) 详情页 banner 板块间距回退修复（继续播放 / 剧情简介离标题太远）

承接 v2.0.51 真机反馈：标题旁翻译按钮已能点，但「继续播放」和「剧情简介」被推到海报底部之后，与标题之间空出一大截。

- **根因**：v2.0.51 把标题块改为 `Stack` 里的 `Positioned` 后，作为 `ListView` 第一个 child 的 `Stack` 仍占**完整海报高度 `posterH`**；标题块只是压在海报内部，后续板块（播放行 → 剧情简介 → 其余信息）却仍从 `posterH` 之后开始排，凭空多出 `titleLift`（56~150px）的空白。原版是整个 `Column` 一起 `Transform.translate` 上移，所有板块同步上抬。
- **修复**：把第一个 child 的**布局占位高度**缩短为 `posterH - titleLift`（`SizedBox`），再用 `OverflowBox(minHeight/maxHeight: posterH, alignment: topCenter)` 让内部 `Stack` 仍以完整海报高度布局并溢出显示（`clipBehavior: Clip.none`）。视觉完全不变，但布局槽位上抬 `titleLift`，后续板块自然紧跟标题块；徽章 → 播放行间距恢复为 20（v2.0.51 之前的值）。**全程不用 `Transform`**，布局位置与视觉位置一致，不会重演 v2.0.51 修掉的命中测试错位。
- **回归**：新增 `test/detail_banner_layout_test.dart`（手机 390×844 真实渲染）1 条 `testWidgets`，几何断言四条：播放按钮 `top < posterH - titleLift + 60`（修复前 ≈601、修复后 ≈512）、标题→播放按钮间距 < 150（修复前 ≈180、修复后 90.5）、剧情简介紧跟播放行、海报渲染高度仍等于 `posterH`（`OverflowBox` 不能压扁海报）；并真实 `tester.tap` 播放按钮断言 `onPlay` 触发，锁死按钮仍可点。v2.0.51 的标题/简介翻译按钮点击回归与字幕弹窗 `blur` 回归一并复跑通过。

验证：`flutter analyze` 0 error / 0 warning（仅 info 级既有弃用）；`flutter test` **367 全过**（原 366 + 新增 1 条几何回归）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.52-release-arm64.apk`。

### v2.0.51 (251) 在线字幕弹窗液态玻璃 + 标题翻译按钮点不动根治

承接 v2.0.50 真机反馈的 2 项残留问题（用户截图复核：搜索字幕弹窗仍是实色卡片、标题旁翻译按钮依旧点不动），并合并方案 B 的播放页弹窗统一磨砂。

- **播放页四类弹窗统一液态玻璃（方案 B）**：变速、字幕、信息、字幕样式四类 `GlassPanel` 统一开 `blur: true`，与详情页弹层观感一致；播放器视频层本就常驻高负载，磨砂仅在弹窗打开的静态帧生效，不引入逐帧重采样。
- **在线字幕搜索弹窗补液态玻璃**：`showOnlineSubtitleSheet → _OnlineSubtitleSheet` 里的 `GlassPanel` 未传 `blur`，走默认 `blur:false`（高不透明纯色伪装），与已磨砂的其他弹层不一致。补 `blur: true`，与详情页翻译弹层同款真高斯磨砂，播放页四类弹层保持不动。
- **标题翻译按钮点不动——真正根因与修复**：v2.0.50 把 `Tooltip > GestureDetector` 换成 `LiquidPress` 后仍点不动，且 `lara_sheet_ui_test.dart` 只做源码守卫、从未真正 `tester.tap` 验证过弹层。诊断测试证明：点标题按钮时 `_openTranslate` **完全不被调用**，而点简介按钮正常——真因是手机 banner 用 `ListView` 垂直排列「海报 + 内容」，再用 `Transform.translate(offset: Offset(0, -titleLift))` 把内容视觉上移到海报上方；`Transform` 只改**视觉位置**、不改**布局槽位**，命中测试按布局位置把标题按钮所在区域判给下层海报，事件到不了 `LiquidPress`。改为 `Stack` 重叠（海报作底、`Positioned(bottom: titleLift)` 放标题块），标题块位于绘制上层，命中测试正确派发到按钮，与平板 `_tabletBanner` 一致。
- **回归测试补上真实点击**：新增 `test/translate_banner_tap_test.dart` 2 条 `testWidgets`，强制手机布局 390×844，**真正 `tester.tap` 标题/简介翻译按钮**并断言 `GlassPanel` 弹层出现，锁死这次修复（此前只有源码守卫）。测试里 `path_provider` 按项目既有做法 mock 原生通道；`testWidgets` 的 `FakeAsync` 会让 `LaraTranslateCache.load` 的真实文件 I/O 挂起，故点击放 `tester.runAsync`（真实异步区）完成 I/O，再回 `FakeAsync` 固定帧 pump 让 route 渲染出弹层。

- **回归测试补齐**：`translate_banner_tap_test.dart` 2 条真实点击回归（锁死标题/简介翻译按钮），`online_subtitle_test.dart` 新增 2 条（`blur:true` 必须产生 `BackdropFilter`、源码守卫锁死字幕面板 `blur:true`），把两个「只改代码没验证」的漏洞都堵上。

验证：`flutter analyze` 0 error / 0 warning（仅 info 级既有弃用）；`flutter test` **366 全过**（原 362 + 新增 4 条回归）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.51-release-arm64.apk`。

### v2.0.50 (250) 翻译弹层液态玻璃 + 标题翻译按钮可点修复

- **翻译弹层真正液态玻璃**：`GlassPanel` 新增 `blur` 参数；翻译弹层（详情页场景，非播放器）开启 `BackdropFilter` 背景磨砂 + 半透明深色玻璃 + 顶部高光，不再是高不透明纯色卡片。播放器四类弹层保持无模糊（性能考量，设计注释已说明）。
- **标题翻译按钮按不动修复**：根因是 `onBanner` 变体用 `Tooltip > GestureDetector` 包裹，而 `Tooltip` 内部会给子节点套一层 `behavior: opaque` 的 `GestureDetector`（只认 `onLongPress`），把短按吞了。改为基于 `LiquidPress` 的圆形玻璃钮（与顶部返回/刷新/收藏同款，已验证可点），且不复用带 `BackdropFilter` 的 `_RoundBtn`，避免详情页凭空多一层实时模糊、破坏「顶栏 3 圆钮」的滚动降级计数。已缓存译文时青色高亮。

### v2.0.49 (249) 翻译/剧照弹层 UI 优化：消除黄线 + 补标题按钮 + 圆角/间距调整

承接 v2.0.48 真机反馈的 5 项 UI 问题，逐项修复：

- **弹层黄色双下划线（根因）**：`GlassPanelRoute` 与剧照查看器都是裸 route（前者 `PageRouteBuilder`、后者 `showDialog` 直接返回 `GestureDetector`），不继承主页 `Scaffold` 的 `Material`。缺 `Material` 祖先时 `WidgetsApp` 的兜底 `DefaultTextStyle`（`debugLabel: "fallback style; consider putting your text in a Material"`，**黄色双下划线**）会 merge 进每个 `Text`——`Text` 自带 `style` 只能覆盖颜色/字号，盖不掉 `decoration`。两处统一补透明 `Material`，一次性修好所有玻璃面板。
- **翻译弹层样式**：此前把裸 `Column` 直接 push 进 route，缺 `GlassPanel` 卡片容器和明确高度，详情页文字从半透明背景后透出、长简介把译文挤出屏幕。补齐 `GlassPanel + 定高 + Material` 三件套；原文/译文各自限高内滚、加副标题与「识别为 xx」源语言提示、主按钮改蓝紫渐变、风格 chips 收成小圆角。
- **标题翻译按钮**：手机布局标题压在封面上，此前只有平板 banner 挂了按钮。手机标题改 `Row` 挂按钮，并新增 `onBanner` 变体（半透明深色圆底 + 白图标），保证在浅色海报上也看得清。
- **剧照页码**：原固定在屏幕最顶部、与居中的图片隔一大片黑。改为「页码 + 图片区」组成居中 `Column`，页码紧贴图片区上缘 10px；`SizedBox.expand` 保留点按空白关闭。
- **服务器「切换」按钮**：~30px 高的按钮用 14 圆角几乎成胶囊，收成 8px 小圆角矩形，与卡片 24 圆角、旁边方形编辑/删除图标更协调。

新增 `test/lara_sheet_ui_test.dart` 4 条回归：`GlassPanelRoute` 提供 Material（直接断言面板文字 `DefaultTextStyle.decoration` 不再是黄色下划线）、翻译弹层含 `GlassPanel` 且无布局异常、剧照查看器与手机标题按钮的源码守卫。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **360 全过**（新增 4 条）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.49-release-arm64.apk`。

### v2.0.48 (248) Lara 翻译：标题 / 简介一键中译 + 确认后本机缓存

集成 **Lara Translate 官方 REST API**（按用户选择走「官方 API + 我的 key」，非免密钥网页接口）：详情页**标题旁**、**剧情简介标题旁**（手机 / 平板两处布局）各加一个翻译按钮，点击弹出玻璃面板，自动检测源语言翻译成中文，可选**忠实 / 流畅 / 创意**三种风格；点「确认并缓存」后译文落到 App 私有目录，下次点开直接回显，翻译按钮高亮为「已译」。

- **官方鉴权客户端** `lib/lara/lara_client.dart`：移植官方 SDK `@translated/lara` v1.18.2 的 Access Key 签名换 JWT 流程（`POST /v2/auth` 用 `X-Lara-Date` + `Content-MD5` + `Authorization: Lara:<HMAC-SHA256 签名>`；`x-lara-refresh-token` 续期；`POST /v2/translate` 发送 `q/target/style/instructions`）。响应兼容单 JSON / NDJSON / SSE 流式。新增依赖 `crypto: ^3.0.6`。
- **凭证设置** `设置 → Lara 翻译`：填 Access Key ID + Secret（存 SharedPreferences），可「测试连接」验证有效性；未配置时点翻译会引导去设置页。
- **本机缓存** `lib/lara/translate_cache.dart`：按 `MediaItem.id + 字段`（title / overview）写 `lara_translate_cache/<id>_<field>.json`，含译文与来源元信息（目标语 / 风格 / 检测到的源语言 / 时间）；读不到或文件损坏静默返回 null，绝不卡住详情页。翻译属个人偏好，故只存本机，不写服务器。
- **弹层** `lib/lara/translate_sheet.dart` 复用 `GlassPanelRoute`；已缓存时打开即展示译文，可「重新翻译」（沿用上次风格）/「复制」/「确认并缓存」。
- **测试**：新增 `lara_client_test.dart`（HMAC-SHA256 / MD5 命中 RFC 基准向量、签名挑战串、多格式响应解析、凭证存取）与 `translate_cache_test.dart`（存取 / 标题与简介隔离 / 中文 UTF-8 无损 / meta 缺省 / 文件损坏兜底）。

> 修复回归：新按钮把 `_SectionLabel`（内部含 `Spacer`/`Expanded`）包进 `Row` 曾导致「unbounded width」渲染异常、以及设置页新增输入框缺 `Material` 祖先——分别用 `Expanded` 包裹标签、`_Field` 自带透明 `Material` 解决；同步更新了 `online_subtitle_test.dart` 的版本号守卫。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **356 全过**（新增 26 条 Lara 测试）；`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.48-release-arm64.apk`。

### v2.0.47 (247) 导出字幕按影片名（优先视频文件原名）命名

承接 v2.0.46 的「导出字幕…」：导出文件名从 `cleanTitle(片名)` 改为**优先用视频文件原名**（去扩展名），
确保字幕落到影片旁时 Emby 按同名自动关联；拿不到服务器路径时回退到影片展示名，再不行兜底到字幕来源标题，
绝不会落到无意义的 `subtitle.*`。命名形如 `<视频文件原名>.zh-CN.srt`（如 `Movie.2023.1080p.zh-CN.srt`），
与 Emby 外挂字幕习惯一致，拷到影片目录即被识别。

- `OnlineSubtitleCache.exportFileName` 不再额外去画质标签（保留原文件名好匹配），仅清洗非法字符 + 拼 `语言.格式`；
- `export()` 新增影片名兜底链：调用方传入名 → 缓存字幕标题 → `subtitle`；
- 播放页 `_exportMovieName()` 取 `MediaItem.filePath` 基名（跨 `/` `\` 分隔）作为导出名。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` 全过（`subtitle_cache_test.dart` 命名用例已同步更新）；
`perf_audit.py` 0 命中；`verify_release.sh --build` 出包 `releases/camby-2.0.47-release-arm64.apk`。

### v2.0.46 (246) 在线字幕：本机缓存复用 + 导出 + 简繁宋体

**1. 字幕本机缓存与自动复用**
播放页下载在线字幕后，按 `MediaItem.id` 把**解码并去标签后的字幕原文**与来源元信息写入 App
私有文档目录 `subtitle_cache/<id>.{sub,json}`（不占 Emby 字幕轨、不污染媒体库、不写临时文件）。
下次进入该影片播放页时，若**没有外部指定字幕轨、用户未手动选过轨、且影片本身无 Emby 服务端
字幕轨**，则自动 `parseAny` 挂回叠加层，省掉再次联网搜索。底栏 / 信息面板据此显示「字幕 · **本机**」
而非「字幕 · 在线」，避免用户以为又搜了一次。

**2. 导出字幕到手机**
字幕菜单新增「**导出字幕…**」：写成用户可见的 `.srt`（命名 `片名.zh-CN.srt`，与 Emby 外挂习惯一致，
拷到影片目录即可被识别），并弹出面板提供「**系统分享…**」（发 NAS / 文件管理器）与「**复制文件路径**」。
> 为什么不是直接写到影片所在文件夹：`MediaItem.filePath` 是 **Emby 服务器上**的路径，手机 App 无写权限；
> Emby 也**没有字幕上传 API**（官方至多建议手动拷到媒体目录，Jellyfin 才有对应端点）。故采用本机缓存 +
> 用户自行拷到 NAS 的稳妥路径。

**3. 内置宋体升级为简繁并集子集**
`assets/fonts/FangSong.ttf` 由原先的 **GB2312 简体子集**替换为 **Noto Serif SC + Noto Serif TC 的并集子集**
（OFL 可商用），用 `fontTools` 子集化到 GB2312 + Big5 一级常用 + 港台补字，内部 family 名保持 `FangSong` 不变。
实测简繁样本均不再缺字，繁体字幕（如 `zh-TW` 结果、外挂繁体）不再回退系统黑体/豆腐块。许可全文随附
`licenses/OFL-NotoSerif.txt`。

**4. 清理与健壮性**
- `export()` 对非 Android 平台用 `try/catch` 兜住 `getExternalStorageDirectory()` 的异常并回退文档目录；
- 缓存 `load` / `remove` 全程 try/catch，读不到 / 损坏一律返回 null，绝不因缓存问题卡住播放页；
- 字幕菜单加「**删除本机字幕**」：删后立即撤下当前字幕并标记本页不再自动选轨，下次不再自动加载。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **332 全过**（新增 `subtitle_cache_test.dart`
9 条存取/导出/边界、`release_2_0_46_test.dart` 4 条交付守卫）；`perf_audit.py` 0 命中；
`verify_release.sh --build` 出包 `releases/camby-2.0.46-release-arm64.apk`。

### v2.0.45 (245) 在线字幕搜索（迅雷 + SubtitleCat）

播放页字幕弹窗新增「**在线搜索字幕…**」，按文件名并行搜索两个公开字幕源，选中后
下载 → 解码 → 解析成 `SubtitleCue` 写入播放页叠加层。**不重建播放器、不丢进度、
不占用 Emby 服务端字幕轨、不写临时文件**。没有外挂字幕、又不想去 Emby 装插件时，
在 App 里直接搜一条就能用。

| 项 | 实现 |
|---|---|
| 中文主力 | 迅雷 `oracle/subtitle` JSON 接口，读真实 `languages` 字段；返回字幕实测为 **GBK** 且带 `<font>` 内联标签 |
| 补充源 | SubtitleCat 搜索页 → 限并发 4 抓最多 8 个详情页 → 解析静态 `.srt` + `-orig.srt` 兜底。该站「中文」是页面 JS 实时机翻，`-zh-CN.srt` 静态链接实测 404，因此不硬找 |
| 容错 | 两源 `Future.wait` 并行、各自 25s 整体超时 / 8s 单请求超时，单源失败静默降级为空列表，不拖累另一源；按 url 去重、中文优先排序 |
| 关键词 | `cleanTitle()` 去站点前缀 / 方括号 / 扩展名 / 画质编码标签，提取 JAV 番号；剧集拼 `S01E02`（文件名已带则不重复拼）；弹层里可手动改关键词重搜 |
| 编码 | BOM → 严格 UTF-8 → 注入的 `gbkDecoder`（`gbk_codec`）→ `latin1` 兜底；解码后 `stripInlineTags()` 去掉 `<font>/<b>/<i>/<u>` 等标签 |
| 挂载 | SRT/VTT 一律走 App 叠加层 `_cues`（先 `setSubtitle(null)` 摘掉 MPV 内核轨避免重叠）；ASS/SSA + MPV 交给内核原生渲染保住特效 |

**状态同步**：在线字幕不是 `SubtitleTrackInfo`，项目里有 3 处用 `_subtitle == null` 判断
「字幕关闭」。新增 `_onlineSubtitle` 单独记录，底栏显示「字幕 · 在线」、播放信息面板显示
「在线 · 迅雷 / SubtitleCat」，选回服务端轨道或关闭字幕时清掉。已挂载时字幕菜单里会多出
一条带选中态的当前项，点它可重新搜索。

**UI**：把播放页原先私有的玻璃面板 / 居中路由 / 行组件抽成
`lib/widgets/glass_sheet.dart`，在线字幕搜索面板复用同一套外观 —— 居中卡片、同样的
底色边框与入场动画，按屏幕短边限宽（手机 470 / 平板 620），不再是拉满整屏的底部抽屉；
横屏也用可用高度自适应，输入框不会被键盘遮住。结果行带「迅雷 / SubtitleCat」来源角标、
语言与格式。

**合规**：上游思路来自 MIT 项目 `PotplayerJavChineseSubs_subtitlecat` 3.0，用 Dart 重写；
许可全文随附于 `licenses/LICENSE-UPSTREAM.txt`，版权人 `Exhen & Contributors` 原样保留。
两个数据源均为第三方未文档化端点 / HTML 结构，随时可能变更，故设计为**显式点击触发**
而非起播自动搜索。

验证：`flutter analyze` 0 error / 0 warning；`flutter test` **319 全过**（新增
`online_subtitle_test.dart` 16 条，含手机/平板限宽的 widget 测试）；`perf_audit.py` 0 命中；
`verify_release.sh --build` 出包 `releases/camby-2.0.45-release-arm64.apk`。

### v2.0.44 (244) 状态栏模糊与首页对齐（取消降级、sigma 恢复 30）

用户反馈「这次快很多了」，要求把详情页滚动时的状态栏模糊改成首页的样子。

之前为了省 GPU，详情页的状态栏带做了两处削弱：`degraded`（滚动时换纯渐变）
和 `sigma: 14`（首页是默认 30）。结果是滚动时状态栏视觉「变了样」，跟首页对不上。

现在两处都回滚：

| | 首页（main.dart shell） | 详情页（本版） |
|---|---|---|
| `degraded` | 不传（始终实时模糊） | **不传** |
| `sigma` | 默认 30 | **默认 30** |
| `active` | 上滑后才显示 | 同上 |

顶部与首页完全一致。底部那条模糊带已在 v2.0.43 删除、3 个圆钮仍保留降级，
所以详情页滚动负载已经降到很低，这条不需要再省。

测试同步调整：`scroll_degrade_test` 改为断言**状态栏不降级、sigma=30**，
同时断言**圆钮仍降级**（`ClipOval` 里包 `BackdropFilter` 的数量 3 → 0 → 3）。

### v2.0.43 (243) 海报断层回滚 + 播放按钮内联到简介上方 + 系列空值标「无」

实测反馈三点：①滑动快了一点但效果一般，**大封面出现断层**；②底部悬浮的
播放/重播按钮压住内容；③没有系列时那一格是空的。

**一、海报底部断层：回滚 v2.0.41 的「渐变叠加」**

v2.0.41 为了省 `saveLayer`，把 `ShaderMask` 换成「叠一层纯色渐变」，用的是
固定色 `#06080E`。但页面背景是随主色变化的，两者对不上就在海报底部露出硬边——
就是看到的断层。

恢复 `ShaderMask`（真实 alpha 渐隐，透明处直接透出页面背景，不依赖色值）。
性能上并不亏：外层本来就有 `RepaintBoundary`，`saveLayer` 的结果会被缓存成图层，
滚动时只是平移复用。

**二、播放按钮从底部悬浮改为内联（+ 顺带再少一处实时模糊）**

原来底部一条常驻的 `BottomBarBlur`（第三处 `BackdropFilter`）+ 56×58 的重播圆钮，
飘在内容之上，把剧情简介和剧照压住。改为：

```
[ ▶ 继续播放（蓝色进度填充）]  [ 字幕 ▾ ]     ← 排在「剧情简介」卡片上方
```

- 高度 58 → 46，内联进内容流，不再遮挡任何东西。
- 字幕选择器从「媒体信息」卡里搬出来，紧贴播放按钮右侧（仅手机；平板仍留在原处）。
- 重播圆钮取消，改为**长按播放按钮 = 从头播放**，功能没丢。
- 底部 `SizedBox(120)` 留白改为 `24 + 手势条高度`。
- 详情页的 `BackdropFilter` 从 3 类降到 2 类（两条带 + 3 个圆钮）。

**三、系列为空也显示，标「无」**

空着会让三列看着像少了一格、以为没加载出来。现在固定三列，「系列」无值时
显示中性灰胶囊「无」（`#7E8DA6`，与胶囊行末尾 `+N` 同色，语义都是弱信息占位）。

**新增测试** `play_row_test` 4 条：播放按钮在简介之上、底部无悬浮条、有字幕时
字幕在按钮右侧同一行、系列空值显示「无」/有值显示名称。

### v2.0.42 (242) 方案 A 落实到位：补齐漏网的 3 个圆钮模糊 + 消除滚动期全页重建

用户确认「性能优化用方案 A（滚动时自动降级，静止保留完整玻璃）」。v2.0.41 已实现骨架，
本轮把 A 真正做彻底——复查时发现骨架有 4 处漏洞，都会让降级形同虚设：

| # | 问题 | 后果 | 修法 |
|---|---|---|---|
| 1 | 顶栏 3 个圆钮各带一个 `BackdropFilter(sigma 16)`，**没纳入降级开关** | 滚动时仍在实时模糊，A 只挡了 2 条带、漏了 3 个钮 | `_RoundBtn` 加 `degraded`，降级时不创建 `BackdropFilter` |
| 2 | `_onScrollActivity` 每帧 `cancel()` + `new Timer()` | 60fps 下每秒造 60 个 Timer，GC 压力把省下的帧吃回去 | 改为「滚动序号」机制，每帧只 `++` 一个 int（零分配） |
| 3 | 恢复判定用 `DateTime.now()` 比对 | **墙钟与 Timer 时钟不同源**，NTP 校时后会误判，表现为「停下后模糊再也回不来」（新测试直接复现了） | 改为比对滚动序号：期间又滚过就顺延一轮，不依赖任何系统时钟 |
| 4 | 降级状态用 `setState` | 滚动起始帧整页 build 重跑（10 个板块 widget 全部新建），正好发生在最不该掉帧的时刻 | 改为 `ValueNotifier<bool>`，只让「3 个圆钮 / 顶部带 / 底部带」三处局部重建 |

另修：顶栏原来把「渐变 + 3 个按钮」整体包在 `ValueListenableBuilder<double>(_offsetVN)` 里，
滚动时**每帧重建 3 个按钮**；现拆成两层，每帧只重建一个 `DecoratedBox`。

**新增测试** `scroll_degrade_test`：断言「静止不降级 → 拖动后立即降级 → 停下恢复」。
这个测试抓出了第 3 条墙钟 bug——写测试时就红了。

### v2.0.41 (241) 详情页信息区重排 + 板块紧凑化 + 滑动卡顿修复（实测反馈）

实测：预告片与额外部分已正常，但**手机端布局太占空间**（主演/标签/预告片/额外部分/剧照
纵向叠了 3 屏），且**详情页滑动明显卡顿，媒体库页却丝滑**。

**一、新增「信息区」（参考用户提供的三列 + 三色胶囊设计稿，改深色版）**

- 规格三列：**系列 / 发行日期 / 时长**。系列用橙色胶囊（`SeriesName` 为空时该格隐藏），
  日期与时长用纯文字（`45m` / `2h32m`，与参考稿一致）。
- **演员**：紫色胶囊，带 `♀` 性别符号，点击进演员页。
- **标签**：绿色胶囊，「中文字幕」排第一。
- 按确认的**紧凑版**执行：单行横滑、超出折成 `+N`，**去掉锁图标**。
- 新增数据字段：`MediaItem.premiereDate`（`PremiereDate` 截成 `YYYY-MM-DD`）、
  `MediaItem.seriesName`（`SeriesName`）；请求字段补 `SeriesName`。
  旧缓存缺字段时回退空串，不崩。

**二、板块紧凑化（功能零删减）**

- **预告片 + 额外部分 → 合并为「视频」板块**：一行横滑，卡片左上角挂来源角标
  `预告`（蓝）/ `分段`（橙）/ `花絮`（绿）/ `外链`（蓝）。卡片 168×98 → 132×74。
- 剧照 136 → 104，板块间距 22 → 16。
- 手机与平板共用同一套 `_InfoBlock` 与 `_videoSection`。
- 清理死代码：`_castRow` / `_TagButton` / `_InfoTag`（已被信息区取代）。
- 净省约 **380px**，板块 5 → 4。

**三、滑动卡顿：定位到液态玻璃（`BackdropFilter`），按方案 A 修复**

根因（与媒体库页对比得出）：

| 元凶 | 位置 | 为什么卡 |
|---|---|---|
| `BackdropFilter` ×2 | 顶部状态栏模糊、底部播放条模糊 | 每帧把**整块滚动内容**重新采样 + 跑模糊着色器（`inspire_blur` 内部就是 `BackdropFilter`） |
| `ShaderMask` | 海报底部渐隐 | 给约 500px 高的图层开 `saveLayer`，滚动每帧重新合成 |

媒体库页用懒加载 `CustomScrollView`，**无任何常驻 BackdropFilter 压在滚动内容上**，
所以丝滑。

修复（方案 A：滚动时自动降级）：

- `StatusBarBlur` / `BottomBarBlur` 新增 `degraded` 参数：为 true 时直接渲染
  **同色半透明渐变**（包 `RepaintBoundary`），完全不碰 `BackdropFilter`。
- 详情页监听滚动：滚动开始 → 立即降级；停止 180ms → 恢复完整液态玻璃。
  静止态视觉与之前完全一致。
- 海报 `ShaderMask` 换成叠一层背景色渐变（省掉 `saveLayer`），视觉几乎无差。
- 两条模糊带都补 `RepaintBoundary`，避免把滚动重绘扩散给整棵子树。

**四、测试**

- 新增 `info_block_test`（10 条）：日期解析（含 7 位小数秒）、新字段往返、旧缓存兼容、
  时长格式化、演员数量。
- `extra_parts_section_test` 改为断言「视频」板块 + 分段角标 + cd2 名称。
- `tablet_layout_test` 的「主演」断言改为「演员」。
- 全量 **298 通过**，0 error / 0 warning，性能审计无红线。

### v2.0.40 (240) 真正根因：`ChildCount==0` 闸门掐死同目录兜底（实测：v2.0.39 仍无变化）

v2.0.39 加的单条详情补拉没解决问题，诊断依旧全 404。继续查后发现**两个真正的坑**：

- **坑 1（致命）**：同目录兜底被 `if (dir.isEmpty || childCount == 0) return;`
  卡死。而 `-cd1`/`-cd2` 这类分段影片，两个文件属于**同一个 Emby 条目**，
  `ChildCount` 天然就是 **0**——闸门一卡，兜底永远不跑。改为只看目录前缀
  （含结尾分隔符，防 ABP-01 串到 ABP-018），并放宽 `IncludeItemTypes`
  到 `Video,Movie,Episode,MusicVideo`。
- **坑 2**：额外部分探测漏了 Emby 官方的 `AdditionalParts` 端点
  （`/Videos/{id}/AdditionalParts`、`/Items/{id}/AdditionalParts`）——
  网页版「附加媒体」正是走它。已补进 `_extraProbes`，两条 baseUrl 都试。
- 诊断升级：
  - `[分段]` 段提到**最前面**，打开第一屏就能看到；
  - 新增 `[同目录]` 段——按影片路径前缀全库反查同文件夹所有视频，列出
    `名称 [类型/ExtraType] | 路径`，无论服务端把 cd2 存成什么形态都能一锤定音；
  - 弹窗新增 **「复制」** 按钮，一键复制纯文本，不必再靠截图（截图常被滚动截断，
    前两次都因为只截到底部而看不到 `[分段]` 段）。
- 新增 `extra_parts_childcount_test`：假 Emby 复现 `ChildCount=0` + cd2 独立条目，
  断言能取到 cd2、排除自身、排除预告片、不串到别的影片目录（3 条）。
- 全量测试 288 通过，0 error / 0 warning，性能审计无红线。

### v2.0.39 (239) 分段（Cd1/Cd2）额外部分真正显示（实测：诊断全 404 误判）

实测反馈：影片 15607（`IPZ-018-C-cd1.mp4`，带 `-cd2`）在网页版能切换 `附加内容` 分段播放，
但 App 详情页「额外部分」不显示，诊断弹窗 `[额外]` 段全 404 / 0 项。

- 根因（两处）：
  1. **Emby 批量 `/Items` 列表查询只回「主版本」那一条 MediaSource**，完整的
     `-Cd1/-Cd2` 分段只有**单条详情** `/Users/{uid}/Items/{id}` 才给全。旧代码只从
     列表条目里的 `MediaSources` 解析额外部分，于是 cd2 永远取不到；
  2. 诊断弹窗 `[额外]` 段只探测了 `SpecialFeatures` / 子项接口，**根本没看 `MediaSources`**，
     所以即使分段存在也被误报成「没有额外部分」。
- 新增 `EmbyServer.mediaSources(id)`：走单条详情补拉一次，解析出非主版本的额外分段
  （跳过 `Index` 最小 / `Id` 与 `MediaSources[0]` 相同的主版本）。
- `_fromJson` 的额外部分解析抽成静态 `_extraPartsFromSources`，与 `mediaSources()`、
  诊断共用同一逻辑，避免三处漂移。
- 详情页 `_loadExtras()` 同时调用 `mediaSources()` 并写回 `_item.extraParts`；
  `_onStateChanged` 全局状态回写时保留已加载的分段，避免被只带主版本的列表条目覆盖。
- 诊断弹窗新增 `[分段]` 段：如实报告 `MediaSources` 真实条数与解析出的额外分段，
  不再被 `SpecialFeatures` 404 误导。
- 新增 `media_sources_test`：本地假 Emby 验证「单条详情带 cd1+cd2 → 只解析出 cd2」
  「单条 1 个源 → 空」「缺字段 → 空」等 4 条；全量测试 285 通过，0 error/0 warning。

### v2.0.38 (238) 诊断入口两端统一（实测：平板有预告片时入口消失）

实测反馈：平板端「预告片」已显示，「额外部分」没有，但**诊断入口也看不见**，无法排查。

- 根因：手机与平板两套布局各写一份诊断入口条件，平板那份仍是旧逻辑
  「有预告片就整行隐藏」——内容只拿到一半时入口反而消失。
- 统一为 `_showDiagEntry`：**预告片或额外部分任一缺失就显示**，两端共用。
- 手机端板块序列抽成 `_phoneSections()`（与 `_tabletSections()` 对称），
  条件随 `setState` 状态刷新；顺带消除 build 里的巨量内联。
- 诊断弹窗升级为「预告片 / 额外部分诊断」，`trailerDiag` 增加 `[额外]` 段，
  逐条列出额外部分各入口的状态；「重新加载」同时刷新两类内容。
- 新增 `diag_entry_test`：3 档屏幕 × 4 种内容组合（都无 / 只预告片 /
  只额外 / 都有）共 12 条，锁死入口可见性。

### v2.0.37 (237) 「额外部分」覆盖独立子条目（实测：15607 无栏目）

v2.0.36 只覆盖了「同一影片的多个 MediaSource」，实测某些服务端会把 `-Cd2` 扫成
**独立子条目**（有自己的片名与时长），`MediaSources` 仍只有一条，于是栏目整块不出现。

- `EmbyClient.extraParts()`：与预告片同款多入口探测，命中即停
  （`/Items/{id}/SpecialFeatures`、`/Users/{uid}/Items/{id}/SpecialFeatures`、
  子项查询 `ParentId × Recursive=false/true`，每条再分带 `/emby` 前缀与站点根路径）；
  结果**排除预告片**（避免与预告片栏目重复）与影片自身。
- 全落空时兜底：按影片目录前缀全库反查（`IncludeItemTypes=Video,Movie`），
  以 `ChildCount == 0` 作闸门，绝大多数无花絮的影片不会触发全库扫描。
- 详情页栏目合并两类来源：子条目在前（有自己海报/时长，直接起播）、
  MediaSource 在后（带 `MediaSourceId` 起播）；都空才整块隐藏。
- 诊断入口扩展为「没看到预告片/额外部分？点此诊断」，会逐条列出额外部分的探测结果。

### v2.0.36 (236) 详情页「额外部分」栏目（-Cd1 / -Cd2 分段）

预告片实测通过后，补齐 Emby 网页版另一块内容：同一影片的多个 MediaSource。

- `MediaItem.extraParts`：解析 `MediaSources`，跳过主版本（首条 / 与 `MediaSources[0].Id` 相同），
  其余按 `Index` 排序；新增 `MediaExtraPart`（名称 / 路径 / 时长 / 分辨率 / 编解码 / 体积），
  名称缺失时退化为文件名去扩展名。
- 详情页新增「额外部分」栏目，排在「预告片」之后、「剧照」之前，**手机与平板两套布局同步**；
  卡片缩略图用影片 backdrop，标题下方标规格（如 `1080P H264 · AAC · 2小时32分钟`），无分段则整块不出现。
- 起播：`PlayerPage` 新增 `mediaSourceId` / `sourceLabel`，直接按指定来源取流
  （`/Videos/{id}/stream?MediaSourceId=...`），失败再退 HLS 同源；播放页标题后缀显示分段名，
  避免误以为在播主版本。分段不继承主版本的续播位置。
- 新增单测：`extra_parts_test`（解析/命名/时长格式化 5 条）与
  `extra_parts_section_test`（手机 / 平板 / 大平板三档渲染 + 顺序 3 条）。

### v2.0.35 (235) 预告片入口矩阵探测 + 根路径/`api_key` 兼容（实测诊断）

实测诊断显示：`LocalTrailerCount=1`（服务端认这条预告片），但 `/Items/{id}/Trailer`、`/Items/{id}/LocalTrailers`、`/Items/{id}/SpecialFeatures` 与本机所有子项查询**全部 404**，而网页版能播。

- 新增 `_trailerProbes()`：把「可能取到预告片」的入口列成清单逐条试，命中即停。覆盖
  `/Items/{id}/{LocalTrailers,Trailer,SpecialFeatures}`、老版用户级路径
  `/Users/{uid}/Items/{id}/{LocalTrailers,SpecialFeatures}`、子项查询
  `ParentId × Recursive=false/true` ×（`/Users/{uid}/Items` 与 `/Items`），
  每条再分「带 `/emby` 前缀」与「站点根路径」两种——不少服务端的 `/emby` 只是部分路由的别名。
- 所有探测请求补 `api_key=` 查询参数，并同时发 `X-Emby-Authorization` 头
  （部分服务端缺该头会直接 404 隐藏路由）。
- 条目 DTO 若内嵌 `LocalTrailers` 直接采用（绕开路由，用同一个必然可用的 `/Items/{id}`）；
  全落空且 `LocalTrailerCount>0` 时退化「全库扫 Trailer/Video + 按影片目录前缀筛」。
- 单条探测 3s 硬超时，命中即停，避免拖慢详情页。
- 诊断改为逐条列出每个入口的「状态 · 条目数 · 命中数」，一眼看出哪条路通。

### v2.0.34 (234) 修复请求参数被覆盖的底层 bug + 按 LocalTrailerCount 保底全库扫描（实测诊断）
- **底层 bug（关键）**：`_getJsonAny` / `_getAny` 用 `Uri.parse(path).replace(queryParameters: qp)`，会把 **URL 里内嵌的 `?ParentId=..&Recursive=true` 整体覆盖**，只留 `UserId`/token。于是子项查询实际变成了「查根目录全量」，诊断里那「8 项」全是媒体库文件夹（本地珍藏/合集/123strm/播放列表…），「4801 项」是整台服务器——**全是假数据**。改为**合并 `base.queryParameters` + 显式 query**，并抽成 `buildRequestUri()` 加单测回归
- **权威信号 `LocalTrailerCount`**：实测该片 `LocalTrailerCount=1`，说明 Emby 明确知道有 1 个本地预告片。`trailers()` 现在先读详情拿 `LocalTrailerCount` + `Path`，再走多路
- **子项查询补 `Recursive=false`**：电影的直接子项就是花絮，四种组合（Recursive false/true × 是否 IncludeItemTypes）全试取并集
- **保底全库扫描**：前几路全落空且 `LocalTrailerCount>0` 时，拉库内 `Trailer`（无则 `Video`）+ 客户端按影片目录前缀过滤（Emby 忽略 `PathStartsWith`）。该路只在必要触发，且只带 `Path/ExtraType` 两字段控制体积
- **诊断更准**：修合并 bug 后，诊断终于显示**真实子项**；末尾新增「全库扫描 · Trailer 共 N 条 · 本片目录命中 M」，可直接判定是「没取对」还是「Emby 压根没索引这条预告片」

### v2.0.33 (233) 按 Path 前缀反查 trailers/ 目录 + 诊断明细（实测诊断结果）
- **实测数据**：`/Trailer`、`/LocalTrailers`、`/SpecialFeatures` 全部 **404**；子项查询（两种参数组合）均 **200 但只返回 8 项、命中 0**。说明 Emby 没有为 `trailers/` 子目录里的预告片建「本片子条目」，之前的 D 路（子项过滤）因此永远拿不到
- **新增 E 路：按影片 `Path` 前缀全库反查**。读取影片 `Path`（如 `/media/ABP-018/ABP-018.mkv`），截出父目录 `/media/ABP-018/`（**保留结尾分隔符**，避免 `ABP-01` 误匹配 `ABP-018`），以 `PathStartsWith` + `Recursive` 查询，再按 trailer 特征过滤。这条不依赖 Extra 分类，直接按物理目录取，是针对「网页能播、App 不行」最可靠的兜底
- **诊断增强**：除各端点状态，还输出影片自身 `LocalTrailerCount` / `RemoteTrailerCount` / `RemoteTrailers` 数量、真实 `Path`，以及子项查询返回的**每一条明细**（Name / Type / ExtraType / Path），可直接看出那 8 项究竟是什么

### v2.0.32 (232) 子项查询放行 Extra + 预告片诊断入口（实测反馈）
- **修正服务端判定**：用户网页 URL `#!/item?id=15512&serverId=94d1...` 表明这是 **Emby**（Jellyfin 用 `/web/#/details`），且 `94d1...` 是 **serverId 而非影片 ID**。此前拿 serverId 请求 `/Items/94d1.../Trailer` 得到 404「找不到文件」，不是端点问题，是**拿错了 ID**。真实影片 ID 形如 `15512`
- **子项查询放行 Extra（关键）**：Emby `/Users/{uid}/Items` **默认过滤 Extra**，而 `trailers/` 目录扫出的预告片正是 `ExtraType=Trailer` 的 Extra，不加 `IncludeItemTypes` 就永远查不到。改为两种参数组合各试一次取并集（`IncludeItemTypes=Trailer,Video` / 无类型过滤），并补 `Fields=ExtraType`
- **新增「预告片诊断」入口**：详情页在没有预告片时显示「没看到预告片？点此诊断」，逐个端点列出状态码、返回条目数、命中数（含真实影片 ID），一眼看出是哪个接口没通，替代盲猜

### v2.0.31 (231) 接入 Jellyfin 专用端点（`/LocalTrailers`）——预告片终于能取到（实测反馈）
- **定位到服务端是 Jellyfin**：用户实测 `/Items/{id}/Trailer` 返回 404「找不到文件」，但网页能播。Jellyfin 根本没有 `/Trailer` 端点，本地预告片走的是 **`/Items/{id}/LocalTrailers`**——这是此前一直空列表的真正原因
- `trailers()` 改为**四路并发**抓取并合并去重：① Emby `/Items/{id}/Trailer`；② **Jellyfin `/Items/{id}/LocalTrailers`**（主力）；③ `/Items/{id}/SpecialFeatures`（花絮集合，按 trailer 特征过滤）；④ 子项递归兜底。任一路 404/失败退化为空，不影响其它路
- 请求层仍是 `_getJsonAny`（兼容裸数组 / `{Items}` 两种返回）；子项递归仅电影启用

### v2.0.30 (230) 预告片抓取真正的根因修复（响应数组 + 全点子项）（实测反馈）
- **根因①：`/Items/{id}/Trailer` 可能返回 JSON 数组**，而请求层 `_getJson` 用 `as Map` 强转，数组会抛 `TypeError` 被上层 `catch` 静默吞掉 → 永远拿不到预告片。新增 `_getJsonAny()` 保留原始 `dynamic`，`trailers()` 用容错解析兼容「数组」与「`{Items:[...]}`」两种返回
- **根因②：本地 `trailers/` 子目录里的文件类型判定不一**。v2.0.29 用 `IncludeItemTypes=Trailer,Video` 过滤，部分 Emby 版本的类型归类不一致导致漏检。改为**不带 IncludeItemTypes 的全量子项查询 + 客户端特征过滤**，并用 `EmbyServer.looksLikeTrailer()` 综合 `ExtraType / Type / Path / Name / MediaSources[].Path` 五个信号判定（服务端隐藏 Path 时用 Name 或媒体源路径兜底）
- 剧集（Series）下递归会拉海量分集，故子项查询仅对电影启用；剧集远程预告片由官方端点覆盖
- 判定方法单测扩到 9 条（新增 Name、MediaSources[].Path 两路）

### v2.0.29 (229) 预告片识别加固 + 栏目置顶 + 剧照滑动去卡顿（实测反馈）
- **预告片识别加固（本机 trailer 文件）**：上版只按 `IncludeItemTypes=Trailer` 查子条目，而 Emby 对本地 trailer 常以 `Type=Video` + `ExtraType=Trailer` 形态存储、且放在 `trailer/` 子目录时会再嵌套一层，导致漏检。改为**递归拉取子项 + 客户端按 `ExtraType/Type/路径含 trailer` 过滤**，兼容两种存储形态与嵌套目录；查询限定 `Trailer,Video` 两类，避免把剧集 Episode 拉进来。判定逻辑抽成 `EmbyServer.looksLikeTrailer()` 静态方法并加 7 条单测
- **预告片栏目上移到剧照之上**：按要求把「预告片」板块放在「剧照」上方；仅当检测到本地 trailer 或远程外链时才显示该模块，读不到则不出现。手机与平板双布局同步调整
- **剧照全屏滑动去卡顿**：`_showBackdrops` 的每页 `InteractiveViewer` 会与 `PageView` 横向翻页在手势竞技场互相抢，是滑动卡顿的主因——移除 `InteractiveViewer`，翻页恢复顺滑（缩放能力随之取消，换取滑动跟手）；解码宽度再降到 1100，点按空白关闭由外层手势处理

### v2.0.28 (228) 偏好影片修复 + 本地预告片 + 详情页性能（实测反馈）
- **偏好影片修复（服务器+本机次数取较大值）**：v2.0.27 仅认服务端 `userPlayCount`，而很多服务器不会给「普通播放」自动 +1，导致榜单长期为空。v2.0.28 恢复本机播放计数（起播一次 +1，落盘持久化 `play_count_json`），与服务器次数取较大值作为「有效播放次数」。这样本机看过的片必然进榜，其它设备/官方客户端看过的也照常计入，且不会因各记一遍而重复膨胀。数据源徽标改为「服务器+本机次数」
- **预告片栏目兼容本地 trailer 文件**：原 `trailers()` 只查 `/Items/{id}/Trailer`（网页关联的预告片），识别不到用户放在电影文件夹里的本地预告片（`trailer.mp4` / `trailer/trailer.mkv` 等被扫成 `ExtraType=Trailer` 子条目）。改为两路都抓并合并去重：关联预告片 + 按 `ParentId` 查的本地预告片 Extra，任意一路失败都不影响另一路，绝不抛异常。本地预告片无自身海报时退回电影 backdrop 当缩略图
- **详情页性能优化（滑动/剧照切换更顺）**：① `CachedImage` 外包 `RepaintBoundary`，列表与详情滚动时未变化的图不再整帧重绘；② 剧照查看器解码宽度 1600→1280 并逐页 `RepaintBoundary`，左右滑动切换更跟手；③ 详情页顶/底实时模糊 sigma 下调（状态栏 20→14、底部条 20→16），滚动时模糊带每帧重采样的 GPU 开销降低

### v2.0.27 (227) 偏好影片改服务器播放次数 + 详情页预告片/剧照滑动（实测反馈）
- **偏好影片改用服务器播放次数（方案 A）**：移除 v2.0.26 自增的本地 `_playCount` 整套逻辑（计数机 + 持久化 + 起播记一次 + 测试），`LibraryStats.compute` 的 `topMovies` 改为直接读服务端 `userPlayCount`。结果跨设备一致、重装不丢，且 App 起播/退出已回传会话事件，服务端 `PlayCount` 会持续累积（口径为「看完才 +1」）。统计页徽标同步改为「服务器播放次数」
- **影片详情新增「预告片」栏目**：`MediaItem` 新增 `trailerUrls`（解析 Emby `RemoteTrailers` 远程外链）；`emby_client` 新增 `trailers(itemId)` 拉取本地预告片（Emby 独立视频项）。详情页在剧照之后插入「预告片」板块：本地预告片点按即在 App 内直接播放；远程外链点按跳转系统浏览器（新增 `url_launcher` 依赖 + Android 11+ 浏览器 `<queries>`）
- **剧照支持左右滑动查看**：原 `_showBackdrop` 单图对话框升级为 `PageView` 轮播，进入即定位到所点剧照，可左右滑动切换、顶部显示「N / 总数」页码，点按空白关闭。手机与平板双布局同步

### v2.0.26 (226) 偏好演员并入完成观看 + 偏好影片本地播放次数（实测反馈）
- **偏好演员统计扩展**：统计对象从「继续观看」扩展为「继续观看 ∪ 完成观看」（完成观看=已看标记或进度≥90%），两种都算「真正看过的片」，演员各计 1 次，同一部不重复计数。说明弹窗文案同步更新
- **偏好影片（新区块）**：统计页新增「偏好影片」卡片，按**本机 App 播放次数**取前 10 部电影（每次起播 +1，仅计电影，剧集不计入）。与服务端「最常看作品 Top」区分：这里只认本地播放计数，不依赖服务器权限，重装/换端会重置（属预期）
- **本地播放次数持久化**：`app_state` 新增 `_playCount`（`movie_play_count_json` 持久化）+ `addPlayCount` / `flushPlayCount`；`player_page` 起播成功后记一次（每个实例仅一次，引擎切换重建不重复记）；`LibraryStats.compute` 新增 `playCounts` 参数驱动 `topMovies`

### v2.0.25 (225) 播放兼容修复 + 偏好演员口径调整（实测反馈）
- **杜比视界绿屏修复**：DV Profile 5 用 IPT 色彩空间，需播放器做 IPT→BT.2020 转换，否则整体发绿。`MpvController.open` 新增 `dovi=yes` 属性，让 libmpv 处理 DV 的 RPU 元数据（无 DV 时为 no-op，不影响普通片源）。Exo 内核无法解码 DV P5，会静默黑屏，故 DV 片走 MPV 内核
- **TrueHD / DTS-HD MA 无声修复**：`MediaItem` 自带 `audioCodec`，起播 URL 为 `Static=true` 直连无转码。TrueHD / DTS-HD MA 等无损多声道经 ffmpeg 解码成 7.1 PCM 后，Android AudioTrack 常因声道掩码不支持而直接不出声。`open()` 新增 `audioCodec` 参数，检测到 TrueHD / DTS-HD 时强制 `audio-channels=stereo` 立体声下混，保证出声（其余编码保持原声道）
- **偏好演员口径调整 + 移除本地累计规则**：用户反馈「本地 APP 累计播放时长算已看」规则去掉。`LibraryStats.compute` 移除 `localPlaySeconds` 参数与「已看」的 15 分钟本地累计判定；偏好演员改为统计**「继续观看」影片**（续播进度 1%~99%）的演员，不再按「已看」统计；同步移除 app_state / player_page 整套本地累计播放秒数 machinery（计时器、落盘、回写服务器）与对应测试；说明文案改为描述「继续观看」口径

### v2.0.24 (224) 多服务器切换与收藏夹归属修复
- **本地累计播放越过 15 分钟 → 回写服务器「已看」**：用户确认要把 App 本地累计的播放时长同步到服务器。`addLocalPlaySeconds` 在累计秒数跨过 900s 门槛（且已连接）时，调用 `_server.markPlayed(id, played:true)` 把「已看」布尔写回服务端 UserData，网页端 / 其他设备即能看见这部已看。注意：累计秒数本身服务端无对应字段（只有「续播位置」与「是否看完」），故只同步布尔结果、不同步数字，避免污染续播点
- **切换服务器后收藏夹仍显示旧服务器缓存（bug 修复）**：原 `folders` 是跨所有服务器的扁平列表，收藏页直接展示全部，于是从 Emby 切到 Jellyfin 后仍挂着 Emby 的收藏夹。新增 `activeFolders` getter（按 `_activeServerId` 过滤，旧版 `serverId` 为 null 的夹归当前服务器兼容），收藏页头部计数与网格、以及「加入收藏夹」弹层均改为只展示**当前服务器**名下的收藏夹；切到 Jellyfin 即拉取 Jellyfin 的播放列表，Emby 的夹不再混入
- **服务器切换 UI 重做（用户反馈操作隐蔽/提示不清）**：① 取消「编辑需长按列表」的隐藏操作，改为每张卡片右侧显式的铅笔「编辑」+ 垃圾桶「删除」按钮；② 非当前服务器卡片新增醒目的渐变「切换」按钮，点按即切换并给出明确反馈（「正在切换到『X』…」→「已切换到『X』」/ 失败显示具体原因并去掉 `EmbyException:` 前缀）；③ 当前服务器卡片加青色描边 + 「当前」徽标 + 状态行（● 已连接 / ● 离线（显示缓存）/ ○ 点按卡片切换）；④ 区块标题下加一行操作提示「点按卡片切换 · 右侧铅笔编辑 · 垃圾桶删除」，空状态重复文案去重

### v2.0.23 (223) 统计页反馈（液态玻璃说明 + 累计播放计时已看）
- **「?」按钮居中 + 弹窗液态玻璃**：v2.0.22 的「?」圆钮内问号因字体度量未垂直居中（略偏上），改为 `SizedBox` + `TextAlign.center` + `height:1` + `leadingDistribution: even` 真正居中；弹窗由纯色 `AlertDialog` 改为 `Glass`（自带 `BackdropFilter` 实时模糊 + 折射高光），与全局玻璃质感统一
- **累计播放时长纳入「已看」口径**：用户希望「一部影片累计播放超过 15 分钟就算已看」。新增本地累计播放秒数（itemId→秒，落盘 `local_play_seconds_json`）：播放页每 5 秒、仅 `isPlaying` 且非 demo 时 `addLocalPlaySeconds(id, 5)`，退出时 `flushLocalPlaySeconds()` 立即落盘。`LibraryStats.compute` 的「已看」判定新增第三条 `本地累计 ≥ 900s`，与「已看标记 / 进度>90%」为「或」关系；跨门槛时使统计缓存失效重算。本地计数独立于 Emby UserData，重装/换端会重置（属预期）
- **说明文案同步**：弹窗口径说明增补「在本 App 内累计播放时长 ≥ 15 分钟」一条
- **手机/平板同步**：统计页为同一 `StatsPage` 响应式布局（kTabletBreakpoint 双栏），播放页计时两端共用，`app_state` 全局生效，无需分别改动
- **测试**：`local_play_watched_test`（compute 在 899s 不计入、900s 计入、与已看标记/进度 90% 为「或」）、`stats_explain_test` 增补「15 分钟」文案与 `Glass` 弹窗断言；全量 245 全过

### v2.0.22 (222) 统计页两项反馈（去重环 + 偏好演员口径说明）
- **观看完成率顶部重复环移除**：v2.0.21 把「库存覆盖率」并入「观看完成率」后，卡片内出现了两个同为 7% 的环（顶部「库内已看完影片占比」+ 底部「已看/库内」），口径一致属于重复。现删除顶部环，卡片只保留「已看 X / 库内 Y 部 / 还有 Z 部 未看」一个环 + 最近播放 10 部列表
- **偏好演员「已看加权」改为「?」说明按钮**：原胶囊文字 `已看加权` 改为标题行右侧的圆形「?」按钮，点击弹出 AlertDialog 说明统计口径——「已看」= 已看标记 或 播放进度 >90%；每部已看影片最多取前 5 位演员（按影片内顺序去重）计频；「次」= 该演员出现在多少部已看影片；条形长度按「次数÷最高次数」归一化仅用于显示比例。手机/平板同一卡片，两端生效
- **测试**：`stats_explain_test`（顶部环文案 `库内已看完影片占比` 消失 / `已看加权` 消失 / 「?」点击弹出含「什么叫已看一次」「进度超过 90%」的说明、点「知道了」关闭）；全量 241 全过

### v2.0.21 (221) 实测反馈 3 项（首页播放列表隐藏 + 统计卡片合并 + 进度条方向）
- **首页隐藏「播放列表」区块**：收藏夹同步出的 Emby Playlist 视图（`collectionType=playlists`）不是媒体库，`userViews` 与「合集/BoxSets」一并过滤（旧版 Emby 无 collectionType 时按名称「播放列表」兜底）
- **统计页「库存覆盖率」并入「观看完成率」**：两卡指标高度重复（完成率 7% ≈ 覆盖率 7%）。覆盖率圈环与「已看 X / 库内 Y 部、还有 Z 部未看」文案移入完成率卡片（分隔线下方独立一行），独立卡片移除。手机/平板共用同一 children 列表，一处修改两端生效
- **平板详情页观看进度改靠左 + 从左往右**：文字列 `crossAxis.end` → `start`（文字与进度条同一左对齐线）；进度轨道加 `width: double.infinity` + `alignment: centerLeft` 定满宽、填充从左缘锚定向右生长（旧实现轨道随内容收缩且被右对齐，观感是「从右往左走」）
- **测试**：`views_filter_http_test`（真 socket 假 Emby，验证 playlists 视图过滤；独立文件——与 testWidgets 混用会因 binding 劫持 HttpClient 全部 400）、`v2021_ui_test`（统计页卡片合并 + 覆盖率字段仍可算）、`tablet_layout_test` 增补进度条靠左/从左往右填充断言；全量 239 全过

### v2.0.20 (220) 收藏夹改名 400（实测反馈）
- **问题**：用户服务器对 `POST /Items/{id}`（UpdateItem）无论整包还是最小 body 都返回 400，「人妻」改名永远失败，手机/平板端同步均报 400。v2.0.4 补 ProviderIds、v2.0.16 最小 body 重试在该服务器均不奏效
- **根因**：该 Emby 实例 UpdateItem 端点对播放列表改名路径死 400（与字段完整性无关），而创建/删除/加片为独立端点、实测可用
- **修复**：`renamePlaylist` 改为四层兜底——① 整包回传 ② 最小 body 重试 ③ 完整字段回传（GET 带 `Fields=ProviderIds,PlaylistItems,…`）④ **重建式改名（终极兜底，必成）**：`createPlaylist(目标名, 本地片单)` 新建 → `deletePlaylist(旧列表)` 删除，彻底绕开 UpdateItem。已有同名残留则复用并补差集，幂等
- **返回语义**：`renamePlaylist` 由 `bool` 改为 `String?`（成功返回可能变化的最终 Id，失败返回 null）。`_reconcileUpload` 在换 Id 时换绑 `playlistId` 并跳过本轮加/移片；`renameFolder` 以 `null` 判失败置 `pendingSync`

### v2.0.19 (219) 平板详情页横幅信息区重排（实测反馈）
- **海报与背景框等距**：原海报贴底（上 44 / 下 24 / 左 26 不等距）。改为垂直居中：上下间距 = (330-262)/2 = 34，水平边距同步 34，四边视觉等宽
- **信息列垂直居中不再贴底**：原 `CrossAxisAlignment.end` 把徽章/标题/元信息压到底部。改为垂直居中，与海报中线对齐
- **信息流顺序重排**：媒体徽章（H264/AAC 等）→ 标题 → 「2026·已看43%·主演」元信息 → 观看进度信息（右对齐，含百分比+剩余分钟+细进度条）→ 播放按钮行。观看进度从独立右下悬浮块（`Positioned`）挪进信息列，删除按钮区右侧 250px 占位 hack
- **测试**：`tablet_layout_test` 增补海报上下等距守卫断言（顶距/底距 = 34±1）

### v2.0.18 (218) 字幕加粗开关 + 字体可切换（系统/仿宋）
- **字幕加粗开关**：`SubtitleStyle` 新增 `bold` 字段（默认 true，对应影院风格截图），面板新增「加粗」Switch；MPV 链路 `sub-bold` 随开关切换为 `yes`/`no`，Flutter 叠加层 `fontWeight` 在 `w800`/`w500` 间切换。用户想要细字幕可自行关掉
- **字幕字体可切换**：`SubtitleStyle` 新增 `font` 枚举（`system` / `fangsong`），面板新增「字体」选择行（系统 / 仿宋）；Flutter 叠加层通过 `fontFamily: 'FangSong'` 渲染。仿宋字体采用**开源思源宋体（Noto Serif SC，OFL 可商用）**，按 GB2312 字符集子集化为 `assets/fonts/FangSong.ttf`（2.6MB，原 12MB），在 pubspec 注册 family 名 `FangSong` 并同步改 TTF 内部 family 名为 `FangSong` 保证两端一致；MPV 链路在选仿宋时把内置 ttf 抽到应用目录并通过 `sub-fonts-dir` 暴露给 libmpv（按内部 family 名匹配）。字幕偏好新增 `bold`/`font` 持久化键
- **测试**：`camby_1738_test` 的 `SubtitleStyle` group 增补 `bold`/`font` 断言（含 `fontFamily` 与 `w500` 兜底）；`mpv_sub_style_test` 增补 `sub-fonts-dir`/`FangSong`/`_ensureFangSongFont` 守卫

### v2.0.17 (217) 实测反馈 2 项
- **平板详情页横幅模糊对齐首页**：`_tabletBanner` 的 backdrop 原来是清晰直出（`memWidth 1200`），与首页 Hero（高斯模糊 sigma 40 + 低清采样 220）观感不一致。改为同款 `ImageFiltered` 高斯模糊（sigma 40 + `memWidth 220`），外层 `Transform.scale(1.12)` 防止模糊羽化在圆角边缘露透明。渐变压暗层不变
- **字幕样式固定为「影院风格」+ 面板只留大小/位置**：用户截图要求字幕为白色加粗 + 黑色描边。`SubtitleStyle` 砍掉「描边/不透明度/颜色/偏移」可调项，样式固定为**白字加粗（w800）+ 8 向黑色硬描边**（比旧默认更粗，更接近影院字幕）；MPV 链路同步固定下发 `sub-color` 白 / `sub-border-color` 黑 / `sub-border-size 3` / 新增 `sub-bold=yes`（系统黑体加粗，零打包体积）；设置面板仅剩「大小」「位置」两行滑杆，删掉了描边/不透明度滑杆与颜色色板。已存用户偏好只保留 size/pos 生效。字体采用系统黑体方案（Android 自带 Noto/MiSans/HarmonyOS 均为黑体系，观感一致）

### v2.0.16 (216) 实测反馈 3 项
- **手机端收藏夹重复文件夹修复**：同步只按 `playlistId` 匹配、从不看名字——本地夹的播放列表 Id 失效（或从未上云）时直接在服务端**新建**同名播放列表，服务端同名的再被拉回本地，就出现「哈哈×2、OL×2」这类重复。`_reconcileUpload` 两步收敛：① 未上云 / Id 失效的收藏夹**先按名字收养**服务端同名播放列表（只补本地缺的片单，不新建），收养不到才创建；② 同步收尾对当前服务器的收藏夹**按名字去重合并**（历史事故留下的本地重复夹收敛为一个，片单取并集，绑定的多余服务端播放列表一并删除）。另：播放列表改名 400（部分 Emby 版本对整包回传 DTO 仍拒绝，实测「人妻」永远卡重试）增加**最小 body 重试兜底**——播放列表唯一要改的就是名字，片单由 /Playlists/{id}/Items 独立接口管理不受影响
- **统计页「缺简介 0 部」修复**：`missingOverview` 计数条件是 `overview.isEmpty`，但解析层把空简介替换成「暂无简介」占位符，计数永远 0，而下方列表用另一套条件（含占位符）所以能列出条目。计数改为与列表同一套条件（`missingPoster` 同步统一）
- **平板详情页按设计稿 `docs/detail_sections_proposal.html` 重排**：v2.0.14 只修了标题对齐、双栏结构没动，与已确认设计稿不符。现改为**单列**：顺序 = 分集(剧集) → 剧情简介 → 媒体信息 → 主演 → 标签 → 剧照 → 相似推荐，所有板块标题与内容严格同一左缘；扩展档（≥1200）占满内容区、中等档（840–1199）限宽 760 居中。顺带修复扩展档左栏 `Column` 缺 `crossAxisAlignment: start` 导致标签 chip 少时整排居中的问题。手机端不动

### v2.0.15 (215) 移除「选择码率」功能
- 经核验，码率切换依赖**服务端实时转码**（Emby 按 `MaxStreamingBitrate` 重新出流）；当前服务端无转码能力，该功能实际完全无效，且选档后弹「已设 X Mbps」属于虚假反馈。按用户决策**完全移除**：
  - 播放页：底栏「码率」胶囊、播放信息面板「码率上限」行、`_changeBitrate` / `_applyBitrate` / `_bitrateText` / `_bitrateShort` / `_showGlassPanel` 方法及 `_maxBitrate` 字段、`_bitrates` 常量、首播读取 `set_max_bitrate` 一并删除（首播本就直连原片，无行为损失）
  - 设置页：「最大码率」设置项（`_bitrates`、读写 `set_max_bitrate`）删除
  - `EmbyServer.streamUrl` 移除 `maxBitrate` 参数与 `MaxStreamingBitrate` 拼接（无调用方）
  - 测试：`camby_1738_test` 码率拼接用例、`player_boot_order_test` 的 `set_max_bitrate` 断言同步删除；测试总数 235 → 232
  - README 特性表移除「码率上限」一行

### v2.0.14 (214) 实测反馈（详情页重设计 + 图标 + 返回栈）
- **详情页下部板块重设计（按 `docs/detail_sections_proposal.html`）**：修复「标签标题与标签没左对齐」bug——根因是旧版「剧情简介/媒体信息」玻璃卡片把标题内嵌在卡片内（左 padding 16），而其它板块标题贴列左缘（0），中等档并入右栏后错位 16px。改为所有板块标题统一为**列左缘外部标题**，卡片只放正文（`_overviewCard`/`_mediaInfoCard` 加 `withTitle` 参数，手机端默认 true 零改动）；主演横向滚动圆角头像、标签胶囊 chip 流（与标题同左缘）、剧照/相似横向滚动条（标题右侧显示数量）
- **启动图标加白底（方案 A，按 `docs/logo_proposal.html`）**：原蓝标黑底 → 白底圆角方块（圆角 22%）+ 原蓝标居中 60%；导出 mdpi48/hdpi72/xhdpi96/xxhdpi144/xxxhdpi192 五档 mipmap 覆盖 `ic_launcher.png`
- **返回栈逐级返回 bug 修复（手机+平板通用）**：详情页点演员→演员页→点影片详情，旧实现给演员页的 `onOpenDetail` 里先 `Navigator.pop(context)`（context 属详情1，弹掉的正是演员页自己），栈变成 `[首页→详情1→详情2]`，返回跳过演员页。改为直接复用 `widget.onOpenDetail`（与「相似推荐」卡片同一套逐级压栈），现在 `详情1→演员→详情2` 返回逐级回演员页

### v2.0.13 (213) 实测反馈 2 项
- **详情页去掉重复播放按钮**：底部常驻「继续播放·90%」进度条按钮改为仅手机保留；平板横幅操作行已有「继续播放 / 从头播放」，底部再放一条属于重复（平板内容底部预留 120→32）
- **播放器进度条圆点与轨道居中对齐**：轨道 top 旧实现按按下态高度（barActiveH）计算而实际渲染高度随 pressed 切换、圆点 top 是硬编码 8/10，两套偏移在平板档位下中心最大偏差 6px。现统一以热区中线（barHitH/2）垂直居中：轨道 `top = barHitH/2 - trackH/2`、圆点 `top = barHitH/2 - r`

### v2.0.12 (212) 实测反馈 6 项
- **详情页按设计稿 `docs/detail_tablet_proposal.html` 落地**：① 头部横幅 330 定高 —— 横版 backdrop 全宽铺底 + 底部/左侧双向渐变压暗，竖版海报（180×262、圆角 16、投影）悬浮在左，标题/徽章/元信息/操作按钮压左下，右下角观看进度条；操作行含 **立即/继续播放（渐变主按钮）+ 从头播放 + 收藏 + 标记已看**（新增服务端 `markPlayed` / `AppState.togglePlayed` 直写 UserData.Played）；② 扩展档（≥1200）内容双栏 1fr / 340px，右栏 = 剧情简介 + 媒体信息；③ 中等档（840–1199）横幅同款 + 右栏并入改为限宽居中单列；④ 手机端（<840）完全不动
- **统计页数据第四轮修复（真正的根因）**：本账号归一化匹配后一条都没命中时（实测服务器日志里的 UserId 是另一套内部 Id，与登录 GUID 对不上——「日志播放 519 条，本账号 0 条」），**自动回退为全部播放统计**并在诊断文案说明口径，不再整版丢空
- 首页 Hero 卡：海报左边距 36 → **22**，与上下间距一致
- Rail：搜索与首页之间去掉多余的 8dp（此前实际视觉间距 16，与 Tab 间 8 不一致）
- 媒体库 / 演员页栅格：中等档 5 列 → **7 列**（`mediaGridColumns` 中等档与扩展档统一 7），与首页行宽一致
- 演员页：头部卡片避让状态栏（`padding.top + 12`）；作品网格与媒体库完全同一套参数（边距 24、行距 14、比例 0.55）

### v2.0.11 (211) 实测反馈 6 项
- 统计页数据兜底再补三层：活动日志接口不再传 `HasUserId=true`（部分服务器版本加该参数后日志直接为空——「统计页又没数据」的疑凶）；插件与日志都不可用时，改用「已看历史」（`/Users/{id}/PlayedItems`，普通用户权限 100% 可用）近似生成**每日观看时长**（按片长估算）、**播放时段分布**（DatePlayed 小时分布）、**最常看作品 Top**（条目级 PlayCount），数据源徽章显示「已看历史近似」
- 平板整体下移避让状态栏：Rail 顶部避让 `padding.top + 10`（此前搜索按钮顶进状态栏）；首页 Hero 卡顶部同样避让（手机满幅设计不动）
- Rail 间距统一：搜索与 Tab 组之间的间距统一为按钮间标准间距（8，与 Tab 按钮间一致）
- 首页连接状态胶囊（wifi+数量）：平板上从页面顶层悬浮**移进 Hero 滚动卡内右上角**（随卡滚动），手机保持原悬浮
- 首页横行卡片左间距 24 → **12**，与卡片间 gap、上下间距统一；行标题同步对齐
- 收藏页：平板瓦片高度按内容收窄（比例 0.54 → 0.66，封面贴底后上方大空白消失）、行距 18 → 12、顶部留白 6 → 2，与切换栏的间距明显收紧；手机端全部不动

### v2.0.10 (210) 实测反馈 6 项
- 统计页没数据根因修复：`_loadPlayback` 四项请求（播放报告/活动日志/最近播放/已看历史）以前串在一个 try 里，Playback Reporting 插件接口一失败全部连坐置空 → 拆成独立 try，任何一项失败不再影响其余
- 收藏页：角标贴到**封面右上角**（此前固定在瓦片 top:8，平板上封面贴底后角标悬空）；新建收藏夹虚线框平板下按海报原生比例收窄，与收藏夹封面同大
- 首页推荐位落地设计稿**方案 C**：横版剧照高斯模糊铺满整卡做氛围底 + 左侧清晰竖版海报做识别主体 + 右侧信息列（换一批挪进信息列底部）
- Rail：去掉顶部 Logo（与状态栏叠放观感不对）；**搜索挪到最顶部**（首页上方），Tab 组贴顶上移
- 详情页头部与首页推荐位效果一致（方案 C 同款）
- 全量测试 235 通过（收藏墙 golden 因角标移位重新生成基线）

### v2.0.9 (209) 实测反馈 7 项（详情页重设计另出方案待确认）
- 媒体栅格加密：媒体库/搜索/标签/字幕筛选等 6→**7** 列（中等档 4→**5**），收藏页 5→**6** 列（中等 4→**5**）——封面不再偏大
- 统计页双栏重写：废弃「两两塞同一 Row」（矮卡下方留洞、左右错位），改为**两条独立流式纵列**左右交替，高度互不影响
- 首页行样式统一：最近添加与「按媒体库」行统一为**一屏 7 张整卡 + 露出下一张一小截**（peek 0.35），最近添加数量 9→20
- 首页继续观看：一屏 7 张→**5 张**，封面显著变大
- 首页推荐 Hero：背景由横版剧照改为**竖版海报铺满整卡**（海报为主题），左→右压暗不变
- 平板导航 Rail 重做：弃用 NavigationRail（图标 21dp 太小），改为**液态玻璃按钮**（选中项玻璃胶囊 + 实时模糊、未选中半透明省 GPU），触控目标 ≥56dp；**搜索升级为 Rail 独立按钮**
- 详情页重设计方案（头部横幅 + 海报悬浮 + 双栏）已出 HTML 稿，**待确认后实施**
- 全量测试 235 通过

### v2.0.8 (208) 播放器 UI 随平板分辨率放大
- 新增 `PlayerUi` 度量表（`lib/layout.dart`）：播放页所有控件尺寸/间距/字号抽成两套常量——**手机端逐项等于改造前写死值（零漂移）**，平板端按设计稿整体放大
  - 中央三键：快进退钮 50→**56**、播放钮 66→**84**、按钮间隔 26→**44**、图标 23/30→**26/36**
  - 顶栏：内边距 14/8→**26/16**、图标 15→**19**、标题 13.5→**16**、元信息 10→**12**、内核胶囊 34→**38**
  - 底栏：左右留白 16→**30**、离底 10→**18**、与进度条间隔 8→**12**、时间字号 11→**13.5**、功能胶囊 30→**38**、胶囊间隔 8→**12**
  - 进度条：热区 34→**46**、轨道 4→**6**、按下态 8→**11**（拖动更好按）
  - 双击 ±10 秒气泡：宽 92→**112**、字号 17→**21**，位移由 `tipOffset` 公式自动算出 181→**242**
  - 拖动大时间提示 32/12→**44/15**；亮度/音量条 宽 68→**84**、离边 48→**72**、进度条高 150→**190**
  - 弹窗/面板限宽 470→**620**；外挂字幕字号 ×1.6（设计稿 `.psub` = 27 ≈ 基准 17×1.6；平板画面更大，同样 dp 相对偏小）
- **顺带修 bug**：`tipOffset` 原公式漏算一次快进退钮整宽（`+sideBtn/2` 应为 `+sideBtn`），算出的位移会让气泡压在按钮上；已修正并加断言「气泡左缘 ≥ 按钮右缘且间距正好一个 clusterGap」
- 判定方式复用屏幕**短边 ≥620**（与播放器强制横屏策略一致），横屏手机 852×393 不会被误判成平板
- 新增 `test/player_ui_metrics_test.dart`（手机 27 项度量逐项回归 + 平板设计稿值 + 620 边界 + 播放页无遗留硬编码）、`player_double_tip_layout_test.dart` 升级为「源码走度量 + 公式校验」双保险
- 全量测试 235 通过

### v2.0.7 (207) 剩余页扫尾 + 每版固定验证 + 性能门禁
- 剩余页平板适配：搜索结果/演员 6 列、标签页与字幕筛选页 6 列、人物页头部改 300 定高卡片（左头像右信息）、设置页限宽 720 居中、统计页双栏卡片
- 栅格列数统一走断点：新增 `context.mediaGridColumns`（扩展 6 / 中等 4 / 手机 3）与 `favoriteGridColumns`（5/4/3），替换散落的硬编码列数
- 详情主从分栏按设计稿只在 **≥1200（expanded）** 生效；840–1199（中等档）侧栏折叠为单列
- 每版固定验证：`tools/verify_release.sh`（版本一致性 + analyze + 全量测试 + 性能静态审计 + 构建，一条命令、失败即禁止发布）；新增 `test/phone_regression_test.dart` 手机端不回归守卫（底部 Tab/满幅 Hero/单列详情/16 边距）与平板形态守卫
- 性能：`tools/perf_audit.py` 静态红线（模糊层需 RepaintBoundary、图片必带 memWidth、itemBuilder 内禁 setState、禁 shrinkWrap 长列表、列数走断点）；`PERFORMANCE.md` 给出 profile 真机测量阈值表
- 播放器方向策略定稿：**手机与平板一律强制横屏**（一套控件树，两端行为一致），已在代码注释中记录决策与日后支持竖屏的改法
- 全量测试 230 通过

### v2.0.6 (206) 平板首页/详情/收藏按设计稿适配（实测反馈 5 项）
- 首页每日推荐：平板改为设计稿 `.hero` 卡片——定高 300、圆角 18、横版封面整卡铺满 + 左侧压暗信息列（徽章/标题/元信息/简介/换一批/页码点），保留 PageView 翻页；手机整版竖图不动
- 首页继续观看：平板按设计稿 `.hrow` 一屏 **7 张横版卡**（800/538 零裁切），`ContinueCard` 支持自定义比例；手机 16:9 全宽大卡不动
- 首页最近添加：平板按设计稿 `.hrow-hp` 一屏 **9 张竖版横排行**（替换原 3×3 网格的 0.53 拉伸比例）；"按媒体库"行同步升为一屏 7 张自适应
- 详情页：平板落地 `.detailHead`（定高 300 横版头部 + 左侧信息列）+ `.detailBody` **1fr/380px 主从分栏**（左=分集/主演/标签/剧照/相似推荐，右=剧情简介+媒体信息）；手机单列不动
- 收藏页：平板 5 列（设计稿 `.collection`），堆叠瓦片按海报原生比例（宽×1.45）约束卡高，修复封面上下裁切；演员收藏 6 列；夹内网格与媒体库一致 6 列
- 回归测试：新增 `tablet_layout_test.dart`（Hero 定高 300/边距 30、详情头部 300/右栏 380、收藏渲染），全量 224 测试通过

### v2.0.5 (205) 平板改造 M1：统一断点 + 左侧 Rail 外壳

**平板/手机单 APK 适配 · 第一阶段（形态解锁）**
- 新增 `lib/layout.dart`：按设计稿 `camby_tablet_redesign.html` 三档断点——`<840` 手机（底部 Tab）、`840–1199` 中等（图标条 Rail）、`≥1200` 扩展（带标签 Rail + 主从分栏）；收敛原散落在 4 个页面的 `MediaQuery...size.width >= 840` 魔法数字为 `context.isTablet` / `context.breakpoint`
- `main.dart` 导航外壳改造：**唯一裁决者**按 `breakpoint` 分支——手机走原样底部玻璃栏（零改动），平板走左侧 96px `NavigationRail` + `Expanded(内容区)`
- 关键修复：Rail 分支通过 `LayoutBuilder` + `MediaQuery` **把"内容区宽度"注入**页面，避免 `home_page` 用全设备宽算「继续观看」大卡宽高导致溢出 96px（设计稿评审缺陷 #2）
- 手机路径代码一行未动；页面保活（`Offstage`+`TickerMode`）、切 Tab 过渡、状态栏模糊全部复用
- 新增 `test/layout_breakpoint_test.dart`：锁定三档 840/1200 与 `isTablet/useRail` 一致性
- 回滚锚点：`git tag pre-tablet-phase1`（= v2.0.4 手机版），随时 `git reset --hard pre-tablet-phase1`

### v2.0.4 (204) 修复收藏夹改名 400

**收藏夹同步后在 APP 改名提示 400 失败（真机 2.0.3）**
- 根因：改名走 `GET /Users/{uid}/Items/{id}` 取完整对象 → 只改 `Name` → `POST /Items/{id}` 写回。但 Emby 的 `ItemUpdateService.UpdateItem`（`ItemUpdateService.cs:327`）会对 `request.ProviderIds` 直接 `.ToList()`；而该 GET **默认不返回** `ProviderIds`（`DtoService.cs:861` 仅在请求 `ItemFields.ProviderIds` 字段时才塞进 DTO）→ 回传 DTO 里 `ProviderIds` 为 null → 服务端 `ArgumentNullException: source` → **400**。Emby Web 能改名是因为它的元数据编辑器显式请求了 `ProviderIds` 字段，APP 之前没请求
- 修复：回传前给 DTO 补上 `ProviderIds`（及 `Genres/Tags/Studios/People` 等常见集合字段）空值，保证形态完整；播放列表本就没有这些元数据，补空不会丢数据
- 新增 `test/rename_playlist_providerids_test.dart`：模拟 Emby 默认 GET（不带 ProviderIds）+ 复刻服务端「缺 ProviderIds 即 400」行为，断言修复后改名成功

### v2.0.3 (203) 双击 ±10 秒提示布局统一

**双击快进/快退提示不统一（真机 2.0.2）**
- 旧布局把「+10秒 / -10秒」都浮在按钮组正上方、仅做 34dp 方向感偏移，左右提示视觉上没和对应按钮对齐，方向感弱
- 改为**紧贴对应按钮的同一水平线**：
  - `+10秒` → 贴在**快进按钮右侧**，与其水平对齐
  - `-10秒` → 贴在**快退按钮左侧**，与其水平对齐
  - 与按钮的间距 == 快进↔播放 / 快退↔播放 的间隔（**26dp**，与 `_centerControls` 的 `SizedBox(width:26)` 完全一致）
- 几何按 `_centerControls` 复刻（播放钮半宽 33 + 间隔 26 + 快进退钮半宽 25 → 快进钮右缘 109 / 快退钮左缘 -109），气泡固定宽 92，故位移恒为 ±181、纵向 0，保证不论屏宽都精确对齐
- 更新 `test/player_double_tip_layout_test.dart` 覆盖新布局（贴边、同水平、26dp 间距、固定宽 92）

### v2.0.2 (202) 会话上报改 query 双形态 / 播放历史兜底 / 双击提示错位

**播放记录与活动日志仍为空（真机 2.0.1）**
- 根因：Emby 10.9 起 `/Sessions/Playing|Progress|Stopped` 用 `[FromQuery]` 绑定模型，只认 **query 参数**，body JSON 被忽略 → ItemId 为空，服务端 204 但活动日志一条不落（与 `addToPlaylist` 同一个坑）
- 修复：会话事件统一走 `_postSession()`，**先 query（Emby 10.9+）再 body（Jellyfin/旧版）**，任一成功即成功；两种都失败时把原因写进 `lastSessionError`
- 心跳不再依赖 UserData 写入成功（两条链路解耦），UserData 被拒也会照发会话事件
- 起播事件丢失时，Progress/Stopped 会先补发一次 `Playing`，避免孤立事件被服务端忽略
- 监听前后台：退到后台 / 被系统回收前补发 `Stopped`，回到前台重新起会话——上滑杀 App 也不会只剩「开始播放」没有「停止播放」
- 新增 `playedHistory()`（`/Users/{id}/Items?Filters=IsPlayed`，普通用户可读、不依赖活动日志权限），「继续观看」在本地续播点为空时用它兜底
- 收藏同步加固：`listPlaylists` 失败**中止**同步（旧实现当成「服务端没有播放列表」，会误判每个收藏夹已被删而逐个重建，产生重复播放列表）

**播放页双击快进提示与按钮重叠**
- 旧布局把「+10秒」气泡放在与中央按钮**同一水平线**、距中心 148dp 处，窄横屏（1092×525）上正好压在快进按钮上
- 改为按钮组正上方：常规上移 60dp、窄屏 46dp，横向只做 34dp 方向感偏移

### v2.0.1 (201) 收藏夹加片 / 播放会话上报修复

- **修复：收藏夹同步后服务端播放列表是空的**。`addToPlaylist` 把 `Ids` 放在 JSON body 里，而 Emby 的加片接口只认 **query**（`/Playlists/{id}/Items?Ids=&UserId=`）——服务端返回 2xx 却一条都没加。改为 query 传参（与 v1.7.68 修 `createPlaylist` 同类问题）
- **修复：服务端活动记录里没有 APP 的记录**。会话事件补上 `PlaySessionId`（部分 Emby 版本缺失即 400，旧实现把异常吞了），并记录 `lastSessionError`，统计页空态直接展示失败原因
- **修复：「继续观看」被重置**。`/Sessions/Playing` 起播时带上**当前续播位置**（`PositionTicks`），此前不带会被服务端按 0 处理，把已有进度清掉；起播事件也改为先于 UserData 写入
- **设备名统一为 `Camby`**：服务端活动日志里能直接认出是本 APP，而不是 `Android`
- 新增 `test/playlist_add_http_test.dart`：加片参数必须走 query + 失败写入 `lastPlaylistError`

### v2.0.0 (200) · 重大版本：统计体系修正与播放上报升级

- **修复：统计页三条卡片全空（真正根因）**。1.7.72 用严格字符串 `UserId == 本账号Id` 过滤活动日志，但 Emby 同一账号在不同接口返回的 GUID **可能带/不带连字符、大小写不同**，播放事件**还可能不带 UserId**——结果本账号网页/TV 的播放全被误判成「非本人」丢弃。v2.0 改为**归一化匹配**（去连字符 + 转小写），空 UserId 视为本人，他人账号仍排除
- **诊断可见**：活动日志统计附带 `lastActivityDiag`（如「日志播放 128 条，本账号 128 条」），三张卡片空态直接展示，能区分「确实没数据」和「账号/权限没匹配上」
- **保留并升级播放上报**：v1.7.73 引入的会话型上报（`/Sessions/Playing`、`/Progress`、`/Stopped`）继续生效，APP 内播放从此与其他客户端一致写入活动日志（带本账号 UserId）
- 新增 `test/activity_log_account_match_test.dart`：GUID 带/不带连字符、大小写、空 UserId、他人账号排除 4 种场景 + 诊断信息 1 条守卫

### v1.7.73 (113)

- **修复统计页三条卡片全空**（每日观看时长 / 播放时段统计 / 最常看作品 Top）：根因是这三张卡片的数据源是服务器**活动日志**，只有会话型播放（网页端 / TV 端）才写入，而本 APP 此前只走 `UserData` 直写、从不产生活动日志条目——1.7.72 按账号过滤后，日志里没有本账号的记录，统计全部清零（此前的数据其实全部来自其他客户端/家人的播放）
- **治本：APP 播放接入标准会话上报**——起播 `POST /Sessions/Playing`、30s 心跳 `/Sessions/Playing/Progress`、退出 `/Sessions/Stopped`（`emby_client.dart` 新增 `reportPlaybackStart/Progress/Stop`；`AppState` 增加 `reportServerPlaybackStart/Stop`；播放页 `_open()`/`dispose()` 各挂一次）。APP 播放从此带本账号 UserId 进入活动日志，统计页数据真实且只属于本人；会话事件尽力而为、失败静默，不影响播放
- **空态文案修正**：三张卡片的「暂无」提示改为说明数据来源与生效时间（1.7.73 起 APP 播放计入），避免再次误解为数据丢失
- 新增 `test/session_playback_report_test.dart`：本地 mock 服务器验证会话三事件契约（Playing/Progress/Stopped 请求体）+ 服务端 500 不抛异常 2 条守卫

### v1.7.72 (112)

- **标签页排序统一**：新增共用组件 `SortChipRow`（年份/标题/评分），「#分辨率/标签」页（TagPage）与「中文字幕」页（SubtitleFilterPage）同款；点选字段默认**倒序**（↓），再点同字段切**正序**（↑），来回切换；中文字幕页旧的「最近添加」字段移除，三字段全端统一
- **偏好演员 Top 4→5 条**（`LibraryStats.compute` 的 `topPeople.take(5)`）
- **常看作品裸 Id 修复（如「34847」）**：活动日志里出现、但不在当前库列表的条目（已从服务器删除/其它类型），先向服务器批量反查片名（`itemNamesByIds`），查不到显示「库外影片（已删除）」，不再显示裸 Id
- **活动日志按账号过滤**：管理员账号拉到的日志含全家用户，现按 `UserId == 本人` 过滤，统计不再混入他人播放
- 新增 `test/sort_chip_row_test.dart`：排序方向翻转、TagPage/中文字幕页 chip 渲染与交互 3 条守卫

### v1.7.71 (111)

- **全局搜索 · 方案 C 落地**：双击「当前所在」Tab（300ms 内连点同一格、不切换）唤起搜索页；改为 `StatefulWidget` 的 `GlassNavBar`，用 `_lastTap`/`_lastIndex` 做双击判定，第三次连点不会重复触发
- **「我的」页右上角搜索按钮**：新增玻璃质感的搜索圆钮（与首页旧搜索钮同款），点击唤起搜索页（`SettingsPage` 增加 `onOpenDetail` 入参）
- 新增 `test/global_search_test.dart`：双击触发搜索且不再切换、点其它 Tab 只切换、我的页搜索钮打开 `SearchPage` 三条守卫；同步修复 `settings_render_test`/`all_pages_render_test` 因新增必填参数导致的编译失败

### v1.7.70 (110)

- **收藏页网格一行 2 个 → 3 个**：`crossAxisCount` 2→3、间距与 `childAspectRatio` 同步收窄（0.60→0.54），标题/片数不挤压；新增守卫测试锁定 3 列，黄金图 `favorites_wall.png` 已更新
- **首页顶栏精简**：移除左上角 `CAMBY` 品牌字与「服务器 · 片数」副标题、移除搜索圆钮（搜索将改为全局可唤醒，见 `docs/global_search_proposal.html`）；顶栏仅保留右上角连接状态胶囊，并清理了随之无用的 `_sourceInfo` / `_searchRoute` / `_GlassCircleBtn` 与 search 导入
- **全局搜索方案设计稿**：`docs/global_search_proposal.html` 给出悬浮球 / 下拉唤醒 / 双击 Tab 三方案对比与推荐组合（A1 常驻悬浮球 + C 双击兜底），待你确认后实施

### v1.7.69 (109)

- **修复 v1.7.68 遗留：收藏夹带旧 playlistId 但服务端播放列表已消失时，之前只标 pending 永远卡「待重试」**——现改为用本地名称与片单**重新创建**播放列表
- **失败原因可见**：播放列表 API（创建/改名/加片/移片/删除）失败原因写入 `lastPlaylistError`，同步后 toast 显示「N 个待重试：「夹名」创建失败：请求失败 (500)」这类具体原因，不再静默
- **创建播放列表兼容性增强**：补 `MediaType=Video`；部分 Emby 版本 2xx 但空 body 不回 Id 时，自动按名字重新拉列表匹配兜底
- **真 HTTP 测试**：新增 `playlist_http_mock_test.dart`（本地假 Emby 服务），验证 Name/Ids/UserId 确实走 URL query、空 body 兜底、rename 先取全对象再写回

### v1.7.68 (108)

- **收藏夹同步机制修复（治本）**：Emby 创建播放列表的参数在 **URL query** 而非 JSON body，之前放 body 导致服务端创建出「空名空片」播放列表并返回合法 Id，同步时又用空壳覆盖本地好名字。现改为 `POST /Playlists?Name=&Ids=&UserId=`；`renamePlaylist` 改为先取完整对象再写回，避免整包覆盖丢片
- **以谁为准（按用户拍板）**：本地已有收藏夹 → **APP 为准**（名称、片单全部推到服务端，服务端独有非空名播放列表拉回本地不丢数据）；本地无内容（新装）→ **服务端为准**（自动恢复）
- **合并规则**：仅服务端名称**非空**才覆盖本地；服务端**空名**播放列表自动删除（事故脏数据清理），不再建成本地收藏夹，也不会冲掉本地名
- **上行失败不再静默**：新增 `pendingSync` 标记（持久化），创建/改名/增删影片上云失败时置位，下次同步自动重试；同步 toast 显示「N 个收藏夹（M 个待重试）」
- **测试**：新增 `sync_folders_upload_test.dart`（上行/下行/pending 全链路，假服务端）+ `sync_folders_test.dart` 补决策用例，共 12 条全绿

### v1.7.67 (107)

- **收藏页布局二次修正**：① 海报真正贴底——v1.7.66 外层改了贴底但 `_layer` 内部 `Center` 又把海报居中了一次（间距没变），现改为 `Align(bottomCenter)`、名称间距 6→3；② 「新建收藏夹」**虚线外框缩小到与海报卡同尺寸**（0.85 缩放 + 贴底），内部按钮/文字还原原尺寸；③ 标题行「收藏 / 副标题 / 同步按钮」改水平居中对齐

### v1.7.66 (106)

- **修复收藏夹未同步到服务端**：根因是 `Ids` 参数格式错误——Emby 要求逗号分隔字符串，之前传 JSON 数组被服务端 400 拒绝后又被静默吞掉，播放列表从未创建成功；收藏夹映射现已真正生效
- **收藏页新增同步按钮**：标题行右上角，一键把本地收藏夹推上服务端 + 拉回其他设备的改动，转圈指示 + 完成后汇报数量
- **收藏页布局优化**：海报堆叠改贴底对齐（封面与标题间距明显收紧）；「新建收藏夹」卡整体放大（图标 40→54、加号 21→26）
- 测试 176 → **183**

### v1.7.65 (105)

- **多设备同步（进度/收藏夹）**：播放进度上报重写——补写「已看完」标记、校验 HTTP 状态码（不再把 500 当成功）、瞬时错误自动重试、新增持久化待上报队列（App 被杀也不丢）；播放页心跳 10s → **30s**；另一台手机/刷新后即可续播
- **收藏夹映射到 Emby 服务端播放列表**：新建/改名/删除/增删影片都会同步到服务端，换设备/重装登录后自动拉回；顺手修复多服务器下收藏夹互相串号的 bug（新增 `serverId` 字段）
- **卸载重装自动恢复**：开启 Android Auto Backup 让服务器配置与收藏夹随 Google 备份还原；设置页「我的服务器」已连接时新增「从服务器恢复收藏夹」手动入口
- 测试 168 → **176**

### v1.7.64 (104)

- **播放中屏幕常亮**：接入 `wakelock_plus`，播放时不黑屏不锁屏，暂停/退出播放页自动恢复系统默认
- **亮度/音量指示条加高**：竖向进度条 88 → 150、胶囊加宽，离屏幕边缘 22dp → 48dp，更醒目不顶边
- **收藏页标题区收紧**：标题 → 分段控件 → 封面的间距压缩（网格顶留白 16 → 6），与「夹名 ↔ 新建卡」的节奏一致
- 测试 165 → **168**

### v1.7.63 (103)

- **收藏夹海报扇形收敛**：修「两个收藏夹的扇形互相压盖」——后卡扇角 ±7° → **约 ±2.5°**、水平探出 6% → **2%**、卡片缩放 0.86 → **0.85**，扇形整体收进格内（约 6dp 余量），相邻收藏夹不再重叠
- 保留后层真实海报、压暗渐变、前卡微倾与上探露顶边的层次感
- 测试 162 → **165**（新增扇形幅度守卫测试，避免以后又把幅度调大）

### v1.7.62 (102)

- **拖动进度条中央时间实时刷新**：修复「底部小字已到 04:54、中央大时间还停在 01:01」——气泡原来直接读 `_scrubPos` 且只靠整页 `setState` 重建（拖动期间整页不重建，气泡冻结）；改为 `ValueListenableBuilder` 订阅 `_posNv`，跟着手指实时走
- **亮度/音量指示条换到对侧**：左半屏上滑调亮度 → 指示条显示在**右**侧；右半屏上滑调音量 → 指示条显示在**左**侧，不再被手指挡住
- 测试 160 → **162**（新增手势修复守卫测试）

### v1.7.61 (101)

- **取消字幕背景块**：移除 v1.7.58/59 加的半透明黑底圆角块，字幕回到纯文字；可读性交给样式面板的描边/阴影。保留「文字居中 + 限宽 85% 自动换行」，长句不顶出屏幕
- 测试 160 不变

### v1.7.60 (100)

- **拖动进度条松手回弹**：修复「圆点先到目标、松手后先弹回起点再跳目标」——`_scrubbing` 与 `_seeking` 必须同帧切换；并新增跳转后「粘滞显示」（900ms 窗口，等内核真实位置追上再交还），消除 position 回调滞后带来的回跳
- **设置页版本号动态化**：改为运行时读 `package_info_plus` 包信息，不再硬编码（发版不会再漏改）
- 测试 157 → **160**

### v1.7.59 (99)

- **字幕背景块贴文字宽度**：修复 v1.7.58 背景块横贯整行的问题（`Positioned(left+right)` 紧约束把块撑满全宽）；外包 `Align` 让块随文字收缩居中，多行长字幕限宽 85% 自动换行
- 测试 157 不变

### v1.7.58 (98)

- **文本字幕统一外观**：SRT/VTT 一律改由 App 叠加层渲染（ASS/SSA 仍走 MPV 内核保留特效），两内核统一为「白字 + 半透明黑底圆角块」。mpv 0.36/0.37 无法给文本字幕指定 BorderStyle（`sub-border-style` 不存在、`sub-ass-style-overrides` 对 SRT 无效），故换渲染主体而非加属性
- 切换字幕/切内核时按类型分流，避免内核渲染与叠加层两份字幕重叠
- 测试 153 → **157**

### v1.7.57 (97)

- **MPV 字幕样式修复**：样式面板「大小/位置/描边/不透明度/颜色」在 MPV 内核下不生效——根因是 `sub-opacity` 属性在 mpv 中根本不存在，而 media_kit 的 setProperty 吞掉错误码静默失败。现把不透明度烤进颜色 alpha（`#AARRGGBB`），描边属性带 `sub-outline-*` 旧名回退 + 写后回读校验
- 测试 152 → **153**

### v1.7.56 (96)

- **播放中顶栏内核胶囊切换失效修复**：`onTap: _switchEngine`（`Future<void> Function({bool silent})` 被赋给 `VoidCallback?`，编译通过但 Future 被静默丢弃）改为显式无参 `_toggleEngine()` + `unawaited`；MPV↔Exo 互切统一三条 toast（切换中 / 已切换 / 失败）。测试 **152/152**。

### v1.7.55 (95)

- **起播加载弹窗合并为一套**：删除独立路由 `strm_loading_dialog` 与播放页内部胶囊层，新增 `StrmBootOverlay` 由播放页直接渲染；点「切换 Exo」（显式 `_switchTo` 非取反）与超时自动回退真正作用于播放器 State，不再因弹窗是另一路由而失效。测试 **149/149**。

### v1.7.54 (94)

- 播放页锁定钮与未锁定时同位置对位；收藏页/演员页筛选控件统一为媒体库同款 `MediaFilter`（排序×升降 + 分辨率多选 + 仅中文 + 标签多选）；字幕样式面板补「恢复默认/确认」且修复不生效（MPV 增发 `sub-ass-override=force` 覆盖 ASS 原生样式）。测试 **139/139**。

### v1.7.53 (93)

- 首页下拉刷新加「已同步 N 项」提示；媒体库改为下拉刷新并移除顶栏按钮；收藏夹「全部影片」接入演员页同款筛选（抽出公共 `lib/widgets/media_filter_sheet.dart`），删约 340 行重复代码。测试 **139/139**。

### v1.7.52 (92)

- 所有页面顶栏按钮统一液态玻璃；添加服务器弹窗端口/协议两列对齐；媒体库加刷新按钮；演员页未选中标签改白色 90%；详情页收藏按钮改为心形状态钮（已收藏实心 + 粉红描边）。测试 **139/139**。

### v1.7.51 (91)

- 收藏页堆叠墙「边缘被裁剪」修复：`LiquidPress` 新增 `clip` 开关（默认 `true` 保持既有行为），`_StackTile` 传 `clip: false` 解除裁剪；三卡统一缩到 0.86 居中、后卡 ±7° 扇开探出。测试 **139/139**。

### v1.7.50 (90)

- 六屏 UI 对齐设计稿（逐项）：播放页控件布局/底栏码率 chip/字幕弹窗黄线/字幕调节面板/详情弹窗；收藏页堆叠墙（真实后层 + 加大扇形）；设置页清冗余项 + MPV 显示修复；演员页背景模糊 + 滚动懒加载 + 筛选 + 液态玻璃按钮；详情页媒体信息后置；首页 tab 按下态 + 图标磨砂。测试 **139/139**。

### v1.7.49 (89)

- 修复「设置选 MPV 实则永远开 Exo」（`initState` 并发读设置、`_open()` 不等读取完成）；STRM 加载弹窗改为进入播放页前弹出（片名/三阶段/切 Exo/插件提示）；播放信息弹层裁切修复；字幕样式入口与底部按钮补齐；收藏夹弹窗补字数计数与取消收藏。测试 **139/139**。

### v1.7.48 (88)

- 删除「在线字幕搜索」占位开关（不做就不占开关位，避免假开关）；新增守卫：设置页出现「预留/暂未接入」等字样直接失败，且不再有任何例外白名单。测试 **122/122**。

### v1.7.47 (87)

- 接通字幕默认语言自动选轨（`SubtitlePicker.pick` 纯函数，语言优先于 `IsDefault`、不被 forced 轨劫持）；ASS 特效字幕渲染真开关（`sub-ass`）；在线字幕如实标注「未接入字幕源」；新增假开关静态守卫测试。测试 **122/122**。

### v1.7.46 (86)

- 修复「我的」页渲染崩溃（`type 'Null' is not a subtype of type 'int'`：v1.7.42 删 `_load()` 键却漏删 Widget 树引用）；删除 4 组失效 UI（字幕语言/弹幕/主题/画中画）、补齐活键、落地「STRM 优先 Exo」开关；新增全页面渲染测试（数据驱动扫码源与初始化键差集）。测试 **105/105**。

### v1.7.45 (85)

- 启动黑屏修复：Impeller 回退 Skia、删除 `_ShaderWarmup` 离屏图层、`main()` 各初始化逐个 `try`、`restore()`/`ErrorWidget.builder` 加固可见化异常。测试 **98/98**。

### v1.7.44 (84)

- STRM 起播三件套（A/B/D）：加载态玻璃胶囊（片名/已等待 N 秒/切 Exo/插件提示，秒数走 ValueNotifier）；MPV `user-agent`/`network-timeout` 调优 + 10s 无首帧自动切 Exo；STRM 优先 Exo 智能内核判据；抽离 `BootWatchPolicy` + 首帧信号。测试 **97/97**。

### v1.7.43 (83)

- 收藏夹弹窗 v2：头部可点红心切换收藏、内联新建夹（回车即建/同名复用）、未收藏态禁用、键盘与手势条分别避让不叠加、`AppState.disablePersistence` 测试开关。测试 **84/84**。

### v1.7.42 (82)

- 设置项与隐性优化复查：默认内核/最大码率/缓存大小不生效修复、自动连播下一集、设置页「推荐」分栏、首页 CAMBY 字距、演员页筛选计数行、播放信息文件大小。测试 **76/76**。

### v1.7.41 (81)

- 重建代码复核：修复推荐引擎种子/权重/多样性（已看完排除、同系列 1 部）、详情页 `_onStateChanged` 进度刷新、`AppState.updateProgress` 进度回写、continueWatching 排序与文件大小。测试 **73/73**。

### v1.7.40 (80)

> 在重建版 v1.7.38 的基础上，把原会话 v1.7.23 之后遗漏的 7 项逐条补齐。

**稳定性（P0）**

- **字幕响应体积上限 8MB + 视频魔数嗅探（对齐 v1.7.28）**：`/Items/{id}/File` 这类端点在 strm 片源上偶尔会**直接返回视频本体**，几 GB 一次性读进内存就是 OOM 闪退 —— 这正是「加载字幕时 App 突然闪退」的根因。现在：先看 `content-length`，超限一个字节都不收；再流式读取边读边查上限；返回内容以 EBML（MKV）或 `ftyp`（MP4）开头就判定为视频、直接拦截；失败 600ms 后自动重试一次，对应「字幕有时加载不出来、重启才好」的偶发问题。失败原因会写进 `EmbyServer.subtitleDiag`，播放页提示里能直接看到是「体积超限」还是「返回了视频本体」。
- **字幕地址第 5 级 `/Items/{id}/File?Path=`（对齐 v1.7.25）**：strm 片源的 `/Videos/…/Subtitles/…` 常 404，而字幕文件在服务器上的绝对路径是唯一的可靠线索。候选顺序补成五级：`DeliveryUrl` → 带 `/0/` 标准路由 → 无 `/0/` 路由 → 旧路由 → **文件直取**，逐个尝试。

**播放器（P1）**

- **高频刷新解耦（对齐 v1.7.38）**：`_ticker` 原本每 300ms 就 `setState` 一次，整页（含一堆毛玻璃控件）跟着重建，拖进度、切倍速时肉眼可见掉帧。现在拆成三个 `ValueNotifier` —— `_posNv`（位置）、`_bufNv`（缓冲文字）、`_cueNv`（字幕文本），进度条、时间文字、缓冲速率、字幕叠加层各自用 `ValueListenableBuilder` 局部刷新，页面本身不再每 300ms 重建一次。字幕样式滑杆另走 `_styleRev` 信号，拖动时只重画叠加层。
- **底栏重排（对齐 v1.7.33 / v1.7.40）**：改成单行 —— 左边当前时间，中间胶囊区（字幕 / 画面比例 / 倍速 / 硬解软解）弹性占据并可横向滚动，右边**缓冲速率 + 总时长固定贴右且常显**（无数据时显示 `-- MB/s` 占位，不再忽隐忽现）。

**交互与观感（P2）**

- **四类弹层统一为居中玻璃面板（对齐 v1.7.32）**：播放速度、选择字幕、播放信息、字幕样式原本都是 `showModalBottomSheet` 从屏幕底边推上来，遮住进度条又不方便单手够。现在统一为居中卡片：最大宽度 470、高度留 12% 余量、内容超出时面板内部滚动，圆角 24 + 描边高光 + 投影。
- **面板返回手势退场动画（对齐 v1.7.39）**：`showGeneralDialog` 底层的 `RawDialogRoute` 不接受返回手势，系统侧滑时面板会「啪」地消失。改用 `_GlassPanelRoute`（标准 `PageRouteBuilder`），参与返回手势并驱动反向过渡。
- **路由转场统一（对齐 v1.7.39）**：新增 `lib/routes.dart` 的 `CambyRoutes.fade()`，把原本用 `MaterialPageRoute`（默认右滑/缩放，平台相关且时长不可控）的筛选、标签、文件夹、演员、播放器共 6 处入口全部切到统一淡入 + 8dp 上浮。
- **动效规范常量（对齐 v1.7.38）**：`theme.dart` 新增 `Anim` 类（`curve`/`curveIn` + `fast` 160ms / `base` 220ms / `slow` 320ms / `exit` 280ms），路由与面板都从它取值，不再散落 150/200/260/280/300ms。
- **Impeller + 首帧着色器预热（对齐 v1.7.39）**：`AndroidManifest` 显式开启 Impeller（构建期预编译着色器）；启动时用 2×2 的隐形控件把毛玻璃、圆角裁剪、缩放、淡入四类 shader 先画一遍，两帧后自行移除，消除「第一次进详情页/第一次弹面板卡一下」。

### v1.7.38 (78)

> 本版源码为**重建版本**（见文末说明）。以下每一条都对应 `libapp.so` 中实际存在的新符号或新字符串，标注了证据来源。

**播放页**

- **硬解 / 软解热切换**：顶栏新增「硬解 / 软解」胶囊，长按切换，不需要重建播放器。MPV 内核通过 `platform.setProperty('hwdec', 'auto-safe' | 'no')` 实时生效，Exo 内核恒为硬解（切换时给出提示）。播放中切换会同步回写 `set_hw_decode`，与设置页双向一致。证据：`_toggleHardware`、`hwdec`、`hwdec-codecs`、`getDefaultHwdec`。
- **码率上限现场切换**：`MaxStreamingBitrate` 从「只能进设置页预设」变成播放页可调。Emby 侧会以该值重新出流，因此比客户端侧限速更省流量。取值 `-1` 走 `-1` 哨兵表示「不限」并返回原片地址。证据：`_changeBitrate`、`MaxStreamingBitrate=`、`set_max_bitrate`、`fallback_bitrate_handler`。
- **字幕样式面板**：外挂字幕叠加层原来硬编码「17 号白字 + 四向黑描边」，在明亮动画画面 / 横屏大屏上偏小偏淡。现开放字号、位置、偏移、不透明度、描边六项 + 六色调色板，拖动手势即时预览（`_emit`，不落盘）、松手写盘（`_commit`）；滑块旁补 ± 微调按钮（`_nudge`，大屏上滑块很难拖准）。入口有两处：播放页长按「字幕」胶囊、设置页「字幕样式」。持久化键沿用 APK 中的 `camby_sub_size / pos / opa / stroke / offset / color`。
- **字幕样式双内核落地（v1.7.22 对齐）**：面板改的不只是 Exo 叠加层。MPV 内核真正接管字幕渲染，样式会被翻译成 libmpv 原生属性下发：`sub-scale`（字号，以 `SubtitleStyle.baseSize` = 17 为 1.0 基准）、`sub-pos`（位置，方向相反——App 存「距底比例」，libmpv 吃「距顶百分比」，换算 `(1 - bottomRatio) * 100`）、`sub-delay`（偏移，正值 = 字幕延后）、`sub-color`、`sub-border-color`（恒黑描边）、`sub-opacity`、`sub-border-size`。任一项失败都被吞掉，不打断播放；切内核与冷启动读盘后都会重新下发一次。证据：`applySubtitleStyle`、`_mpvColor`、`sub-pos`、`sub-delay`、`sub-border-color`、`sub-opacity`。
- **字幕地址多候选（v1.7.22 对齐）**：Emby 的字幕路由在各版本上不一致，旧实现只拼 `/Videos/{id}/Subtitles/{idx}/Stream.ext`，缺 `mediaSourceId` 与 `StartPositionTicks`，部分服务器直接 404 —— 表现就是「没有字幕，且没有任何报错」。现在优先用服务器返回的 `DeliveryUrl`（相对路径会自动补成绝对地址），并同时准备「带 mediaSourceId 的新路由」与「旧路由」两份候选，`Subtitles.load` 逐个尝试，任一成功即用。证据：`DeliveryUrl`、`_absolutize`、`SubtitleTrackInfo.altUrls`。
- **中央按钮精简（v1.7.22 对齐）**：去掉中央的「上一部 / 下一部」两个按钮，它们既挤压播放键的呼吸空间，又和双击 ±10 秒提示抢位置。中央只留「快退 / 播放 / 快进」，双击提示直接占回腾出的位置（设计值距屏幕中心 148dp，窄屏自动内收）。
- **播放进度写回服务器**：原来播放位置只写本机，换台设备 / 重装就丢。现在 `_reportProgress`（节流 5 秒）+ `_reportProgressNow` 定时把当前位置写回条目 UserData，服务端「继续观看」与其它设备上的续播位置跟着走。  上报选择了 `POST /Users/{UserId}/Items/{ItemId}/UserData` 而不是 `Sessions/Playing*` 三件套——APK 里只有 `/Users/`、`/Items/`、`/UserData` 三个插值片段，找不到 `Sessions` 或 `Playing/` 字面量；前者单请求即可入账，也不需要维护会话生命周期。证据：`_reportProgress`、`_reportProgressNow`。
- **长按锁定 / 解锁**：顶栏新增锁形入口，锁定后隐藏所有控件并禁用手势，`GestureDetector(onLongPress)` 长按才解锁，避免躺着看手机误触。「锁定态」有两处证据：`_lockScreen`、`_unlockScreen`。
- **倍速胶囊**：底栏倍速按钮在 ≠1× 时用冷色描边高亮，一眼看出当前是否在变速播放。

**首页**

- **Hero 每日推荐**：原来 Hero 轮播是「随机 6 部 + 每次进 App 重新摇」。现在是带状态的推荐引擎：按「未看完 > 新入库 > 高评分 > 随机」加权打分，同一部作品 3 天内不再出现（冷却表），跨天自动刷新（含 0 点定时器），也可以点右侧「换一批」手动重摇。种子与冷却状态持久化到 `home_reco_seed / home_reco_recent / home_reco_at`。证据：`_pickRecommendations`、`_recoWeight`、`_shuffleReco`、`_scheduleMidnightRefresh`、`_persistReco`、`_restoreRecoState`、`_rebuildHeroPool`、`_commitShown`。

**演职员页**

- **作品筛选**：作品列表原来是「全部 / 电影 / 剧集」三颗 `_FilmTab`，现在是分段控件 `_Seg` + 右侧漏斗入口 `_showFilterSheet`，可叠加「年代区间」（含未上映）与「排序」（年份 / 评分 / 片名）。当前条件以摘要条形式展示。证据：`_Seg`、`_showFilterSheet`。

**Emby 数据层**

- **文件名分辨率兜底**：部分条目服务端没给 `MediaStreams.Height`（老版刮削器 / 手动匹配的网盘原盘），卡片一片 `?p`。新增 `_heightFromName`，从 `Path`/`Name` 里认 `2160p / 1080p / 720p` 这类显式标记，以及 `4k / 8k / uhd / uhdremux / hdrip` 这类隐含标记。
- **`streamUrl` 支持 `maxBitrate`**，配合上面的码率切换使用。

### v1.7.21 (61)
- **点击画面视频停顿（重点）**：与 v1.7.0（基准分支）APK 做符号比对确认——v1.7.0 根本没有 `_beginScrub/_endScrub/_commitSeek` 这套拖动状态机，所以点画面不可能触发跳转。后来加的 `onHorizontalDragCancel` 是**无条件**调用 `_endScrub()`，普通点按在手势竞技场判负时也会走到，把 `_scrubPos`（初值 0 或上次拖动留下的旧位置）当成目标真跳一次 → 视频重新缓冲约 1 秒、并从稍早的帧继续。现已加 `_scrubbing` 守卫，并让「目标与当前位置相差 ≤1 秒」的 seek 直接跳过。
- **Exo 字幕（SRT）加载失败**：下载通道改为传**原始字节**，新增 UTF-8/UTF-16LE/UTF-16BE/GBK 解码（中文 SRT 常为 UTF-16，原来按 UTF-8 解会连时间轴都读不出）；新增 ASS/SSA `Dialogue` 解析（Emby 有时不按扩展名转码）；主地址失败时用原格式地址再试一次。失败提示改为带具体原因（HTTP 状态 / 内容为空 / 识别不到时间轴）。
- **首页搜索按钮**：图标恢复 `Icons.search_rounded`；真正的问题是圆钮外圈——顶部那条高光直线在圆弧上像一道断开的弦，且边框比右侧胶囊更亮。现统一成与「wifi + 片数」胶囊相同的玻璃参数，去掉高光直线。

### v1.7.20 (60)
- **播放器缓冲速度**：ExoPlayer 内核此前只能显示「缓冲至 00:00」，现改为用「已缓冲时长增速 × 平均码率」估算下载速度，底栏显示 `缓冲 x.x MB/s`（MPV 仍读 libmpv 的 `cache-speed`，更精确）。
- **收藏堆叠墙**：恢复设计稿的「扑克牌」效果。原来 4 层都画海报，色调相近叠成一张；现改为后 3 层使用不同色调的渐变卡（蓝灰 / 浅蓝 / 酒红）并按 8°/4°/-4° 扇形散开，最上层才是夹内最新海报。
- **首页搜索图标**：Material 的 `search` 线太细、柄太短，20dp 下像字母 Q；改为自绘粗线长柄放大镜。
- **媒体库顶栏**：排序按钮与漏斗按钮打开的是同一个抽屉（纯重复），合并为一个入口——显示当前排序字段 + 方向箭头，筛选条件数作为角标。
- **媒体库筛选**：移除「类型」分组，只保留分辨率、中文字幕、标签。

### v1.7.19 (59)
- **播放控件层关闭实时模糊**：控件层原有十几个 Glass(`BackdropFilter`) 压在逐帧更新的视频纹理上，中低端 GPU 每帧重算模糊，表现为唤出控件时视频卡顿约 1 秒、像暂停了。播放页统一关模糊，只保留半透明渐变质感。

### v1.7.18 (58)
- **网络瞬断自动重试**：Wi-Fi/移动数据切换、锁屏唤醒导致的 `ECONNABORTED/ECONNRESET`，GET 请求自动重试一次。
- **连接失败中文诊断**：把底层 socket 错误翻译为中文，并识别局域网地址（`192.168.x.x` 需同一 Wi-Fi）。

### v1.7.17 (57)
- **隔离视频渲染面**：视频 widget 实例缓存为独立子树，控件显隐不再牵连原生 Surface。
- **Exo 字幕加载**：外挂字幕改走 App 的 Emby 鉴权下载通道（Token 头 + 忽略自签证书）。

### v1.7.16
- 双击快进/退加位置约束（两击 < 64dp）与 700ms 防抖，杜绝误触导致的播放/暂停死循环。
- Toast 黄色下划线修复（根 Overlay 包透明 Material）。
- 满屏改 `SizedBox.expand` + `BoxFit.cover`，修复点「满屏」未铺满。
- 倍速从右侧竖排滑轨移到底栏「画面比例」旁。

### v1.7.15
- 单击立即切换控件显隐（去掉 250ms 延迟），唤出后重置隐藏计时。

### v1.7.14 (54)
- **详情页性能**：背景 `ImageFiltered` 加 `RepaintBoundary`；状态栏/底栏模糊 sigma 30→20；`ListView cacheExtent: 800`，滑动更顺。
- **媒体文件信息卡**：相似推荐后新增「媒体文件信息」液态玻璃卡，展示封装格式·大小·添加时间；路径超 2 行折叠，支持展开/收起 + 长按复制；URL 中文自动解码。
- 旧缓存条目首次进详情不显示该卡，刷新该影片即可。

### v1.7.13
- **进入/退出动画重做**：改用纯黑幕遮罩（`_veil`）+ `PopScope` 接管系统返回；横竖屏切换延迟 280ms 藏在黑幕后，消除录屏中详情页 45° 歪斜旋转。

### v1.7.12
- **字幕 4 项修复**：
  1. 选字幕不加载 → `setSubtitle` 原生换轨（MPV）/ 叠加层（Exo），不再销毁重建播放器；
  2. 开关字幕进度跳回 00:00 → 仅换轨不重置进度；
  3. 点画面关弹窗顺带关字幕 → 引入 `_SubPick` 哨兵区分「关闭字幕」与「点外部关闭」；
  4. 拖动时间提示残留 → `onHorizontalDragCancel` + 1.2s 看门狗防 `_scrubbing` 卡死。
- **媒体库页按 `camby-library-filter-design.html` 设计稿重做**：排序按钮 + 漏斗角标、筛选抽屉（5 字段独立升降、分辨率多选计数、仅中文字幕、类型/标签多选）、应用后摘要条单条✕/清空。

### v1.7.11
- **播放页（13 项问题）**：变速按钮与浮层重叠、快进/退不对称、按下态需长按、按钮重叠、缓冲速度展示、Toast 黄横线（实为底栏溢出）、软硬解与双内核取舍。
  - 决策：**双内核保留** + MPV 加 `hwdec=auto-safe` 自动硬解；缓冲速度置于字幕选项旁（替换重复标题）。
- **其他（6 项）**：首页媒体库信息不显示、搜索返回动画、右上角按钮玻璃感、搜索结果进详情、搜索影片/演员分类、搜索背景动态模糊。
- 修复「搜索点不进详情」（`_open()` 误 `maybePop` 把刚 push 的详情页 pop 掉）。
- 修复「首页媒体库不显示」（空结果被永久缓存 → 不缓存 + `force` + 1.5s 自动重试 + 「点此重试」）。

### v1.7.10
- **进度条交互**：点击进度条跳转（区别于拖动）；跳转时间提示与播放控件重叠修复；字幕旁第二个变速改为「画面比例：自适配 / 满屏」。
- **双内核检查**：统一 Exo/MPV 的 seek、缓冲、字幕挂载行为，修复手势滑动进度不同步。


---

## 源码重建说明

v1.7.21 (61) 之后的工作副本丢失，本仓库的 v1.7.38 由以下两条线索交叉取证后重建：

| 线索 | 内容 | 用途 |
| --- | --- | --- |
| APK | `Camby-v1.7.38-arm64-release.apk`（33 MB，versionCode **78** / versionName **1.7.38** / 仅 `arm64-v8a` / minSdk 28 / targetSdk 36 / `package cn.camby.camby`） | 版本锚点：确立 1.7.38 ↔ versionCode 78 的对应，并确认权限清单（仅 INTERNET / ACCESS_NETWORK_STATE / WAKE_LOCK）与 ABI 裁剪策略 |
| APK · 符号表 | `libapp.so` 中 34,777 条 Dart 符号，按 `ClassName@<库哈希>` 聚合 | 定位「哪些源文件动过」——同哈希 = 同编译单元 |
| APK · 字符串 | 二进制 AndroidManifest + `strings` 提取 | 确认新 UI 文案、新配置键、新 API 参数 |
| 旧仓库 | `github.com/run456/camby` @ v1.7.21 (61)，17,109 行 Dart | 代码基线，避免凭空重写 |

**归并结果**：13 个库里只有 5 个存在新符号 —— `player_page`（13 个）、`home_page`（8 个）、`person_page`（2 个）、`emby_client`（1 个）、`settings_page`（5 个）；其余 8 个文件（`main` / `app_state` / `detail` / `library` / `search` / `favorites` / `stats` / `subtitle_filter`）**零新增符号**，判定为未改动，直接沿用旧仓库实现。改动因此被收敛到 6 个文件而非整个 App。

**验证**：

1. `flutter analyze` → **0 error / 0 warning**（299 条 info 全部是基线代码就有的 `withOpacity` 弃用提示与风格建议）。
2. `flutter test` → **25/25 通过**（含新增 `test/camby_1738_test.dart`）。
3. `flutter build apk --release --target-platform=android-arm64` → 成功产出 **34.4 MB**（原始 APK 33 MB）。
4. 把重建 APK 的 `libapp.so` 与原始 APK 做符号对拍：**26 个 1.7.38 新增符号全部命中，且库哈希完全一致**（`player_page` = 28472116、`home_page` = 559049366、`person_page` = 596023365、`emby_client` = 555127961）。

> 库哈希一致说明：同一个 Dart 文件编译出的符号带同一个 `@hash`，哈希由**文件路径**决定而非内容——所以这几份重建文件虽重新写过注释与内部实现，交付编译后仍落到与原始 APK 完全相同的编译单元上。

**与原始 1.7.38 的已知差异**：

1. **字幕样式面板的位置**：原始把它放在 `settings_page` 的编译单元里（`@605399474`），播放页要使用它就得 import 整个设置页。重建时抽成独立文件 `lib/widgets/subtitle_style_sheet.dart`（`@604383483`）—— 逻辑、类名、持久化键完全一致，只是编译单元不同；这是本次唯一一处哈希对不上的地方。
2. **辅助方法**：为了可读性抽出了若干小方法（`_bitrateText`、`_subInfoText`、`_applyBitrate`、`_dedupeSeries`、`_jumpToPage`、`_syncHeroNotifiers`、`_filterSummary`、`_SheetBtn`、`_openSubtitleStyle`、`_subStyleSummary`、`_colorRow`、`_copyBy`），原始 APK 里没有这些符号，说明当时是内联写的。行为等价。
3. **命名之外的部分**：注释、日志文案、Toast 措辞无法从 APK 还原，属重写。
4. **v1.7.22 → v1.7.37 中间版本**：无 APK 留存，其改动已全部折叠进 v1.7.38 的特性清单，无法再做版本拆分。
5. UI 参数（圆角、间距、配色）以旧仓库同族组件为准；APK 只能证明「存在某个组件」，证明不了像素值。

