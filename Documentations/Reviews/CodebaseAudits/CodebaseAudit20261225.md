# 代码库体检 2026-12-25

- **分支与提交**: `develop` @ `72dcc0ca`（工作树干净）
- **范围**: 改动集自 `f5b606eb`（2026-12-04）起 207 个提交，识别改名后约 1.6 万行生产代码；轮转深审 `LyricsAppleMusicUI`（12,107 行）与发版工具，都是第一次深审；全仓机械扫描
- **降级**: `swift-source-index` 在这个检出里没有可用索引，死代码的引用判定靠全仓文本搜索加读码；没跑 lint（项目没有配置）；全程只读代码，没有构建或运行，「能复现吗」都是推演
- **对照已裁决清单**: 理由仍成立的条目都跳过；没有推翻任何一条

## 总评

`AppController` 拆成 8 个协作者、设置窗口用 SwiftUI 重写，这两次大改动质量不错：逐个方法对照旧代码，没有发现拆分丢掉守卫、调用先后或订阅条件；上一轮最大的结构问题（一个 2,000 行的类）已经消除。

确认的严重 bug 有 6 条，比上一轮的 8 条少。其中 4 条是老问题，这一轮才查出来；2 条是上次体检之后新出现的（过滤词被改写、发版令牌留在自托管机器上），另有 1 条待确认的也是新的（偏移存到别的播放路由）。它们都已随 1.12.0 或更早的版本发布。

最该先处理的是第 1 条（用户在外部编辑器里改好的歌词会被旧内容盖掉）和第 2 条（启动后第一首歌没有歌词）：都在默认设置下就能遇到。第 6 条不影响用户，但令牌现在很可能就在 MacBook 的磁盘上，处理起来只要几分钟。

## 修复状态

用户在 2026-12-26 决定修第 1–8 条，第 9 条先实测再定，三条轻微问题不修（见[已裁决清单](../../ReviewDecisions.md)「2026-12-26 · 第二次代码库体检」）。
修复在分支 `fix/second-codebase-audit` 上逐条提交，每条都先在只有测试、还没修的提交上看到失败。

| 编号 | 结果 | 提交 | 验证 |
|------|------|------|------|
| 1 | 已修：文件在 LyricsX 之外被改过，或里面是用户写的歌词时不再写回；调偏移、切候选之前先换上改过的内容 | `9ab59a12`、`d1ee7256`、`285584ef`、`ed6d6db7` | `LyricsEditedElsewhereTests`、`LyricsPlaybackLaunchTests`；用户在 2026-12-26 手工试过 TextEdit 往返，正常；手工步骤见[歌词库的存放](../../Internal/LyricsLibraryStorage.md)「怎么复查」 |
| 2 | 已修：先同步装好不需要 token 的歌词源，最后才订阅曲目；主线程那次直接处理一并去掉 | `c0ca72e7` | `LyricsPlaybackLaunchTests`；用户在 2026-12-26 手工试过先放歌再启动，能搜到歌词 |
| 3 | 已修：拒绝记录不重复追加，手选时全部清掉，旧版本留下的重复记录也清 | `fde939bb` | `LyricsSearchRejectionsTests`、`pickingACandidateLiftsRepeatedRejections` |
| 4 | 已修：行的原始序号算进签名 | `7c8b1339` | `LyricsReplacementTests`，修复前错行并越界崩溃 |
| 5 | 已修：没编辑过的关键词原样保留，全空白的照旧丢掉 | `cf1e0883`、`d1ee7256` | `keywordsTheUserDidNotEditStayAsStored`、`blankStoredKeywordsAreDropped` |
| 6 | 已修：令牌改由环境变量以请求头交给 git，不进地址、参数和磁盘 | `e1c17ba2` | `Scripts/Tests/test_deploy_feed.py`；MacBook 上 1.12.0 留下的两份克隆确有明文令牌，已去掉，发版日志与 runner 日志里没有 |
| 7 | 已修：先解析成具体的那首歌再读写；解析不出时自动写入放弃，手动写入再核对一次后照旧 | `e1f48f27`、`d1ee7256` | `MusicLyricsWriterTrackChangeTests` 用替身；真实「音乐」里的云端歌曲没有实测 |
| 8 | 已修：写入前核对歌词属于这首歌 | `e1f48f27` | `lyricsOfThePreviousSongAreNotTakenForTheNextOnes` |
| 9 | 未修，待实测 | — | 步骤见下文该条 |

修复经过三轮独立审查。前两轮查出第 1 条没修全的几种情形（再点一次「编辑歌词」、非 UTF-8 的文件、全选粘贴、切候选来回），第三轮查出切候选会盖掉
刚写的歌词，都已补修；第三轮之后的改动没有再复审。

结构类发现里，第 3 条「拒绝歌词的业务流程留在 app 外壳里」和第 1 条「采用手选歌词写了五份」只做了一小步：拒绝记录的增删收进了 `LyricsSearchRejections`。

## 严重 bug

### 1. 在外部编辑器里改好的歌词，会被 LyricsX 用内存里的旧歌词盖掉

- **位置**: `LyricsX/Component/AppDelegate.swift:578`（`editCurrentLyrics`）、`:608-617`；`LyricsXPackage/Sources/LyricsAppCore/DomainExtensions.swift:182`（`persist()`）；`LyricsPlaybackCoordinator.swift:77`、`:275-276`；`LyricsTranslationCoordinator.swift:317-319`
- **判定**: CONFIRMED
- **失败场景**: 用户点「编辑歌词」，在 TextEdit 里改好并保存。LyricsX 不会重新载入文件，之后下面任何一件事都会把旧歌词整份写回同一个文件：
  - 同一首歌里再点一次「编辑歌词」：打开 TextEdit 之前就先写回，最容易触发；
  - 同一首歌里调过歌词偏移，切歌或退出时写回；
  - 翻译刚好在这时完成，立即写回。
- **影响哪些文件**: 歌词库和自定义目录里的 `.lrcx` 会丢失编辑。库里的 `.lrc` 文件本身还在，但旁边会多出一份 `.lrcx`，查找时它优先，编辑等于失效。歌曲旁边的文件默认不受影响，打开了「写回歌曲旁边的歌词」才会丢。
- **能复现吗**: 能，确定性路径，默认设置即可。写之前既不比对内容，也不看修改时间。
- **新的还是旧的**: 早已存在。编辑入口来自 `31d2f4f7`（2026-07-22），再点一次就写回来自 `6b5afc1c`（2026-08-12）；master 上有，1.9.0 起的版本都带着。
- **值不值得修**: 建议修，排第一。丢的是用户手工改的内容，找不回来。可行的做法：载入或保存时记下文件的修改时间，写之前发现文件被别人改过就重新载入，不写回；「编辑歌词」在文件已经有手选标记时不再重写。
- **以前修过吗**: 没有，也没有相关 issue。`6b5afc1c` 的注释考虑过「保存动作在 LyricsX 之外」，只处理了标记，没处理覆盖。
- **同类实例**: 没有歌词时会新建空白文件给用户填写，这时如果自动搜索还在跑，晚到的结果写到同一个文件，也会盖掉用户输入的内容（`AppDelegate.swift:638-653`，已复核）。

### 2. 启动时正在播放的那首歌，没有歌词

- **位置**: `LyricsXPackage/Sources/LyricsAppCore/Coordinators/LyricsPlaybackCoordinator.swift:245-247`；`LyricsSearchCoordinator.swift:171-177`；`LyricsProviderCoordinator.swift:39`
- **判定**: CONFIRMED
- **失败场景**: 「音乐」已经在播放一首本地没有歌词的歌，这时启动 LyricsX（「跟随播放器启动」也是这种情况）。`start()` 先开始自动搜索，之后才装上歌词源，第一次搜索面对的是空的一组，立刻结束。这首歌一直没有歌词，切歌、「下一条候选歌词」或搜索面板才能救回来。
- **能复现吗**: 能。复核理清了启动期间主线程的任务先后，搜索必定先于换源。只有设了 Apple Music token 且检查通过的用户，会因为补搜而恢复。播放器选「系统正在播放」时曲目来得晚，多半不受影响。
- **新的还是旧的**: 早已存在，旧 `AppController` 就是这个顺序，master 上也是。
- **值不值得修**: 建议修。没设 token 的用户占绝大多数，每次「先放歌、再开 LyricsX」都会遇到。做法是先同步装上不需要 token 的歌词源，再处理当前曲目；`:245` 这次直接调用也可以删掉，`:197` 的订阅一建立就会在歌词队列上处理当前曲目。
- **以前修过吗**: 修过相邻的一条。已裁决清单 2026-10-28「设置了 Apple Music token 时，启动后第一首歌搜不到歌词」在 2026-11-18 标为已修复，但那次只让换源不再等联网检查，没有动「先搜索、后换源」的顺序。
- **同类实例**: 同一处还有一个只影响 Debug 版的崩溃。`start()` 在主线程上直接处理当前曲目，开着「读取音轨旁边的歌词」、或这首歌手选过内嵌歌词时，会读「音乐」里的歌词，触发 `DomainExtensions.swift:29` 的主线程断言。按上面的做法改完，这条一起消失。

### 3. 「歌词有误」按两次后再手选歌词，下次播放时手选的歌词不出现

- **位置**: `LyricsX/Component/AppDelegate.swift:725`；清除处 `LyricsPlaybackCoordinator.swift:417`、`:447`，`LyricsSearchCoordinator.swift:368`，`LyricsX/Search/SearchLyricsViewController.swift:272`；读取处 `LyricsPlaybackCoordinator.swift:297`
- **判定**: CONFIRMED
- **失败场景**: 用户对同一首歌按了两次「歌词有误」快捷键（快捷键不经过菜单的可用性检查），拒绝记录里就有两份。之后手选一份歌词，只清掉其中一份。下次播放这首歌，开头就因为还有拒绝记录而返回，轮不到读取手选的歌词。
- **能复现吗**: 能，确定性路径。
- **新的还是旧的**: 早已存在，来自上游 `9b1f70a6`（2017-07-08）；master 上有。
- **值不值得修**: 建议修。触发面不大，但用户看到的是「明明选过了，下次又没了」，再选一次才好。追加前去重，清除时删掉所有匹配项，两处都改。
- **以前修过吗**: `d6bd9c95`（2018-11-03）让导入歌词也清除拒绝记录，同样只删第一份。
- **同类实例**: 专辑的拒绝记录（`AppDelegate.swift:739`）写法相同，后果较轻：手选的歌词照常出现，但这张专辑的其他歌仍不自动搜索。

### 4. 歌词面板唱到最后一行时可能数组越界崩溃

- **位置**: `LyricsXPackage/Sources/LyricsAppleMusicUI/AppleMusicLyricsScrollView.swift:1070-1071`（`lineDuration`）；成因在 `:252-265` 与 `:1084-1103`（`LayoutSignature`）
- **判定**: CONFIRMED
- **失败场景**: 播放中给同一首歌换上另一份歌词，两份显示出来的行完全相同（文字、时间、译文），只是新的一份少了被隐藏的作词作曲行或空行。面板认为内容没变，不重建行视图，继续用旧的行号去取新歌词的行。最后一行没有逐字时间时，唱到那里必定越界。
- **能复现吗**: 能，最小数据：旧歌词是 `[00:00.00]作词：A`、`[00:10.00]甲`、`[00:20.00]乙`，新歌词去掉第一行，播到 20 秒崩溃。没崩溃的情况下，整首歌的高亮会错位几行，直到换歌。
- **新的还是旧的**: 早已存在，`c2dbdf28`（2026-06-14）重写面板时带入；master 上有，1.9.0 起的版本都带着。
- **值不值得修**: 建议修。很少见：复核时扫了本机歌词库 3,386 份歌词，正文与时间全同的 90 组里没有一组行数不同；现实中要用户自己删掉制作信息行再重新导入。但后果是整个 app 崩溃，修法只有一行：把行的原始序号也算进签名。
- **以前修过吗**: 没有。
- **同类实例**: 逐处核对了其他按行号取歌词行的代码。面板里另外几处用的是刚建好的行号表或有范围检查，桌面歌词、菜单栏、Touch Bar 都有检查，没有同类。

### 5. 打开一次过滤页，关键词首尾的空格就被去掉并存回

- **位置**: `LyricsX/Settings/Controls/FilterKeywordListEditor.swift:105-109`；`LyricsXPackage/Sources/LyricsSettings/Policies/FilterKeywordList.swift:51-54`；`FilterKeywordPolicy.swift`
- **判定**: CONFIRMED
- **失败场景**: 老用户存过 `"by "` 这类靠空格限定的关键词。升级后只要打开过滤页再离开，什么都没改，它就变成 `"by"`。过滤按包含匹配，之后凡是含 `baby` 的歌词行都会被隐藏。
- **能复现吗**: 能，确定性路径。默认的关键词没有首尾空格，只影响自己加过这种词的用户。
- **新的还是旧的**: **上次体检以来新出现**，`2b246cdd`、`8af63b3f`（2026-12-15）重写设置窗口时带入，1.11.0 起发布；master 上没有。
- **值不值得修**: 建议修。用户的设置被悄悄改掉，原值找不回来。只在用户真的编辑过时才写回；是否允许关键词带首尾空格，要顺便定下来（现在存不进去，只能改用正则）。
- **以前修过吗**: 没有。提案 0006 写明了「去首尾空白」是设计，没有写明不编辑也会改写旧数据。
- **同类实例**: 其他离开页面时写回的文本框（语言、店面、token、全局偏移）都先比对有没有变化，没有同类。

### 6. 发版用的组织站点令牌，明文留在自托管的 MacBook 上

- **位置**: `Release.zsh:127`、`:133`
- **判定**: CONFIRMED（体检时没有登录 MacBook；修复时查看，令牌确实在两份克隆的配置里）
- **失败场景**: 发版脚本把令牌拼进克隆地址，git 把完整地址写进克隆目录的 `.git/config`，用完不删，要到下一次运行才清理。GitHub 的机器用完即弃，没有影响；自托管机器上它会一直留着。这个 `PAGES_MIRROR_TOKEN` 能改写 1.9.0 及以后版本读取更新信息的站点。
- **能复现吗**: 能。1.12.0 在 2026-12-24 正是在 `JHs-MacBook-Pro` 上发布的，令牌现在很可能就在那里，路径按脚本推算是检出目录下的 `build/AppRelease/LyricsX/1.12.0/AppcastDeployment/OrganizationSite/.git/config`。
- **新的还是旧的**: **上次体检以来新出现**。拼地址的写法早就有，`ddd9402a`（2026-12-24）让发版能在自托管机器上跑之后才有实际暴露；master 上没有。
- **值不值得修**: 建议修，并手动删掉 MacBook 上的残留。只有能读那台机器的人或进程拿得到；更新包另有签名，拿到令牌也推不了恶意更新，只能改坏更新信息。做法是发版结束时删掉克隆目录，或用一次性的凭据参数代替把令牌写进地址。
- **以前修过吗**: `f1053e02`（2026-12-24）专门处理过「自托管机器上的登录状态」，管住了钥匙串，漏了这一处。
- **同类实例**: 同一函数也给 LyricsX 仓库用 `GH_TOKEN` 拼地址，那个令牌随任务结束失效，没有风险。

## 严重 bug（待确认）

### 7. 自动写入「音乐」或清空歌词时恰好切歌，会写到下一首

- **位置**: `LyricsXPackage/Sources/LyricsAppCore/Coordinators/MusicLyricsWriter.swift:100-113`、`:223-226`
- **判定**: PLAUSIBLE
- **失败场景**: 开着自动写入时，核对「正在播放的是 A」、读取歌词、写入，是几次独立的请求，对象始终指向「当前播放的歌」。中间切到 B，A 的歌词就盖掉 B 里用户自己的歌词；「歌词有误」之后的清空同样可能清掉 B 的。
- **能复现吗**: 机制属实，窗口通常只有几毫秒，「音乐」忙时更长。在读取与写入之间插入延时并切歌即可证实。
- **新的还是旧的**: 早已存在。`8c5f3f87`（2026-12-04，上轮第 9 条的修复）加了写入前的核对，把窗口缩小了，没有消除。
- **值不值得修**: 建议修。后果是不可恢复地丢掉用户在「音乐」里的歌词，而同一文件的 `lyricsFieldInMusic(of:)`（`:168`）已经有把对象固定到具体歌曲的写法，照用即可。
- **以前修过吗**: 见上，修过一半。

### 8. 菜单「写入歌词到 iTunes」可能把上一首的歌词写进下一首

- **位置**: `LyricsX/Component/AppDelegate.swift:549-554`；`LyricsPlaybackCoordinator.swift:460` 起的 `writeLyricsToMusic(for:automatically:)`
- **判定**: PLAUSIBLE
- **失败场景**: 刚切到 B，换歌处理还没轮到时点了菜单：曲目取到 B，歌词还是 A 的，手动写入又不检查会不会盖掉已有内容，A 的歌词就写进了 B。
- **能复现吗**: 机制属实，窗口通常几毫秒，歌词队列正忙时更长。让歌词队列先堵几秒，再切歌并点菜单即可证实。
- **新的还是旧的**: 早已存在，上次体检时的代码就是这样。
- **值不值得修**: 建议与第 7 条一起修：写入前核对歌词属于这首歌。单独修不值得。
- **以前修过吗**: 没有。

### 9. 编辑「当前播放」的偏移时换了播放器或输出设备，新值会存到另一条路由

- **位置**: `LyricsX/Settings/Sheets/PlaybackRouteLyricsOffsetsSheet.swift:85-99`、`:200-206`
- **判定**: PLAUSIBLE
- **失败场景**: 用户在「当前播放」一行敲了 300 还没按 Return，输出从 AirPods 切到音箱，再按 Return，300 存到音箱名下并盖掉它原有的偏移，AirPods 的没改。
- **能复现吗**: 提交时才取当前路由，这点属实。缺的证据是：编辑中绑定的值变化时，SwiftUI 的输入框会不会保留没提交的文字。给两条路由设不同的偏移，按上面的步骤试一次就知道。
- **新的还是旧的**: **上次体检以来新出现**，`2e56582a`（2026-12-15）带入，1.11.0 起发布。
- **值不值得修**: 先花一分钟实测，成立就修。
- **以前修过吗**: 旧窗口有明确的守卫（路由一变就重填输入框），改写成 SwiftUI 时丢了。

## 规则

### 新增违规（上次体检以来）

机械检查的规则没有新增违规。判断类规则核对过下面几项，也没有违反：`persist()` 的 10 个调用点都在歌词队列上；歌词上屏或进候选池前都先算了分；没有在主线程以外读实时设置；封面指纹都在 utility 优先级上算。

店面与歌词语言的文本框写完设置后自己重建歌词源（`AppleMusicSettingsControls.swift:197-201`），与 `SettingsWindow.md`「页面只写模型，不直接触发副作用」不符。它属于已裁决清单 2026-12-04「哪些设置变了要重建歌词源组」那一条，不修的理由（只有这一个写入入口）仍成立，不另报。

### 存量计数

| 规则 | 模块 | 本轮 | 上轮 | 变化 |
|------|------|------|------|------|
| 不用 `print` 打日志 | 测试 21、生产代码 2（都在注释里） | 23 | 13 | +10，全在测试与探针里 |
| 不手写 `NSLog` 等 | `LyricsX/Search` 5、`LyricsAppCore` 4、`LyricsXHelper` 2、`LyricsUtilities` 1 | 12 | 12 | 0 |
| 泛型参数不用单字母 | `LyricsUtilities/CXExtensions` 16 | 16 | 23 | −7 |
| 变量不用单字母 | 测试 4、`LyricsUtilities/CXExtensions` 1 | 5 | 8 | −3 |
| 构建设置不写回 pbxproj | `LyricsX.xcodeproj` | 2 | 2 | 0（已裁决不修） |
| 发布说明不写 app 名 | `ReleaseNotes/` | 14 | 14 | 0。上轮账本记的 6 是数错了，同一提交重数是 14 |

## 代码异味与层次

1. **「采用用户手选的歌词」写了五份** —— `LyricsPlaybackCoordinator.swift:412`、`:436`，`LyricsSearchCoordinator.swift:364`，`SearchLyricsViewController.swift:283`、`:305`。几份已经走样：「下一条候选」只清曲目的拒绝记录、不清专辑的；自动写回「音乐」只有两条路会做。
   - 更简单的形状：清除拒绝记录收成一个函数；「关联曲目、标记、保存、记住选择」收成一个函数。五份不能整块合并，「本地歌词」不保存、不打手选标记是有意的。
   - 四问：读码确认；早已存在；建议随严重 bug 第 3 条一起修；没修过。
2. **`currentLyrics` 仍是公开可写的中枢状态** —— `LyricsPlaybackCoordinator.swift:31`，包外有三处直接赋值（`AppDelegate.swift:730`、`:744`，`SearchLyricsViewController.swift:318`）；搜索协作者靠 13 个闭包与中枢往来，其中 5 个反过来调中枢。每个写入方都要自己记住线程约定和配套步骤。
   - 更简单的形状：显示中的歌词与行号放进单独的类型，对外只读，只留「采用」「拒绝」两个动作。
   - 四问：读码确认；公开可写是旧的，闭包往来是提案 0038 拆分时新增的；建议留给模块化愿景的下一期；没修过。
3. **拒绝歌词的业务流程留在 app 外壳里** —— `AppDelegate.swift:721-760`。「歌词有误」与「不搜索这张专辑」只差写哪个键，后面四步完全相同；流程在 app target 里，测试够不着。
   - 更简单的形状：移成 `LyricsPlaybackCoordinator` 的一个方法，`AppDelegate` 只转发。
   - 四问：读码确认；早已存在；建议随严重 bug 第 3 条一起做，那样回归测试才写得进包里；没修过。
4. **包内依赖方向不对** —— `LyricsXPackage/Package.swift:155-180`。工具模块 `LyricsUtilities` 为了两个假名对齐函数（`CFExtension.swift:16-31`）依赖业务策略层，连带 LyricsKit 与 MusicPlayer；`LyricsAppCore` 依赖整个门面，带上了一个类型都没用到的界面层 `LyricsUI`。
   - 更简单的形状：两个函数移到 `LyricsPolicies`；`LyricsAppCore` 直接依赖 `LyricsPolicies`、`LyricsTranslation`、LyricsKit、FoundationToolbox。
   - 四问：读码确认；新出现（`51b34cda`、`04927cd8`，2026-12-20）；建议在下一期迁包之前修，否则会有更多代码长在上面；没修过。
5. **两种设置样式各写一份启用规则** —— `ClassicGeneralSettingsPane.swift:154/160/213` 对 `GeneralSettingsPage.swift:74/76/93`，`ClassicSourceSettingsPane.swift:75` 对 `LyricsSourcesSettingsPage.swift:51`，翻译页的启停逻辑、中文转换菜单同理。现在两边一致，但守卫测试只核对有哪些设置，查不出条件不一致。
   - 更简单的形状：启用条件放进 `LyricsSettings` 的策略，菜单与启停逻辑做成共用控件。
   - 四问：读码确认；新出现（2026-12-16）；值得，但不急；没修过。
6. **「面板是否在屏幕上」由三个视图各自判断** —— `LyricsPanelViewController.swift:362-416`、`AppleMusicLyricsScrollView.swift:859-920`、`GradientBackgroundView.swift:318-430`，各自订阅同样的窗口通知，背景用的还是另一套规则。最小化时背景会停，这点没有错。
   - 更简单的形状：一个统一的可见性来源，三处只订阅。
   - 四问：读码确认；早已存在；下次改省电规则时顺手做；没修过。

### 效率

7. **没有封面的歌，歌词面板每秒在主线程向「音乐」取一次封面** —— `LyricsPanelViewController.swift:352`、`:487-498`，`LyricsPolicies/MusicPlayerExtensions.swift:27`。面板开着就一直取，暂停也不停，没有次数上限；「音乐」忙时主线程要跟着等，卡多久没有实测。同类的主线程调用还有 `AppleMusicLyricsWindowController.swift:143`、`TouchBarArtworkViewController.swift:27`（未复核）。
   - 更简单的形状：取封面挪到后台队列，每首歌限定次数；给 `resolvedArtwork` 加上与 `track.lyrics` 相同的 Debug 断言。
   - 四问：读码确认；早已存在（`c2dbdf28`，2026-06-14）；建议修，与上一轮第 3 条（手选入口在主线程等「音乐」）同类；那次横向排查漏了取封面这条路。

## 重复代码

1. **两个语言输入框** —— `TranslationSettingsControls.swift:26-75` 与 `:153-210`，约 45 行，只差文字和读写的字段。合成一个带参数的控件。新出现（2026-12-15），建议合并，没修过。
2. **处理罗马音的两段绘制** —— `KaraokeLabel.swift:440-483` 与 `:502-540`，约 35 行。两份已有出入：后一份没设字体，不缩小时按默认字体画，像是漏写。合并前先定以哪边为准。早已存在，建议修，没修过。
3. **两条 Metal 管线的创建代码** —— `NowPlayingBackdropPipeline.swift:476-527` 与 `ArtworkBackdropPipeline.swift:387-428`，约 40 行。抽成一个共用工具；`makeFallbackTexture` 两边不是一回事，不要合。早已存在，优先级低，没修过。
4. **换行动画的开场** —— `LineTransitionCoordinator.swift:142-196` 与 `:234-295`，约 30 行。早已存在，收益小，不急，没修过。
5. **五个隐藏开关各写一份 `resolve(from:)`** —— `AnimationVariants.swift:25/56/84/110`、`ArtworkBackdropVariant.swift:26`，共 35 行。收成一个协议。早已存在，优先级低，没修过。

## 死代码

引用都在全仓 Swift、测试、storyboard、`Config/`、pbxproj、plist、entitlements 和文档里搜过，另查了按键名访问与图片名字符串。

1. **Mac App Store 审核期隐藏逻辑** —— `LyricsX/Utility/IBInspection.swift` 整个文件，连同 `isInMASReview`、`masReviewPeriodLimit`、`isFromMacAppStore`。它依赖的编译开关从没定义过。**必须同时删掉 `Main.storyboard:297`、`:364`、`:365` 三行**，否则加载时找不到属性。早已存在，建议删。
2. **给 macOS 10.12、10.13 补的接口** —— `LyricsX/Utility/Polyfill.swift` 整个文件。部署目标是 14，实际用的是系统版本。没有编译验证，删后编译一次确认。早已存在，建议删。
3. **没人用的共享偏好与转发** —— `LyricsAppRuntime.swift` 的 `groupDefaults`（启动时还会白建一个）、`lyricsXGroupIdentifier`、`lyricsXSharedSuiteName`，`LyricsPlaybackCoordinator.updateWidgetSnapshot()`，`NSImage.scaled(to:)`。后面几个是拆分 `AppController` 之后才没人用的。`WidgetDataStore.swift` 里的同名私有属性是活的，别误删；`DesktopWidget.md:184` 要同步改。建议删。
4. **歌词引擎里走不到的代码** —— `KaraokeMode.wordLevel` 及一路传下去的 `mode` 参数（只有一条测试用到），空方法 `setLineSelected`，从没登记过回调的 `addCompletion`。早已存在，建议删；`setLineSelected` 注释里「不缩放整行是有意的」那句要留下。
5. **没人引用的图片** —— `donate_alipay`、`hud_button_cross_on`、`hud_button_cross_off`、`audirvana_plus_icon`。早已存在，建议删。
6. **上一轮报过、仍在的**：`KaraokeLabel.swift` 两段注释掉的旧实现与 `resumeProgressAnimation()`；`mystery`、`isInSandbox`、`defaultNC`、`desktopLyricsWindow`、`postNotification`、`observeObject`、`mostFrequentElement`；`CXExtensions` 六个没人用的文件（已搬到 `LyricsUtilities`）；低于部署目标的版本判断（部署目标提到 14 后又多了几处）；`LyricsX.xcscheme` 归档后置脚本里已停用的 `altool`。

## 上一轮发现的去向

- 13 条严重 bug 已在上一轮当天修完或判为误报，本轮没有发现被冲掉的。
- 已消除：`AppController` 职责过多、旧设置窗口里的死键与版本判断。
- 仍在、没变坏：歌词预处理写了五份、从右到左的判断写了两份、翻译状态以本地化文字存进偏好、`startTranslation` 约 170 行、`CLAUDE.md` 依赖一节仍写 `branch: main`。

## 建议不修（用户确认后登记进已裁决清单）

| 发现 | 理由 | 重新判断的条件 |
|------|------|---------------|
| 过滤词逐字保存并立即生效，敲到 `/.` 时恰好载入歌词会隐藏整首歌（`FilterKeywordListEditor.swift:105`，成立） | 要在两次按键之间载入歌词，重新载入就恢复，隐藏状态不写进文件。同文件注释写「屏幕上的歌词会跟着变」与实际不符，下次改到时更正 | 过滤改动要做成立即作用于当前歌词时 |
| 全局偏移没有上下限，接近 `Int.max` 时加法溢出崩溃（`PlaybackRouteLyricsOffsetController.swift:176`、`LyricsOffsetStepPolicy.swift:33`，成立） | 数值要离上限很近才会溢出，几乎只有故意输入才碰得到，随手敲 19 个 9 会被拒绝 | 有用户报告，或偏移改成能从外部导入 |
| 同一版本「推 tag」与「手动填 tag」两次发版不互斥（`release.yml:28`，成立） | 发版流程已写明手动发版前不要先推 tag，违反它才会遇到 | 又出现两次发版并行，或有第二个人参与发版。改法只有一行，也可以顺手修掉 |

## 没进报告的候选

- **小组件按钮拉起 LyricsX 时可能把播放命令发给「音乐」**（`WidgetPlaybackIntents.swift:56-60`，疑似）：设置还没加载时播放器按默认值选。后果不在「待确认」要保留的几类里。首选播放器设为 Spotify、退出 LyricsX、点小组件的播放键，就能证实。
- **发版校验不检查小组件的描述文件**（`Release.zsh:76`，疑似）：漏检属实，但缺授权时归档多半先失败，证明不了会发出坏版本。
- **歌词面板每次换行都重算整首歌的签名、选译文时按行重复统计**（`AppleMusicLyricsScrollView.swift:252`、`LyricsMetadata+Extension.swift:43`）：机制属实，用户能不能感觉到没有证据，要给一首带逐字时间、双译文的长歌计时。
- **搜索出错时搜索面板的进度圈不停**（`SearchLyricsViewController.swift:204-229`）：影响轻，没有做独立复核。

## 下一轮

- **轮转到**: 测试与探针（从未深审，约 2.7 万行，先审 `LyricsSettingsTests` 与 `LyricsFoundationTests`）；`LyricsPolicies`、`LyricsTranslation`、`LyricsUtilities`、`LyricsUI`、`LyricsX/View`（上次整体深审是 12-04，这一轮只看了改动）。
- **本轮没读到的**: `ArtworkBackdropMeshPresets`、`AppleMusicLyricsSpecs`、`LineTranslationLayer`；`SearchResultCellViews`、`SearchResultTagsView`；经典设置样式六个面板只核对了绑定与启用条件。
