# 面板高清封面

Apple Music 风格歌词面板的封面，什么时候会被一张联网找来的高清图顶掉，以及为什么这条链路
长成现在这样。设计与取舍见提案
[歌词面板封面改用联网取到的高清图](../Evolutions/0015-high-resolution-panel-artwork.md)，网易云曲库与指纹的修正见
[网易云的歌在歌词面板上也换上高清封面](../Evolutions/0028-netease-panel-artwork.md)。

## 一句话

播放器给的封面（系统 Now Playing 常见 300–600 px，网易云音乐只给 100 px）在全屏时会被拉到约 1400 px，所以
`HighResolutionArtworkService` 去 iTunes Search API、网易云曲库和歌词候选自带的封面 URL 找，
确认是**同一张封面**且明显更大之后，换掉面板封面视图里的那一张。

## 三个参与者

| 谁 | 在哪 | 管什么 |
|---|---|---|
| `HighResolutionArtworkPolicy` | `LyricsXPackage/Sources/LyricsPolicies/` | 纯判断：URL 怎么改写、多大才算值得换、缓存键怎么算、没有指纹时怎么用元数据兜底、网易云搜索请求怎么构造与解析。没有网络和磁盘，所以能在 `LyricsFoundationTests` 里全测。 |
| `ArtworkFingerprint` | 同上 | 封面指纹与「算不算同一张」的判定（`ArtworkFingerprintComparison`），同样在 `LyricsFoundationTests` 里测。 |
| `HighResolutionArtworkService` | `LyricsXPackage/Sources/LyricsAppCore/Services/` | actor。发请求、读写磁盘缓存、跟 `ArtworkSimilarityScorer` 握手，最后从 `artworkPublisher` 发出结果。 |
| `AppleMusicLyrics.WindowController` | `LyricsX/AppleMusicLyrics/` | 触发与注入。订阅活在面板窗口的生命周期里——**面板没开，这套东西一次网络请求都不发**。 |

面板本身只认 `AppleMusicLyrics.HostEnvironment.artworkUpgrades` 这一个口子，默认值是
`Empty`，所以离屏 probe 测试套件完全不受影响。

## 为什么一首歌要看三次

换歌那一刻拿到的信息是残缺的：系统 Now Playing 的封面常常比标题晚一两秒，歌词更晚。而这两样
恰恰决定校验强度——有本地封面才能走 dHash 指纹比对，没有就只能退到标题/艺人/时长的元数据校验。

所以 `WindowController` 在三个时刻各调一次 `resolve`：

1. `currentTrackWillChange` —— 换歌。
2. `LyricsPlaybackCoordinator.currentLyricsPublisher` —— 歌词落定（含落定为 `nil`）。
3. 换歌后 3 秒的一次性兜底 —— 给「歌词一直不来但封面晚到了」的曲目留的。

`resolve` 自己是幂等的：这首歌已经出过图就直接返回。**下载过的候选按曲目留在内存**，第二次不重
新下载、只重新校验——第二次的判定可能和第一次不同，因为这时本地封面到了，弱的元数据校验升级成了
真正的指纹比对。iTunes 和网易云的搜索每首歌各只发一次、同时发出，结果缓存在同一份 per-track 状态里。

## 网易云曲库

网易云的歌是这条链路最需要、也最难办的一群：客户端交给 Now Playing 的是重度压缩的 100 px JPEG，而它曲库里的
中文歌、日文同人曲 iTunes 常常没有；歌词若是从本地歌词库读回来的，又不带封面链接。所以服务也去搜网易云的曲库
（`/api/search/pc`，和 LyricsKit 的网易云歌词源同一个接口），取结果的 `album.picUrl` 加 `param=1024y1024`。

这个接口拒绝不带会话 cookie（`NMTID`）的请求，返回 code -462，并在拒绝里下发 cookie。服务关掉请求的自动 cookie、
自己记着这个值整个运行期复用，被拒时换上新下发的再试一次。被拒不算「没搜到」，不会写成失败记录。

## 校验：宁可糊，也不能放错

`ArtworkSimilarityScorer` 原本只用来给歌词候选加分，现在多了一个**不下载、只比对**的入口
`evaluate(image:)`，复用同一套判定（`ArtworkFingerprintComparison`：结构 dHash + 模糊带里的色度校验）。它返回三态，而不是
`Bool`：

- `.match` —— 换。
- `.mismatch` —— 不换。这是真正的拒绝。
- `.noReference` —— 播放器压根没给封面，**没有东西可比**。这时才退到
  `HighResolutionArtworkPolicy.metadataMatches`：标题（允许去掉括号后相等）、艺人（允许一方多带
  featuring，但必须落在词边界上）、时长差 ≤ 3 秒。

还有一个容易漏的点：ScriptingBridge 会把 `artwork` 缓存成 `NSNull`，`LyricsPlaybackCoordinator` 因此可能给
这首歌记了个空指纹，而 `MusicTrack.resolvedArtwork` 明明能从原始 AppleEvent 字节里读出图来。
`supplyNowPlayingIfMissing(image:trackIdentifier:)` 就是来补这一刀的——不补的话，Apple Music
用户（最大的一群）会全部掉到弱的元数据校验上。

Spotify 是另一种缺封面：它的脚本字典把 `artwork` 标成已废弃、永远不会有值，正确来源是
`artwork url`。在 MusicPlayer 接上这个 URL 之前（issue #195），Spotify 曲目从播放器那里一张图都拿不到，
永远走 `.noReference`；而同一份适配器又把 Spotify 以毫秒计的 `duration` 当秒透传，时长差 1000 倍，
3 秒的元数据容差把所有候选都拒了——面板上于是一张封面都没有。现在 MusicPlayer 的 Spotify 适配器换歌后
异步下载 `artwork url` 指向的图，下载完把同一首曲目再发布一次，面板的 `refreshArtwork()` 和这里的
指纹比对都能拿到播放器自己的封面，Spotify 用户不再依赖元数据校验。

## 五个具体的坑

**同一张封面，大小差十倍。** dHash 比较的是 9×8 个格子的亮度。早先把图直接画进 9×8，比一格更细的图案不会被平均掉，
而是混进格子里，混进去多少还随原图尺寸而变；网易云的 100 px 缩略图又带着压缩噪声。同一张封面的 1024 px 大图和
它的缩略图于是常差 9–14 位，超过上限 10，真的高清图被当成别的封面丢掉。现在先画到 72×64、每 8×8 求和成一格再比，
同一张封面最多差 5 位。`ArtworkFingerprintTests` 用一张带细波纹的合成封面守着这一点，旧算法下它是红的。

**指纹在 utility 优先级上算。** 把一张大 JPEG 画进指纹的小位图时，ImageIO 走硬件解码器，画图的线程要等解码器自己的
一个线程，那个线程的优先级低于「用户发起」。打分器的比对都发生在换歌或面板发起的任务里，优先级是「用户发起」，于是
Xcode 的 Thread Performance Checker 报优先级反转（`[Internal] Thread running at User-initiated quality-of-service class
waiting on a lower QoS thread`）。现在打分器一律经 `ArtworkFingerprint.computed(from:)` 算指纹：工作交给 utility 队列、
强制用这个优先级，调用方挂起等结果，不再占着线程干等。当前曲目的参照指纹因此存成一个任务，比对先等它算完，换歌后最早
到的那批候选照样比得上新歌的封面，不会因为参照还没算完就被当成「没有参照」。`ArtworkFingerprintPriorityInversionProbes`
在检查器下并发给 16 张 JPEG 封面算指纹，再读回进程日志里的反转报告：用同步的初始化器每次都红，同样的封面改存成 PNG
（不走硬件解码器）就绿，换成 `computed(from:)` 也绿。检查器由 `xcodebuild test` 注入，所以它只在 xcodebuild 下跑，
命令见 `CLAUDE.md` 和测试文件开头。

**每次等待之后都要确认还是这首歌。** `resolve` 中间要等网络、等 `ArtworkSimilarityScorer`，这期间可能已经换歌，
下一首的 `resolve` 会插进来：它把 per-track 状态（下载过的候选、iTunes 结果、已发布的尺寸）换成下一首的，打分器的
参照也换成下一首的封面。原来只在下载回来时核对过一次，校验那一步没核对：上一首的 `resolve` 醒来后，拿到的候选是
下一首的，又对着下一首的指纹比，自然通过，结果按**上一首的缓存键**存了下来。之后再放上一首，显示的一直是下一首的
封面，而缓存命中时只比尺寸，不会再校验。现在每次等待之后先用 `isCurrent(_:)` 核对，歌已经换了就整个放弃这一轮，
日志里留一条 `Dropped an artwork pass`。iTunes 搜索结果也一样，只在还是这首歌时才记进 per-track 状态。

这个竞态要快速连续切歌、网络又恰好让下一首先下载完才会出现，自动化测试复现不了：这段在 app 里的 actor 上，没有
测试宿主。

**像素不是点。** `NSImage.size` 是点，跟着图片声明的 DPI 走：一张 1200×1200、标了 144 dpi 的
JPEG 报出来的 `size` 是 600×600。所有尺寸比较都走 `longestPixelEdge`（读
`representations` 的 `pixelsWide` / `pixelsHigh`），拿 `size` 比会把大图判成小图。

**背景不吃高清图。** 面板背景把封面下采样到 128 px（`NowPlayingBackdropConfiguration()`
的 `artworkDimension`，`legacyTSL` 变体是 300 px）才进渲染管线，所以换上高清图对它零收益、
只会白白触发一次交叉淡入。面板因此只在**背景还没拿到这首歌的封面时**才把高清图也喂给它。

## 缓存

`~/Library/Caches/<bundle id>/HighResolutionArtwork-2/`，文件名是
`sha256(归一化的 标题|艺人|专辑)`。**不用 `MusicTrack.id`** —— 它由当前播放器分配，同一首歌换个
播放器就认不出自己刚写的缓存。

目录名带 `-2`，是因为原来的 `HighResolutionArtwork/` 里可能存着上面那个竞态放错的封面，又分不出是哪几张，所以
启动时整个删掉、换新目录从头攒。代价是每首歌的高清封面要重新找一次。

- `.artwork` = 下载到的原始字节，直接存不重新编码。命中时顺手 touch 一下 mtime，剪枝时先扔没人听的。
- `.miss-2` = 空文件，表示这首歌哪儿都没找到高清封面，7 天内不再重查。**只有歌词落定、且至少一个曲库正常回应
  之后才允许写** —— 换歌那一刻就写，会把「歌词源」这条路整个封死七天；网络不通或被拒时写，则是把一次失败的请求
  当成了「没有」。
- 旧的 `.miss` 每次启动时删掉：它们是指纹修正之前、也没搜网易云时判的，不能说明这首歌真没有高清封面。
- 超过 300 个文件时按 mtime 从旧到新剪，每次运行只剪一次。

## 开关

设置的「歌词窗口」页上的「Use a higher-resolution cover in the Apple Music-style window」，
字段是 `lyricsSources.highResolutionPanelArtworkEnabled`，默认开。关掉之后 `resolve` 第一行就返回，
面板退回只用播放器给的那张图。
