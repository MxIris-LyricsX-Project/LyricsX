# 0034 - LyricsKit 的歌词格式正则改用 RegexBuilder，最低系统提到 macOS 14

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-07
- **最后更新**: 2026-12-08
- **所属愿景**: 无
- **关联提案**: 无
- **实现分支 / PR**: `feature/regex-builder-lyrics-patterns`（LyricsKit、LyricsX），2026-12-08 合进两边的 `develop`；
  功能树 `.worktrees/MxIris-LyricsX-Project-RegexBuilderLyricsPatterns`（父仓库，已删）
- **配套文档**: 实现说明 [读歌词文本的正则](../Internal/LyricsTextPatterns.md)
- **网页版**: 同目录同名的 `.html`

## 摘要

LyricsKit 的 `LyricsCore` 模块用 8 个正则解析 LRC 歌词、ID 标签、歌曲长度和行内附件，现在经第三方库
`ddddxxx/Regex` 包一层 `NSRegularExpression`，模式写成一行字符串。本提案把这 8 个正则改写成 Swift 的
RegexBuilder，调用处改读带类型的捕获组；行为与改写前逐位一致。**第一个带上改写的版本保留原实现**：新正则是默认，
原来的 `NSRegularExpression` 模式原样留在 `LyricsCore` 里，一个隐藏的 user defaults 键能切回去；这个版本没有问题，
下一版就删掉原实现，`LyricsCore` 随之不再依赖 `Regex` 库。
一致性由测试保证：先在旧代码上写一组特征测试（把现有解析结果钉成测试）并跑通；再写差分测试，
把改写前的 8 个模式原样冻结在测试里当参照，对手写边界例子、测试夹具、固定种子生成的随机串和本机歌词库，
逐个比对每次匹配的范围和每个捕获组；两套实现解析同一批语料的结果也逐字比对。RegexBuilder 要求 macOS 13，用户定为 LyricsKit 与 LyricsX
一起把最低系统提到 macOS 14。

## 动机

- **模式难读、难改**：`lyricsLineRegex` 是一行 `^((?:\[[+-]?\d+:\d+(?:\.\d+)?\])+)(?!\[)([^【\n\r]*)(?:【(.*)】)?`，
  时间标签的子模式在三个正则里各抄一遍（`LyricsKit/Sources/LyricsCore/RegexPattern.swift:5`、`:16`、`:18`、`:22`），
  调用处按下标取组并强制解包（`match[1]!.content`），组号写错只能在运行时发现。RegexBuilder 能把时间标签写成一个
  共享组件，捕获组的个数和可选性进到类型里（`Regex<(Substring, Substring, Substring, Substring?)>`），
  调用处解构元组，组号错了编译不过。
- **少一个第三方依赖**（下一版删原实现时兑现）：`ddddxxx/Regex` 1.0.1 只是 `NSRegularExpression` 的薄包装
  （`.build/checkouts/Regex/Sources/Regex/Regex.swift`），`LyricsCore` 用到的只有 `matches(in:)` 与 `firstMatch(in:)`。
  它导出的类型名 `Regex` 还和标准库的 `Regex` 同名，同一个文件里没法同时用两者。
- **范围先限定在 `LyricsCore`**：用户点名的是 `LyricsCore/RegexPattern.swift`。`LyricsService` 里的另一组正则
  （见非目标）留给以后。

## 前期调研

- **现状代码怎么走的**
  - 8 个正则都在 `LyricsKit/Sources/LyricsCore/RegexPattern.swift:5-28`：`timeTagRegex`（`private`，只给
    `resolveTimeTag(_:)` 用）、`id3TagRegex`、`lyricsLineRegex`、`base60TimeRegex`、`lyricsLineAttachmentRegex`、
    `timeLineAttachmentRegex`、`timeLineAttachmentDurationRegex`、`rangeAttachmentRegex`。三个带
    `.anchorsMatchLines`（`id3TagRegex`、`lyricsLineRegex`、`lyricsLineAttachmentRegex`），其余不带。
  - 调用处共 7 处：`Lyrics.init?(_:)` 读 ID 标签、歌词行和附件行（`Lyrics.swift:20`、`:28`、`:53`，后两处再调
    `resolveTimeTag`）；`Lyrics.length` 读 `[length:]`（`Lyrics.swift:147`）；`InlineTimeTag.init?(_:)` 读 `<毫秒,下标>`
    与 `<时长>`（`LyricsLineAttachment.swift:204`、`:209`）；`RangeAttribute.init?(_:)` 读 `<内容,起,止>`（`:258`）。
  - 旧库按 UTF-16 偏移匹配，捕获组经 `Range(NSRange, in:)` 转成 `Substring`；没参与匹配的组是 `nil`
    （`Regex/Sources/Regex/Match.swift`、`Capture.swift`）。
  - `LyricsService` 有自己的一份 `timeTagRegex` / `resolveTimeTag` / `id3TagRegex`（`LyricsService/Utilities/RegexPattern.swift:5-16`，
    与 `LyricsCore` 的逐字相同、各自 `internal`），外加 KRC、QRC、网易云与酷狗行内标签的 5 个正则，以及
    `NetEase.swift:109` 的 `netEaseTimeTagFixer`；它们服务于各家歌词的解析器，与本提案无关。
- **现有行为里的几处怪癖（改写后原样保留）**
  - `base60TimeRegex` 的小数点没转义（`(\d+(?:.\d+)?)`），`[length:1x5]` 匹配成秒数 `1x5`，`Double` 解析失败，
    长度按 0 秒算。
  - `lyricsLineAttachmentRegex` 的第一组是重复捕获 `(\[…\])+`，只留下最后一个时间标签；所以
    `[00:01][00:02][tr]译文` 只把译文挂到 00:02 那一行。
  - `\d` 匹配所有 Unicode 十进制数字（Nd），`[１:00]x` 这种全角数字时间标签能被正则认出，`resolveTimeTag` 里
    `Double("１")!` 随即崩溃。已核实这条路径的两半：旧正则对 `[１:00]` 匹配成功、捕获 `１`；`Double("１")` 返回 `nil`
    （`swift /tmp/spikes/fullwidth-probe.swift`）。`Lyrics("[１:00]x")` 整体崩溃这一点由落地步骤 1 的退出测试确认。
- **平台**
  - RegexBuilder 与 `Regex` 类型要求 macOS 13。LyricsKit 在 `HEAD` 上是 `.macOS(.v10_15)`（`ce5d856` 为了
    FrameworkToolbox 降到这里）；主检出的工作区里已有一处未提交的改动把它改成 `.macOS(.v14)`。
  - LyricsX 的 app 与 helper 是 macOS 12（`Config/Project-Debug.xcconfig:7`、`Project-Release.xcconfig:7`、
    `Config/LyricsX/LyricsX.xcconfig:11`、`Config/LyricsXHelper/LyricsXHelper.xcconfig:6`），`LyricsXPackage` 是
    `.macOS(.v12)`（`LyricsXPackage/Package.swift:57`）。SwiftPM 不许低版本的包依赖高版本的包，所以只要
    LyricsKit 的本地检出是 14，经 workspace 解析本地检出的 LyricsX 就编不过 —— 现在主检出就是这个状态。
  - 正则引擎 `_StringProcessing` 是系统自带的动态库（SDK 里 `libswift_StringProcessing.tbd` 的 install name 是
    `/usr/lib/swift/libswift_StringProcessing.dylib`），同一段 RegexBuilder 代码在不同系统上跑的是不同版本的引擎。
    这里只能在 macOS 27.2 上测。
  - Sparkle 的 `minimumSystemVersion` 来自主 app 的 `LSMinimumSystemVersion`（`Info.plist` 里是
    `$(MACOSX_DEPLOYMENT_TARGET)`），`Scripts/insert-appcast-item.py:89-91` 原样搬进两个更新源，所以提高部署目标后，
    macOS 12、13 的用户自动收不到新版本，不用另改发布流程。
- **基线**：LyricsKit 现有测试 100 个、17 组，全部通过（`queued-build swift test --scratch-path …/SwiftPM/LyricsKit`，
  工作区是 macOS 14 的那份 `Package.swift`）。联网的集成测试默认关闭（`INTEGRATION_TESTS=1` 才跑）。
- **验证过什么**
  - **小实验：RegexBuilder 能否逐位复现旧正则** —— 做法：在一次性包里把 8 个旧模式交给 `NSRegularExpression`，
    把下文「详细设计」里的 RegexBuilder 写法交给 Swift Regex，比对每次匹配的整体范围与每个捕获组的 UTF-16 范围；
    输入是 80 条手写边界例子（`\r\n`、`\r`、U+2028、U+0085、`\v`、`\f`、组合附加符、ZWJ 表情、全角 / 阿拉伯 / 数学数字、
    不换行空格……）、按固定种子从 57 种记号拼出的 6 万条随机串、本机 `~/Music/LyricsX` 的 3162 个 `.lrcx` 全文；
    结论：**505,936 次比对，8 个正则全部 0 差异**；证据：`/Volumes/DerivedData/Agents.noindex/claude/SwiftPM/RegexBuilderSpike/release/Spike`
    → `timeTag: 0 mismatching inputs` …… `rangeAttachment: 0 mismatching inputs`；代码在 `/tmp/spikes/regex-builder/`（不进仓库）。
  - **小实验：比对灵不灵** —— 做法：把 `lyricsLineRegex` 与 `base60TimeRegex` 去掉 `.matchingSemantics(.unicodeScalar)`、
    按 Swift 默认的「整字符」语义跑同一批边界例子；结论：分别报出 3 条与 2 条差异，说明比对能抓到语义差别，
    也说明**必须按 Unicode 标量匹配**；证据：同一程序 → `lyricsLine(grapheme): 3`、`base60Time(grapheme): 2`。
    （第一次把带标量语义的正则包进外层 `Regex { }` 再设整字符语义，内层设置不被覆盖，报 0 差异 —— 那次检查无效，已改正。）
  - **小实验：解析慢多少** —— 做法：对 3162 个文件（24 MiB）按 `Lyrics.init?(_:)` 的顺序跑全部正则（ID 标签、歌词行、
    每行的时间标签、附件行、附件里的三种行内标签），release 构建，各 5 轮；结论：**Swift Regex 慢约 3.5 倍**，
    旧实现中位数 2534 ms、新实现 8839 ms，即每个文件平均约 0.8 ms → 2.8 ms（M3 Ultra）；逐个正则慢 2.5–6 倍，
    只有锚定开头的 `base60TimeRegex` 反而快（64 ms → 2.5 ms）；两边累加的校验和一致（609948692.756）。
    老系统上的引擎版本更旧，慢多少这里测不到。

## 提议方案

1. **8 个正则改写成 RegexBuilder**，名字不变，全部 `.matchingSemantics(.unicodeScalar)`：旧库按 Unicode 码点匹配，
   Swift 默认按整字符匹配，后者把 `\r\n` 和「字母 + 组合附加符」各当一个字符，结果不同（见调研）。
   时间标签 `[mm:ss.xx]` 写成一个不带捕获的私有组件 `timeTag`，`id3TagRegex` 的否定前瞻、`lyricsLineRegex`
   和 `lyricsLineAttachmentRegex` 的时间标签串都复用它。行首行尾用 `Anchor.startOfLine` / `Anchor.endOfLine`
   显式写出，不再靠 `.anchorsMatchLines` 选项改变 `^` `$` 的含义。字符类用内置的 `.digit`、`.whitespace`、
   `.anyNonNewline`，实验证明它们与 ICU 的 `\d`、`\s`、`.` 在 macOS 27 上逐位一致。
2. **每个正则标注输出类型**，读组的地方解构元组，可选组是 `Substring?`；强制解包与失败时的回退值照旧，
   包括全角数字时间标签的崩溃。
3. **`timeTagRegex` 从 `private` 改为 `internal`**，让差分测试能直接比对它。
4. **原实现保留一个版本**：
   - 改写前的 8 个模式原样搬进 `LyricsCore/LegacyRegexPattern.swift`（`import Regex`，名字加 `legacy` 前缀），
     取组的写法也照旧（`match[1]!.content`、`match[3]?.content`）。
   - 新增内部枚举 `LyricsPatternEngine`（`regexBuilder` / `legacy`）。它在第一次用到时从标准 user defaults 读键
     `LyricsKitPatternEngine`，值为 `legacy` 就用原实现，其余（没设、拼错）都用新正则；读一次就记住，改了要重启 app。
     切回原实现的命令：`defaults write com.JH.LyricsX LyricsKitPatternEngine legacy`。
   - 测试经 task-local 的 `LyricsPatternEngine.$override.withValue(_:)` 指定引擎，不改全局状态，并行的测试互不影响。
     附件文字经 `Attachments` 的下标 setter 解析成 `InlineTimeTag`、`RangeAttribute`，没法逐层传参，task-local 也能管到这里。
   - 两套实现只在「从文字里找出哪些片段」这一层分开：新增内部枚举 `LyricsPatternMatching`，每种用法一个静态函数
     （ID 标签、歌词行、附件行、时间标签、长度、行内时间标签及其时长、范围属性），按当前引擎走新正则或原正则，
     返回 `Substring` 组成的元组。去空白、转数字、排序、挂附件这些后续处理两套共用，仍在原来的调用处。
   - `LyricsCore` 这一版仍依赖 `Regex` 产品；下一版删原实现时一起删掉。
5. **LyricsKit 最低系统提到 macOS 14**（工作区那处改动随本提案提交）。**LyricsX 的 app、helper 与
   `LyricsXPackage` 也提到 macOS 14**，小组件维持 15；同步 README、`CLAUDE.md`、`AGENTS.md` 与两处注释和文档。
   LyricsX 不需要为切换开关改代码。
6. **三层测试**（Swift Testing，放 `LyricsKitTests`）：
   - 特征测试 `LyricsParsingCharacterizationTests`：在旧代码上写好并跑通，覆盖 `Lyrics.init?(_:)`、`length`、
     `InlineTimeTag`、`RangeAttribute` 的每条分支和上面三处怪癖；改写后对两种引擎各跑一遍，都必须通过。
   - 差分测试 `LyricsPatternDifferentialTests`：`Support/LegacyLyricsPatterns.swift` 把改写前的 8 个模式和选项
     原样交给 `NSRegularExpression`，作为冻结在测试里的参照（产品里的原实现下一版删掉，这份不删）；对每个正则、
     每条输入，比对两边每次匹配的整体范围与每个捕获组的 UTF-16 范围（没参与匹配记 `nil`）。语料四份：手写边界例子、
     `Fixtures/` 下所有文件的全文与 JSON 里的每个字符串、固定种子生成的 2 万条随机串、本机歌词库（目录不存在就跳过，
     环境变量可改目录）。
   - 引擎对照测试 `LyricsPatternEngineTests`：同一批语料分别用两种引擎跑 `Lyrics(_:)`，把结果按规范顺序（ID 标签按键
     排序、每行的位置与内容、按键排序的附件）写成文本，两边逐字相同；再加 `resolve(from:)` 读开关的几条。
     原先计划的「一次性核对、不提交」由它取代。下一版随原实现一起删。

### 非目标

- 不在这一版删原实现：等带上改写的版本发出去、没有歌词解析出错的报告，下一版再删 `LegacyRegexPattern.swift`、
  `LyricsPatternEngine`、`LyricsPatternEngineTests` 与 `LyricsCore` 对 `Regex` 的依赖，`LyricsPatternMatching` 里的分支
  收成一条。
- 开关不做界面：没有设置项、不进发布说明，只在实现说明里写明命令，给报告问题的用户用。
- `LyricsService` 的正则（`Utilities/RegexPattern.swift` 的 8 个、`NetEase.swift` 的 `netEaseTimeTagFixer`、
  `QQMusicQrcDecrypter.swift` 的两个 `NSRegularExpression`）不动，`Regex` 包依赖也就留着。
- 不修上面三处怪癖（未转义的小数点、附件只挂最后一个时间标签、全角数字崩溃）；要修另开提案，届时把对应的
  特征测试改成新行为。
- 不清理提高最低系统后恒为真的 22 处 `#available` / `@available` 判断（LyricsX 7 个文件、LyricsKit 6 个文件，都 ≤ 14.0），也不删为老系统准备的兼容代码（`PreferenceViewController.swift` 为 macOS 12 自带的 `flask` 符号、`AppleMusicLyricsPanel/Polyfill.swift`），它们的注释仍写着旧的最低系统。
- 不给 LyricsKit 打 tag、不改 LyricsX 对 LyricsKit 的版本锁定；那是发版流程的事（见「影响 › 发布」）。
- 不追性能：不为抵消 3.5 倍的耗时去改解析结构（比如先切行再逐行匹配，切行规则要和 ICU 的行终止符完全一致，
  风险大于收益）。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsKit/Tests/LyricsKitTests/LyricsParsingCharacterizationTests.swift` | 新增 | `Lyrics.init?(_:)`、`length`、`InlineTimeTag`、`RangeAttribute`、`resolveTimeTag` 的特征测试，含全角数字崩溃的退出测试 | 改写前先把现有行为钉住 | 1 |
| `LyricsKit/Package.swift` | 修改 | `platforms` 为 `.macOS(.v14)`；`LyricsCore` 这一版保留 `Regex` 产品依赖 | RegexBuilder 要 macOS 13，用户定为 14；原实现还要用旧库 | 2 |
| `LyricsKit/Sources/LyricsCore/RegexPattern.swift` | 修改 | 8 个正则改写成 RegexBuilder，加私有组件 `timeTag`，标注输出类型，`timeTagRegex` 改 `internal`；`import Regex` 移走 | 本提案的主体 | 2 |
| `LyricsKit/Sources/LyricsCore/LegacyRegexPattern.swift` | 新增 | 改写前的 8 个模式原样搬来（`import Regex`），名字加 `legacy` 前缀 | 第一版保留原实现，下一版整个删 | 2 |
| `LyricsKit/Sources/LyricsCore/LyricsPatternEngine.swift` · `LyricsPatternEngine` | 新增 | 内部枚举 `regexBuilder` / `legacy`；`userDefaultsKey`、`resolve(from:)`、第一次用到时读一次的 `preferred`、task-local 的 `override`、`current` | 隐藏开关，测试按引擎跑 | 2 |
| `LyricsKit/Sources/LyricsCore/LyricsPatternMatching.swift` · `LyricsPatternMatching` | 新增 | 8 个静态函数，按 `LyricsPatternEngine.current` 走新正则或原正则，返回 `Substring` 元组；`resolveTimeTag` 移到这里旁边 | 两套实现只在找片段这一层分开，后续处理共用 | 2 |
| `LyricsKit/Sources/LyricsCore/Lyrics.swift` · `Lyrics.init?(_:)`、`Lyrics.length` | 修改 | 4 处调用改走 `LyricsPatternMatching` 并解构元组 | 跟随上一行 | 2 |
| `LyricsKit/Sources/LyricsCore/LyricsLineAttachment.swift` · `InlineTimeTag.init?(_:)`、`RangeAttribute.init?(_:)` | 修改 | 3 处调用同上 | 同上 | 2 |
| `LyricsKit/Tests/LyricsKitTests/LyricsPatternEngineTests.swift` | 新增 | 两种引擎解析同一批语料、规范化结果逐字相同；`resolve(from:)` 读开关 | 保证原实现这条路还是原样，开关读得对；下一版随原实现删 | 2 |
| `LyricsKit/Tests/LyricsKitTests/Support/LegacyLyricsPatterns.swift` | 新增 | 冻结的 8 个旧模式（`NSRegularExpression`）与 `PatternMatchRecord`（整体与各组的 UTF-16 范围），两边转成记录的辅助函数 | 差分测试的参照 | 2 |
| `LyricsKit/Tests/LyricsKitTests/Support/SeededRandomNumberGenerator.swift` | 新增 | SplitMix64，固定种子 | 随机语料可复现 | 2 |
| `LyricsKit/Tests/LyricsKitTests/LyricsPatternDifferentialTests.swift` | 新增 | 按正则参数化的差分测试：边界例子、夹具、随机串；本机歌词库探针（目录不在就跳过） | 证明改写前后逐位一致 | 2 |
| `LyricsKit/Tests/LyricsKitTests/Support/LyricsTextCorpus.swift` | 新增 | 语料：边界例子、夹具、固定种子的随机串与随机文档、本机歌词库（默认抽样 200 个，`LYRICSKIT_LYRICS_LIBRARY_SWEEP_LIMIT=all` 跑全部，`LYRICSKIT_LYRICS_LIBRARY_DIRECTORY` 换目录）；`containsTrappingTimeTag(_:)` | 差分测试与引擎对照测试共用 | 2 |
| `LyricsX/Config/Project-Debug.xcconfig`、`Project-Release.xcconfig`、`LyricsX/LyricsX.xcconfig`、`LyricsXHelper/LyricsXHelper.xcconfig` | 修改 | `MACOSX_DEPLOYMENT_TARGET` 12.0 → 14.0 | LyricsX 要能依赖 macOS 14 的 LyricsKit | 3 |
| `LyricsX/Config/LyricsXWidget/LyricsXWidget.xcconfig` | 修改 | 注释里的「rest of the project (12.0)」改 14.0 | 注释跟随事实 | 3 |
| `LyricsX/LyricsXPackage/Package.swift` | 修改 | `.macOS(.v12)` → `.macOS(.v14)` | `LyricsXFoundation` 依赖 LyricsKit | 3 |
| `LyricsX/README.md` | 修改 | Requirements 的 macOS 12+ 改 14+ | 用户看得到的要求 | 3 |
| `LyricsX/CLAUDE.md`、`LyricsX/AGENTS.md` | 修改 | 平台一行与 xcconfig 树里的 12.0 改 14；`AGENTS.md` 原来写的 macOS 11 本就过时 | agent 指令跟随事实 | 3 |
| `LyricsX/Scripts/insert-appcast-item.py` | 修改 | 第 89-90 行注释「macOS 12 to 14 still get updates」改成 macOS 14 | 注释跟随事实，逻辑不变 | 3 |
| `LyricsX/Documentations/ReviewDecisions.md` | 修改 | 2026-11-01「Apple Music 风格歌词窗口的开关在 macOS 15 以下是灰的」一条末尾补一行：最低系统提到 14 后，待验证的范围只剩 macOS 14 | 裁决的前提变了 | 3 |
| `LyricsX/Documentations/Internal/LyricsTextPatterns.md` | 新增 | 实现说明：为什么按 Unicode 标量匹配、两套实现怎么切换（命令）、下一版删什么、几层测试各管什么 | 开关的命令要有地方查；下次维护会踩的决定 | 4 |
| `LyricsX/Documentations/README.md` | 修改 | 登记上一行的实现说明 | 文档索引 | 4 |
| `LyricsX/Documentations/Evolutions/0034-regex-builder-lyrics-patterns.md`、`.html`（起草时名为 `draft-regex-builder-lyrics-patterns`），`Evolutions/README.md`，`Documentations/README.md` | 新增 / 修改 | 本提案、网页版与两处索引 | 提案制 | 0 |

## 架构图

```text
LyricsKit/Package.swift
  platforms:  - .macOS(.v10_15)   + .macOS(.v14)
  LyricsCore dependencies: Regex (kept for one release, for LegacyRegexPattern.swift),
                           SwiftCF, FoundationToolbox, CoreFoundationToolbox

Call sites                                   LyricsCore
  Lyrics.init?(_:), Lyrics.length            + LyricsPatternMatching   idTags / lyricsLines / attachmentLines /
  InlineTimeTag.init?(_:)          ──────►                             timeTags / base60Time / inlineTimeTags /
  RangeAttribute.init?(_:)                                             inlineTimeTagDuration / rangeAttributes
                                                 │ switch LyricsPatternEngine.current
                                                 │   (= $override ?? preferred; preferred read once from
                                                 │    UserDefaults "LyricsKitPatternEngine")
                                   .regexBuilder ▼                       ▼ .legacy
                              ~ RegexPattern.swift          + LegacyRegexPattern.swift
                                Swift Regex                   ddddxxx/Regex → NSRegularExpression
                                (stays)                       (deleted next release)

LyricsCore/RegexPattern.swift
  - import Regex
  + import RegexBuilder
  + private let timeTag: Regex<Substring>                 shared, no captures
  ~ timeTagRegex                  Regex<(Substring, Substring, Substring)>          private → internal
  ~ id3TagRegex                   Regex<(Substring, Substring, Substring)>
  ~ lyricsLineRegex               Regex<(Substring, Substring, Substring, Substring?)>
  ~ base60TimeRegex               Regex<(Substring, Substring?, Substring)>
  ~ lyricsLineAttachmentRegex     Regex<(Substring, Substring, Substring, Substring)>
  ~ timeLineAttachmentRegex       Regex<(Substring, Substring)>
  ~ timeLineAttachmentDurationRegex Regex<(Substring, Substring)>
  ~ rangeAttachmentRegex          Regex<(Substring, Substring)>
    all: .matchingSemantics(.unicodeScalar)

Call sites
  ~ Lyrics.init?(_:)              regex.matches(in: s) → LyricsPatternMatching.lyricsLines(in: s); match[n]!.content → tuple fields
  ~ Lyrics.length                 regex.firstMatch(in: s) → LyricsPatternMatching.base60Time(in: s)
  ~ InlineTimeTag.init?(_:)
  ~ RangeAttribute.init?(_:)

LyricsX
  ~ MACOSX_DEPLOYMENT_TARGET 12.0 → 14.0   (app, helper, project; widget stays 15.0)
  ~ LyricsXPackage platforms .v12 → .v14
```

```text
LyricsKitTests
+ LyricsParsingCharacterizationTests      step 1, green on the old code first; later run under both engines
    Lyrics("…") / .length / InlineTimeTag("…") / RangeAttribute("…") → explicit expected values
+ LyricsPatternEngineTests                same corpus, Lyrics(_:) under .legacy and .regexBuilder → same canonical text
                                          (deleted with the legacy engine)
+ LyricsPatternDifferentialTests          step 2
    corpus ── edge cases ─┐
            ── Fixtures/** ┤
            ── 20k seeded random ┤──► for each of the 8 patterns:
            ── ~/Music/LyricsX (skip if absent) ┘     LegacyLyricsPatterns (NSRegularExpression, frozen)
                                                         vs LyricsCore (Swift Regex)
                                                       compare [PatternMatchRecord]: whole match + each group,
                                                       UTF-16 ranges, nil = group did not participate
+ Support/LegacyLyricsPatterns.swift
+ Support/SeededRandomNumberGenerator.swift
```

## 详细设计

### `RegexPattern.swift`

```swift
import Foundation
import RegexBuilder

// Every pattern here matches one Unicode scalar at a time, as the
// NSRegularExpression patterns it replaced did. Swift's default reads
// "\r\n", or a letter and its combining mark, as one character and finds
// different matches. LyricsPatternDifferentialTests compares each pattern
// with its predecessor, kept in Tests/LyricsKitTests/Support/LegacyLyricsPatterns.swift.

/// One time tag, `[mm:ss]` or `[mm:ss.xx]`, minutes optionally signed. No captures.
private let timeTag = Regex {
    "["
    Optionally(.anyOf("+-"))
    OneOrMore(.digit)
    ":"
    OneOrMore(.digit)
    Optionally {
        "."
        OneOrMore(.digit)
    }
    "]"
}

/// A time tag's minutes and seconds: `[-1:02.5]` → ("-1", "02.5").
let timeTagRegex: Regex<(Substring, Substring, Substring)> = Regex {
    "["
    Capture {
        Optionally(.anyOf("-+"))
        OneOrMore(.digit)
    }
    ":"
    Capture {
        OneOrMore(.digit)
        Optionally {
            "."
            OneOrMore(.digit)
        }
    }
    "]"
}
.matchingSemantics(.unicodeScalar)

func resolveTimeTag(_ timeTags: String) -> [TimeInterval] {
    timeTags.matches(of: timeTagRegex).map { match in
        let (_, minutes, seconds) = match.output
        let minutesValue = Double(minutes)!
        let secondsValue = Double(seconds)!
        return minutesValue * 60 + secondsValue
    }
}

/// A line that is one ID tag, `[key:value]`, and not a time tag: (key, value).
let id3TagRegex: Regex<(Substring, Substring, Substring)> = Regex {
    Anchor.startOfLine
    NegativeLookahead { timeTag }
    "["
    Capture { OneOrMore(.anyNonNewline, .reluctant) }
    ":"
    Capture { OneOrMore(.anyNonNewline) }
    "]"
    Anchor.endOfLine
}
.matchingSemantics(.unicodeScalar)

/// A lyrics line: (time tags, content, translation in 【】 if any). A line whose
/// time tags are followed by `[` is an attachment line and does not match.
let lyricsLineRegex: Regex<(Substring, Substring, Substring, Substring?)> = Regex {
    Anchor.startOfLine
    Capture { OneOrMore { timeTag } }
    NegativeLookahead { "[" }
    Capture { ZeroOrMore(CharacterClass.anyOf(["【", "\n", "\r"] as [Character]).inverted) }
    Optionally {
        "【"
        Capture { ZeroOrMore(.anyNonNewline) }
        "】"
    }
}
.matchingSemantics(.unicodeScalar)

/// `[length:]`'s value, `m:ss` or `ss`, with optional fraction: (minutes, seconds).
/// The fraction separator is any character, as it always was.
let base60TimeRegex: Regex<(Substring, Substring?, Substring)> = Regex {
    Anchor.startOfSubject
    ZeroOrMore(.whitespace)
    Optionally {
        Capture { OneOrMore(.digit) }
        ":"
    }
    Capture {
        OneOrMore(.digit)
        Optionally {
            CharacterClass.anyNonNewline
            OneOrMore(.digit)
        }
    }
    ZeroOrMore(.whitespace)
    Anchor.endOfSubjectBeforeNewline
}
.matchingSemantics(.unicodeScalar)

/// An attachment line, `[mm:ss][tag]content`: (last time tag, tag, content).
let lyricsLineAttachmentRegex: Regex<(Substring, Substring, Substring, Substring)> = Regex {
    Anchor.startOfLine
    OneOrMore { Capture { timeTag } }
    "["
    Capture { OneOrMore(.anyNonNewline, .reluctant) }
    "]"
    Capture { ZeroOrMore(.anyNonNewline) }
}
.matchingSemantics(.unicodeScalar)

/// An inline time tag, `<milliseconds,index>`: ("milliseconds,index").
let timeLineAttachmentRegex: Regex<(Substring, Substring)> = Regex {
    "<"
    Capture {
        OneOrMore(.digit)
        ","
        OneOrMore(.digit)
    }
    ">"
}
.matchingSemantics(.unicodeScalar)

/// An inline time tag line's duration, `<milliseconds>`: ("milliseconds").
let timeLineAttachmentDurationRegex: Regex<(Substring, Substring)> = Regex {
    "<"
    Capture { OneOrMore(.digit) }
    ">"
}
.matchingSemantics(.unicodeScalar)

/// A range attribute, `<content,start,end>`: ("content,start,end").
let rangeAttachmentRegex: Regex<(Substring, Substring)> = Regex {
    "<"
    Capture {
        OneOrMore(CharacterClass.anyOf(",").inverted)
        ","
        OneOrMore(.digit)
        ","
        OneOrMore(.digit)
    }
    ">"
}
.matchingSemantics(.unicodeScalar)
```

小实验里跑过的正是这套写法（类型标注与注释除外）。

### 引擎开关

```swift
/// Which patterns LyricsCore reads lyrics text with.
enum LyricsPatternEngine: String, CaseIterable, Sendable {
    /// The RegexBuilder patterns in RegexPattern.swift. The default.
    case regexBuilder
    /// The NSRegularExpression patterns they replaced, in LegacyRegexPattern.swift,
    /// kept for one release in case the rewrite misreads some lyrics.
    case legacy

    static let userDefaultsKey = "LyricsKitPatternEngine"
    static let `default`: LyricsPatternEngine = .regexBuilder

    /// Read from the standard user defaults the first time it is needed; a change takes a relaunch.
    static let preferred = resolve(from: .standard)

    /// Pins the engine for the code a test runs, without touching the process-wide choice.
    @TaskLocal static var override: LyricsPatternEngine?

    static var current: LyricsPatternEngine { override ?? preferred }

    static func resolve(from userDefaults: UserDefaults) -> LyricsPatternEngine {
        userDefaults.string(forKey: userDefaultsKey).flatMap(LyricsPatternEngine.init(rawValue:)) ?? .default
    }
}
```

### 找片段这一层

```swift
/// What LyricsCore reads out of lyrics text, found by the engine `LyricsPatternEngine.current` names.
enum LyricsPatternMatching {
    static func identifierTags(in text: String) -> [(key: Substring, value: Substring)]
    static func lyricsLines(in text: String) -> [(timeTags: Substring, content: Substring, translation: Substring?)]
    static func attachmentLines(in text: String) -> [(lastTimeTag: Substring, tag: Substring, content: Substring)]
    static func timeTags(in text: String) -> [(minutes: Substring, seconds: Substring)]
    static func base60Time(in text: String) -> (minutes: Substring?, seconds: Substring)?
    static func inlineTimeTags(in text: String) -> [Substring]          // "milliseconds,index"
    static func inlineTimeTagDuration(in text: String) -> Substring?    // "milliseconds"
    static func rangeAttributes(in text: String) -> [Substring]         // "content,start,end"
}

// Each function is one switch, e.g.:
static func lyricsLines(in text: String) -> [(timeTags: Substring, content: Substring, translation: Substring?)] {
    switch LyricsPatternEngine.current {
    case .regexBuilder:
        return text.matches(of: lyricsLineRegex).map { match in
            let (_, timeTags, content, translation) = match.output
            return (timeTags, content, translation)
        }
    case .legacy:
        return legacyLyricsLineRegex.matches(in: text).map { match in
            (match[1]!.content, match[2]!.content, match[3]?.content)
        }
    }
}
```

原实现一侧取组的写法照搬旧调用处（`match[n]!` 强制解包、可选组 `?.content`、附件内容 `?? ""`）。

### 调用处

```swift
// Lyrics.init?(_:)
LyricsPatternMatching.identifierTags(in: description).forEach { identifierTag in
    let key = identifierTag.key.trimmingCharacters(in: .whitespaces)
    let value = identifierTag.value.trimmingCharacters(in: .whitespaces)
    if !value.isEmpty {
        idTags[.init(key)] = value
    }
}

let lines = LyricsPatternMatching.lyricsLines(in: description).flatMap { lyricsLine -> [LyricsLine] in
    let positions = resolveTimeTag(String(lyricsLine.timeTags))
    var line = LyricsLine(content: String(lyricsLine.content), position: 0)
    if let translation = lyricsLine.translation, !translation.isEmpty {
        line.attachments[.translation()] = String(translation)
    }
    return positions.map { position in
        var positionedLine = line
        positionedLine.position = position
        return positionedLine
    }
}.sorted { $0.position < $1.position }

LyricsPatternMatching.attachmentLines(in: description).forEach { attachmentLine in
    for position in resolveTimeTag(String(attachmentLine.lastTimeTag)) { … attachments[.init(String(attachmentLine.tag))] = String(attachmentLine.content) … }
}

// resolveTimeTag(_:)
LyricsPatternMatching.timeTags(in: timeTags).map { timeTag in
    let minutes = Double(timeTag.minutes)!
    let seconds = Double(timeTag.seconds)!
    return minutes * 60 + seconds
}

// Lyrics.length
guard let lengthTag = idTags[.length],
      let lengthComponents = LyricsPatternMatching.base60Time(in: lengthTag) else { return nil }
let minutes = lengthComponents.minutes.flatMap { Double($0) } ?? 0
let seconds = Double(lengthComponents.seconds) ?? 0
return minutes * 60 + seconds

// InlineTimeTag.init?(_:)
tags = LyricsPatternMatching.inlineTimeTags(in: description).compactMap { Tag(String($0)) }
if let duration = LyricsPatternMatching.inlineTimeTagDuration(in: description) { durationMSec = Int(duration) }

// RangeAttribute.init?(_:)
attributes = LyricsPatternMatching.rangeAttributes(in: description).compactMap { Attribute(String($0)) }
```

求值顺序与旧代码一致：先解析时间标签再建行，先算分钟再算秒、两者各自强制解包。
改动行里的缩写变量名（`len`、`l`、`str`、`matchs`、`min`、`sec`）顺手改成完整名字；没改动的行不碰。

### 差分测试的比对单位

```swift
/// One match, as UTF-16 ranges: the whole match first, then each capture group,
/// `nil` where a group did not take part.
struct PatternMatchRecord: Equatable {
    var groupRanges: [Range<Int>?]
}

enum LyricsPattern: String, CaseIterable {
    case timeTag, id3Tag, lyricsLine, base60Time, lyricsLineAttachment,
         timeLineAttachment, timeLineAttachmentDuration, rangeAttachment

    /// The pattern before the RegexBuilder rewrite, verbatim, with its options.
    var legacyExpression: NSRegularExpression { … }

    /// The pattern LyricsCore uses now, type-erased for comparison.
    var currentRegex: Regex<AnyRegexOutput> { … }   // Regex<AnyRegexOutput>(lyricsLineRegex) …
}
```

旧侧用 `NSRegularExpression.matches(in:range:)` 的 `range(at:)`；新侧用 `String.matches(of:)`，`AnyRegexOutput`
每个元素的 `range` 经 `utf16Offset(in:)` 换算。比较的是范围而不只是文字，所以「匹配到同样的字、但位置不同」
也会被抓到。随机语料用实验里的 57 种记号（时间标签片段、标点、各种换行与空白、组合附加符、表情、全角与其他
Unicode 数字、常见 ID 标签名……），每条 0–30 个记号，种子写死；失败信息带输入的转义形式和前三次匹配的两边记录，
一次断言最多报 6 条，避免刷屏。

特征测试的全角数字一条用 Swift Testing 的退出测试（`#expect(processExitsWith: .failure) { _ = Lyrics("[１:00]x") }`），
测试名写明这是已知问题；以后修这个崩溃时把它改成新行为。

## 替代方案考量

- **不改，保留 `NSRegularExpression`**：快约 3.5 倍，零风险。否决理由是用户要的正是改写，可读性和类型安全是目的；
  耗时差在每个文件 2 ms 量级，解析发生在搜索结果到达与读本地歌词时，不在逐帧的路径上。
- **Swift 正则字面量 `/…/`**：同样要 macOS 13，写法最接近旧字符串、也有类型化输出。用户点名要 RegexBuilder，否决。
- **按 Swift 默认的整字符语义匹配**：实验里边界例子就报出差异（`\r\n`、组合附加符），否决。
- **所有字符类都写成显式集合**（不用 `.digit`、`.whitespace`、`.anyNonNewline`）：为了减少对系统里引擎版本的依赖。
  内置类在 macOS 27 上与 ICU 逐位一致、读起来更清楚，显式集合要手抄 ICU 的 Nd、White_Space 与行终止符清单，
  抄错的风险不比引擎差异小。否决；老系统上的差异风险记在「影响」里。
- **`TryCapture` 直接把分钟、秒转成 `Double`**：转换失败时匹配会回溯跳过，全角数字从崩溃变成忽略这一行 —— 是行为改变，
  否决，留给修怪癖的提案。
- **用 `Reference` 按名字取组**：要为每个组另外声明一个全局 `Reference`，而元组输出在类型里就带着组数与可选性，
  解构时起名即可。否决。
- **顺带统一 `LyricsService` 那份副本**：会把 KRC、QRC、网易云的解析也换到新引擎上，要再做一轮同样规模的差分测试。
  不在用户点名的范围里，否决（见非目标）。
- **LyricsKit 只提到 13、或保持 12 并让新旧两套并存**：用户定为两边都提到 14。
- **开关做成 LyricsKit 的公开 API、由 LyricsX 启动时设置**：多一个下一版就要删的公开类型，删时又是一次破坏性变更；
  LyricsKit 自己读 user defaults，LyricsX 一行代码都不用改，`LyricsXPackage` 的动画变体开关也是这样读的
  （`AnimationVariants.swift` 的 `resolve(from:)`）。否决。
- **两套同时跑、比对结果写日志（影子模式）**：每次解析多花原实现那 0.8 ms，日志只留在用户自己的机器上，没人会看到；
  维护者机器上的比对由引擎对照测试和本机歌词库探针做。否决。
- **默认走原实现、新正则做成可选**：新正则就没人在真实环境里用，「这一版没问题」也就无从判断。否决。
- **两套实现各自一份完整的调用处**（原函数体原样复制一份）：`Lyrics.init?(_:)` 挂附件要用 `Lyrics.swift` 里
  `fileprivate` 的 `lineIndex(of:)`，复制就得在同一个文件里放两份初始化逻辑；而两边真正不同的只有找片段这一步。否决。

## 影响

### 用户可见变化

- 歌词解析结果不变：同一份歌词文件、同一条搜索结果，解析出的行、时间、翻译、ID 标签与行内标签和改写前逐位相同
  （差分测试与一次性核对保证，仅限测试所在的 macOS 27）。
- **macOS 12、13 的用户不再收到更新**，停在最后一个支持它们的版本。

### 可发现性

- 下一版发布说明必须写明最低系统要求提高到 macOS 14（中英两份）；README 的 Requirements 同步改。
- 解析本身没有界面，无所谓默认开关。

### 数据与配置兼容

- 偏好设置、歌词库文件、钥匙串都不受影响；歌词库文件仍按原格式读写。

### 平台与最低版本

- LyricsX app 与 helper：macOS 12 → 14；小组件维持 15。LyricsKit：macOS 10.15 → 14。
- 正则引擎随系统发布，macOS 14–26 上的引擎版本比测试所在的 27.2 旧。实验证明内置字符类与 ICU 在 27.2 上一致，
  旧版本上是否有差异测不到。需要时可以把差分测试拿到 macOS 26 虚拟机里跑一次（本提案不做）。
- 解析耗时约为原来的 3.5 倍（见调研），老系统上的引擎可能更慢。

### 发布

- 无新权限、entitlement 或隐私清单条目；公证不受影响。
- Sparkle：两个更新源的 `minimumSystemVersion` 自动变成 14.0，macOS 12、13 的用户不会看到这次更新。
- LyricsKit 提高最低系统对依赖方是破坏性变更，下次打 tag 按大版本走（2.0.0）；LyricsX 发版前照 `CLAUDE.md`
  的顺序打 tag、改 `exact:` 锁定。
- 在这之前，发版构建仍解析 LyricsKit 1.13.1（锁定的 tag），不受本提案影响；本地 workspace 构建用本地检出，
  所以 LyricsX 的部署目标必须和 LyricsKit 的改动同时落地。
- 带上改写的那一版里原实现还在；有用户报告歌词解析出错时，先让对方执行
  `defaults write com.JH.LyricsX LyricsKitPatternEngine legacy` 并重启 app，看问题是否消失。那一版之后没有这类报告，
  下一版删原实现（见非目标第一条）。

## 落地步骤

1. **特征测试，在旧代码上跑通**（已完成）—— 改动地图第 1 行
   - 行为：`identifierTagsAreTrimmedAndEmptyValuesDropped`
   - 行为：`aTimeTagIsNeverAnIdentifierTag`
   - 行为：`anIdentifierTagValueRunsToTheLastBracketOfItsLine`
   - 行为：`aLineWithSeveralTimeTagsBecomesOneLinePerTag`
   - 行为：`linesAreSortedByPosition`
   - 行为：`signedAndFractionalTimeTagsResolveToSeconds`
   - 行为：`aLineStartsOnlyAtTheBeginningOfALine`
   - 行为：`textInCornerBracketsBecomesTheTranslation`
   - 行为：`theTranslationRunsToTheLastClosingBracket`
   - 行为：`anEmptyTranslationIsNotKept`
   - 行为：`aLineWhoseTimeTagsAreFollowedByABracketIsNotALyricsLine`
   - 行为：`anAttachmentLineAppliesToItsLastTimeTagOnly`
   - 行为：`anAttachmentReachesOnlyALineAtExactlyItsPosition`
   - 行为：`anAttachmentTagEndsAtTheFirstClosingBracket`
   - 行为：`inlineTimeTagAttachmentsParseIntoTags`
   - 行为：`furiganaAttachmentsParseIntoRanges`
   - 行为：`carriageReturnAndCRLFLineEndingsParseLikeLineFeeds`
   - 行为：`otherLineSeparatorsStayInsideTheContent`
   - 行为：`aDocumentWithoutTimedLinesIsNil`
   - 行为：`lengthReadsMinutesAndSecondsOrSecondsAlone`
   - 行为：`lengthTreatsAnyCharacterAsTheFractionSeparator`
   - 行为：`inlineTimeTagReadsTagsAndDuration`
   - 行为：`inlineTimeTagNeedsAtLeastOneTag`
   - 行为：`rangeAttributeReadsContentAndBounds`
   - 行为：`rangeAttributeContentRunsToItsFirstComma`
   - 行为：`fullWidthDigitTimeTagsStillCrash`（已知问题，退出测试；在旧代码上通过，确认了崩溃）
2. **RegexBuilder 改写、保留原实现、差分与引擎对照测试**（已完成）—— 改动地图第 2–13 行
   - 行为：`eachPatternMatchesItsPredecessorOnEdgeCases`
   - 行为：`eachPatternMatchesItsPredecessorOnFixtures`
   - 行为：`eachPatternMatchesItsPredecessorOnSeededRandomInput`
   - 行为：`eachPatternMatchesItsPredecessorOnTheLyricsLibrary`（目录不在就跳过）
   - 行为：`bothEnginesParseTheCorpusIdentically`（边界例子、夹具、随机文档）
   - 行为：`bothEnginesParseTheLyricsLibraryIdentically`（目录不在就跳过）
   - 行为：`theRegexBuilderEngineIsTheDefault`
   - 行为：`legacyInTheUserDefaultsSelectsTheLegacyEngine`
   - 行为：`anUnknownUserDefaultsValueFallsBackToTheDefault`
   - 行为：`aTestCanPinTheEngine`
   - 行为：步骤 1 的特征测试对两种引擎各跑一遍、都通过；原有 100 个测试照旧全部通过
3. **LyricsX 最低系统提到 macOS 14**（已完成）—— 改动地图第 14–20 行
   - 行为：LyricsX 经 workspace（本地 LyricsKit）Debug 构建通过
   - 行为：`LyricsXPackage` 的 `LyricsXFoundationTests` 照旧通过
   - 行为：`python3 -m unittest discover -s Scripts/Tests` 照旧通过
4. **实现说明与收尾**（实现说明已完成）—— 改动地图第 21–22 行
   - 行为：`Documentations/Internal/LyricsTextPatterns.md` 写明标量语义的理由、切回原实现的命令、下一版删什么、各层测试管什么
   - 收尾：判断术语；LyricsKit、LyricsX 推送集成分支后，父仓库更新两个指针

**收尾时必须判断两件事**（判断结果写进决策日志，不允许沉默跳过）：

- **要不要配套专题文章** —— 有「从 API 签名看不出来的调用方契约」就写使用指南；有「下次维护会踩、
  代码本身看不出来的决策」就写实现说明。写了就登记到头部的「配套文档」。
- **有没有引入新术语** —— 有就同批次登记进术语表。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-07 | Created as Draft | 用户要求把 `LyricsCore/RegexPattern.swift` 的正则改写成 RegexBuilder，并用完整的测试保证行为不变 |
| 2026-12-07 | 可选工序 | 用了做小实验；没用带验收、独立方案对比 |
| 2026-12-07 | 最低系统定为 macOS 14 | RegexBuilder 要 macOS 13，而 LyricsX 支持 macOS 12；用户在「两边提到 13」「两边提到 14」「保持 12、两套并存」中选了 14 |
| 2026-12-07 | 小实验结论 | 内置字符类加 Unicode 标量语义与旧正则 0 差异；整字符语义有差异；解析慢约 3.5 倍 |
| 2026-12-08 | 用户批准，开始实现 | 接受约 3.5 倍的解析耗时；追加要求：第一个带上改写的版本同时保留原实现，没有问题下一版再删 |
| 2026-12-08 | 原实现的保留方式 | 默认走新正则（否则无从判断它有没有问题）；隐藏的 user defaults 键 `LyricsKitPatternEngine` = `legacy` 切回原实现，由 LyricsKit 自己读、第一次用到时读一次；两套只在找片段这一层分开；测试用 task-local 指定引擎。替代做法见「替代方案考量」 |
| 2026-12-08 | 改动范围随之调整 | `LyricsCore` 这一版保留 `Regex` 依赖；原计划的一次性核对改成提交的引擎对照测试；增加实现说明 `LyricsTextPatterns.md` |
| 2026-12-08 | 可选工序（开工时） | 在当前会话里实现，不交给 subagent；不带验收（沿用写提案时的选择） |
| 2026-12-08 | 步骤 1 完成 | 26 个特征测试在旧代码上全部通过；逐字时间不合字数被丢弃一条已有 `SynchronizedTextTimingTests` 覆盖，特征测试改测 `tt`、`fu` 附件的解析 |
| 2026-12-08 | 步骤 2 完成 | LyricsKit 136 个测试全部通过（原有 100、特征 26、差分 4、引擎 6）；本机全部 3162 个歌词文件上差分与引擎对照也都相同。临时改坏两处（去掉 `lyricsLineRegex` 的标量语义、新引擎读 ID 标签时键值对调），差分、引擎对照与特征测试共 8 个变红，恢复后全绿 |
| 2026-12-08 | 原实现保留三处 `try!` | 带 `options:` 的三个模式在原代码里走会抛错的 `String` 重载，`try!` 不可少；其余五处原来就走不抛错的 `StaticString` 重载、编译器报 `try!` 多余，去掉，选中的重载不变。模式与选项和原文件逐字相同 |
| 2026-12-08 | 语料单独成文件 | `Support/LyricsTextCorpus.swift`，差分与引擎对照测试共用；本机歌词库默认抽样 200 个文件，照 LyricsX 歌词库探针的做法用环境变量放大或换目录，平时整套测试 4 秒内跑完 |
| 2026-12-08 | 引擎对照测试跳过会崩溃的文档 | 含非 ASCII 数字时间标签的文档两种引擎都会崩溃（已知问题），对照时跳过；崩溃本身由特征测试的退出测试对两种引擎分别钉住 |
| 2026-12-08 | 步骤 3 完成 | LyricsX 经 workspace（本地 LyricsKit）Debug 构建通过，11 条警告都是原有的（macOS 10.14 起废弃的 API、第三方包），没有因提高最低系统而新增的；`LyricsXFoundationTests` 292 个通过（1 个是原有的已知问题），`Scripts/Tests` 6 个通过 |
| 2026-12-08 | 步骤 4：配套文档 | 写实现说明 `Internal/LyricsTextPatterns.md`：标量语义、内置字符类、两套实现的分界、开关怎么读、参照为什么冻结在测试里，以及切回原实现的命令与下一版要删的清单；登记进文档索引 |
| 2026-12-08 | 步骤 4：术语 | 新增「正则引擎（pattern engine）」一条，把 `LyricsPatternEngine` 与「翻译引擎」、系统的 `_StringProcessing` 分开；下一版删 `legacy` 时一起删 |
| 2026-12-08 | 自审第 1 轮 | 2 条发现，都已修：新写的标识符用了缩写 `id`，改成 `identifierTags(in:)` 等（`id3` 作为 ID3 格式名保留，记入已裁决清单）；网页版没跟上 Markdown，重新同步 |
| 2026-12-08 | 自审第 2 轮 | 结论 clean，第 1 轮两条确认修好。两条建议：注释里仍写着 macOS 12 的兼容代码不改，归入非目标里的兼容清理；语料缺 Prepend 字符（U+0600 会和下一个字符合成一个字符，只有逐标量试起点才找得到那里的匹配），补进边界例子与随机记号。另行验证过：按字符匹配时 `"\u{600}[00:01]a"` 里找不到时间标签，按标量匹配找得到；补完后测试全过 |
| 2026-12-08 | 自审第 3 轮 | 结论 clean，第 2 轮两条确认处理妥当。一条建议：「下一版删原实现」的清单漏了术语表的「正则引擎」一条与文档索引里的这个词，已补进实现说明与 `LegacyRegexPattern.swift` 的注释；这是最后一轮，这条修复没有再复审 |
| 2026-12-08 | 实现完成，待用户看过后收尾 | 自审三轮：第 1 轮 2 条、第 2 轮 2 条、第 3 轮 1 条，修了 4 条，1 条（注释里仍写着 macOS 12 的兼容代码）归入非目标；文档判断：实现说明与术语已同批落地，提案网页版已同步 |
| 2026-12-08 | 落地为 0034，状态改 Implemented | 用户看过后收尾，两个仓库的功能分支都已合进 `develop`。后续项：带上改写的版本没有解析出错的报告后，下一版删原实现（清单在实现说明「后续工作」）；兼容代码清理与三处怪癖另开改动；`LyricsService` 的正则留在旧库。配套文档与术语已同批落地，不需要使用指南 |
