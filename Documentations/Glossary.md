# LyricsX 术语表

收录本项目自造词、内部代号，以及通用术语在本项目里的特定含义。
语言与框架的通用术语（Swift 的 `optional`、AppKit 的 `NSView`）不收 —— 收进来只会稀释。

一个术语只登记一处；跨项目通用的术语登记在全局术语表，这里链过去即可。

## 候选池（candidate pool）

一首歌的全部可用歌词结果，按质量排序后留在内存里的那份名单
（`LyricsSearchCoordinator.candidatePool`）。

**要点在于「全部」**：在此之前，自动搜索只保留优先级最高的那一条，落败结果当场丢弃。
候选池是「切换到下一条歌词」这个功能的前提。

- 由 `PriorityOrderedCandidatePool` 实现，排序规则与手动搜索面板的结果列表**完全一致**
  （同一个 `lyricsHasHigherPriority`）。
- 生命周期绑定单曲：切歌即清空。不持久化。
- 详见 [歌词候选池](Internal/LyricsCandidatePool.md)。

## 钉住（pinned）

用户手动选定某条候选之后的状态（`selectionIsPinned`）：后续到达的搜索结果
**仍然进入候选池**，但**不再自动替换屏幕上的歌词**。

不要读成「锁定歌词不可改」—— 用户按快捷键还能继续往下切，钉住挡的只是**自动**替换。
没有它的话，用户切走两秒后一条高分结果到达就会把屏幕拽回去。

## 补充搜索（replenish search）

候选池里没有别的候选时，由「下一条歌词」快捷键**当场发起**的一次搜索。

存在的理由：歌词命中本地缓存时，`currentTrackChanged` 会直接返回、从不搜索，
所以这类歌曲的候选池天然是空的（重启后播老歌就是这个情况）。
没有补充搜索的话，快捷键对它们永远只能回答「没有其他候选」。

## 覆盖表（selection override table）

`LyricsSelectionOverrideTable`：记录「用户为某首歌亲手选定了哪份本地歌词」的一张
`track id → 文件路径或内嵌歌词` 表，存在偏好设置里。播放器不给曲目标识时，track id 由歌名、歌手和专辑拼成。

它解决的是顺序问题而非存储问题：自动加载依次查内嵌歌词、音轨旁边的文件、保存目录，
而用户选定的那条写在保存目录（最末），下次播放会被前两者压过；开关关着时内嵌歌词则根本不会被读到。
表里的条目把那一份歌词提到查找顺序最前，**且不改写用户自己的任何文件**。每一种亲手选歌词的方式
都经 `LyricsPlaybackCoordinator.rememberLyricsSelection`（委托 `LyricsLibraryRepository.rememberSelection`）更新它，细节见
[歌词候选池](Internal/LyricsCandidatePool.md)。

## 写入记录（music lyrics write record）

LyricsX 按曲目记下的、它写进「音乐」歌词字段的内容指纹（`MusicLyricsWriteRecord`，存在偏好
`LyricsWrittenToMusic`），跨启动保留。自动写入靠它分辨字段里是自己写的还是用户的：只写空字段或覆盖
记录里那份；否掉歌词时也靠它认出以前启动写进去的那份。不要和覆盖表混淆 —— 覆盖表记的是用户手选了
哪份本地歌词，写入记录记的是 LyricsX 往「音乐」里写了什么。详见[把歌词写进「音乐」](Internal/MusicLyricsWriting.md)。

## Route B / name recovery

Apple Music 曲目本地化名恢复：先拿到曲目的原文（母语）名，再用它重新搜索。
这类结果比直连各歌词源慢，因此在优先级窗口之外**豁免**丢弃规则
（`lyrics.isFromSearchPlugin` 为真的那些）。

## 优先级窗口（priority window）

首条歌词到达后的一段时间（`lyricsPriorityWindow`，默认 5 秒），窗口内允许更高优先级的
结果替换已上屏的那条，窗口外则不再替换。例外是补上缺的逐字时间：30 秒内还可以换一次。

**只影响上不上屏，不影响进不进候选池** —— 窗口外到达的结果同样是合法候选，
只是不该在用户已经开始读歌词之后突然把屏幕换掉。这类结果带 `arrivedAfterPriorityWindow`
标记，两个判断点（正常上屏、封面加分后的重新比较）都要看它。

「能不能上屏」的完整判定 —— 钉住、迟到、Route B 分层、质量比较 —— 集中在
`LyricsDisplayEligibilityPolicy`。改上屏规则请改那里，不要在 `LyricsSearchCoordinator` 里另开分支。

## 歌词库缓存（lyrics library cache）

LyricsX **自己**保存歌词的那个目录（默认 `~/Music/LyricsX/`，或用户自定义路径）里的文件。

**「缓存」只指这一层，且只指其中没有[手选标记](#手选标记user-pick-mark)的那些。**
内嵌歌词和 beside-track 歌词同样是本地文件，但它们是**用户的**资产，不是缓存；
库里带手选标记的文件也不是缓存，它是用户的**决定**，只是恰好存在同一个目录里。
这条分界正是 `IgnoreCachedLyricsLibrary` 开关的作用范围
（详见 [绕过歌词库缓存](Internal/LyricsLibraryCacheBypass.md)）。

缓存命中会让 `currentTrackChanged` 直接返回、一次网络请求都不发，所以库里存错的文件
**永远不会自我修复**。

## 手选标记（user-pick mark）

写在 `.lrcx` 文件里的一行 `[lxpick:<来源>]`，表示这份歌词是用户**手动应用**的，
而不是自动搜索自己存下的。四个入口会打它：搜索面板「使用歌词」、快捷键切换候选、
拖入/粘贴导入、手动编辑（分别记 `search-panel` / `next-candidate` / `import` / `edit`）。

- **判断只看标签在不在，不看取值** —— 取值只为排查时看一眼来路；未来版本写下的陌生取值
  同样算数，因为它照样出自某个人的动作。
- **标记跟着文件走**，不存偏好设置：换设备、恢复备份、手动整理歌词库都不丢，也没有条数上限。
  这正是它与[覆盖表](#覆盖表selection-override-table)的分工 —— 覆盖表解决查找**顺序**，
  标记解决**归属**。
- 旧文件没有标记，一律按自动缓存处理，不做迁移。
- 定义在 `LyricsPolicies/LyricsUserPickMark.swift`（`Lyrics.isUserPicked`、
  `markAsUserPicked(origin:)`）。

## 分数桶（quality bucket）

把匹配分数量化到固定网格后的整数：`floor(分数 / 同分容差)`。

「分数优先，同分再按歌词源」这一模式用它判定「同分」——**不是**比较分差。理由是分差比较
（`abs(a − b) < 容差`）不满足传递性，而非传递的比较会让「自动匹配的冠军」和「搜索面板第一条」
对不上。分桶把比较退化成两个整数的字典序，传递性由构造保证。详见
[歌词候选的排序](Internal/LyricsSourceOrdering.md)。

## 同分容差（quality tolerance）

分数桶的宽度，固定 **0.02**，不可配置（`LyricsSourceOrderingPolicy.qualityTolerance`）。

取值依据是分数本身的量级：时长差 5 秒约造成 0.019 的分差、差 3 秒只有 0.007，而「有无翻译」
是 0.05。0.02 恰好吸收时长抖动，又保留翻译与逐字歌词这两档加分的区分度。

**保证是「分差严格大于容差时分数一定说了算」，不是「≥」** —— 浮点加法会让名义上差一个容差的
两个分数实际间隔略小于容差，从而落进同一个桶。

## beside-track 歌词

放在音频文件同目录、同主文件名的 `.lrc` / `.lrcx`。**默认只读**：视为用户自有资产，
除非显式开启 `WriteBackToLyricsBesideTrack`，否则 LyricsX 不写回。

## 截图副本（replicant）

AppKit 为状态栏条目在后台维护的静态快照（`ActiveSnapshot` / `InactiveSnapshot`）。macOS 26 起，`NSSceneStatusItem`
采用双轨呈现：活跃屏幕的菜单栏实际直接由 WindowServer GPU 合成 App 的 `NSStatusBarWindow.contentView` 所绑定的实时
`CAContext`（`primaryPresentation`），而截图副本用于非活跃屏幕与切换过渡态（状态栏窗口号是 2³²，本身不在屏幕上）。

`NSStatusBarWindow` 监听子视图的 `NSViewNeedsDisplayInRectNotification` 与几何变化通知，**不监听 `CALayer` 属性变化**。
只要条目内视图触发 `needsDisplay` 或几何变化，AppKit 就会调度 `_updateReplicantsUnlessMenuIsTracking:`，对后台每个副本翻转外观、
执行 `cacheDisplay(in:to:)` 并做 CPU 阴影模糊。因此高频动画（滚动、卡拉OK进度）必须通过纯 `CALayer` 更新、避免触发 `needsDisplay`，
而会对外观切换做出反应的视图（`NSTextField`）甚至能让副本截图停不下来。
详见[菜单栏歌词的绘制](Internal/MenuBarLyricsRendering.md)。

## 显示语言与目标语言（display language / target language）

设置窗口「翻译」页（经典样式在「实验室」页的翻译盒子里）上两个容易混的语言设置：

- **显示语言**（`PreferredLyricsTranslationLanguage`）：歌词带着几种译文时，桌面歌词、歌词窗口、Apple Music 面板、
  小组件和 iTunes 导出显示哪一种，由 `Lyrics.displayTranslation(for:)` 一处决定。留空就取覆盖行数最多的那种。
  和翻译开没开、用哪个引擎无关。
- **目标语言**（存储名 `AILyricsTranslationTargetLanguage`，代码里的键叫 `lyricsTranslationTargetLanguage`）：
  翻译引擎把缺译文的行**翻成**哪种语言，两个引擎共用，和引擎在同一页设置，留空即 zh-Hans。存储名沿用只有 AI 翻译的时候，
  改名会丢掉已存的值。

两者故意分开：目标语言只要填过就会写入，哪怕用户从没打开过翻译。拿它决定显示的话，只填过一次的人，歌词就换了
一种译文显示。详见 [AI 翻译的提案](Evolutions/0020-ai-lyrics-translation.md)。

## 翻译引擎（translation engine）

设置窗口「翻译」页里「Translation」下拉框选的东西，`LyricsTranslationEngine`：关、**系统翻译**（`system`，用系统的
Translation 框架在本机翻译，要求 macOS 26，只用已下载的语言）、**AI 翻译**（`ai`，发给 OpenAI 兼容端点）。
同一时刻只有一个引擎在跑。存在设置模型的 `translation.lyricsTranslationEngine` 里；从 `UserDefaults` 迁移设置时，
还没选过引擎的人按旧的 AI 开关（`AILyricsTranslationEnabled`）定下引擎。此后不再写回这个开关，降级回旧版本时
看到的是升级前的开关。详见[系统翻译的提案](Evolutions/0021-system-lyrics-translation.md)与[设置的存储](Internal/SettingsStorage.md)。

## 正则引擎（pattern engine）

LyricsKit 读歌词文本用哪一套正则（`LyricsPatternEngine`）：`regexBuilder` 是默认，即 RegexBuilder 写的模式；
`legacy` 是改写前的 `NSRegularExpression` 模式，只在带上改写的第一个版本里保留，由 user defaults 键
`LyricsKitPatternEngine` 选中。详见 [读歌词文本的正则](Internal/LyricsTextPatterns.md)。

- 不要和「翻译引擎」混淆，也不是系统里实际执行 Swift 正则的 `_StringProcessing`（文档里称「系统的正则引擎」）。
- 下一版删掉 `legacy` 时，这一条一起删。

## 封面指纹（artwork fingerprint）

判断两张图是不是同一张封面用的签名，`ArtworkFingerprint`：一个 64 位的 dHash（把图分成 9×8 格、比较相邻格子的亮度），
加一个平均色。每格取的是那一块的平均亮度，所以同一张封面不论 1000 像素还是 100 像素的缩略图，指纹都几乎一样。
两处用它：「歌词源」设置页的「封面相似的歌词加分」给封面和正在播放的歌一致的歌词加分；歌词面板的高清封面在换上之前，
先用它确认联网找到的大图和播放器给的小图是同一张。判定规则（相差几位算同一张、什么时候还要比颜色）在
`ArtworkFingerprintComparison`。详见[网易云高清封面的提案](Evolutions/0028-netease-panel-artwork.md)。

## 播放路由（playback route）

正在播放的 App 与系统默认输出设备这一对，`PlaybackRoute`：播放器按 bundle ID 认，设备按
`AudioOutputDevice.persistentIdentifier` 认，也就是设备的 UID，只有 AirPlay 例外，所有 AirPlay 输出共用 `transport.airplay`
（AirPlay 设备的 UID 每次连接都换）。「通用」页全局偏移旁的按钮打开的表单，按播放路由各存一个歌词偏移，
叠加在歌词自带的偏移和全局偏移之上。不是 AVFoundation 的 audio route，那里只有输出端口，不含播放器。
详见[按播放器与输出设备的歌词偏移](Internal/PlaybackRouteLyricsOffset.md)。

## 设置快照（settings snapshot）

设置模型 `Settings` 的一份纯值拷贝，`SettingsSnapshot`，放在加锁的 `SettingsSnapshotReader` 里，经 `@Dependency(\.settingsSnapshot)` 取用。
主线程以外读偏好只能读它；写偏好只能在主线程经 `@Dependency(\.settings)` 写模型，写入一返回快照就已是新值。

- 不要和 `Settings` 本身混淆：模型隔离在主线程，快照任何队列都能读、但不能写。
- 不要和桌面小组件的快照（`WidgetDataStore` 存进 App Group 的那份）混淆，那是给小组件看的当前歌词与播放状态。
- 详见[设置的存储](Internal/SettingsStorage.md)。
