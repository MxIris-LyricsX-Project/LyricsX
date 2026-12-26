# 代码库体检 2026-12-04

- **分支与提交**: `develop` @ `f5b606eb`（工作树有 4 个未提交文件：`project.pbxproj` 被 Xcode 27.2 改写成新格式、两个 scheme 的 `LastUpgradeVersion`、拆分草案；都不是 Swift 源码，代码按 `HEAD` 审）
- **范围**: 首次体检。改动集取近 30 天（自 `a0f399fa`，2026-11-01 起）：67 个生产文件，另删除 `Scripts/release/` 13 个；轮转深审整个 app target（`LyricsX/`）、`LyricsXHelper`、`LyricsXWidget`、`LyricsXFoundation`、`LyricsXWidgetShared`，约 2.1 万行；全仓机械扫描
- **降级**: 未装 `jscpd` / `pmd`，重复全靠人工判断；项目已删除 `.swiftlint.yml`，没跑 lint；子 agent 预算用完，补漏那条（严重 bug 第 13 条）由主线程复核，没有独立复核
- **对照已裁决清单**: 跳过 30 余条理由仍成立的条目；两条暂缓的理由已经失效，重新报告（严重 bug 第 1、8 条）

## 总评

没有发现会让大多数用户崩溃的问题。最该先处理的是 11-18 那批「记住每次手选」改动带进来的两条回归（第 2、3 条）：它们还没进 master、没发布，下次发版前修掉成本最低。

第二优先是第 1 条：开着「自动写入」时，用户在「音乐」里的歌词会被覆盖。它 10-27 被暂缓的理由是「1.9.0 正式版之前不动」，1.9.0 已于 11-11 发布，这个理由已不成立。其余几条多是上游遗留的老问题，触发面窄，可以排进后续版本。

结构上，`AppController` 约 2,000 行、承担七八种职责，是本轮几乎所有严重 bug 的所在地。`CXExtensions` 等处约 1,000 行死代码可以直接删。

## 修复状态

体检当天，用户决定 13 条都处理。修复在分支 `fix/codebase-audit-findings` 上逐条提交，能放进包测试的都先写了失败的测试；
改动只在 app target 里的，按项目先例写了 Debug 断言或手工复查步骤。

| 编号 | 结果 | 提交 | 验证 |
|------|------|------|------|
| 1 | 已修：自动写入只写空字段，或覆盖 LyricsX 自己写过、没人改过的文本（`MusicLyricsWriteRecord`，跨启动保留） | `8c5f3f87` | `MusicLyricsWriteRecordTests`，照旧行为「一律放行」时修复前失败；手工步骤见[把歌词写进「音乐」](../../Internal/MusicLyricsWriting.md)「怎么复查」 |
| 2 | 已修：只在曲目查找前后都还在播放时才采信查找结果 | `3137843e` | 手工步骤见[歌词候选池](../../Internal/LyricsCandidatePool.md)「已知空白」 |
| 3 | 已修：查找、写入「音乐」、撤回歌词都挪到串行的后台队列 | `3137843e` | `MusicTrack` 的三个现场读写在 Debug 版里一上主线程就 trap；手工步骤同上。同类「主线程同步等歌词队列」登记为这批不修 |
| 4 | 已修：超长文件名截短并加指纹 | `7ef48e34` | `lyricsForATrackWithAVeryLongTitleCanBeWrittenToTheLibrary`，修复前报 POSIX 63。**更正**：门槛是 255 个 UTF-16 单元，不是 255 字节，134 个字符、386 字节的名字照常能写 |
| 5 | 已修：书签过期时照常用解析出的地址并重建书签 | `d3aa0a06` | `SecurityScopedBookmarkProbes` 确认改名后书签跟过去且报过期；手工步骤见[歌词库的存放](../../Internal/LyricsLibraryStorage.md) |
| 6 | 已修：偏移变化改在主线程上通知 | `ad230d52` | 用 Main Thread Checker 手工复查，见 `StatusMenuTitleAlignment.md` |
| 7 | 已修：恢复「Enable lyrics filter」的判断，删掉没人读的 `LyricsSmartFilterEnabled` | `5690b18e` | 手工：Filter 页关掉开关后，含过滤关键字的行照常显示 |
| 8 | 已修：两个 token 改存钥匙串，偏好里的旧值第一次读取时迁移 | `9c0e8c4f` | 手工步骤记在已裁决清单对应条目下 |
| 9 | 已修：写入前核对「音乐」此刻播放的 persistent ID | `8c5f3f87` | 手工，同第 1 条 |
| 10 | 防御性修复：取行前检查下标 | `e6da3ae3` | TSan 实测没有结论（报告没写出来），按用户决定直接加防护 |
| 11 | 防御性修复：轮询定时器的替换统一到一个串行队列 | `e6da3ae3` | 同上 |
| 12 | 已修：搜索面板收到结果时先算分 | `876dc6ff` | 要点搜索面板才能复现，没有实测，按 `CLAUDE.md` 的规则补上 |
| 13 | 误报 | `d3aa0a06` | `SecurityScopedBookmarkProbes` 实测：非沙盒进程里子文件 URL 能开始访问。已记进已裁决清单 |

## 严重 bug

### 1. 开着「自动写入」时，「音乐」里原有的歌词被覆盖

- **位置**: `LyricsX/Component/AppController.swift:632`、`:1445`；`LyricsX/Search/SearchLyricsViewController.swift:227`
- **判定**: CONFIRMED（2026-10-27 已确认为真）
- **失败场景**: 用户在「音乐」里给一首歌手填了纯文本歌词，并打开了「写入歌词到 iTunes：自动写入」（`WriteToiTunesAutomatically`，默认关）。播放时 LyricsX 搜到歌词，`writeToiTunes(overwrite: true)` 覆盖原文，原文不可恢复。
- **能复现吗**: 能，确定性路径。只要求用户开了自动写入、并且「音乐」里有 LyricsX 读不懂的歌词。
- **新的还是旧的**: 上游 2017 年就是这样（`74ee2665`、`17e3c854`），master 上有。
- **值不值得修**: 建议修。只影响主动开了自动写入的用户，但后果是丢掉用户自己的数据。仓库里 issue #21「如何撤销所有写入到iTunes的歌词」至今开着。
- **以前修过吗**: 没修过。`addd843a` 把它记成已知问题（[把歌词写进「音乐」](../../Internal/MusicLyricsWriting.md#已知问题自动写入会覆盖用户原有的歌词)）。**已裁决清单 2026-10-27「自动写入会覆盖『音乐』里原有的歌词」暂缓的理由是「1.9.0 正式版之后处理」，1.9.0 已于 11-11 发布，这条裁决的理由已经失效。** 那份文档写了修法：自动写入只写空字段，或者只覆盖 LyricsX 自己写过的文本。
- **同类实例**: 严重 bug 第 9 条（同一调用点可能写进下一首），建议一起修。

### 2. 搜索面板为已经不在播放的歌保存歌词，会删掉那首歌的手选记录

- **位置**: `LyricsX/Search/SearchLyricsViewController.swift:180-199` → `LyricsX/Component/AppController.swift:1561`（`rememberLyricsSelection`）→ `LyricsXPackage/Sources/LyricsXFoundation/LyricsSelectionOverrideTable.swift:72-73`
- **判定**: CONFIRMED
- **失败场景**: 歌 A 带内嵌歌词，「读取音轨旁边的歌词」开着，播放器是脚本版「音乐」。用户在搜索面板为 A 搜歌词，期间「音乐」切到了 B（B 没有内嵌歌词，旁边也没有歌词文件）。用户点「使用」后，`rememberLyricsSelection` 用 A 的 `MusicTrack` 做本地查找，但 `MusicTrack.lyrics` 是经 `originalTrack` 现场读的。`originalTrack` 是 `app.currentTrack` 返回的引用、没有 `get`（`MusicPlayer` 的 `LXMusicTrack.m:139` 被注释掉），所以读到的是 B 的内嵌歌词（nil）。查找随后命中刚为 A 存下的歌词库文件，判断不需要覆盖条目，就把 A 的条目删了。下次播放 A，内嵌歌词把用户的手选顶掉。
- **能复现吗**: 能。前提：开着「读取音轨旁边的歌词」、用脚本版「音乐」，并在面板打开期间切歌。
- **新的还是旧的**: 本轮改动集新增。`8f0cdc81`（2026-11-18，「remember every hand pick, the embedded lyrics included」）让面板的「使用 / 保存」走 `rememberLyricsSelection`，之前的 `save(_:forTrackNoLongerPlaying:)` 不碰覆盖表。master 上没有，还没发布。
- **值不值得修**: 建议修，在下次发版前。手选被静默撤销，正是 0001 提案的覆盖表要防的事。
- **以前修过吗**: 没有。覆盖表的来历见[歌词候选池](../../Internal/LyricsCandidatePool.md)。修法：曲目已不在播放时不做现场查找，或者在 `MusicTrack` 创建时就缓存 `lyrics` 和 `fileURL`，和 `title`、`artist` 一样。
- **同类实例**: `AppController.swift:465`（`removeRejectedLyricsFromMusic` 现场读 `track.lyrics`）（未复核）。

### 3. 手动选歌词的四个入口在主线程上同步等「音乐」回 Apple Event

- **位置**: `LyricsX/Component/AppController.swift:1561`（`rememberLyricsSelection` 同步跑 `automaticLocalLookup`）、`:1504`（读 `track.lyrics`）、`LyricsX/Utility/Extension.swift:35`
- **判定**: CONFIRMED
- **失败场景**: 「读取音轨旁边的歌词」开着（默认关），「音乐」正忙或无响应（同步资料库、开着模态对话框）。这时用户在搜索面板点「使用」、按「下一条候选」、在「本地歌词」菜单里选一项或导入歌词，主线程同步等 ScriptingBridge 的 Apple Event，app 转彩球，直到「音乐」回应或 Apple Event 超时。同一文件里 `localLyricsChoices` 的注释就要求「call it off the main thread」，菜单那一路也确实放到了后台。
- **能复现吗**: 调用线程与 Apple Event 都从代码确认。卡顿时长取决于「音乐」无响应多久，没有实测。
- **新的还是旧的**: 本轮改动集新增，由 `8f0cdc81`（2026-11-18）引入。之前的 `5613bb91` 只写覆盖表、不做查找。master 上没有。
- **值不值得修**: 建议修，和第 2 条一起改：查找挪到后台队列，或者复用菜单已经在后台读到的结果。
- **以前修过吗**: 没有。
- **同类实例**: `LyricsX/Controller/LocalLyricsMenuController.swift:79` 和 `currentLyrics` 的 didSet（`AppController.swift:38`）在主线程经 `performOnLyricsDisplayQueue` 同步等歌词队列，而队列上的 `currentTrackChanged` 可能正在发同一个 Apple Event（复核判为 PLAUSIBLE，根因相同，修法不同：别让主线程 `sync` 进一个会阻塞的队列）。

### 4. 歌词库的文件名不限长度，超长歌名的歌词存不进去

- **位置**: `LyricsXPackage/Sources/LyricsXFoundation/LyricsStoragePolicy.swift:211`、`:284-286`
- **判定**: CONFIRMED
- **失败场景**: 「歌名 - 歌手.lrcx」超过 255 个 UTF-16 单元（修复时实测更正：原先写的「255 字节、约 85 个中日文字」不对）时，`persist()` 写文件得到 ENAMETOOLONG，被 catch 后返回 false。这首歌每次播放都重新搜索，用户手选的歌词重启后也找不回来。
- **能复现吗**: 能，确定性路径，只需要一个足够长的歌名。
- **新的还是旧的**: 现在的写法来自 `301eff52`（2026-07-22，「share LRCX destination and atomic writes」），master 上有。拼文件名的方式沿用自更早的代码。
- **值不值得修**: 建议修，改动小：按 UTF-8 字节截断，并在截断后加一段短哈希，避免重名。
- **以前修过吗**: 没有相关记录。
- **同类实例**: `LyricsX/Search/SearchLyricsViewController.swift:574`（把搜索结果拖出面板时，用 `fileName` 拼目标文件）（未复核）。

### 5. 自定义保存目录的书签一旦过期，歌词库静默换到默认目录

- **位置**: `LyricsX/Utility/Extension.swift:142-145`
- **判定**: CONFIRMED
- **失败场景**: 用户把自定义歌词目录移动、改名或换卷重新挂载后，书签解析成功但 `bookmarkDataIsStale` 为真。代码丢掉已经解析出的 URL 直接返回 nil，也不刷新书签、不打日志。存储随即走 `LyricsStoragePolicy.swift:190-191` 退回 `~/Music/LyricsX`：原目录里的歌词不再被读取，新歌词写到别处，拒绝歌词时也不再删原目录的文件。
- **能复现吗**: 代码路径是确定的；移动目录后 macOS 是否一定报 stale，需要实测一次。
- **新的还是旧的**: 上游 `f252d191`（2017-03）引入，master 上有。
- **值不值得修**: 建议修：stale 时照常用解析出的 URL，并重新生成书签存回去。
- **以前修过吗**: 没有。
- **同类实例**: 全仓只有这一处解析书签。

### 6. 每次换曲，状态菜单的偏移输入框都在后台线程上被改值

- **位置**: `LyricsX/Component/AppController.swift:33`、`:37`（`currentLyrics` 的 willSet/didSet 发 `lyricsOffset` 的 KVO）；`LyricsX/Component/AppDelegate.swift:121-125`（`lyricsOffsetTextField.bind(.value, to: controller, withKeyPath: #keyPath(AppController.lyricsOffset))`）
- **判定**: CONFIRMED（后台线程改 AppKit 控件这一点；崩溃是可能的后果，不是必然）
- **失败场景**: `currentTrackChanged` 经 `.receive(on: DispatchQueue.lyricsDisplay)` 在后台执行 `currentLyrics = nil`（`:533`），译文落地时也在后台给 `currentLyrics` 赋值（`:1087`）。KVO 同步通知 Cocoa binding，binding 不会转回主线程，于是在后台给 `NSTextField` 设值，和主线程绘制竞争。
- **能复现吗**: 能，每次换曲都会走到。打开 Main Thread Checker 跑 Debug 版就能看到报告。
- **新的还是旧的**: 手动 KVO 来自上游（2017），输入框的 binding 来自 `2360d14c`（2025-01-06），`3abbed13`（2026-11-14）改过这一行。master 上有。
- **值不值得修**: 建议修：KVO 通知改在主线程发，或者输入框改用主线程上的 Combine 订阅、不用 Cocoa binding。
- **以前修过吗**: 没有。已裁决清单里的「歌词偏移步进器在主线程上改屏幕上的歌词」是反方向（主线程写歌词），不是这一条。
- **同类实例**: `AppController` 里只有 `lyricsOffset` 这一处手动 KVO。

### 7. 偏好设置里的「Enable lyrics filter」开关不起作用

- **位置**: `LyricsX/Utility/Global.swift:211-212`（`lyricsFilterEnabled`、`lyricsSmartFilterEnabled`）、`LyricsX/Utility/Extension.swift:268-270`（`filtrate()`）
- **判定**: CONFIRMED
- **失败场景**: 用户在 Filter 页取消勾选「Enable lyrics filter」后，`filtrate()` 照样按关键字把行标成不显示。勾选框只经 storyboard 的 `values.LyricsFilterEnabled` 写进偏好，全仓没有代码读它。被过滤的行只是 `enabled = false`，`persist()` 写的文件里仍有全部行，所以不丢数据，但用户想看的行看不到。
- **能复现吗**: 能，确定性路径。
- **新的还是旧的**: 上游 `f4bad0b5`（2017-10-10，「update: lyrics filter」）删掉了 `filtrate()` 开头的 `guard defaults[.LyricsFilterEnabled]`，此后开关一直无效。master 上有。
- **值不值得修**: 建议修：要么把 guard 加回去，要么删掉开关和它的默认值，二选一要用户定。
- **以前修过吗**: 没有。`LyricsSmartFilterEnabled` 的默认值（`UserDefaults.plist:37`）同样无人读。
- **同类实例**: 主线程把 storyboard 与 xib 里所有 `values.<Key>` 绑定的偏好键逐个对照代码读取，只有 `LyricsFilterEnabled` 没人读。

### 8. Apple Music 与 Musixmatch 的账户凭据明文存在偏好设置里

- **位置**: `LyricsX/Utility/Global.swift:298`（`AppleMusicMediaUserToken`）、`:242`（`MusixmatchToken`）；`LyricsX/Preferences/PreferenceLabViewController.swift:733`、`:751`
- **判定**: CONFIRMED（属实，严重度低）
- **失败场景**: 两个 token 经 `UserDefaults.standard` 存在 `~/Library/Preferences/com.JH.LyricsX.plist`。app 没开沙盒，同一用户下任何进程都能读到，备份里也是明文。AI 翻译的 API key 则在钥匙串（`AITranslationService.swift:65`）。
- **能复现吗**: 能。
- **新的还是旧的**: `media-user-token` 来自 `b30cd9c5`（2026-06-29），Musixmatch token 更早，master 上都有。
- **值不值得修**: 建议修，优先级排在前几条之后：照 `AITranslationService` 的写法搬进钥匙串，并迁移已有的值。
- **以前修过吗**: **已裁决清单 2026-10-28「`media-user-token` 明文存在偏好设置里」暂缓的理由是「发版前不动」**，那一节规定「1.9.0 正式版发布之后，不能再以『发版前』为由跳过」。1.9.0 已发布，理由失效。Musixmatch token 是本轮新发现的同类。
- **同类实例**: 上面两处就是全部（`Global.swift` 里名字含 Token、Key、Password 的偏好键只有这两个账户凭据）。

## 严重 bug：待确认（PLAUSIBLE）

这几条的机制在代码里真实存在，但触发依赖时序或运行环境，还缺证据。

### 9. 切歌瞬间结束的自动搜索，可能把歌词写进下一首

- **位置**: `LyricsX/Component/AppController.swift:631-633`、`:437-443`
- **失败场景**: 歌 A 的搜索恰好在「音乐」切到 B 之后、歌词队列执行 `currentTrackChanged` 之前结束。`completion == .finished` 成立，`writeToiTunes` 拿 `currentLyrics`（仍是 A 的）写进 `track.originalTrack`。后者是「当前曲目」引用，已经指向 B，所以 A 的歌词被持久写进 B。
- **缺的证据**: 在 `writeToiTunes` 下断点、命中后切歌再继续，看 B 的歌词字段。
- **新旧 / 来历**: 写入调用点来自上游（2017）。`b2262cd1`（2026-10-27）加了 `completion == .finished` 的守卫，注释写着为了不「write over another track's」，但没堵住这个窗口。master 上有。
- **建议**: 和第 1 条一起修：写入前核对曲目 ID，SBObject 按 persistent ID 取，不用「当前曲目」。

### 10. 桌面歌词、Touch Bar 取行时下标可能越界

- **位置**: `LyricsX/Controller/KaraokeLyricsController.swift:195-203`；`LyricsX/TouchBar/TouchBarLyricsItem.swift:42`
- **失败场景**: 歌词队列先读到旧歌词 A，主线程（`lyricsReceived`，`AppController.swift:1255`）接着把 `currentLyrics` 换成更短的 B，歌词队列再拿 B 的行号去取 A 的行（或者反过来，Touch Bar 的 `combineLatest` 配成「B + A 的行号」），`lines[index]` 越界崩溃。
- **缺的证据**: 用 TSan 版跑「首个结果上屏后、更高优先级结果再替换它」。
- **新旧 / 来历**: 取下标的代码来自上游（2019–2020），主线程赋值 `currentLyrics` 是既有设计。已裁决清单 2026-11-21「`currentLyrics` 与候选池在两个线程上都被改 —— 不在这次修」写着：再出现相关崩溃时先用 TSan 看写的一方。这条就是那条设计的一个具体崩溃路径。
- **建议**: 先加越界保护（两处各一行，成本极低），根治等统一到一个 actor 的方案（PR #183）。

### 11. `SelectedPlayer` 的轮询定时器在两个线程上无锁替换

- **位置**: `LyricsX/Component/SelectedPlayer.swift:54-58`（`scheduleCanceller`）
- **失败场景**: `playbackStateWillChange` 会在 `playerUpdate` 队列（脚本播放器）和主线程（切换播放器、mediaremote-adapter 回调、拖动进度）上发出。两边同时进 `scheduleManualUpdate()`，同时 cancel 并给同一个引用赋值，可能过度释放崩溃，或留下两个并行的 1 秒轮询。
- **缺的证据**: TSan 加「播放中切换首选播放器」。
- **新旧 / 来历**: 定时器来自上游 `b56e53a2`（2020-11）。`c738a2ee`（2026-11-18，#222）让暂停时也保持轮询，sink 对每个非停止状态都会调用它，调用比以前更频繁。复核更正：`manualUpdateInterval` 的 didSet 这一路是死的，全仓没有写它的地方。
- **建议**: 把 `scheduleManualUpdate` 收到同一个队列上执行。

### 12. 搜索面板的候选不算分就进候选池，之后上屏可能重现 11-21 的崩溃

- **位置**: `LyricsX/Search/SearchLyricsViewController.swift:459-462` → `AppController.adoptLyricsCandidates` → `applyUserPickedCandidate`
- **失败场景**: 面板收到的结果只做了 `filtrate()` 和 `recognizeLanguage()`，没调 `cacheQualityBeforeDisplay()`。主路径「使用」在上屏前补算了分（`:206`），排序和 Score 列也会在主线程顺带算分。但如果某条候选从没被比较过、也没被 Score 列显示过，又经 `adoptLyricsCandidates` 进池、再被「下一条候选」上屏，`Lyrics.quality` 第一次被读时就会在主线程写 `metadata`，和歌词队列上的读竞争。这正是 11-21「本地歌词」崩溃的机制。
- **缺的证据**: 照[候选池实现说明](../../Internal/LyricsCandidatePool.md)「并发」一节的 TSan 回路，走一遍「搜索面板 → 下一条候选」。
- **新旧 / 来历**: `adoptLyricsCandidates` 来自 `5613bb91`（2026-08-11），`8f0cdc81`（11-18）改过；`cacheQualityBeforeDisplay()` 的规则由 `99a9ef6f`（11-21）定下，这一入口没覆盖到。
- **建议**: 修。顺手把 `AppController` 里 4 处相同的「假名注音 → 过滤 → 识别语言 → 算分」收成一个方法（`AppController.swift:1225`、`:1587`、`:1605`、`:1958`）。面板那份把算分推迟到 apply，合并时要保留这个差别。

### 13. 自定义保存目录下，歌词库文件可能一直读不到

- **位置**: `LyricsX/Component/AppController.swift:1198`、`:1524`、`:1720`（把拼接出的子文件 URL 当作 security-scoped URL 传入）；`:1573`（`loadLyrics` 在 `startAccessingSecurityScopedResource()` 失败时返回 nil）
- **判定**: PLAUSIBLE（补漏发现，主线程复核，**没有独立复核**）。修复时用探针实测，判为**误报**，见上文「修复状态」
- **失败场景**: 写入与读手选文件用的是书签解析出的目录 URL，这三处读歌词库用的却是子文件 URL。子 URL 不带 security scope 时，`startAccessingSecurityScopedResource()` 返回 false，`loadLyrics` 随即返回 nil。结果是：选了自定义目录的用户，自动查找、搜不到时的兜底和「本地歌词」菜单都读不到库里的文件，每次播放都重新搜索；新结果写盘时会覆盖同名的手选歌词文件。
- **缺的证据**: 在自定义目录下播一首已经存过歌词的歌，看它是否重新搜索。app 没开沙盒，非沙盒进程里这个调用对子 URL 返回什么要实测。
- **新旧 / 来历**: `63a585bd`（2026-08-11，绕过歌词库缓存的开关）引入，`2ff05a0f`（11-18，#217）照抄到菜单；master 上有。
- **建议**: 先实测；成立的话三处都改传目录 URL。

## 规则

### 新增违规（2026-11-01 以来）

| 规则 | 位置 | 说明 |
|------|------|------|
| 全局指令「编码风格」：用 `@Loggable` + `#log` 写日志，不手写日志 API | `LyricsX/Component/ArtworkSimilarityScorer.swift:129` | `9ea61a11`（2026-11-15）新增一处 `NSLog`，这个文件也没有 `@Loggable` |
| 全局指令「文档维护」：文档与代码同批次落地 | `AGENTS.md:9`、`:38-44`、`:52`、`:62` | 给 Codex 的指令和 `CLAUDE.md`、代码都对不上：写着 macOS 11+（实际 12）、SwiftLint 配置和 `SwiftLint` target（`2adf685` 已删）、`LyricsXFoundationTests` 是空 target（实际三个套件）、`LyricsXFoundation` 是薄封装（实际约 5,000 行）。11-30 那次只同步了构建命令。Codex 照它做会跑不存在的 lint、不跑测试，也不知道「不往 pbxproj 加设置」等规则 |
| 同上 | `CLAUDE.md:557-558`、`AGENTS.md:59-60` | 依赖写成「LyricsKit (…, branch: main)」「MusicPlayer (…, branch: master)」，和 `LyricsXPackage/Package.swift:81`、`:92` 的 `exact: "1.13.0"` / `exact: "1.12.0"` 矛盾，也和 `CLAUDE.md` 自己的发版一节矛盾 |

### 存量计数

首次体检，没有上一轮可比，计数见[账本](README.md#规则检查式)。值得一提的存量：

| 规则 | 模块 | 本轮 |
|------|------|------|
| 不手写日志 API | `Component` 4、`Search` 5（`SearchLyricsViewController.swift:628-653` 一组调试用 `NSLog`）、`Utility` 1、`LyricsXHelper` 2 | 12 |
| 泛型参数不用单字母 | `Utility/CXExtensions` 20（都在死代码里）、`AppDelegate.swift:597/601/607` 3 | 23 |
| 构建设置不写回 pbxproj | 项目级 Debug / Release 的 `DEVELOPMENT_TEAM`（`bc47dc95`，2026-06-28，Xcode 签名界面写回的）；工作树里又多了一处 | 2 |

## 代码异味与层次

### `AppController` 一个类型约 2,000 行、承担七八种职责

- **位置**: `LyricsX/Component/AppController.swift`（主体 `:26-1927`）
- **问题**: 搜索调度、候选池（`:1261-1460`）、本地歌词查找（`:1491`、`:1698`）、写回「音乐」（`:434-520`）、AI 与系统翻译（`:713-1131`，`startLyricsTranslation` 一个函数约 217 行）、封面加分（`:1628-1680`）、小组件数据桥（`:1767-1927`）都在一个类型里。`currentTrackChanged`（`:522`）一个函数约 125 行，串起十来个步骤。
- **代价**: 本轮 13 条严重 bug 里有 7 条落在这个文件（第 1、2、3、6、9、12、13 条）。每个新功能都往这里加，都要碰 `currentLyrics` 的线程约定，而 app target 没有测试，这些逻辑全都测不到。
- **更简单的形状**: 拆出 `LyricsTranslationCoordinator`、`LocalLyricsLookup`、`WidgetSnapshotWriter`。纯逻辑下沉到 `LyricsXFoundation` 才能测，`AppController` 只管 `currentLyrics` 和候选池。
- **四问**: 事实已复核（CONFIRMED）；上游起就是中心类，近三个月翻译、本地歌词、小组件桥陆续加进来；值得在拆分 `LyricsXFoundation` 的草案之后单独立项；以前没拆过。

### 生效偏移的「哪些来源变了要重画」在四个订阅方各拼一份

- **位置**: `AppController.swift:155-157`、`LyricsX/Controller/MenuBarLyricsController.swift:197`、`:205-207`、`LyricsX/Controller/KaraokeLyricsController.swift:48-50`、`:128`、`LyricsX/Search/SearchLyricsViewController.swift:253-255`
- **问题**: 生效偏移 = 歌词自带 + 全局 + 按播放设备（`Extension.swift:280` 的 `adjustedOffset`）。四处订阅的组合各不相同：有的走 `lyricsOffset` 的 KVO，有的把全局偏移混在显示偏好键表里，搜索面板不含歌词自带偏移。
- **代价**: 再加一种偏移要找齐四处，漏一处那个显示就不跟着动。0029（按播放器与输出设备的偏移）就是逐处补的。
- **更简单的形状**: `AppController` 暴露一个 `effectiveLyricsOffsetDidChange` publisher 统一合并三种来源，各显示层只订阅它。
- **四问**: CONFIRMED；随 0029（2026-11）变成三种来源；值得在下次碰偏移时顺手做；没修过。

### 「哪些设置变了要重建歌词源组」分在两处

- **位置**: `AppController.swift:174-185` 对比 `LyricsX/Preferences/PreferenceSourceViewController.swift:99-101`、`LyricsX/Preferences/PreferenceLabViewController.swift:734/738`、`:751/753`、`:761/763`、`:771/773`
- **问题**: 一部分键由 `AppController` 自己订阅，另一部分（`disabledLyricsSources`、两个 token、店面、语言）靠视图控制器写完设置后手动调 `updateLyricsManager()`。
- **代价**: 目前每个键只有一个写入方，还没有实际漏掉的路径。以后从别处写这些设置（导入导出、迁移）时，歌词源组不会重建。
- **更简单的形状**: `AppController` 订阅全部相关键，视图控制器只写设置。
- **四问**: CONFIRMED；0031（2026-11-20）新增的 `disabledLyricsSources` 延续了手动调用的写法；**建议暂不修**（见下文）；没修过。

### AI 翻译状态以本地化字符串存进 `UserDefaults`，当界面消息通道用

- **位置**: `LyricsX/Utility/Global.swift:235`（`AILyricsTranslationStatus`）；`AppController.swift:752-1111` 十几处写入；实验室页 `:717` 写、`:722` 读、`:138-141` 靠 `UserDefaults.didChangeNotification` 刷新
- **问题**: 状态能从 `AppController` 推导，却另存一份进持久化存储，而且存的是已经本地化的字符串。启动时没人清它。
- **代价**: 重启或切换界面语言后，实验室页显示上次运行、旧语言的状态；每写一次都会经 `didChangeNotification` 唤醒所有监听偏好的地方。
- **更简单的形状**: `AppController` 上放一个 `@Published` 状态枚举，由界面本地化。
- **四问**: CONFIRMED；`52fb9a22` 等（2026-10-20）引入；值得在拆 `AppController` 时一起改；没修过。

## 重复代码

本轮没有达到门槛（约 20 行以上近乎相同、或已有共享实现又写一份）的重复。两条低于门槛的记在这里：

- `AppController` 里 4 处「假名注音 → 过滤 → 识别语言 → 算分」的预处理，各 4 行左右，合并方式写在严重 bug 第 12 条。
- 从右到左文字不显示进度的判断，`LyricsX/View/ScrollLyricsView.swift:563` 与 `LyricsXFoundation/MenuBarMarqueeLabel.swift:398-400` 各写一份，几行而已。改 RTL 规则时要记得两处一起改。

`automaticLocalLookup` 与 `localLyricsChoices` 的查找顺序相同，复核认定用途不同、门控差异是有意的（`AppController.swift:1735-1737` 的注释），不算重复。

## 死代码

### `CXExtensions` 里六个没人用的 Combine 工具（约 755 行）

- **位置**: `LyricsX/Utility/CXExtensions/AnyScheduler.swift`、`Blocking.swift`（含 `:174` 的 `#if false`）、`WeakAssign.swift`、`SelfRetainedCancellable.swift`、`DelayedAutoCancellable.swift`、`IgnoreError.swift`
- **判定依据**: `CXExtensions/` 之外零引用。复核在 LyricsX、LyricsKit、MusicPlayer 三个仓库里搜过类型名、方法名（`.blocking()`、`cancel(after:)`、`ignoreError()`）与 `assign(to:…weaklyOn`；满屏的 `weaklyOn:` 都是 `Invoke.swift` 的 `.invoke(_:weaklyOn:)`。`Invoke.swift`、`Signal.swift` 不引用它们，pbxproj 和测试 target 里也没有。
- **四问**: CONFIRMED；上游遗留；建议删，顺带消掉 20 处单字母泛型参数计数；已裁决清单 2026-10-27 只裁了它们的计算错误「不修」，并写了「更省事的做法是直接删掉」。

### `Global.swift` 里一批没人读的常量与偏好键

- **位置**: `LyricsX/Utility/Global.swift:9`（`masReviewPeriodLimit`）、`:43`（`defaultNC`）、`:47`（`isInSandbox`）、`:71`（`CAMediaTimingFunction.mystery`）、`:83-85`（三行注释掉的 identifier）、`:95`（`SceneIdentifier.desktopLyricsWindow`）、`:102`（`notifiedUpdateVersion`）、`:193`（`lyricsWindowFontNameFallback`）、`:254`（`appleMusicLyricsBackgroundMode`）；`LyricsX/Supporting Files/UserDefaults.plist:19`、`:21`（`DesktopLyricsInsetBottomEnabled` / `DesktopLyricsInsetBottom`）
- **判定依据**: 逐个搜了标识符和原始键字符串，范围是三个仓库的 Swift、storyboard、plist，都只命中定义处。
- **四问**: CONFIRMED；多为上游遗留，`appleMusicLyricsBackgroundMode` 是 `c2dbdf28` 重写面板后留下的；建议删；没修过。

### `Observation.swift` 与 `Lyrics+Language.swift` 里没人调用的工具

- **位置**: `LyricsX/Utility/Observation.swift:39`（`postNotification`）、`:58`（`observeObject(_:keyPath:...)`）；`LyricsX/Component/Lyrics+Language.swift:5`（`fileprivate var mostFrequentElement`）
- **判定依据**: `rg -w` 只命中定义；不是 `@objc`，storyboard 里也没有。
- **四问**: CONFIRMED；上游遗留；建议删；没修过。

### `KaraokeLabel` 里没人调用的方法与注释掉的旧实现

- **位置**: `LyricsX/View/KaraokeLabel.swift:374`（`resumeProgressAnimation()`）、`:185-198`（旧的 `ctFrame`，14 行）、`:237-246`（旧的 NSImage 绘制，10 行）
- **判定依据**: `resumeProgressAnimation` 只命中定义，没标 `@objc`；另两段是整段注释。
- **四问**: CONFIRMED；旧 `ctFrame` 不看尺寸变化，正是 #215 修掉的问题，留着容易被人照抄回去；建议删；没修过。

### 低于部署目标的版本判断，另一侧永远走不到

- **位置**: `LyricsX/Preferences/PreferenceLabViewController.swift:113`（`#available(macOS 12, *)` 的 `else`，带一条需要翻译的 tooltip）、`:792`、`:802`；`AppController.swift:300`、`:312`；`LyricsX/Preferences/NowPlayingApplicationListViewController.swift:29`、`:218`；`LyricsX/LyricsHUD/LyricsHUDViewController.swift:146`、`:160`；`AppDelegate.swift:282`
- **判定依据**: app target 与 `LyricsXFoundation` 的部署目标都是 macOS 12（`Config/LyricsX/LyricsX.xcconfig:11`、`Package.swift:57`），这些判断都 ≤ 12。
- **四问**: CONFIRMED；前三处在改动集里（实验室页的改动），其余是部署目标从 11 提到 12 时留下的；建议删，Lab 页那条 tooltip 的译文也可以一起去掉；没修过。

### LyricsX scheme 的 archive 后置脚本还是上游作者的公证流程

- **位置**: `LyricsX.xcodeproj/xcshareddata/xcschemes/LyricsX.xcscheme:93-110`；`CLAUDE.md`「Build Commands」的「Archive (triggers post-archive export + notarization script)」
- **判定依据**: 脚本做的是 `rm -rf $PROJECT_DIR/Product`、`xcodebuild -exportArchive`、`xcrun altool --notarize-app --primary-bundle-id "ddddxxx.lyricsx" --username "dengxiang2010@gmail.com"`、`open`。`Release.zsh:7` 用的就是这个 scheme，所以每次发版的 archive 都会多导出一次，并跑一次必然失败的 `altool` 公证（Apple 已停用 altool 公证；输出被重定向到 `/tmp/post_archive_log.txt`，所以构建不失败）。导出目录 `Product/` 已被忽略，和 AppRelease 的 `build/AppRelease/` 不冲突。
- **四问**: CONFIRMED；上游遗留，发版改用 AppRelease（11-14）后失去作用；建议删掉 PostAction，并更正 `CLAUDE.md` 那句注释；没修过。

## 建议不修（用户确认后登记进已裁决清单）

用户已同意，两条都已登记进[已裁决清单](../../ReviewDecisions.md#2026-12-04--首次代码库体检)。严重 bug 1–13 条全部定为要修，其中 10–13 条先实测。

| 发现 | 理由 | 重新判断的条件 |
|------|------|---------------|
| pbxproj 项目级 Debug / Release 写着 `DEVELOPMENT_TEAM = D5Q73692VW` | 值与 `Config/Shared.xcconfig:17` 相同；是 Xcode 的签名界面写回的，删了下次在 Xcode 里动签名或 capability 又会写回来 | 要换开发团队时，或者两处值不一致时 |
| 「哪些设置变了要重建歌词源组」分在 `AppController` 与视图控制器 | 每个键目前只有一个写入方，没有实际漏掉的路径 | 出现第二个写这些设置的入口时（导入导出、偏好迁移） |

## 下一轮

- **轮转**: `AppleMusicLyricsPanel`（12,105 行，本轮只审了改动集里的 10 个文件），加上发版工具（`Release.zsh`、`Scripts/`、`.github/workflows/`）、`LyricsXFoundationTests`、`LyricsXWidgetSharedTests`、`MenuBarLyricsTests` 与两个探针支持 target，约 2 万行。
- **再下一轮**: `AppleMusicLyricsPanelTests`（7,599 行）。
- **本轮没覆盖到**: 所有测试 target 的深审；storyboard 与 xib 只在排除死代码时搜过，没有审它们的接线。
