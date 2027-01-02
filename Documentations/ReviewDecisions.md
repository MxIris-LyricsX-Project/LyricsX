# 已裁决的 code review 发现

这份清单记录**判定为误报、判定为不值得修、或决定暂缓修**的 code review 发现，以及判定的理由。

**每次 code review 先对照这份清单**：已裁决且理由仍成立的发现直接跳过，不再重复走"能否复现 / main 是否也有 / 值不值得修 / 以前修过吗"这四问。若有新证据推翻当初的理由，更新对应条目并重新裁决，不要另起一条。

确认为真并已修复的发现不记在这里 —— 它们的记录是修复 commit 本身和随之保留的回归测试。

---

## 2026-08-08 · PR #177（拆分为 #179 / #181 / #182 / #183 / #184）

### 新增用户可见字符串未本地化 —— 误报

**发现内容**：AI 翻译相关的界面新增了约 25 条 `NSLocalizedString`，声称只有 `Edit`、`Search`、`Embedded lyrics cannot be edited.` 三条进了 `Localizable.xcstrings`，其余在全部 16 种语言下都是英文。

**裁决：误报。** 实际比对 `Localizable.xcstrings` 的 key 集合，42 条新增 key **全部**已登记。其中 39 条只带 `zh-Hans` / `zh-Hant` 两种译文，其余语言留空 —— 而这正是本项目的正常流程：源字符串即英文，其余语言由 Crowdin（`crowdin.yml`）同步补齐。空译文不等于未登记。

**复核方式**：解析 master 与 PR 两侧的 `.xcstrings`，对 `strings` 的 key 集合求差集，而不是看 diff 行数。

### 歌词窗口占位标签可能弹出空右键菜单 —— 不可达，不修

**发现内容**：`LyricsHUDViewController` 里 `noLyricsLabel.contextMenuProvider` 直接返回 `lyricsViewContextMenu()`，没有像 `ScrollLyricsView` 那样加 `!menu.items.isEmpty` 判断，因此用户右键"暂无歌词"占位文字时可能得到一个空菜单。

**裁决：不修。** `lyricsViewContextMenu()` 只有在 `NSApp.delegate as? AppDelegate` 转换失败时才返回空菜单。本应用的 delegate 恒为 `AppDelegate`，该分支在运行期不可达，构造不出触发场景。

**若理由失效**：若将来引入了替换 app delegate 的测试宿主或插件宿主，这条要重新裁决 —— 届时正确做法是让 `lyricsViewContextMenu()` 在为空时返回 `nil`，而不是在三个调用点各写一遍判断。

### 队列收敛应改用 `@globalActor` —— 属架构建议，不作为缺陷记录

**发现内容**：`AppController` 用 `@unchecked Sendable`、手写的 transfer box、`DispatchQueue.isOnLyricsDisplay` 分支和 continuation 包装来把 `currentLyrics` 收敛到 `DispatchQueue.lyricsDisplay`，而不是用 Swift 6 的 `@globalActor`。

**裁决：不作为缺陷。** 代码能编译、行为正确，这是设计取舍而非 bug。但它是真实缺陷「主线程 `persist()` 与队列上的 `persist()` 竞争」的成因 —— 约定式的收敛没有编译器兜底，所以同一个 PR 自己新增的主线程写入没人拦得住。

**已转入**：PR #183 的设计讨论。若该 PR 最终仍采用手写收敛，则那条竞争缺陷必须单独修复并保留回归测试。

**2026-10-19 重新裁决（PR #204）**：#204 仍是手写收敛（`performOnLyricsDisplayQueue`），竞争本身已修：`persist()` 的每个调用点都挪进了歌词队列，包括搜索面板「使用」按钮那一处。回归测试做不到 —— 这些调用都在 app target 里，而 app 没有测试 target。JH 选定的替代是在 `persist()` 开头加一条只在 Debug 构建生效的 `dispatchPrecondition(condition: .onQueue(.lyricsDisplay))`：以后谁从别的队列写歌词，开发时第一次调用就会 trap，不会悄悄留下竞争。

**若理由失效**：app 有了测试 target，或 `currentLyrics` 改成 `@globalActor` 由编译器检查，这条要重新裁决 —— 前者补回真正的回归测试，后者连断言都可以删。

---

## 2026-10-19 · PR #204

### 设置面板的提示词编辑框宽度为 0 —— 误报

**发现内容**：AI 翻译设置面板把一个裸 `NSTextView()` 设成 `NSScrollView` 的 document view，没设 `autoresizingMask`、
`minSize`、`maxSize`。审查时判断它会停在创建时的零宽度、提示词看不见，为此提交过一次修复（`d13ace10`，改用
`NSTextView.scrollableTextView()`）。

**裁决：误报，那次修复已撤回。** 离屏探针在 macOS 26.7 上实测：照原写法放进 Auto Layout 滚动视图的裸 `NSTextView`
被撑到滚动视图的宽度（381 pt 的滚动视图里 381 pt）；真实的设置面板里也一样，英文、德语、俄语、简体中文、阿拉伯语都
撑满（英文 454 pt、简体中文 499 pt）。

**复核方式**：AppKit 的尺寸行为别凭读代码判断。按《设置窗口的尺寸》「怎么验证」一节的离屏方法，把面板放进透明窗口
布局之后，比较 `promptTextView.frame.width` 和 `enclosingScrollView.contentSize.width`。

---

## 2026-10-27 · 发版前的整项目审查

### `CXExtensions` 里几个 Combine 工具写错了 —— 不可达，不修

**发现内容**：`LyricsX/Utility/CXExtensions/AnyScheduler.swift` 的 `_equalTo` 用 `<` 判断相等（第 126 行），毫秒、微秒、纳秒的时间换算是乘而不是除（第 290–292 行）。

**裁决：不修。** `AnyScheduler`、`Blocking`、`WeakAssign`、`SelfRetainedCancellable`、`DelayedAutoCancellable`、`IgnoreError` 在 app 里都没有调用方（`CXExtensions/` 之外 grep 不到），这些错误在运行期碰不到。真正用到的只有 `Invoke`（`weaklyOn`）、`Signal` 和 `prepend`，审查没在它们身上发现问题。

**若理由失效**：一旦有代码开始用上面任何一个，这条要重新裁决，而且得先修好再用。更省事的做法是直接删掉这些没人用的工具。

### 自动写入会覆盖「音乐」里原有的歌词 —— 确认为真，暂缓到 1.9.0 正式版之后

**发现内容**：开着「写入歌词到 iTunes：自动写入」时，每次搜索跑完，`writeToiTunes(overwrite: true)` 都会覆盖「音乐」里
这首歌原有的歌词，用户自己的纯文本歌词也不例外。

**裁决：这一版不修，正式版之后处理。** 上游 2017 年起就是这样，不是这一版引入的；要修得让 LyricsX 跨启动记住自己写过
什么，超出了发版前的范围。完整说明和绕过办法见
[把歌词写进「音乐」](Internal/MusicLyricsWriting.md#已知问题自动写入会覆盖用户原有的歌词)。

**若理由失效**：1.9.0 正式版发布之后，这条就该修了，不能再以「发版前」为由跳过。

**2026-12-04 已修复**：1.9.0 发布后理由失效，代码库体检（报告第 1 条）重新报告后修掉。自动写入只写空字段、或覆盖写入记录
（`MusicLyricsWriteRecord`）里 LyricsX 自己写过且没人改过的那份，判断由 `MusicLyricsWriteRecordTests` 覆盖（照旧行为
「一律放行」时修复前失败）；写入前还核对「音乐」此刻播放的仍是歌词所属的那首。说明与手工复查步骤见
[把歌词写进「音乐」](Internal/MusicLyricsWriting.md)。

---

## 2026-10-28 · 发 RC2 前的取舍

上面那次审查列为「可以等」的发现里，这次修了四条：菜单栏残留上一首的歌词、app 退出后小组件仍显示正在播放、往歌词源
列表拖数字会崩溃、高清封面存到别的歌名下。下面这些决定留到 1.9.0 正式版之后。除了最后一条（系统翻译是 rc.1 新加的功能），
它们在 1.9.0-beta.14 里就有，不是这一版引入的。

**若理由失效**（这一节每条都一样）：1.9.0 正式版发布之后，不能再以「发版前」为由跳过，要逐条复核再修。

### 设置了 Apple Music token 时，启动后第一首歌搜不到歌词 —— 确认为真，2026-11-18 已修复

**发现内容**：`AppController` 初始化时 `lyricsManager` 是空的 `LyricsProviders.Group()`。设置了 `media-user-token` 时，
`updateLyricsManager()` 要先联网等 `isAuthorized` 返回，才把真正的歌词源装上，这之前开始的搜索一个歌词源都没有。

**裁决：暂缓。** 只影响设置了 token 的用户，而且只影响启动后的第一首，切一首歌或用「下一条候选歌词」就恢复。要修得改
搜索的初始化顺序：先同步装上不依赖 token 的歌词源，验证通过后再补上 Apple Music。

**2026-11-18 已修复**：提案《0030 实验室页显示 Apple Music token 是否有效》（`Evolutions/0030-apple-music-token-status.md`）重写了 `updateLyricsManager()`，正是按上面的顺序：不需要 token 的歌词源立即装上，token 检查通过后才换成带 Apple Music 的一组。`AppController` 在 app target 里，app 没有测试 target，所以没有回归测试；这条留在清单里，是为了让当初的暂缓有个去向。

### `media-user-token` 明文存在偏好设置里 —— 确认为真，暂缓

**发现内容**：Apple Music 的 `media-user-token` 存在 `UserDefaults`（`AppleMusicMediaUserToken`），没有放进钥匙串。

**裁决：暂缓。** 搬进钥匙串还要迁移已有用户的值，发版前不动。AI 翻译的 API key 已经存在钥匙串里（`AITranslationService`），
照它的做法改。

**2026-12-04 已修复**：1.9.0 发布后理由失效，代码库体检（报告第 8 条）重新报告后修掉，连同同样明文存放的 Musixmatch token。
两个 token 改由 `LyricsSourceTokenStore` 存在钥匙串里；偏好里还有旧值的，第一次读取时搬进钥匙串，搬成功才从偏好删掉，
钥匙串写不进时 token 暂留在偏好里照常可用。降级到这之前的版本会读不到 token，要重新填。代码在 app target 里，没有
自动化测试；手工复查：在旧版填好两个 token → 换新版启动、打开实验室页，两个输入框仍显示 token，
`defaults read com.JH.LyricsX AppleMusicMediaUserToken` 报不存在，Apple Music 歌词照常搜得到；清空输入框后钥匙串访问
里对应的条目消失。

### Intel 双显卡的 Mac 会切到独立显卡 —— 疑似，暂缓

**发现内容**：歌词面板的背景用 `MTLCreateSystemDefaultDevice()` 取 Metal 设备，在双显卡的 Intel Mac 上会选中独立显卡，
让系统切过去，开着面板更费电。

**裁决：暂缓。** 只影响开着 Apple Music 风格窗口的 Intel 双显卡 Mac，手上没有这类机器，改了也验证不了。修法方向：优先选
`isLowPower` 的设备，并在 Info.plist 里声明 `NSSupportsAutomaticGraphicsSwitching`。

### 从右到左的文字，扫光方向是反的 —— 未复现，暂缓

**发现内容**：卡拉 OK 的扫光从左往右推进，阿拉伯语、希伯来语这类从右到左的歌词会反着扫。

**裁决：暂缓。** 审查是读代码推出来的，没有用真实的从右到左歌词复现过，这类歌词也少。

### 泰文等文字的附加符号可能被裁掉 —— 疑似，暂缓

**发现内容**：泰文这类在字母上下叠附加符号的文字，符号可能超出行的绘制范围被裁掉。

**裁决：暂缓。** 要先写 probe 用真实字形确认是不是真的会裁。

### 发版流程在 GitHub Release 建好之后不能重跑 —— 确认为真，暂缓

**发现内容**：`release.yml` 中途失败、而 GitHub Release 已经建好时，重跑会在建 Release 那一步因为 Release 已存在而失败。

**裁决：暂缓。** 只影响发版出故障时的补救，用户碰不到。现在的办法是手动删掉那个 Release 再重跑。

### 系统翻译在 macOS 27 上不翻日文歌里的英文行 —— 确认为真，暂缓

**发现内容**：macOS 27.2 上，日译中的会话把「Baby I love you」原样返回，原样返回的行不保存，于是这一行没有译文，也不算失败。
macOS 26.7 上会翻。

**裁决：暂缓。** 要翻这些行，得再开一个英译中的会话，用户就要多下载一个语言，属于改方案，要单独写提案。行为差别已写进
[Lyrics translation](LyricsTranslation.md)，探针 `anEnglishLineInAJapaneseSongIsTranslatedWithTheRest` 在 macOS 27 上
把它记为已知问题，哪天系统又会翻了，探针会失败提醒。

---

## 2026-11-01 · 写 1.9.0 正式版发布说明时的核对

### Apple Music 风格歌词窗口的开关在 macOS 15 以下是灰的 —— 确认为真，暂缓

**发现内容**：窗口本身从 1.9.0-beta.9 起已能在 macOS 12–14 上运行（`bf48beac` 去掉了面板里的 macOS 15 限制），
但实验室页的「Use Apple Music-style lyrics window」开关仍被 `PreferenceLabViewController` 里的
`#available(macOS 15, *)` 禁用，提示「Requires macOS 15 or later」。所以 12–14 的用户只能用
`defaults write com.JH.LyricsX UseAppleMusicLyricsWindow -bool true` 打开，beta.9 发布说明里「12–14 可用」的说法言过其实。

**裁决：1.9.0 维持 macOS 15 起，暂缓到 1.9.x。** 放开要改代码，就得再发一个 RC、重新观察一周；而窗口在 12–14 上
没有经过界面打开的实测。正式版发布说明照现状写「macOS 15 或更高版本」。

**若理由失效**：1.9.0 发布后，在 macOS 12–14 的虚拟机里用上面的 `defaults write` 打开窗口实测；没有问题就删掉这个
版本判断，并在那一版的发布说明里写明支持范围。

**2026-12-08 补记**：应用的最低系统提到了 macOS 14（提案《LyricsKit 的歌词格式正则改用 RegexBuilder，最低系统提到
macOS 14》），12、13 不再需要验证，待实测的只剩 macOS 14。

**2026-12-14 补记**：设置存储迁到 `Settings.json`（提案《设置存储迁到 UIFoundation 的 PersistentSettings》）之后，
上面的 `defaults write` 不再起作用：app 只在升级后第一次启动时从 `UserDefaults` 读一次这个值。macOS 14 上要打开这个窗口，
改为退出 app 后编辑 `~/Library/Application Support/com.JH.LyricsX/Settings.json`，把 `lyricsWindow.useAppleMusicLyricsWindow`
改成 `true`（Debug 版的目录是 `dev.JH.LyricsX`）。「若理由失效」一段的实测也照这个办法打开窗口。

---

## 2026-11-08 · 行内扫光改按 Music 26.6 的逐音节推进（`feature/apple-music-syllable-sweep`）

自审发现十条，修了四条：暂停时扫光继续走、行尾不带时间的文字在行结束时突然点亮、时长为零的末音节抢走整个羽化宽的
前沿、扫光与抬高各有一份音节分组。下面六条不修。

### 两个带时间的词之间夹着不带时间的可见文字，会在前一个词的最后一个音节里被扫亮 —— 确认为真，不修

**发现内容**：音节是词的最后一个音节时，目标取同一行下一个**带时间**的词的起点，中间不带时间的文字（比如
`Hello (oh) world` 里没有 span 的 `(oh)`）随前一个词一起扫亮。

**裁决：不修。** LyricsKit 解析 TTML 时，和声 `x-bg` 的外层 span 由内层词的时间合成一个带时间的词，可见文字几乎都在
span 里，只剩 span 之间的空格不带时间。真遇到这种文字，它本来就没有时间，何时点亮都是任意的；旧扫光是在前一个词
唱完时一下全亮，并不更好。

**若理由失效**：库里出现大量 span 之外的可见文字（比如某个来源把括号放在 span 外）时，改成停在下一个含可见字形的
词条起点。

### 从全亮或全暗的状态落进音节之间的空隙时，渐变不就地重放 —— 确认为真，不修

**发现内容**：行结束后时间小幅回退（不到 0.1 秒、不算跳变）落进最后一个音节之前的空隙，或者行首第一个音节短到一帧
都没碰上，阶段变成 `sweeping(lastSyllableIndex: nil)`，渐变停在原来的全亮或全暗，直到下一个音节开始。

**裁决：不修。** 前者要求最后一个音节短于 0.1 秒且前面有空隙，后者要求第一个音节短于一帧，持续时间也都不超过那个
音节本身，肉眼看不出来；Music 在同样的情况下也一样停着不动。

### 跳时间后，即将唱完的词仍会从头放大一次 —— 确认为真，基线已有，不在本分支修

**发现内容**：`synchronizeEmphasisState` 按 `elapsedTime` 把已经唱完的词标成「已安排」，`scheduleDueWords` 却按
`elapsedTime + animationHeadstart` 判断是否该放大，跳到某个词结束前 0.1 秒以内时，那个词会再放大、发光一次。

**裁决：基线已有，不在本分支修。** 审查说「这次改动之前两处都用 `elapsedTime`」不对：`scheduleDueWords` 在 `develop`
上本来就加了提前量，这次只给逐音节抬高也加上了，而抬高每帧按音节重新判断，不受这个标记影响。只影响放大（`.factor`）
的词，且只在跳时间落在词尾 0.1 秒内时出现。已记进提案后续项。

**若理由失效**：用户报告跳转后词「多弹一下」时，把标记条件改成 `upperBound <= elapsedTime + animationHeadstart`。

### `featherLeadFraction` 的 `isFollowedBySyllable` 读到时恒为真 —— 误报，不改

**发现内容**：这个参数等于「不是本行最后一个音节」，而最后一个音节第一档就返回了，所以它从不起作用。

**裁决：不改。** 这是 Music 自己的判断（`sub_1001689D4` 先比较末音节，再看下一个音节是否存在），在从左到右的行里
同样恒真。保留它让函数与它移植的代码逐条对应，文档注释里写明了这一点。

### `characterFraction` 档下抬高也提前 0.1 秒，和改动前的观感不完全相同 —— 有意为之，不改

**发现内容**：旧扫光档本该原样保留改动前的样子，但逐音节抬高在两档下都加了 0.1 秒提前量。

**裁决：不改。** 提案定过：提前量是移植时漏掉的一处，不是两种可供比较的观感，所以不跟开关走；放大在 `develop` 上
本来就提前 0.1 秒。开关只用来比较扫光本身。

### 每次重建行都计算一遍扫光计划，旧扫光档下用不上 —— 确认为真，不值得修

**发现内容**：`rebuild(with:contentsScale:)` 总会调用 `SyllableSweepPlan.make`，`characterFraction` 档下结果用不上。

**裁决：不修。** 重建只在换行、换字号、改宽度时发生，同一次重建还要做 Core Text 排版、建每个字形的 layer；计划只是
按行过滤一遍词、截几段字符串，开销可以忽略。而开关在行变成当前行时也会重读，按档跳过反而要处理切档后计划缺失。

### 第二轮：只审修复那一批

第二轮七条，修两条：时长为零的音节仍在决定「是不是词的最后一个音节」和「下一个词是谁」（第一轮的修复漏掉了这两处，
`aZeroLengthLastSyllableDoesNotHoldTheWordBack`、`aWordThatLastsNoTimeIsPassedOver` 修前红）。下面五条不修。

#### 暂停那一帧仍会安排放大与抬高，已开始的放大照常放完 —— 基线已有，不修

**裁决：不修。** 暂停时只渲染一帧，`develop` 上这一帧就照常安排放大，已开始的弹簧与收回定时器也照常走完，单帧渲染的
注释写明这是有意的（「sung glyphs keep their lift」）。这次新增的只是抬高也提前 0.1 秒，所以离音节开始不到 0.1 秒时暂停，
它会在暂停中抬起；那个音节下一刻就要唱，抬起是状态而不是进度，不会跑到音频前面去。扫光不一样，它表示进度，所以停住。

#### 暂停时扫光放到按时间算出的位置，而不是画面上的位置 —— 确认为真，不值得修

**裁决：不修。** 两者只在动画曾因掉帧落后时才有差别，差的是几帧的位移；改成停在画面上，恢复播放时重新同步也会跳同样
一下，只是换了时机。按时间放，暂停的画面就是暂停时刻该有的样子。

#### 只有前几个词带时间的行，尾部整段文字在最后一个音节里扫过 —— 确认为真，不修

**裁决：不修。** 结构化时间只覆盖一行的一部分属于异常数据；第一轮之前是行结束时整段突然点亮，现在是随最后一个音节扫过，
两种都不对、也都谈不上更糟。正常的行尾只有标点或空格。

#### `isPlaying` 有默认值 `true`，漏传就不会在暂停时停住 —— 不修

**裁决：不修。** 唯一的生产调用点（`AppleMusicLyricsScrollView.updateKaraokeLine`）传了它；改成必填要改十几处只关心运动
轨迹、本来就在「播放中」的测试调用，换不来实际的保护。

#### 重叠的音节让行在结束时先停在半途再跳满 —— 误报

**裁决：误报。** 每段动画的时长是「音节结束 − 当前时间」，而行的结束时刻是所有音节结束时刻的最大值，所以在走的动画
一定在行结束时或之前走完，不会出现先停在半途、过一会儿再跳的情形。重叠时被扫向的若不是最后一个音节，行结束那一刻会
从它的目标跳到全亮，这与 Music 在行结束时直接设成全亮一样。

---

## 2026-11-15 · 菜单栏歌词的卡拉OK进度（`feature/menu-bar-karaoke-progress`）

自审发现十条，修了四条，各带回归测试或探针：主线程把一行的文字和下一行的进度凑到一起（主线程改为只读交给它的那一份）、
从右到左的文字进度反着走（这类行不显示进度）、功能关着时每次切换 App 都重启滚动的 display link（没有进度时直接返回）、
两份并行的位图缓存（并成一份，按 key 区分）。第二轮只审修复，又修了两条：开关开着时切换 App 仍会重新锚定（同一行、与
视图时钟相差不到 0.1 秒时不再锚定），以及英文里夹一个希伯来字母时方向判断漏网（改看 Core Text 的 run 方向）；
第二轮其余几条是对探针覆盖面和文档措辞的意见，随这两条一起补齐。下面六条不修。

### 简繁转换改变字数时，进度对不上字 —— 不可达，误报

**发现内容**：进度的字符数来自歌词原文，字符位置按简繁转换后的文字量，转换改变字数时标签会指到别的字上。

**裁决：误报。** 应用只用 OpenCC 的 `simplify`、`traditionalize`、`twStandard`、`hkStandard` 四种选项，都是逐字或等长的词组替换；
会改变字数的台湾惯用词替换 `twIdiom` 在 827eaac9 里被有意删掉了（「歌词用不上」）。桌面歌词同样用原文的标签配转换后的文字，
也从没出过问题。

**若理由失效**：重新加入 `twIdiom` 或别的会改字数的转换时，转换前后字数不同的行不显示进度（桌面歌词同样处理）。

### 换歌那一刻，上一首的那行会按新歌的位置闪成「没唱」 —— 确认为真，不值得修

**发现内容**：每次 `playbackStateWillChange` 都按当前播放位置重新锚定进度，换歌时新歌的位置约为 0，旧行在占位文字或
新行到达之前会被画成一个字都没唱。同一类：跳转到另一行、或在行的交界处调歌词偏移时，旧行会按新位置画成全满或全空。

**裁决：不值得修。** 新行或占位文字紧接着就由同一条主队列送到，旧行的错误状态最多停一帧。能想到的修法是「锚定到这一行
开始之前就不理会」，可那样往回拖到第一行之前时，菜单栏停着的那一行（策略规定这时保持不变）会继续往前走，反而更错。

**若理由失效**：有人报告换歌时菜单栏闪一下，再在控制器里区分换歌事件。

### 前一遍没有逐字时间、这一遍有的同文字长句不会从头滚动 —— 确认为真，不值得修

**发现内容**：视图只在「上一个时间」和「这一个时间」都存在且不同时从头滚动；同一首歌里前一遍没有逐字时间、紧接着的同文字
一行有，长句的进度会从左边看不见的地方开始。

**裁决：不值得修。** 一份歌词要么每行都有逐字时间，要么都没有，混在一起只会出现在拼接来源的异常歌词里。审查提到的另一种
情形——行中途打开开关——不受影响：滚动和进度都按这一行开始的时刻计时，两者对得上。

### 行唱完时，已唱宽度从最后一个字的末尾一步跳到文字框边缘 —— 误报

**发现内容**：最后一步跳过 cell 右侧 2 pt 的内边距，比一个设备像素大。

**裁决：误报。** 那 2 pt 里没有墨迹，跳过去看不出任何变化；之所以画到文字框边缘，是为了让伸出最后一个字的字形（彩色
emoji）也算唱完。开销探针断言的是步长的中位数，不受这一步影响。

### 进度的关键帧和桌面歌词各算一份 —— 确认为真，不在本分支修

**发现内容**：`KaraokeLineTiming` 和 `KaraokeLyricsController` 都从逐字时间标签算关键帧，修一处另一处不会跟着改。

**裁决：不在本分支修。** 桌面歌词的那份是基线代码，改成用 `KaraokeLineTiming` 会顺带改变它对乱序、越界标签的处理，
属于桌面歌词的改动。已记进提案后续项。

### 调整偏移时，菜单栏先按旧行号套用新偏移 —— 确认为真，不值得修

**发现内容**：偏移变化后，菜单栏立即用旧的行号和新的偏移重画进度，新的行号要等 `scheduleCurrentLineCheck` 发出来。

**裁决：不值得修。** 偏移设置的同一次调用里就安排了行号检查，新行号随后就到；在那之前旧行按新偏移画成全满或全空，
和上面「换歌那一刻」是同一类一帧的问题。

## 2026-11-18 · 合并后审查 PR #222（暂停时也轮询播放器）与 #217（「本地歌词」子菜单）

#217 的两条确认为真，已修，各带回归测试（`LyricsSelectionOverrideTableTests` 里选内嵌歌词、以及后一次选择清掉前一次条目的几条，修复前是红的）：
在「本地歌词」里选内嵌歌词只活一次播放（「读取音轨旁边的歌词」默认关，自动查找不读内嵌歌词，而那里却把覆盖表的条目删了）；
在那里选过音轨旁的文件之后，搜索面板与导入的选择下次播放被那个文件顶掉（这两个入口从不更新覆盖表）。现在每种亲手选歌词的方式
都经 `rememberLyricsSelection` 更新覆盖表，见[歌词候选池](Internal/LyricsCandidatePool.md)。「每个入口都调它」是 app target 里
的接线，没有测试宿主可放自动化测试，那份文档的「已知空白」里写了手工验证的步骤。下面一条判为疑似误报。

### 暂停后退出「音乐」，每秒一次的轮询可能把它重新打开 —— 疑似误报，不修

**发现内容**：#222 让暂停时也保持每秒一次的 `updatePlayerState`。轮询在全局队列上跑，而 `LXScriptingMusicPlayer` 的 `isRunning`
要等主线程处理 `NSWorkspaceDidTerminateApplicationNotification` 才变成假；「音乐」进程已经退出、主线程还没处理这条通知时恰好轮询，
ScriptingBridge 发出的事件会把「音乐」重新启动。

**裁决：疑似误报，不修。** 构造不出触发场景：窗口只有进程退出到通知送达主线程的几十毫秒；「音乐」退出时通常会先发一条「已停止」的
`playerInfo` 让轮询停下（未实测）。播放中退出一直有同样的窗口，#222 只是把它扩大到暂停时。「意外打开播放器」以前修过三次
（MusicPlayer 的 `dc8724b`、`a90a5fc`，LyricsX 的 `a50c6992`），都靠发事件前检查 `isRunning`，这道防护仍在。

**若理由失效**：有人报告退出「音乐」后它又自己打开，就在 MusicPlayer 的 `updatePlayerState` 里发事件之前，用
`NSRunningApplication.runningApplications(withBundleIdentifier:)` 当场确认进程还在。

## 2026-11-21 · 合并后审查 NickJi2019 的 PR（#208、#209、#224、#226、#227）

起因：#226 带进一个审查时没人发现的回归（开着允许拖放时，换行会让桌面歌词框先横跳再单边收缩），所以把这位作者合进来的
PR 重新审了一遍。#222 在 2026-11-18 已审过（见上一节），这次没有重审。每个 PR 先由一个只读审查独立给出发现，再逐条核实；
含日文判断的几条在 macOS 27.2 上用探针实测过。

当时判为真、已修的六条（带测试的写测试名，其余写在[桌面歌词实现说明](Internal/DesktopLyrics.md)的「怎么复查」里）。
同日在 MacBook 上对照修复前后的版本手工复查，其中两条改判，见本节末尾：

- #226 的 cursor rect 让开着允许拖放的桌面歌词在换行时横跳（录屏二分确认），手形光标改由 tracking area 设置。
- 这个修复本身：重建 tracking area 后会多收到一次 `mouseExited`，把光标设回箭头。现在只还原自己设过的手形。
  （复查后改判为疑似误报。）
- #227：中文行里只要有一个假名，整行汉字就被注成日文读音；英文行里颜文字的单个片假名被标罗马音。现在逐段判断语言，
  一个假名不算证据（`JapaneseAnnotationTests`，修复前红）。
- #209：「ヶ月」「関ヶ原」「〆切」「山﨑」等整词丢了自动假名，「ヶ」「〆」和扩展区、兼容区汉字没算作汉字
  （`JapaneseAnnotationTests`，修复前红）。
- #224：同样的两行再次发布时保留标签，换成没有逐字时间的同一句歌词后，旧高亮继续走、最后整行停在高亮色。现在没有
  逐字时间就清掉高亮。
- #209：开罗马音的一句排成两行时，第二行跟着第一行一起被扫亮。现在遮罩只并入第一行的罗马音。（复查后改判，
  所述场景不成立。）

#224 那条（换成没有逐字时间的同一句后旧高亮继续走）复查确认：修复前点下的那一刻高亮在 17%，之后照旧扫到 97% 并停住；
修复后当帧清零。

下面几条判为误报、不值得修，或暂不修。

### 全屏判断依赖菜单栏窗口的未公开名字 —— 误报（在 macOS 27.2 上）

**发现内容**：`NSScreen.isFullScreen` 靠 `CGWindowListCopyWindowInfo` 里 owner 为 `Window Server`、名字为 `Menubar`
的窗口认菜单栏。名字拿不到或改名时，判断恒为「全屏」，所有屏都会用 `screen.frame`、压住 Dock，#208 的修复也就失效。

**裁决：误报。** 两台 macOS 27.2 的 Mac 上，桌面歌词窗口的 frame 都等于 `visibleFrame`（避开了 Dock 和菜单栏），说明
判断在实际运行中有效。这段写法来自 `a2b4c0e9`，不是 #208 引入的。

**若理由失效**：有人报告桌面歌词压住 Dock，先查这个判断，改成比较 `visibleFrame` 与 `frame`。

### 关掉「显示器具有单独的空间」时，副屏被当成全屏 —— 不修

**发现内容**：这时只有主屏有菜单栏，副屏一定找不到，于是用 `frame`；Dock 在副屏时歌词会压住它。

**裁决：不修。** #208 之前就是这样，只影响关掉了这个系统设置、又把 Dock 放在副屏的人。和上一条同一处代码，
要改就一起改判断方法。

### 罗马音在竖排里画错位置；行尾判断的单位不一致 —— 不修

**发现内容**：罗马音的位置一直只按横排计算，竖排时画在错的地方；#209 又把这个范围并进了竖排的进度遮罩。另外遮罩判断
「到了行尾」时用 `stringValue.count`（字形簇），而进度下标是 UTF-16。

**裁决：不修。** 进度被带偏这一半已顺带消除（竖排时不再并入罗马音范围）。罗马音在竖排里的位置不修：竖排加罗马音的人
极少，2025 年加入罗马音时就是这样。单位不一致只在一行含 emoji 或扩展 B 区汉字时让最后一帧提前满格，#209 之前就混用单位。

### 改字号后，同样的两行再次发布时标签尺寸不更新 —— 疑似误报

**发现内容**：#224 让同样的两行再次发布时直接返回，不再换新标签；而 `KaraokeLabel.font` 的 `didSet` 只清缓存、
不调 `invalidateIntrinsicContentSize()`。

**裁决：疑似误报。** 字体经 binding 走 `NSTextField.setFont:`，AppKit 在这里会让 Auto Layout 下的 intrinsic size 失效。
没有实测，构造不出触发场景。

**若理由失效**：改字号后桌面歌词被裁切或留白，就在 `font` 的 `didSet` 里补 `invalidateIntrinsicContentSize()`。

### 自带假名的注音字体前后不一致、顶部可能被裁 —— 未实测，暂不修

**发现内容**：#224 为「0時流石に」这类数字配假名的行，给自带假名统一用系统字体按日文选的字体、并加基线偏移；不需要
校正的行仍用正文字体推导。最高处多抬的 0.1 em 可能没算进标签高度，注音顶部可能被裁。

**裁决：暂不修。** 只影响歌词源自带假名、且一行里有数字与假名混排的歌词，没有实测到。

**若理由失效**：有人报告这类歌词的假名字体突兀或被裁，用「0時流石に」那首歌实机看一眼再改。

### 拖动中途遇到间奏、歌词被隐藏，拖动会不会断 —— 疑似误报

**发现内容**：`displayLrc` 在空行时隐藏整个歌词视图，此时正在拖动。

**裁决：疑似误报。** `NSWindow` 把拖动和松手事件发给按下时的那个视图，不重新做 hit-test，拖动应能继续，松手也会清掉
拖动状态。隐藏期间无法开始新的拖动，这是 #226 之前就有的、也是必然的。

### LyricsX 在后台时悬停不显示手形 —— 不修

**发现内容**：#226 的提交说明说指针在歌词上显示张开的手，但后台 app 调 `NSCursor.set()` 一般不生效。

**裁决：不修。** #226 之前根本没有手形光标，不算回归；桌面歌词窗口不会让 LyricsX 常驻前台。

### 只有汉字的日文行不注音，连歌词源自带的假名都丢 —— 不在这次修

**发现内容**：「永遠」这样的行系统判为中文，整行不注音；这个判断还挡在应用歌词源自带假名之前。

**裁决：不在这次修。** 2018 年起就是这样，不是这几个 PR 引入的。改起来要决定「自带假名是否不看语言判断就应用」，
属于功能取舍，另议。

### 复查后改判：重建 tracking area 后光标被设回箭头 —— 疑似误报

**发现内容**：同上「这个修复本身」一条。tracking area 带着 `.assumeInside`，换行重建后指针在框外时会多收到一次
`mouseExited`，把 LyricsX 自己窗口里的光标（例如偏好设置输入框上的文本光标）换成箭头。

**裁决：疑似误报。** 2026-11-21 在 MacBook 上用修复前的版本复现：偏好设置在前台、指针停在输入框上，静止或来回小幅移动
各 12 秒、其间换了好几行，带光标截图每次都是文本光标。推测 AppKit 在输入框上随即把光标设了回去，或者这次 `mouseExited`
没有发到，没有再查。修复（只还原自己设过的手形）不影响正常的悬停与拖动，留着当防御。

**若理由失效**：有人报告 LyricsX 的窗口里光标莫名变成箭头，先看这个守卫。

### 复查后改判：开罗马音的一句排成两行时第二行跟着被扫亮 —— 所述场景不成立

**发现内容**：同上 #209 两行一条，修复是让进度遮罩只并入第一行的罗马音。

**裁决：所述场景不成立，修复几乎看不出效果。** 横排的一句不会因为太长而折行：标签的水平抗压缩优先级（750）高于把
歌词框留在窗口里的约束（499），宽过屏幕就整句冲出屏幕两侧。只有歌词文本带行分隔符 U+2028 才会排成两行（LRC 解析
只把 `\n`、`\r` 当行尾）。用这样的歌词对照修复前后：两版都是第一行不亮、第二行被扫亮；修复前第二行下方的罗马音也跟着
变色，修复后不会，差别仅此而已。修复无害，留着。

### 排成两行时高亮扫在第二行上 —— 不修

**发现内容**：上一条复查中看到的：标签排成两行时，进度遮罩按第一行计时，却盖在第二行的位置上，第一行从不变色。

**裁决：不修。** 只有歌词里带 U+2028 才会出现，正常的歌词源不会给出这种文本；修复前后两版都这样，不是这几个 PR 引入的，
来历没有追。

**若理由失效**：真有歌词源给出带 U+2028 的行，或以后让长句在横排里折行，就要改遮罩的位置（看第一行在 CoreText 坐标与
视图坐标之间怎么换算）。

## 2026-11-21 · 「本地歌词」换歌词时的崩溃（`fix/lyrics-quality-cache-race`）

起因：手工复查桌面歌词时，从状态菜单「本地歌词」换歌词，大约十次崩一次（`LyricsDisplay` 队列给小组件写快照、读
`metadata.attachmentTags` 时 `EXC_BAD_ACCESS`）。用 Thread Sanitizer 版复现，拿到了写的一方：主线程在
`applyLocalLyrics` 里给候选排序，第一次读这份歌词的 `quality`，LyricsKit 把分数写进 `metadata` 缓存。

**已修**：歌词从各个入口进来时，在上屏或入池之前先算分（`cacheQualityBeforeDisplay()`：本地文件、内嵌歌词、导入、
搜索结果、搜索面板选中）；封面相似度加分改在歌词队列上写。「本地歌词」这条路是 #217 带来的，还没发布；在线搜索的
同类空子（第一条结果进空池、未算分就上屏）1.9.x 就有，是读代码推断的，没有跑出来。没有单元测试够得着 `AppController`，
回归检查是 TSan 回路，步骤在[候选池实现说明](Internal/LyricsCandidatePool.md)的「并发」一节。

### `currentLyrics` 与候选池在两个线程上都被改 —— 不在这次修

**发现内容**：搜索结果在主线程上处理，直接给 `currentLyrics` 赋值、改候选池；换曲目在歌词队列上做同样的事。
`metadata` 之外的读写也可能撞上。

**裁决：不在这次修。** 这是既有设计，候选池实现说明的「并发」一节写明了不在局部改；PR #183 提过统一到一个
actor 的方案，还在等回复。这次只堵已确认会崩的「读分数时写」。

**若理由失效**：再出现 `metadata` 或候选池相关的崩溃，先用 TSan 回路看写的一方，再考虑 #183 的方案。

### 歌词偏移步进器在主线程上改屏幕上的歌词 —— 疑似误报

**发现内容**：`lyricsOffset` 的 setter 在主线程上写 `currentLyrics.offset` 和 `metadata.needsPersist`，与上面是同一类写法。

**裁决：疑似误报。** 在 TSan 版上用状态菜单的步进器加减偏移，TSan 没有报竞争（推测菜单与歌词队列之间别的同步
已给这两次访问排了先后）。没有证据就不改。

**若理由失效**：TSan 或崩溃报告指到 `lyricsOffset` 的 setter，就把它的写入放进 `performOnLyricsDisplayQueue`。

**2026-12-22 不再适用**：setter 的写入已移进 `performOnLyricsDisplayQueue`。不是因为发现了竞争，而是它现在还要更新
只在歌词队列上读写的偏移记录（提案《记住每首歌的歌词偏移》）。

## 2026-12-04 · 首次代码库体检

体检报告是 [CodebaseAudit20261204](Reviews/CodebaseAudits/CodebaseAudit20261204.md)，其中确认和待确认的严重 bug 都定为要修。
另外两条结构类发现用户同意不修，记在下面。

### 项目级构建配置里写着 `DEVELOPMENT_TEAM` —— 违反「设置不写回 pbxproj」，不修

**发现内容**：`project.pbxproj` 里项目级 Debug 和 Release 两个配置的 `buildSettings` 都写着 `DEVELOPMENT_TEAM = D5Q73692VW`，
违反 `CLAUDE.md`「Build System」里设置只放 `Config/*.xcconfig` 的规定。它们是 `bc47dc95`（2026-06-28，给小组件开 iCloud）
时由 Xcode 的签名界面写进去的。

**裁决：不修。** 值与 `Config/Shared.xcconfig` 里的相同，现在没有效果上的差别。删掉之后，下次在 Xcode 里改签名或
capability，它又会写回来。

**若理由失效**：要换开发团队，或者两处的值不再一致时，删掉 pbxproj 里的这两行，只改 xcconfig。

### 「哪些设置变了要重建歌词源组」分在 `AppController` 和视图控制器两处 —— 不修

**发现内容**：`AppController` 自己订阅了一部分会影响歌词源组的偏好键。另一部分（`disabledLyricsSources`、Musixmatch 与
Apple Music 的 token、店面、语言）靠歌词源页和实验室页写完设置后手动调 `updateLyricsManager()`。从别的路径写这些
设置时，歌词源组不会重建。

**裁决：不修。** 这些键目前都只有设置页这一个写入方，没有实际漏掉的路径。

**若理由失效**：出现第二个写这些设置的入口时（导入导出设置、偏好迁移），改由 `AppController` 统一订阅全部相关键，
视图控制器只写设置。

### 主线程同步等歌词队列，而队列上换曲时的本地查找可能正在等「音乐」—— 这批不修

**发现内容**：体检第 3 条（手选入口在主线程等 Apple Event）的同类。`currentTrackChanged` 跑在 `DispatchQueue.lyricsDisplay`
上，开着「读取音轨旁边的歌词」时，它的本地查找会经 Apple Event 读这首歌的内嵌歌词；主线程又在许多地方经
`performOnLyricsDisplayQueue` 同步等这个队列（「本地歌词」子菜单 `LocalLyricsMenuController.swift:79`、主线程给
`currentLyrics` 赋值时的 didSet、搜索面板「使用」等）。「音乐」无响应时，换曲撞上这些操作，主线程会等到 Apple Event 返回。

**裁决：这批不修。** 只在「音乐」无响应、又开着「读取音轨旁边的歌词」（默认关）时出现，复核也只判为疑似。要修得把换曲流程里的
查找挪出歌词队列，再核对换曲各步的先后，属于线程模型的改动，和「`currentLyrics` 与候选池在两个线程上都被改」是同一件事，
留给统一线程模型的方案（PR #183）。

**若理由失效**：有人报告换歌时 LyricsX 的菜单或面板卡住，或统一线程模型开工时，一并处理。

### 自定义目录下的歌词库可能读不到（体检第 13 条）—— 误报

**发现内容**：`AppController` 读歌词库时（`:1198`、`:1524`、`:1720` 附近）把「书签目录 + 文件名」拼出的子文件 URL 当作
security-scoped URL 传给 `loadLyrics`，而它在 `startAccessingSecurityScopedResource()` 失败时直接返回 `nil`。若子 URL
开始不了访问，选了自定义目录的用户就永远读不到库里的歌词。

**裁决：误报。** LyricsX 没开沙盒。`SecurityScopedBookmarkProbes` 在同样不开沙盒的测试进程里实测（macOS 27.2），对书签
目录下拼出的子文件 URL 调这个方法返回 `true`，文件照常读得到。

**若理由失效**：这个探针失败（某个 macOS 改了行为），或 LyricsX 开了沙盒，就改成从目录 URL 开始访问，三处一起改。

## 2026-12-06 · 合并 PR #230（Apple Music token 检查通过后，重搜还没有歌词的歌）

PR #230（`7458ea93`）补的是提案 [0030](Evolutions/0030-apple-music-token-status.md) 留下的空档：token 检查要联网，检查期间
开始的自动搜索——启动后的第一首、换播放器后的第一首——只有不需要 token 的歌词源。合并后检查一通过，当前这首歌的自动搜索
还没把歌词放上屏幕、用户也没手动选过的，就整首重搜一次；在实验室页、歌词源页改完设置、检查通过时也一样。0030 写的
「Apple Music 的结果在检查通过后的下一次搜索里出现」对这类歌不再成立，提案作为决策记录保持原样。重试写在 app target 里，
app 没有测试 target，所以没有回归测试。这个 PR 修的不是 #229：#229 是 Apple Music 逐行歌词的时间戳解析失败，修复在
LyricsKit 的 PR #8。

### 检查期间开始的搜索，别的源先出了词，这首歌仍没有 Apple Music 的歌词 —— 确认为真，暂缓

**发现内容**：`retryAutomaticSearchIfNeeded()` 只在 `currentLyrics == nil` 时重搜。token 检查返回之前，网易云、QQ 音乐这类
源已经把歌词放上屏幕的，这首歌不再搜，Apple Music 的结果要等它的下一次搜索。

**裁决：暂缓。** 合并之前就是这样，0030 当初有意接受，PR #230 没让它变坏。只影响设了 token 的用户启动后、换播放器后的
第一首，切一首歌就恢复。补齐有两条路：自动搜索等检查结果再开始（0030 正是为了不等，才先装上不需要 token 的源）；或者
Apple Music 加入时只对它补搜一次，结果照优先级窗口进候选池。两条都要改搜索流程，为第一首歌不值得。

**若理由失效**：有人报告「设了 token 却常常看不到 Apple Music 的歌词」，或者 `updateLyricsManager()` 因别的原因要重写时，
按第二条路一并处理。

## 2026-12-06 · 封面指纹的优先级反转

Xcode 的 Thread Performance Checker 报 `ArtworkFingerprint` 在「用户发起」优先级的线程上画图时，等一个优先级更低的线程：
把大 JPEG 画进指纹的小位图时，ImageIO 用硬件解码器，要等解码器自己的低优先级线程。已修：指纹改经
`ArtworkFingerprint.computed(from:)` 在 utility 优先级上算，`ArtworkFingerprintPriorityInversionProbes` 守着（原因与做法见
[实现说明](Internal/HighResolutionPanelArtwork.md)「指纹在 utility 优先级上算」）。横向排查找到下面这一处同类，暂缓。

### 准备小组件封面也会等硬件解码器 —— 确认为真，暂缓

**发现内容**：`AppController.writeWidgetSnapshot` 在 `DispatchQueue.lyricsDisplay` 上同步调 `WidgetCoverArtwork(artwork:)`，把播放器给
的封面画进 400 像素的位图。这个队列没设 QoS，跟着提交方走，常是「用户发起」。用同一套检查器实测：别的 JPEG 封面在 utility
优先级上解码、占着硬件解码器时，在「用户发起」优先级上准备小组件封面，两次分别报了 1 次和 3 次同类反转。

**裁决：暂缓。** 小组件封面每首歌只准备一次，要碰上别的封面正在解码才会等得久到被报出来；播放器给的封面通常也比曲库的小。
要修得把封面挪到后台、晚到时再写一次快照，这会多出一次小组件刷新，而 WidgetKit 每 5 秒只放行一次 App 发起的刷新
（`WidgetReloadPolicy`），换歌时的刷新时机要重新核对。

**若理由失效**：有人报告换歌时卡顿、或检查器在真实使用中报到 `WidgetCoverArtwork`，就把封面准备挪到 utility 优先级，并让
`WidgetReloadCoordinator` 把晚到的封面并进换歌那一次刷新。

## 2026-12-07 · 搜索面板改版（`feature/search-panel-redesign`）

### 代码里搭的 TextKit 1 文本栈没人持有 —— 误报

**发现内容**：`ScrollLyricsView.init(frame:)` 手工搭 `NSTextStorage` → `NSLayoutManager` → `NSTextContainer`，再用
`init(frame:textContainer:)` 建文本视图，`NSTextStorage` 只是局部变量；`NSLayoutManager.textStorage`、`NSTextContainer.layoutManager`
在头文件里都不持有，于是推断 `init` 一返回整套栈就被释放。

**裁决：误报。** `NSTextView.h` 的「Ownership policy」一节写明，macOS 10.12 起文本视图强持有它的文本存储
（`NSTextView.stronglyReferencesTextStorage`，默认 YES）；文本存储持有布局管理器（`NSTextStorage.h` 的 `layoutManagers`），
布局管理器持有容器（`NSLayoutManager.h` 的 `textContainers`）。部署目标当时是 macOS 12（0034 之后是 14），都在 10.12 之上，这条链从文本视图一路持有下去，栈不会被释放。用弱引用观察的探针
在 macOS 27.2 上也看到栈一直活着，不建文本视图的对照组则被释放。

**曾经的错改，别再照做**：一度改成 `init(usingTextLayoutManager: false)`，理由是「让文本视图自建并持有栈」。这个初始化方法
macOS 13 才有（12.0.1、12.7 的系统缓存里没有这个选择子，13.0 起才有），头文件又没标可用版本，编译器不报，在 macOS 12 上一用就崩；
`NSTextView(frame:)` 从 macOS 13 起建的是 TextKit 2，也不能代替。所以代码保持手工搭 TextKit 1 栈。0034 把最低系统提到 14 之后，
`init(usingTextLayoutManager: false)` 已经可用，但手工搭栈照样成立，没有改。

**若理由失效**：部署目标降到 10.12 以前，或者 Apple 改了文本视图的所有权约定（`stronglyReferencesTextStorage` 不再是 YES）。

### App 被隐藏时，开着的搜索面板会被当成关着 —— 推测，不修

**发现内容**：`LyricsSearchPanelOpening` 只看窗口是否可见、是否最小化。App 被 ⌘H 隐藏时窗口不可见，这时若改了
`LyricsSearchPanelLayout` 开关再按搜索快捷键，开着的面板会换成新布局，当前结果丢失、按正在播放的歌重搜。

**裁决：不修。** 没有实测「隐藏 App 后 `NSWindow.isVisible` 为 false」，按 AppKit 惯常行为推断为真。LyricsX 是菜单栏 App，
很少被隐藏；触发还要先用 `defaults write` 改这个隐藏开关；代价只是重搜一次。实现说明已写明这一点。

**若理由失效**：开关进了设置界面、改起来不再罕见，或者有人报告面板「自己换了样子」，就给 `LyricsSearchPanelOpening` 加一个
「App 被隐藏」的输入，隐藏时按开着处理。

**2026-12-08 重新裁决：仍不修，原因变了。** 开关进了实验室页，上面的条件成立。但同一批改动让面板在设置一变时就换布局、
按正在播放的歌重搜，不再看面板开着与否；打开面板时布局与设置不符也照样换。换不换布局从此与「开着还是关着」无关，这条只剩
一个后果：App 被隐藏时按快捷键，面板会被当成刚打开，光标放回歌名框。代价太小，不为它加输入。

**若理由失效**：有人报告隐藏 App 后再调出面板，光标从正在输入的框里跑掉了。

---

## 2026-12-08 · LyricsKit 的歌词格式正则改写成 RegexBuilder（自审）

提案《LyricsKit 的歌词格式正则改用 RegexBuilder，最低系统提到 macOS 14》实现完成后的整体自审。

### 新写的 `idTags`、`idTag` 用了缩写 —— 已修

**发现内容**：`LyricsPatternMatching` 与原实现里新加的 `idTags(in:)`、`Lyrics.init?(_:)` 里新的闭包参数 `idTag`，
以及三个特征测试名，都用了 `id`，违反全局编码规则「`ID` 照旧拼全（`identifier`）」。

**裁决：已修。** 改成 `identifierTags(in:)`、`identifierTag`，测试名改成 `identifierTagsAreTrimmedAndEmptyValuesDropped`、
`aTimeTagIsNeverAnIdentifierTag`、`anIdentifierTagValueRunsToTheLastBracketOfItsLine`。改名不涉及行为，没有对应的
复现测试。早就存在的公开 API `Lyrics.idTags`、`IDTagKey` 不在这次范围内。

### `id3TagRegex`、`LyricsPattern.id3Tag` 里的 `id3` —— 不改

**理由**：ID3 是标签格式的专有名称，按行业通用缩写对待（与 `URL`、`JSON` 同类），`id3TagRegex` 也是改写前就有的名字。
以后的审查不必再报。

### 提案网页版没跟上 Markdown —— 已修

**发现内容**：开工后网页版只改了状态，Markdown 后来补的步骤完成标记、决策日志与改动地图的新行都没同步。

**裁决：已修**，按当时的提案重新同步；落地取号时照常由收尾流程再生成一次。

### 注释里还写着 macOS 12 的兼容代码 —— 这次不改

**发现内容**：`LyricsX/Preferences/PreferenceViewController.swift` 的注释说为了「this project's macOS 12 floor」在 asset catalog
里自带 `flask` 符号（它是 macOS 14 才有的系统符号），`AppleMusicLyricsPanel/Polyfill.swift` 的注释写「works on macOS 11/12」。
最低系统提到 14 之后，这些注释与它们说明的兼容代码都过时了，运行行为不受影响。

**裁决：这次不改。** 该做的是删掉多余的兼容代码，与提高最低系统后恒为真的 22 处 `#available` 一起清理；提案把这类清理
定为非目标，留给单独的改动。

### 差分测试的语料缺 Prepend 字符 —— 已补

**发现内容**：U+0600 这类 Prepend 字符会和后面的字符合成一个字符，只有逐个标量尝试匹配起点，才找得到从那里开始的匹配；
语料里原本没有这种输入。

**裁决：已补。** 边界例子加了 `"\u{600}[00:01]a"`、`"x\u{6DD}<100,1>"` 等 12 条，随机记号加了 U+0600、U+06DD；差分与
引擎对照测试全部通过。另行确认这些例子是有效的：按字符匹配时 `"\u{600}[00:01]a"` 里找不到时间标签，按标量匹配找得到。

### 「下一版删原实现」的清单漏了文档 —— 已修（未复审）

**发现内容**：`LegacyRegexPattern.swift` 开头与实现说明的删除清单只列了代码，没列术语表的「正则引擎」一条和文档索引里的这个词；
照清单删，术语表会留下指向已删类型的条目。

**裁决：已修。** 实现说明的清单补上这两处，`LegacyRegexPattern.swift` 的注释指向实现说明。这是自审的最后一轮，没有再复审。

## 2026-12-11 · 系统正在播放按白名单跟住 App（自审，mediaremote-adapter 与 MusicPlayer）

修 #219（浏览器盖过 foobar2000 时跟丢）的整体自审。改动在 mediaremote-adapter（有白名单时按播放器读取白名单 App，不再只读系统选出的那个）
和 MusicPlayer（`SystemMedia` 每条报告都同步播放状态，监听进程退出后重启）。

### 两个 adapter 进程的报告先后不定，播放状态可能短暂回跳 —— 推测，不修

**发现内容**：`SystemMedia` 现在每条报告都按其中的 `isPlaying` 改播放状态。`serve` 进程的每秒查询若在暂停前一刻读到「在播放」，
而这一行又比 `loop` 进程的「已暂停」晚送到，状态会回到播放，直到下一次查询。

**裁决：不修。** 要触发，`serve` 从读取到送达得比 `loop` 收到通知后的 0.1 s 合并延迟还慢，而读取只是几次本机 XPC 往返；
即使发生，下一次查询（1 s 内）就纠正回来。查询带回播放状态，正是暂停通知丢了时能自愈的原因，不能为这个推测去掉。

**若理由失效**：有人报告暂停后歌词又走了一下才停，就让 `SystemMedia` 区分报告来源：播放状态只信 `loop` 的变化，查询只在
`loop` 一段时间没报告时补漏。

### 白名单 App 在监听启动后才出现、或停止后再播放，监听接不上 —— 误报

**发现内容**：跟踪模式只靠按播放器的通知，而 daemon 要本进程读过某个播放器才推它的内容更新，所以监听启动后才注册的白名单 App、
或停止清空之后再播放的白名单 App，可能收不到。

**裁决：误报。** 按播放器的播放状态通知对每个注册过的播放器都会发（逆向 mediaremoted 确认），收到后读一次就订阅上了内容更新。
探针 `allowedApplicationStartingAfterTheLoopArrives`、`allowedApplicationPlayingAgainAfterStopArrives` 照这两种情况搭起来都通过，
留作回归测试。

### `MediaController` 旧监听进程的退出回调会清掉新进程的引用 —— 不修，当前调用路径触发不到

**发现内容**：`MediaController` 在 `bundleIdentifiers`、`debugDumpEnabled` 的 `didSet` 里先停后启监听；旧进程的 `terminationHandler`
稍后把已经指向新进程的 `listeningProcess` 清成 nil，再调 `onListenerTerminated`。`SystemMedia` 接了这个回调来重启，于是会多起一个
没人持有、`stopListening()` 关不掉的 `loop`。

**裁决：不修。** 清引用这一半基线就有。`SystemMedia` 换白名单时整个换一个新的 `MediaController`，`debugDumpEnabled` 只在启动前
设成同值（`didSet` 有 guard），两条 `didSet` 路径都走不到。

**若理由失效**：宿主改成就地改 `bundleIdentifiers`，或运行中切换 `debugDumpEnabled` 时，先让 `terminationHandler` 只在
`listeningProcess === process` 时清引用、发回调，并配一条探针。

### 多个白名单 App 时，当前那个停止后切到另一个暂停着的旧曲目 —— 有意如此

**发现内容**：白名单里有 Music 和 Spotify，Spotify 早先暂停、还留着曲目。Music 停止时宿主收不到清空，而是显示 Spotify 那首暂停的歌。

**裁决：保留。** 控制中心也是这样：Music 停止后系统会把暂停着的 Spotify 选为正在播放，基线跟着系统所选时同样显示它。
只有白名单里没有任何 App 还留着曲目时才清空。

### 监听进程一启动就崩时会一直重启 —— 有意如此

**发现内容**：`loop` 若在某个系统上一启动就崩，`SystemMedia` 会不停重启它（间隔加倍，最长 60 s），一直留下崩溃报告；基线是死一次就不再起来。

**裁决：保留。** 不重启的代价是宿主只剩每秒轮询，白名单模式下跟不上任何变化；60 s 一次的重启开销可以忽略。

### 跟踪模式退回读系统所选 App 后，去重记录没清 —— 已修，没有复现测试

**发现内容**：跟踪模式列不出客户端时退回读系统选出的 App，那一行不记进去重用的「上一行」。若退回时打印了清空，之后照常读到的行
又与退回前那一行逐字相同，就会被当成重复跳过，宿主一直是空的。

**裁决：已修**，退回时清掉去重记录。能触发的时机是 mediaremoted 重启：连接断开时列不出客户端、退回路径打印清空，恢复后读到的
暂停曲目时间戳不变，与之前那行相同。探针不该为此重启系统守护进程，所以没有复现测试。

### 发版顺序：MusicPlayer 仍钉着旧的 adapter —— 发版时处理

**发现内容**：MusicPlayer 的 `Package.swift` 仍是 `exact: "0.1.7"`，README 写的跟踪行为要等 adapter 打新 tag、改了这个版本号才生效。

**裁决：不算缺陷。** 照 `LyricsX/CLAUDE.md` 的依赖发版顺序，先给 mediaremote-adapter 打 tag，再改 MusicPlayer 的钉版本并打 tag，
最后改 LyricsX 的钉版本。

### 重启监听时进程起不来，重启链就断了 —— 不修

**发现内容**：监听进程退出后，`SystemMedia` 延迟调 `startListening()`；若这时 `Process.run()` 抛错（进程数或文件描述符耗尽、
`/usr/bin/perl` 不可用），`MediaController` 只把 `listeningProcess` 置 nil、不回调 `onListenerTerminated`，之后不会再试。

**裁决：不修。** 触发要求系统连进程都起不来，那时宿主别的功能也一样失灵；基线连第一次重启都没有，这不是回退。宿主仍有每秒轮询。

**若理由失效**：有人报告监听停了再没恢复，就让 `MediaController.startListening()` 在 `run()` 抛错时也异步回调 `onListenerTerminated`，
由 `SystemMedia` 的加倍等待接着重试。

## 2026-12-13 · 1.10.0 发版前审查（v1.9.2 以来的 LyricsX 与三个依赖库）

三路独立审查：搜索面板、LyricsX 其余部分、三个依赖库。修了两处：工程文件里 Xcode 27 写进的目标级部署目标，和搜索结果拖到
Finder 的文件名（`LyricsStoragePolicyTests` 里有回归测试）。下面是没修的。

### 按播放器读取的私有函数在 macOS 15.4–26 上原型可能不同 —— 误报

**发现内容**：`mediaremote-adapter` 的 `MediaRemote.h` 里 `MRMediaRemoteGetNowPlayingInfoForPlayer`、
`MRMediaRemoteGetPlaybackStateForPlayer`、`MRNowPlayingPlayerPathCreate` 的原型只在 27.2 上用探针验证过，
`MRMediaRemoteCanReadPlayers()` 只查符号在不在。

**裁决：误报。** 对照 15.5（24F74）与 27.2 两个 dyld shared cache 里这三个函数的汇编，参数的取用完全一致：
`GetNowPlayingInfoForPlayer` 用 x0（player path）、w1（是否带封面）、x2（queue）、x3（block），
`GetPlaybackStateForPlayer` 用 x0、x1（queue）、x2（block），`PlayerPathCreate` 把 x0–x2 原样转给三参数的 objc 方法。
26.6 在修 #219 时核对过。上游 ungive 的 `get --bundle-id` 用的也是同一组原型。这次只有 `ipsw dyld disass` 的汇编，
没有经 IDA（idalib 打开 26.4 的 MediaRemote.i64 失败）。

**若理由失效**：有人在 15.x 上报告白名单模式的 adapter 进程反复崩溃，先让对方设 `MEDIAREMOTEADAPTER_elected_application_only=1`。

### 新的正则引擎在 macOS 14–26 上可能与旧引擎不一致 —— 不修（已接受的风险）

**发现内容**：`LyricsKit` 的 RegexBuilder 正则跑在系统自带的 `_StringProcessing` 上，新旧两套逐位一致只在 27.2 上证明过。

**裁决：不修。** 提案 0034 已接受这项风险并保留了旧实现。这次在 macOS 26.6.2 的虚拟机里另跑了一遍差分测试与引擎对照测试，
全部通过；14、15 的虚拟机只有 Swift 6.1，编不了要求 6.2 的 LyricsKit，测不到。有人报告歌词解析出错，先让对方
`defaults write com.JH.LyricsX LyricsKitPatternEngine legacy` 并重启。

### 自动写入「音乐」时，读不到歌词被当成字段为空 —— 暂缓

**发现内容**：`AppController.writeLyricsToMusic` 把 `value(forKey: "lyrics") as? String` 的 nil 交给
`MusicLyricsWriteRecord.allowsAutomaticWrite(over:)`，后者把 nil 当空字段放行；「音乐」对空字段返回的是 `""`。

**裁决：暂缓。** 推测：要 Apple Event 超时或失败时 ScriptingBridge 返回 nil 而不是抛错，没有实测。1.9.2 无条件覆盖，这一版只是
没把这个缺口堵上，不是回退。**若理由失效**：实测到 nil 只出现在读取失败时，就把 nil 当成「不能写」。

### 拒绝专辑后，#230 的重搜仍会让旁边的歌词文件上屏 —— 暂缓

**发现内容**：`AppController` 的注释说重搜会放过被拒的专辑，但拒绝专辑不清 `automaticSearchTrackID`，`currentTrackChanged()`
里的本地查找排在专辑守卫之前。

**裁决：暂缓。** 要在同一首歌上先拒绝专辑、随后 token 检查又通过才会发生，概率很低，后果是旁边的 `.lrc` 或「音乐」里还没清掉的
歌词重新显示，不丢数据。下次动 #230 的重搜时一起改。

### 钥匙串里的 token：交互禁止对文件型钥匙串无效、写入失败后读回旧值 —— 不修

**发现内容**：`LyricsSourceTokenStore` 用 `kSecUseAuthenticationContext` 禁止交互，但没设 `kSecUseDataProtectionKeychain`，
文件型 login keychain 可能照样弹授权框；`store` 写钥匙串失败时退回偏好设置，而 `token()` 先读钥匙串，会一直读到旧值。

**裁决：不修。** 两条都是推测：前者要在自签与官方构建之间切换，后者要「能读不能改」的钥匙串状态，都没构造出来。AI 翻译 key 的存储
用的是同一写法，1.9.0 发布以来没有这类报告。

### 自定义歌词目录被移到废纸篓后，书签沿用废纸篓里的位置 —— 暂缓

**发现内容**：`Extension.swift` 里书签失效后改为沿用解析出的新位置；用户把目录拖进废纸篓时，之后的歌词会写进废纸篓。

**裁决：暂缓。** 推测，没实测书签对废纸篓里的目录是否解析成功；歌词都能重新下载。有人报告再按废纸篓路径排除。

### 其余建议级发现 —— 不修

- `project.pbxproj` 里 MSDisplayLink 的 `minimumVersion` 仍是 2.0.0，`Package.swift` 是 `from: "2.2.1"`：两边取交集后照常解析。
- 「播放器自家歌词源」开关在一次搜索中途切换，候选池前后两部分排序依据不同：封面加分开关同样如此，提案 0033 的非目标。
- 再按一次「搜索歌词」会把开着的面板里改过的框换回正在播放的歌并重搜：1.9.2 就这样；只是 `SearchLyricsWindowController.showWindow`
  的注释说得不对。
- 换布局时 `view.window` 可能为 nil，遮挡通知会订阅到所有窗口：推测，后果只是预览多滚动几次。
- `SearchLyricsViewController` 的 `req`、`lrc` 缩写与 `updateImage()` 里的 `NSLog`：旧代码搬过来的，下次改到这几处时顺手换。
- adapter 监听进程退出后旧管道的 `readabilityHandler` 没清、认不出 bundle ID 的客户端在两条路径上处理相反：推测，基线就有或没有
  真实客户端能触发。
- 全角数字的时间标签（`[１:00]`）在 `LyricsPatternMatching` 的强制解包处崩溃：两套引擎都有，提案 0034 列为非目标。

## 2026-12-14 · 快捷键库从 MASShortcut 换成 KeyboardShortcuts（提案 0005，自审）

### 同一个组合录给两项时两个动作都执行 —— 不修，留给 0006

**发现内容**：`PreferenceShortcutViewController` 没给 `RecorderCocoa` 设 `validateShortcut`。用户把同一个组合录给两项（比如「显示歌词窗口」和「搜索歌词」）时，录制不提示冲突，之后按一次两个动作都会执行。

**裁决：不修。** 很少有人把一个组合录给两项，录了结果也看得见、改得回来。MASShortcut 时同样不提示（推测当时第二项注册热键失败、只触发一项，没核实）。要拦截就得在录制时弹一条新的本地化提示，属于新增的界面行为，放到 0006 的 SwiftUI 快捷键页一起做，已记入提案 0005 的后续项。

**若理由失效**：有用户报告「按一次做了两件事」，或 0006 推迟很久，就在这里用 `validateShortcut` 对照其余 9 个名字拦截。

### 「升级后快捷键清空」只写在提案后续项里，容易漏进发布说明 —— 不修

**发现内容**：这个破坏性变化没有出现在任何提交说明里，也没有占位的发布说明；按提交列表写发布说明的人可能漏掉。

**裁决：不修。** 下一版的版本号还没定，发布说明文件随发版创建；提醒放在提案 0005 的后续项和项目记忆里，写发布说明时会读到。

---

## 2026-12-14 · 设置存储迁到 PersistentSettings（提案自审）

### `Settings.json` 读不出、改名又失败时，保存会盖掉原文件 —— 不修

**发现内容**：`SettingsAccess.load` 遇到读不出的 `Settings.json` 时先把它改名留存，再从 `UserDefaults` 重新迁移并保存。
改名失败（例如目录没有写权限）只记日志，随后的 `save()` 会把那份读不出的文件盖掉。

**裁决：不修。** 提案定的就是「改名失败只记日志，照样迁移保存」：文件既然读不出，留着它也救不回设置，
而不保存会让用户之后改的每一项都在下次启动时丢掉。改名本身只是给排查留个样本。

**若理由失效**：UIFoundation 发版带上「读不出就暂停保存」与 `resumeSaving()` 之后，可以改成改名失败时不恢复保存，
并在界面上告诉用户（见提案后续项）。

**2026-12-16 复审（提案 0006 第 14 步升到 UIFoundation 0.54.0）**：上面的条件已经满足，重新裁决，**仍不修**。0.54.0 读不出存储时
会暂停保存，`SettingsAccess.load` 挪开旧文件后调 `store.resumeSaving()`，改名失败也照样调：改名与写盘要的都是同一个目录的写权限，
改名失败时保存多半也写不进去；而不恢复保存会让这次启动里改的每一项设置都静默丢掉。界面提示要另起一份提案，0036 的那条后续项
（读不出时调 `resumeSaving()`）由 0006 第 14 步做完。

### 降级后在旧版里改的设置，再升级回来会丢 —— 不修

**发现内容**：升级迁移出 `Settings.json` 之后，若用户降级回旧版、在旧版里改了设置（写进 `UserDefaults`），再升级回来，
`SettingsAccess.load` 读到已有的 `Settings.json`（`.loaded`），不再看 `UserDefaults`，旧版期间的改动被静默丢掉。

**裁决：不修。** 要手动装回旧版才会遇到；Sparkle 不会自动降级，beta 通道也只会往更新的版本走。要接住这种情况，得比较
`UserDefaults` 与文件各自的修改时间并逐键合并，为极少数人引入一条很难测全的路径，不值得。实现说明「已知降级」里写明了。

**若理由失效**：有用户报告来回切版本丢了设置，再考虑在旧域的修改时间晚于 `Settings.json` 时重新迁移一次。

---

## 2026-12-15 · 设置界面迁移到 SwiftUI（提案 0006，自审）

### `carriedOverTranslationsStayInTheCatalog` 只核对数量，不逐键锁译文 —— 已修（第二轮审查改判）

**发现内容**：`SettingsLocalizationTests` 里的 `carriedOverTranslationsStayInTheCatalog` 只要求至少 81 个设置文案带有简繁中文以外的译文，
外加三个改名键各自仍有译文；哪一个键的哪一种语言丢了，它看不出来（当时实际有 104 个键带这类译文，丢掉二十几个都不会变红）。

**裁决：已修。** 第一轮判「不修」的两条理由都不成立：一是「之后译者（Crowdin）的正常修改会让逐键检查变红」——Crowdin 的配置在
2026-06 已经删掉，译文没有自动同步进来的途径；二是「逐键锁死会把译文冻在搬过来那一刻」——只核对每个键有哪些语言、不比译文内容，
就不冻结任何一条译文，改译文照样自由。旧目录删了也不妨碍：从当前目录生成一份冻结清单
（`LyricsXSettingsTests/Fixtures/SettingsTranslationLocales.json`，键 → 有译文的语言），测试逐键核对这些语言都还在；
有意增删文案时用 `LYRICSX_RECORD_SETTINGS_TRANSLATION_LOCALES=1` 重录并看 diff。删掉「Add Current Playing」的德语译文时，
它报出 `Add Current Playing: de` 并变红。

### 冻结译文清单的重录会整份重写 fixture —— 不修（第三轮审查）

**发现内容**：`SettingsLocalizationTests` 的重录模式（`LYRICSX_RECORD_SETTINGS_TRANSLATION_LOCALES=1`）按当前目录重新生成整份
`SettingsTranslationLocales.json`，而不是只更新有意增删的那几个键；重录前已经丢了的译文会跟着从清单里消失，测试从此不再替它报警。

**裁决：不修。** 重录是有意的一步，不会在普通测试里发生；它丢掉的东西在 fixture 的 diff 里就是被删掉的行，和改动一起审。
只重录指定的键要多一条只为这个用途的代码路径（指定哪些键、怎么合并），收益很小。测试里的录制说明、`Issue.record` 的提示、
`SettingsWindow.md` 与 `CLAUDE.md` 都写明提交前要读 fixture 的 diff。

**若理由失效**：有人重录后丢了译文却没在 diff 里发现，就改成只重录命令行指定的键，其余键原样保留。

## 2026-12-16 · 设置窗口的经典工具栏样式（提案 0006，自审）

### 样式切换后，旧窗口的页仍会收到新窗口的关窗通知 —— 已修（第二轮审查改判）

**发现内容**：页面经 `onSettingsWindowClose` / `onSettingsWindowReopen` 订阅的通知按 `object: nil` 收，任何设置窗口控制器发的都会收到。
样式切换会建第二个控制器；旧窗口的页若没及时释放，新窗口关闭时它们也会执行存储，把旧窗口里过时的翻译语言或过滤词写回去。

**第一轮裁决：疑似误报。** 理由是订阅随页面 `onDisappear` 取消、随页面释放而取消，且样式切换的测量里旧页跑了 `onDisappear`。

**第二轮改判：修。** 两位审查者都不认可：那次测量没写进提案证据，`SettingsWindow.md` 又写明关窗时 `onDisappear` 不跑，
旧页能否退订全靠旧控制器被释放，没有测试锁住。改为页面只响应自己所在窗口发的通知，由读源码的守卫锁住。

### Debug 启动参数与存着的样式不一致时，选回已存的样式不重建窗口 —— 不修

**发现内容**：存的是侧栏样式、用 `-LyricsXSettingsWindowStyle toolbar` 启动时，窗口是经典样式，菜单却显示「Sidebar」；这时选「Sidebar」
不改变存着的值，`settingsWindowStyleChanges` 不发事件，窗口不重建，要先选另一种再选回来。

**裁决：不修。** 只影响给后台截图用的 Debug 启动参数，Release 不认这个参数；`SettingsWindow.md` 讲这个参数的地方已写明。

### `bothStylesShowTheSameSettings` 有两个看不到的地方 —— 不修，写进注释

**发现内容**：守卫只认 `$x.field` 形式的绑定，不认 `Binding(get:set:)` 与只读展示的字段；共用控件按名字和第一个参数区分，
同一控件的两种外观里漏掉一项设置看不出来。

**裁决：不修。** 现有页面没有前一种写法；后一种由各 `Classic*SettingsPaneTests` 锁住两种外观共用同一份列表与规则。
两处盲区写在守卫的注释里，构造不出现存的漏报。

**若理由失效**：页面里出现 `Binding(get:set:)` 绑定的设置，或某个共用控件的经典外观单独显示设置字段时，扩守卫的识别规则。

### 经典页滚动容器的守卫不管链在后面的 modifier —— 不修（第三轮审查）

**发现内容**：`everyClassicPaneScrollsWhenTheScreenIsTooShort` 只查每个经典页的 `body` 返回 `ClassicSettingsPaneScrollView`，
链在它后面的 `.fixedSize(horizontal: false, vertical: true)` 或固定的 `.frame(height:)` 照样放行；那样小屏幕上内容又会被裁掉。

**裁决：不修。** 现有 6 页都没有这类写法，构造不出现存的漏报；给守卫加 modifier 白名单要随每个新 modifier 改测试，收益很小。

**若理由失效**：某个经典页需要在滚动容器外加限制高度的 modifier 时，把守卫改成只放行已知的 modifier。

## 2026-12-19 · 菜单栏歌词纯 CALayer 渲染（提案 0037，自审）

### `swift test --filter "KaraokeLineTimingTests|MenuBarLyricsLinePolicyTests"` 未运行顶层自由 `@Test` 函数 —— 误报

**发现内容**：第 1 轮审查指出 `KaraokeLineTimingTests.swift` 与 `MenuBarLyricsLinePolicyTests.swift` 只有顶层自由 `@Test` 函数、没有包裹 `struct`/`@Suite`，推断 `--filter` 中的这两个名字实际匹配 0 条测试。

**裁决：误报。** Swift Testing 为顶层自由 `@Test` 生成的测试标识符包含源文件名（如 `LyricsXFoundationTests/KaraokeLineTimingTests.swift:22:1/...`），`--filter` 直接匹配文件名。实测执行 `swift test --package-path LyricsXPackage --filter "KaraokeLineTimingTests|MenuBarLyricsLinePolicyTests"` 实际运行并通过了全部 19 条测试（`Test run with 19 tests in 0 suites passed`）。

**复核方式**：直接运行 `queued-build swift test --package-path LyricsXPackage --filter "KaraokeLineTimingTests|MenuBarLyricsLinePolicyTests"` 观察运行条数。

## 2026-12-22 · 记住每首歌的歌词偏移（自审）

### 手动写入「音乐」之后，同一首歌里再调的偏移不写回 —— 不修

**发现内容**：屏幕上是「音乐」内嵌歌词、开着「转换为普通LRC」时，点「写入歌词到 iTunes」会把「音乐」里的歌词换成平移过的
文本。偏移协调器手里仍是载入时的原文，同一首歌里再调偏移，切歌时原文对不上、不写回，后调的那部分下次播放也找不到。

**裁决：不修。** 要在同一首歌里手动写入之后又调一次偏移才会遇到，结果只是少了后调的那一点，歌词不会坏；再点一次「写入歌词
到 iTunes」就好。要修得让写入器在写完后通知协调器换掉原文，多一条跨队列的回路，不划算。

**若理由失效**：有用户反馈，或写入器因为别的原因已经会通知写入结果时，顺手接上。

## 2026-12-24 · 在 Finder 里预览 LRCX 歌词（提案 0040，自审）

### 预览里看不到整行方括号的歌词，以及 `】` 之后的文字 —— 不修

**发现内容**：`[00:07.648][本作品已获得正版授权……]` 整行不显示；`[00:41.593]【双笙】诗人：` 只剩「双笙」，还被当成译文。

**裁决：不修。** 这是 LyricsKit 的解析规则：时间标签后面紧跟方括号的是附件行，`【】` 里的是译文。App 里显示的也是这样，预览跟着 App，
不另立一套规则。

**若理由失效**：LyricsKit 改了这两条规则，预览会自动跟上。

### 恶意构造的文本让解析时间按长度平方增长 —— 不修

**发现内容**：一行 `[` 后面跟十几万个 `:` 而没有 `]`，正则要从每个冒号扫到行尾；`[fu]` 附件里的一长串 `<` 同理。

**裁决：不修。** 只有专门构造的文件才会这样，后果只是预览出不来：扩展是独立的进程，不影响 Finder 和 App。文件大小已限制在 1 MB。

**若理由失效**：真实的歌词文件触发了它，就去 LyricsKit 里改正则。

### 不带 BOM 的 UTF-16 英文歌词会按 UTF-8 读 —— 不修

**发现内容**：全是 ASCII 字符的 UTF-16 文件，夹着空字符也是合法的 UTF-8，时间标签因此认不出。

**裁决：不修。** Windows 记事本存的 UTF-16 都带 BOM，能认出来；构造不出常见来源。

### 分钟写成负零的时间（`[-0:30.000]`）显示成 `00:30` —— 不修

**发现内容**：LyricsKit 把它读成正的 30 秒，预览看不出它原本是负数，照常显示时间。

**裁决：不修。** App 读到的也是 30 秒，两边一致；歌词库里没有负数时间的文件。

**若理由失效**：LyricsKit 修正了负零，预览会自动跟上。

### 全角数字的时间标签让 LyricsKit 崩溃 —— 只在预览这条入口挡住

**发现内容**：`[１:00]` 在 `resolveTimeTag(_:)` 的强制解包处崩溃（2026-12 已裁决不修，见上文「其余建议级发现」）。

**裁决：扩展里挡住，LyricsKit 仍不改。** 预览会读到任何来历的 `.lrc`，所以 `LyricsPreviewDocument` 解析前先把行首时间标签的数字换成
ASCII，由 `readsTimesInOtherDigits` 等测试守着。App 打开同样的文件仍会崩溃，留给 LyricsKit 下一次发版时一起修。

## 2026-12-26 · 第二次代码库体检

体检报告是 [CodebaseAudit20261225](Reviews/CodebaseAudits/CodebaseAudit20261225.md)。严重 bug 第 1–8 条定为要修；第 9 条（编辑偏移时换了
播放路由）先实测再定。下面三条成立但影响轻，用户同意不修。

### 过滤词逐字保存并立即生效，敲到一半的规则可能隐藏整首歌 —— 不修

**发现内容**：过滤页改完即存（`FilterKeywordListEditor` 的 `onChange(of: keywordList)`），`filtrate()` 在歌词载入时用当时的规则。用户正在输入
`/.*feat`，敲到 `/.` 时恰好载入一首歌，所有行都被隐藏；补完规则后这首歌也不恢复，因为过滤只会隐藏行，设置变化也不会重新过滤。

**裁决：不修。** 要在两次按键之间载入歌词才会遇到，重新载入这首歌就恢复，隐藏状态不写进文件。编辑器注释里「屏幕上的歌词会跟着变」的说法
与实际不符，下次改到这个文件时更正。

**若理由失效**：过滤改动要做成立即作用于当前歌词时，一并处理。

### 全局偏移没有上下限，接近 `Int.max` 时加法溢出崩溃 —— 不修

**发现内容**：全局偏移的输入框接受任何 `Int`。存入 `9223372036854775807` 之后，播放自带正偏移的歌时 `adjustedOffset` 三数相加溢出，
重启后仍会崩；步进器在离上限很近时也会溢出（`LyricsOffsetStepPolicy.offset(steppedFrom:direction:)`）。

**裁决：不修。** 数值要离上限很近才会溢出，几乎只有故意输入才碰得到，随手敲十九个 9 会解析失败并还原。相加那一处在旧设置窗口时就是这样。

**若理由失效**：有用户报告，或偏移能从外部导入时，给输入框和相加都加上范围。

### 同一版本「推 tag」与「手动填 tag」两次发版不互斥 —— 不修

**发现内容**：`release.yml` 的并发组是 `release-${{ inputs.tag || github.ref }}`，推 tag 得到 `release-refs/tags/vX`，手动填同一个 tag 得到
`release-vX`，两次运行可能同时进行，zip 与更新信息里的签名可能来自不同的运行。

**裁决：不修。** `CLAUDE.md`「How a release runs」已写明手动发版之前不要先推 tag，违反它才会遇到。

**若理由失效**：又出现两次发版并行，或有第二个人参与发版时，把两边统一成 tag 名（`inputs.tag || github.ref_name`）。

### 在文件里手改了 `[offset:]` 之后按步进器，手改的偏移丢失 —— 不修

**发现内容**：修复自审时发现。原偏移 0，用户在 TextEdit 里改成 `[offset:500]` 并保存，同一首歌里再按一次「+」：读到的仍是旧的 0，算出 100，
换上新文件后写入 100，而不是 600。

**裁决：不修。** 要在同一首歌里既手改偏移标签、又马上用步进器才会遇到，看到的是偏移跳了一下，再调回来就好，歌词内容不受影响。

**若理由失效**：LyricsX 改成发现文件变化就重新载入时，这条自然消失。

## 2026-12-26 · 歌词面板对齐 macOS 27.2 的 Music（分支自审）

### 暂停时关掉面板、移动鼠标再打开，指针下的那行可能提亮 —— 不修

**发现内容**：`SyncedLyricsContainerView` 只在第一次进入窗口时记下指针位置。窗口控制器复用，关掉再打开不会再触发
`viewDidMoveToWindow`；若 AppKit 此时补发 `mouseEntered:`，指针正下方的非当前行会被当成「指针移上来了」而提亮。

**裁决：不修。** 只在暂停时出现，播放中下一次换行就会重新记位置；指针也确实动过、正停在那一行上，亮起来不算错。改动前同样会
提亮，不是新问题。AppKit 是否补发也没有实测过。

**若理由失效**：有人反馈打开面板时有一行莫名发亮，就在窗口重新可见时（`didChangeOcclusionStateNotification`）也记一次位置。

---

## 2026-12-31 · 有窗口时才出现 Dock 图标（分支 `feature/dock-icon-with-windows`）

### 开着窗口时，桌面歌词不再盖在别的全屏 App 上 —— 误报

**发现内容**：LyricsX 有窗口时变成普通 App，而桌面歌词的 `collectionBehavior` 没有 `.fullScreenAuxiliary`，切到另一个全屏 App 时
桌面歌词可能消失。

**裁决：误报。** 在 macOS 15.5 与 27.2 上实测：设置窗口开着、「终端」全屏时，桌面歌词的窗口都在屏幕上，铺满整个屏幕，与改动前一样；
开着设置时把桌面歌词关掉再打开、在全屏 App 上关掉再打开，也都在。

**若理由失效**：桌面歌词的窗口改成每次打开都新建时重测一次，现在它只在启动时建一次。

### 系统为执行播放动作在后台启动 LyricsX 时，歌词面板会抢到最前面 —— 误报

**发现内容**：启动方式只分「助手」和「其他」。在快捷指令里运行 LyricsX 的播放动作时，没在运行的 LyricsX 会被系统在后台启动，可能被当成
用户打开，面板恢复并抢走焦点。

**裁决：误报。** 用只含「Play/Pause」的快捷指令实测，退出时面板开着、关着，macOS 27.2 上各 3 次，15.5 上各 4 次，LyricsX 启动后都没有
窗口、没有图标，最前面的 App 不变。这种启动 AppKit 不来问要显示什么，与登录时启动一样。

**若理由失效**：有人反馈用快捷指令时面板弹了出来，就在对应的系统版本上重测。

### 关于面板还开着时关掉最后一个窗口，它会留在别的 App 后面 —— 不修

**发现内容**：打开设置，再从应用菜单打开「关于 LyricsX」，然后关掉设置：Dock 图标消失，最前面换成别的 App，关于面板还在屏幕上，
可能被挡住。Sparkle 的更新窗口同理。

**裁决：不修。** 实测属实。关于面板和更新窗口不算窗口是需求定下的；关于面板再点一次菜单就回来。为它们留着图标，就得让它们也算窗口。

**若理由失效**：有人反馈更新窗口找不到了，就让 Sparkle 的窗口也算数。

### 双击歌词文件启动时，上次开着的歌词面板不恢复 —— 不修

**发现内容**：`Info.plist` 声明 LyricsX 是 `.lrcx`、`.lrc` 的默认打开方式。双击文件启动时 AppKit 不问 App 要不要新建窗口，面板因此不恢复；
改动前不分启动方式都恢复。

**裁决：不修。** LyricsX 没有实现打开文件，双击歌词文件本来就看不到那份歌词。要恢复面板，得自己分辨是用户双击还是登录时启动，
为一条走不通的路加判断不值得。

**若理由失效**：以后 LyricsX 能打开歌词文件了，那时要决定显示什么窗口，一并处理。

## 2027-01-02 · QQ 歌词选错版本（LyricsKit 与 LyricsX 的 `fix/qq-lyrics-version`）

### 歌名或歌手换了一种语言写，被当成别的歌扣 0.3 —— 不修

**发现内容**：播放器写 `Jay Chou`、来源写「周杰伦」，或者歌名只写译名时，LyricsKit 按「另一首歌」多扣 0.3。歌词库里已有一份普通
`.lrc`（固定 0.60 分）时，原来能换掉它的逐字歌词现在换不掉。

**裁决：不修。** 同一个来源的候选写法一样，一起被扣，名次不变；只有屏上是没有搜索信息的本地 `.lrc` 时才看得出差别，
而且那份本来就是用户放的。要分清译名和真的是别人，得有歌手和歌曲的别名对照，代价和这点影响不相称。繁简写法不同已经会先统一再比。

**若理由失效**：有人反馈本地 `.lrc` 一直换不成逐字歌词，先看播放器和来源的歌手是不是用两种语言写的。

### 两个版本的歌词一字不差时，只留先到的那份，连同它的版本扣分 —— 不修

**发现内容**：候选池按正文和时间去重。206 秒版先到、被扣到 0.625，254 秒版正文完全相同、本该 1.0 分，却被当成重复丢掉。

**裁决：不修。** 两份正文和时间都一样，显示出来没有区别；分数偏低最多让别的来源排到前面，那一份的时长也对得上。改成留分高的那份，
要同时处理屏上那份、翻译副本和选中项，容易出新错，而且没有见过真实的例子。

**若理由失效**：搜索面板第一条是 QQ 音乐、自动选的却是别家，并且日志里 QQ 的几个版本正文相同，就按「留分高的、沿用先到的位置」改。

### 从搜索面板点「使用」时，候选池把面板当时的排列当成到达顺序 —— 不修

**发现内容**：甲、乙同分且甲先到，乙的封面先下完，面板暂时排成乙、甲。这时点「使用」，甲的封面随后到，面板恢复成甲、乙，
候选池仍是乙、甲，「下一条候选歌词」的顺序和面板不一样。

**裁决：不修。** 改动前就这样。只影响还没比完封面就点「使用」之后的切换顺序，手选的那份不受影响。

### QQ 的歌曲详情把 `interval` 写成字符串时，封面也会丢 —— 不修

**发现内容**：`interval` 按数字解码，类型不对会让整个响应解码失败，封面跟着没有。

**裁决：不修。** 推测，没有见过这样的响应；实测返回的是数字。缺字段、`null` 和 0 都不影响封面，有测试。

**若理由失效**：QQ 音乐的歌词突然都没有封面，先看歌曲详情的响应里 `interval` 是不是变了类型。
