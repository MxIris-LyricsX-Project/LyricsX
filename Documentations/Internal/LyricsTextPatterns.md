# 读歌词文本的正则：实现说明

> 配套提案：[0034 LyricsKit 的歌词格式正则改用 RegexBuilder，最低系统提到 macOS 14](../Evolutions/0034-regex-builder-lyrics-patterns.md)
>
> 面向维护者。代码在 LyricsKit 的 `Sources/LyricsCore/`，测试在 `Tests/LyricsKitTests/`。

## 背景与目标

LyricsKit 的 `LyricsCore` 用 8 个正则读歌词文本：LRC 歌词行、ID 标签、`[length:]`、附件行，以及附件里的
行内时间标签和范围属性（注音、罗马音）。`Lyrics.init?(_:)`、`Lyrics.length`、`InlineTimeTag.init?(_:)`、
`RangeAttribute.init?(_:)` 都靠它们。它们原来是交给 `ddddxxx/Regex`（`NSRegularExpression` 的薄包装）的一行
字符串，现在是 RegexBuilder，捕获组的个数与可选性写进了类型。目标是**读出的东西逐位不变**，连原有的怪癖也一样。

带上改写的第一个版本里，原来的 `NSRegularExpression` 实现还留着，可以切回去；那个版本没有歌词解析出错的报告，
下一版就删掉（见「后续工作」）。

## 关键设计决策

### 一、按 Unicode 标量匹配，而不是按字符

每个模式都带 `.matchingSemantics(.unicodeScalar)`。`NSRegularExpression`（ICU）一次匹配一个码点；Swift 的正则
默认一次匹配一个字符（grapheme cluster），会把 `\r\n`、「字母 + 组合附加符」各当成一个字符。差别是实打实的：
按默认语义，`[^【\n\r]*` 会把 `\r\n` 整个吞进歌词内容，`base60TimeRegex` 的「任意字符」会把 `1é5` 里的 `é`
连同它的附加符一起吃掉。标量语义还决定了匹配从哪里开始找：U+0600 这类 Prepend 字符会和后面的 `[` 合成一个字符，按字符前进
就跳过了那个 `[`，`"\u{600}[00:01]a"` 里一个时间标签也找不到。改写时做过对照：去掉这一句，差分测试在边界例子上马上报出差异。**新增或修改模式时不要
漏掉它。**

### 二、字符类用内置的，不手抄 ICU 的集合

`\d`、`\s`、`.` 分别写成 `.digit`、`.whitespace`、`.anyNonNewline`。在标量语义下它们与 ICU 的结果逐位一致：
两边的 `\d` 都认所有 Unicode 十进制数字（所以全角数字也算）；`\s` 和 `.` 在最容易分歧的字符上（`\v`、`\f`、`\r`、
U+0085、U+00A0、U+2028、U+2029、U+3000）也给出同样的匹配。这是在 macOS 27.2 上用 50 多万次比对得出的结论，
不是读文档推出来的；比对只说明两边一致，没有逐一确认每个字符各自算不算空白或换行。

否掉的做法是把这些集合手抄成显式的 `CharacterClass.anyOf(...)`，以免依赖系统的正则引擎的版本。手抄要照搬 ICU
的 Nd、White_Space 和行终止符清单，抄错的风险不比引擎差异小，读起来也更费劲。

### 三、行首行尾用 `Anchor` 写明

原来三个模式靠 `.anchorsMatchLines` 改变 `^` `$` 的含义。现在直接写 `Anchor.startOfLine` / `Anchor.endOfLine`，
`base60TimeRegex` 写 `Anchor.startOfSubject` / `Anchor.endOfSubjectBeforeNewline`（对应旧模式不带多行选项的
`^` 与 `$`：`$` 允许末尾跟一个换行）。读模式时不用再去找选项。

### 四、两套实现只在「找片段」这一层分开

`LyricsPatternMatching` 的 8 个静态函数是调用处唯一碰到正则的地方：按 `LyricsPatternEngine.current` 走新正则，
或者走 `LegacyRegexPattern.swift` 里原样保留的旧模式，返回 `Substring` 组成的元组。去空白、转数字（包括强制解包）、
排序、挂附件这些后续处理两套共用，仍在原来的调用处。

否掉的做法是把旧的调用处整段复制一份：`Lyrics.init?(_:)` 挂附件要用 `Lyrics.swift` 里 `fileprivate` 的
`lineIndex(of:)`，复制就得在同一个文件里放两份初始化逻辑，而两边真正不同的只有找片段这一步。

### 五、开关由 LyricsKit 自己读，第一次用到时读一次

`LyricsPatternEngine.preferred` 在第一次解析时从标准 user defaults 读键 `LyricsKitPatternEngine`：值为 `legacy`
走旧实现，没设、拼错或其他任何值都走新正则。它是 `static let`，所以改了要重启 app。

否掉的做法是把开关做成 LyricsKit 的公开 API、由 LyricsX 在启动时设置：那会多一个下一版就要删的公开类型，删时又是
一次破坏性变更；而由库自己读 defaults，LyricsX 一行代码都不用改（`LyricsXPackage` 的动画变体开关也是这样读的）。

测试不碰这个全局选择：`LyricsPatternEngine.$override.withValue(_:)` 是 task-local，只对当前测试里运行的代码生效，
并行的测试互不影响。附件文字是经 `Attachments` 的下标 setter 解析成 `InlineTimeTag`、`RangeAttribute` 的，没法
逐层传参，task-local 恰好也能管到那里。

### 六、差分测试的参照冻结在测试里

`Tests/LyricsKitTests/Support/LegacyLyricsPatterns.swift` 把旧的 8 个模式和选项原样抄了一份，直接交给
`NSRegularExpression`，而不是去调用产品里的 `LegacyRegexPattern.swift`。产品里的那份下一版就删；测试里的这份
永久保留，以后谁改了模式，差分测试仍然拿最初的行为来比。要有意改变某个模式的行为时，同时改这里的参照和特征测试，
并在提交里写明。

## 模块结构

```
LyricsKit/Sources/LyricsCore/
├── RegexPattern.swift           # the RegexBuilder patterns, one shared time-tag component
├── LyricsPatternMatching.swift  # what callers use: one function per kind of piece, plus resolveTimeTag(_:)
├── LyricsPatternEngine.swift    # regexBuilder / legacy, the user-defaults key, the task-local override
├── LegacyRegexPattern.swift     # the NSRegularExpression patterns, verbatim, for one release
├── Lyrics.swift                 # init?(_:), length: trimming, numbers, sorting, attaching
└── LyricsLineAttachment.swift   # InlineTimeTag.init?(_:), RangeAttribute.init?(_:)

LyricsKit/Tests/LyricsKitTests/
├── LyricsParsingCharacterizationTests.swift  # what parsing reads, quirks included, under both engines
├── LyricsPatternDifferentialTests.swift      # each pattern against its frozen predecessor, match by match
├── LyricsPatternEngineTests.swift            # the switch, and both engines parsing the same text alike
└── Support/
    ├── LegacyLyricsPatterns.swift            # the frozen predecessors, PatternMatchRecord
    ├── LyricsTextCorpus.swift                # edge cases, fixtures, seeded random input, the local library
    └── SeededRandomNumberGenerator.swift
```

## 切回原实现

用户报告歌词解析出错（行缺了、时间不对、翻译或注音没了）时，先让对方切回原实现，看问题是否消失：

```bash
defaults write com.JH.LyricsX LyricsKitPatternEngine legacy   # then quit and reopen the app
defaults delete com.JH.LyricsX LyricsKitPatternEngine         # back to the RegexBuilder patterns
```

Debug 构建的 bundle ID 是 `dev.JH.LyricsX`。切回后问题消失，就说明新正则在那份歌词上和旧的不一致：把那份歌词
加进 `LyricsTextCorpus.edgeCases`，差分测试会指出是哪个模式、哪一组。

## 与提案的差异

无实质差异。实现中定下的细节（三处带 `options:` 的旧模式保留 `try!`、语料单独成文件、引擎对照测试跳过会崩溃的
文档）都记在提案的决策日志里。

## 验证

- **特征测试**（26 个，每个对两种引擎各跑一遍）：ID 标签、多时间标签、排序、带符号与小数的时间标签、翻译、附件行、
  `tt` 与 `fu` 附件、各种换行、空文档、长度、行内时间标签与范围属性，以及三处怪癖。在改写之前写好，并在旧代码上跑通。
- **差分测试**（每个模式 4 组语料）：手写边界例子、`Fixtures/` 下所有文件与 JSON 里的每个字符串、固定种子生成的 2 万条
  随机串、本机歌词库。比较每次匹配的整体与每个捕获组的 UTF-16 范围，比的是位置而不只是文字。
- **引擎对照测试**：同一批语料（含 5000 份按行拼出的随机歌词文档）分别用两种引擎跑 `Lyrics(_:)`，规范化之后逐字相同；
  另测开关的读取。
- **测试能变红**：改写时临时去掉 `lyricsLineRegex` 的标量语义、把新引擎读 ID 标签的键值对调，三类测试共 8 个变红。
- 本机歌词库默认抽样 200 个文件。跑全部文件、或换一个目录：

```bash
cd LyricsKit
LYRICSKIT_LYRICS_LIBRARY_SWEEP_LIMIT=all swift test --filter "OnTheLyricsLibrary|ParseTheLyricsLibraryIdentically"
LYRICSKIT_LYRICS_LIBRARY_DIRECTORY=/path/to/lyrics swift test --filter "OnTheLyricsLibrary|ParseTheLyricsLibraryIdentically"
```

2026-12-08 在 macOS 27.2 上跑过全部 3162 个文件，都相同。

## 已知降级

- **解析慢约 3.5 倍**：3162 个文件（24 MiB）按 `Lyrics.init?(_:)` 的顺序跑全部正则，release 构建下旧实现约 2.5 秒、
  新实现约 8.8 秒，即每个文件平均约 0.8 ms → 2.8 ms（M3 Ultra）。逐个模式慢 2.5–6 倍，只有锚定开头的
  `base60TimeRegex` 反而更快。解析发生在搜索结果到达与读本地歌词时，不在逐帧的路径上。
- **只在 macOS 27.2 上验证过**：系统的正则引擎 `_StringProcessing` 是系统自带的动态库，macOS 14–26 上跑的是更旧的版本，
  那里与 ICU 是否同样逐位一致测不到。需要时可以把差分测试拿到 macOS 26 虚拟机里跑。
- **保留的怪癖**：`[length:]` 的小数点可以是任意字符（`1x5` 解析成 0 秒）；附件行只挂到它最后一个时间标签上；
  全角数字的时间标签（`[１:00]`）会让 `resolveTimeTag(_:)` 强制解包 `nil` 而崩溃，两种引擎都一样。

## 后续工作

- **下一版删原实现**：删 `LegacyRegexPattern.swift`、`LyricsPatternEngine.swift`、`LyricsPatternEngineTests.swift`，
  把 `LyricsPatternMatching` 里的 `switch` 收成新正则那一支，特征测试去掉按引擎参数化，`Package.swift` 里
  `LyricsCore` 去掉 `Regex` 产品依赖；文档这边删掉本文的「切回原实现」一节、术语表的「正则引擎（pattern engine）」一条，
  以及 `Documentations/README.md` 术语索引里的「正则引擎」。`Tests/.../Support/LegacyLyricsPatterns.swift`
  不删。
- 清理提高最低系统后多余的兼容代码：22 处恒为真的 `#available` / `@available`，`PreferenceViewController.swift` 为 macOS 12
  自带的 `flask` 符号，`AppleMusicLyricsPanel/Polyfill.swift`。
- 修上面三处怪癖，各自另开提案，同时改特征测试。
- `LyricsService` 里还有一份 `timeTagRegex` / `resolveTimeTag` / `id3TagRegex` 和 KRC、QRC、网易云、酷狗、QQ 音乐
  的行内标签正则，仍用 `ddddxxx/Regex`。

## 延伸阅读

- 配套提案（同上）
- `LyricsKit/Sources/LyricsCore/RegexPattern.swift` 开头的注释
