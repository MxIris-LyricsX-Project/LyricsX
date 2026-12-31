# LyricsX 文档索引

**新增或重命名任何文档都必须同步更新这份索引。**

> **项目类型：App（macOS）**。提案的「影响」一节关注用户可见变化、可发现性、
> 数据与配置兼容、平台与最低版本、发布流程，不涉及 ABI。

## 项目概览

- [演进地图](EvolutionMap.html) —— 一页图：这个项目怎么走过来、现在到哪了、接下来往哪走、哪些决定不做。内容只改
  [EvolutionMap.json](EvolutionMap.json)，页面由 `write-project-docs` skill 的脚本生成。

## 愿景

- [LyricsX 应用模块化](Visions/AppModularization.md) —— 统辖主应用向 `LyricsXPackage` 分期迁包的终态架构、按功能域拆分 `Lyrics*UI` 与 `LyricsApp` 门面的边界、第三方依赖收口及资源/语言/测试演进原则。

## 提案

- [提案索引](Evolutions/README.md) —— 所有 evolution 提案及其状态。**新功能与架构级改动动手前必须
  先有一篇被批准的提案。**
  - [0001 切换到下一条歌词候选](Evolutions/0001-next-lyrics-candidate.md) —— 让自动搜索保留候选池，
    并用一个快捷键在候选之间循环切换。
  - [0002 总是忽略歌词库缓存](Evolutions/0002-always-ignore-cached-lyrics.md) —— 一个开关，
    让自动匹配不再读 LyricsX 自己存的歌词库，每次都联网搜。
  - [0003 歌词源排序模式](Evolutions/0003-source-ordering-modes.md) —— 跨来源先比匹配分数，
    分数接近时才由歌词源顺序裁决。
  - [0004 手动应用过的歌词豁免于「忽略已保存的歌词」](Evolutions/0004-user-picked-lyrics-exemption.md)
    —— 给手动挑选/导入/编辑过的歌词打一个文件内标记，0002 的开关不再跳过它们。
  - [0005 换快捷键库](Evolutions/0005-keyboard-shortcuts-library-swap.md) —— MASShortcut 已归档
    且录制控件自绘、不跟随系统外观，换成 KeyboardShortcuts。
  - [0006 设置界面迁移到 SwiftUI](Evolutions/0006-swiftui-settings.md) —— 设置窗口改用 UIFoundation 的 SwiftUI 设置窗口，
    重新分成 10 页，3 张弹出表一起改写，译文按英文原文搬进 `Localizable.xcstrings`，最后删掉旧窗口与 0036 的绑定代理层；
    「通用」里可选回旧窗口的工具栏样式，旧的 6 页用 SwiftUI 重建，两种样式共用规则、控件与弹出表。
  - [0007 对齐 Apple Music 26.6 歌词动画](Evolutions/0007-apple-music-lyrics-animation-parity.md)
    —— 保存 Apple Music TTML 的 word/syllable timing，并对齐主歌词的逐字、行间与 blur 动画。
  - [0008 自绘 Metal 歌词渐变背景](Evolutions/0008-apple-music-metal-gradient.md)
    —— 用异步封面取色、低分辨率 `MTKView` 和窗口生命周期暂停替换 full-window artwork backdrop。
  - [0009 行间 cascade 对齐 Apple Music 26.6 并修复全屏掉帧](Evolutions/0009-apple-music-line-cascade-parity.md)
    —— 行 layer 光栅化，行间 cascade 与结构化行内 emphasis 各做成两档可切换，默认 Apple Music 原值。
  - [0010 歌词面板背景改按 Music 26「正在播放」的 MediaCoreUI 管线重做](Evolutions/0010-apple-music-now-playing-backdrop.md)
    —— 逆向确认对照窗口的背景是 `MediaCoreUI.Backdrop.CompositeRenderer` 而非 `TSLBackdropMetalView`，按其管线重做背景，
    旧管线以 `legacyTSL` 变体保留供并排比较。
  - [0011 行内抬高改成 Music 26.6 的逐音节软弹簧](Evolutions/0011-apple-music-syllable-lift.md)
    —— 行内抬高从「整词一次抬起」改成按音节起始时间逐个抬起，只有 Music 会拖长的词才额外做 swell。
  - [0012 行内标签歌词也走 Music 26.6 的逐音节抬高](Evolutions/0012-inline-tag-syllable-lift.md)
    —— 酷狗 / QQ / 部分网易的 `[tt]` 行内标签歌词按分段逐个抬高，旧的整行 emphasis 保留为可切换策略。
  - [0013 歌词面板的字号、行距、锚点与边缘渐隐改按 Music 26.6「正在播放」模式](Evolutions/0013-now-playing-lyrics-sizing-parity.md)
    —— 之前抄的是 Music 侧栏参数；「正在播放」窗口按歌词列宽把字号分成 28 / 38 / 50 / 72 四档、
    当前行锚在封面中心、上下各 128 pt 渐隐（手动滚动时 30 pt）；分档的输入取「同宽窗口下 Music 会给歌词
    多少宽度」，行距则不照抄 Music 的常量 50，改成跟着字号缩放。
  - [0014 歌词面板全屏时收起标题栏，pin 按钮改挂标题栏视图](Evolutions/0014-panel-full-screen-titlebar.md)
    —— 空 toolbar 与 titlebar accessory 会让 AppKit 把全屏标题栏钉在顶部，露出一条黑底；两者只在
    全屏期间摘掉，pin 按钮改成标题栏视图的普通子视图（不计入 accessory 计数）。
  - [0015 歌词面板封面改用联网取到的高清图](Evolutions/0015-high-resolution-panel-artwork.md)
    —— 换歌时并行查 iTunes Search API 和歌词候选自带的封面 URL，用现有的 dHash 指纹确认是同一张封面后，
    把面板封面换成像素更大的那张。
  - [0016 有窗口时才出现 Dock 图标与菜单栏](Evolutions/0016-lsuielement-tradeoff.md)
    —— 歌词面板、设置、搜索开着时是普通应用，全关了变回菜单栏应用；再次打开先带回已有的窗口；登录时启动什么都
    不显示，由助手启动不抢播放器的前台。实现说明见 [窗口与 Dock 图标](Internal/WindowsAndDockIcon.md)。
  - [0017 菜单栏歌词改为自绘，不再用 NSTextField](Evolutions/0017-menu-bar-lyrics-without-text-field.md)
    —— macOS 26 起菜单栏靠截图副本显示条目，MarqueeLabel 的 `NSTextField` 会让截图停不下来（空闲 ~49% CPU）；
    改用同一个 `NSTextFieldCell` 自绘，截图逐像素一致、静止时零开销。
  - [0018 实验室页的 Apple Music 设置归入一组并补齐翻译](Evolutions/0018-lab-apple-music-group.md)
    —— MusicKit 原名恢复、Token、Storefront、歌词语言四项收进一个 "Apple Music" 组框，页高不变；
    这一页的翻译补齐并修到 16 种语言都能完整显示，输入框在从右到左的语言里不再塌成 0 宽。
  - [0019 小组件统一成一种配置，显示翻译跟随「双语歌词」设置](Evolutions/0019-widget-single-configuration.md)
    —— 去掉小组件每个实例自己的设置项，显示翻译改由「Prefer bilingual lyrics」决定、经 App Group 的快照传给小组件，
    翻译语言留给 AI 翻译 PR #204 接入；所有小组件同属一套配置，app 请求一次刷新就全部立即生效。
  - [0020 实验室：用 OpenAI 兼容端点翻译歌词](Evolutions/0020-ai-lyrics-translation.md)
    —— 默认关闭的实验功能：缺目标语言译文的行发给 OpenAI 兼容端点翻译，另加「显示语言」决定各处显示哪种译文；
    优先级窗口内不发请求、每首歌请求数封顶、内嵌和旁置歌词复用歌词库副本里的译文。
  - [0021 实验室：用系统翻译翻译歌词](Evolutions/0021-system-lyrics-translation.md)
    —— macOS 26+ 用公开的 `TranslationSession(installedSource:target:)` 在本机翻译，与 AI 翻译二选一、共用目标语言；
    一首歌的行全进同一个 session，原样返回的行不存；语言没下载时经 SwiftUI 的 `.translationTask` 请系统弹下载确认。
  - [0022 歌词面板进度条换成 AppKitPlus 的 NSPlaybackSlider](Evolutions/0022-panel-playback-slider.md)
    —— 手写的细条换成 Music 全屏播放器那根时间条的移植（按下长高、plus-lighter），新增 AppKitPlus 依赖
    （`from: "0.19.0"`）；拖动期间不再逐事件 seek，松手时 seek 一次。
  - [0023 歌词面板进度条改用 UIFoundation 的 PlaybackSlider，移除 AppKitPlus](Evolutions/0023-panel-slider-from-uifoundation.md)
    —— 0022 的进度条控件搬进 UIFoundation 用 Swift 重写，LyricsX 改用它并去掉 AppKitPlus（预编译二进制、启动即加载、
    带 LGPL-2.1 组件）；连带把 UIFoundation 从 0.33.0 升到 0.42.0（`from: "0.42.0"`）、打开它的 `AppleInternal` trait。
  - [0024 歌词面板的悬停与按下反馈、非当前行亮度和翻译样式对齐 Music 26.6](Evolutions/0024-apple-music-line-interaction-parity.md)
    —— 行的图层结构改成 Music 的「背景 + 容器（主歌词 + 翻译）」；补上悬停（去模糊、提亮）和按下（白底、
    缩到 0.95）；非当前行从整行 0.55 改为文字白 40%，切行时颜色走切行弹簧；翻译改粗体、白 50% / 40%、间距 7 pt。
  - [0025 菜单栏歌词的暂停隐藏改用独立开关](Evolutions/0025-menu-bar-hide-lyrics-when-paused.md) —— 菜单栏不再跟着
    桌面歌词默认开着的「隐藏歌词：暂停播放时」，改用实验室页默认关的「暂停时隐藏菜单栏歌词」。
  - [0026 行内扫光改按 Music 26.6 的逐音节线性推进](Evolutions/0026-apple-music-syllable-sweep.md) —— 每个视觉行
    一层渐变，进入新音节时按字形坐标发线性动画、前沿超出音节末尾 0.12 / 0.25 / 0.5 / 1 个羽化宽；扫光与逐音节
    抬高都提前 0.1 秒；旧的按字符占比扫光留在隐藏开关 `AppleMusicLyricsSweepVariant` 后面。
  - [0027 菜单栏歌词的卡拉OK进度](Evolutions/0027-menu-bar-karaoke-progress.md) —— 实验室页默认关的开关：
    有逐字时间的行，已唱的部分画成系统强调色或自选的颜色、随演唱线性推进；macOS 26 及以上，推进期间的开销接近长句滚动。
  - [0028 网易云的歌在歌词面板上也换上高清封面](Evolutions/0028-netease-panel-artwork.md) —— 封面指纹改为
    先按块平均再算 dHash，作废旧的「找不到」记录，并把网易云曲库加为高清封面的第三个来源。
  - [0029 按播放器与输出设备设置歌词偏移](Evolutions/0029-playback-route-lyrics-offset.md) —— 在每首歌的偏移和全局偏移
    之上，再按「正在播放的 App × 系统默认输出设备」加一层偏移；所有 AirPlay 输出算作一台设备。
  - [0030 实验室页显示 Apple Music token 是否有效](Evolutions/0030-apple-music-token-status.md)
    —— token 输入框下显示检查中 / 有效（附地区）/ 被拒 / 暂时无法检查；LyricsKit 新增三态的
    `authorizationStatus(for:)` 并发布 1.13.0。
  - [0031 歌词源可以单独关掉](Evolutions/0031-lyrics-source-switches.md)
    —— 歌词源表的「来源」一列改成复选框，默认全开；关掉的源不再参与自动搜索、搜索面板和「下一条候选」，
    设置存为 `DisabledLyricsSources`。
  - [0032 搜索歌词面板：底部改成跟着播放走的歌词预览，搜索框跟着切歌](Evolutions/0032-search-panel-synced-preview.md)
    —— 底部的 LRC 原文换成浮动窗口那种逐行滚动的预览，按应用后的偏移标出正在唱的行，带逐字时间的行照状态栏歌词
    平滑扫过已唱部分；面板开着时换了歌，输入框换成新歌的名字并重新搜索。
  - [0033 歌词来源和正在播放的 App 是同一家时加分](Evolutions/0033-player-lyrics-source-bonus.md)
    —— 在 QQ 音乐、网易云音乐、酷狗音乐或「音乐」里播放时，同一家歌词源的结果加 0.10，自动挑选与搜索面板同时生效；
    歌词源页加一个默认开启的开关。
  - [0034 LyricsKit 的歌词格式正则改用 RegexBuilder，最低系统提到 macOS 14](Evolutions/0034-regex-builder-lyrics-patterns.md)
    —— `LyricsCore` 的 8 个正则改写成 RegexBuilder、行为逐位不变，由特征测试与对照旧模式的差分测试保证；原实现保留
    一个版本、可经隐藏开关切回；LyricsKit 与 LyricsX 的最低系统一起提到 macOS 14。
  - [0035 搜索歌词面板改版：双栏与精修两种布局，可切换比较](Evolutions/0035-search-panel-redesign.md)
    —— 面板从 storyboard 搬到代码，做成双栏（系统侧栏放搜索框与结果，右侧详情加预览，默认）与精修（保持上下结构换外观）
    两种布局，在实验室页选择、马上生效；顺带把拖出导出与颜色偏好绑定换掉弃用的 API。
  - [0036 设置存储迁到 UIFoundation 的 PersistentSettings](Evolutions/0036-settings-persistent-storage.md)
    —— 设置迁移第二步：66 个偏好从 `UserDefaults` 搬进新模块 `LyricsXSettings` 的模型、存成 `Settings.json`，升级后自动迁移；
    后台线程只读加锁快照，旧设置窗口经桥接对象过渡到 0006；数据表、运行状态、隐藏开关留在 `UserDefaults`。
  - [0037 菜单栏歌词改为纯 CALayer 渲染并简化状态栏视图树](Evolutions/0037-menu-bar-lyrics-layer-rendering.md)
    —— `MenuBarMarqueeLabel` 改为 `wantsUpdateLayer` + 5 层 `CALayer` 子图层驱动，逐帧不置 `needsDisplay` 绕开后台副本截图风暴，
    并按设备像素居中对齐系统 14 pt 菜单栏基线；`MenuBarLyricsController` 移除 `HStackView`/Auto Layout、隐藏播放按钮时从视图树移除并改用固定长度，保留 60 fps 流畅度。
  - [Draft 拆分 LyricsXFoundation，包里的模块统一以 Lyrics 开头](Evolutions/draft-split-lyricsx-foundation.md)
    —— 拆出 `LyricsPolicies`、`LyricsTranslation`、`LyricsUI`，总入口改名 `LyricsFoundation`、只做转发；
    面板改名 `LyricsAppleMusicUI`、只依赖策略层，`LyricsXWidgetShared` 改名 `LyricsWidgetShared`，`LyricsXSettings` 改名 `LyricsSettings`。
  - [0038 拆出 LyricsUtilities 与 LyricsAppCore，分解 AppController 并收口核心依赖](Evolutions/0038-modularize-lyrics-app-core.md)
    —— 应用模块化第 1 期：拆分纯工具层 `LyricsUtilities` 与核心运行时层 `LyricsAppCore`，将 `AppController` 拆解为 7 个协作者并经 `swift-dependencies` 暴露，收口 `GenericID` / `SwiftCF` 依赖并升级核心测试与源码守卫。
  - [0039 记住每首歌的歌词偏移，并写进其他播放器读得到的时间里](Evolutions/0039-track-lyrics-offsets.md)
    —— 移植 PR #228：偏移按曲目记住；写回同目录歌词文件和「音乐」内嵌歌词时改进每行时间，写「音乐」另设一个默认关闭的开关。
  - [0040 在 Finder 里按空格预览 LRCX 歌词](Evolutions/0040-lrcx-quick-look.md)
    —— 新增 Quick Look 扩展 `LyricsXQuickLook`，把歌词排成一页 HTML 交给系统显示；逻辑全在包模块 `LyricsQuickLook` 里，扩展不需要描述文件。
  - [0041 歌词面板对齐 macOS 27.2 的 Music：全屏字号、逐字放大、悬停与背景色调](Evolutions/0041-panel-parity-music-27.md)
    —— 全屏字号上限从 72 pt 降到 50 pt、行距恒为 50 pt；没有语言标签的中日文歌不再放大单字；歌词滚到静止的指针下不再提亮；
    背景恒按深色压暗、保留广色域封面的原色值、按 Music 的方式取色表。

## 使用说明

- [Lyrics translation](LyricsTranslation.md) —— 面向用户，英文，README 链到这里：设置窗口翻译页的两种翻译引擎怎么选；
  系统翻译要求 macOS 26、只用已下载的语言、缺语言时怎么下载、哪些语言对不支持；AI 翻译怎么设置、会把什么发给端点、
  API key 怎么保管、请求的限制与重试；以及目标语言和显示语言各管什么、外语行在 macOS 26 和 27 上的不同结果。
  原名 `AITranslation.md`。

## 实现说明

- [歌词候选池](Internal/LyricsCandidatePool.md) —— 自动搜索为什么改成「擂台赛 + 完整名单」，
  「钉住」为什么不能省，以及用户选定的歌词靠什么活过下一次播放。
- [歌词库的存放](Internal/LyricsLibraryStorage.md) —— 过长的「歌名 - 歌手」为什么要缩短、按字符而不是字节算，
  自定义目录被移动或改名后书签为什么要跟着更新，以及从子文件 URL 开始访问为什么可以（附两条系统行为探针）。
- [绕过歌词库缓存](Internal/LyricsLibraryCacheBypass.md) —— 「缓存」到底指哪一层，手选标记的
  判断为什么必须发生在读文件之后，回退为什么也要写在 catch 分支里，以及读文件名为什么改成
  两种拼法都试。
- [歌词候选的排序](Internal/LyricsSourceOrdering.md) —— 为什么用分数分桶而不是比分差
  （传递性），偏好迁移为什么必须跑在 `register(defaults:)` 之前；关掉的歌词源为什么存 rawValue、
  为什么管不到已保存的歌词。
- [把歌词写进「音乐」](Internal/MusicLyricsWriting.md) —— 什么时候写、写什么，否掉歌词时为什么只撤回
  LyricsX 自己写的那份，以及暂缓到 1.9.0 正式版之后的已知问题：自动写入会覆盖用户原有的歌词。
- [读歌词文本的正则](Internal/LyricsTextPatterns.md) —— LyricsKit 的 8 个歌词格式正则改成 RegexBuilder 后为什么必须按
  Unicode 标量匹配、字符类为什么用内置的，原实现怎么保留一个版本、怎么切回去（命令在这里），差分测试的参照为什么冻结
  在测试里，以及下一版要删什么。
- [设置窗口的尺寸（旧窗口，已删除）](Internal/PreferenceWindowSizing.md) —— 只剩一个指针：讲 storyboard 旧窗口切 tab 定尺寸的那篇
  随 0006 作废，留着让旧提案的链接不断，全文怎么从 git 历史里取出来写在里面。
- [Apple Music 歌词动画](Internal/AppleMusicLyricsAnimation.md) —— TTML 的 word/syllable timing
  如何经过 LRCX 保存，行内 factor 与可切换的结构化 emphasis 策略、按音节字形坐标线性推进的扫光与可切换的旧扫光、
  扫光与抬高共用的 0.1 秒提前量、Apple Music 真实的逐行 cascade 与
  可切换的两档参数、行 layer 光栅化、`.topRelative(40)`、多行坐标、contextual blur 与 viewport edge fade
  如何落地，行的图层结构、悬停与按下反馈、非当前行亮度和翻译样式，AppKit view geometry 和
  Core Animation presentation 各自拥有什么状态，以及左栏进度条为什么只在松手时 seek、点击为什么只交给滑块本身。
- [Apple Music 歌词面板 Metal 渐变背景](Internal/AppleMusicMetalGradient.md) —— 一个 `MTKView` 驱动器带两条管线：
  默认复刻 Music 26「正在播放」的 `MediaCoreUI` 背景（128 pixel gamma 空间封面、三实例旋转、四分之一画布 pt 级模糊、
  细分网格、白混与 LUT 近似），`legacyTSL` 保留 MiniPlayer 管线；以及生命周期暂停、失败降级与离屏验证边界。
- [面板高清封面](Internal/HighResolutionPanelArtwork.md) —— 一首歌为什么要看三次、下载过的候选为什么
  留在内存里、`.noReference` 为什么不能当成拒绝、ScriptingBridge 的 `NSNull` 封面怎么补，每次等待之后为什么
  要核对还是不是这首歌（否则下一首的封面会存到上一首名下）、缓存目录为什么换成 `-2`，以及
  `NSImage.size` 是点不是像素这个坑。
- [歌词 HUD 窗口显示与关闭](Internal/LyricsHUDPresentation.md) —— 为什么菜单动作必须读取实际窗口可见性和
  应用前台状态，以及隐藏、后台和前台三种状态分别如何处理。
- [搜索歌词面板](Internal/SearchLyricsPanel.md) —— 双栏与精修两种布局和实验室页的布局选项（改了马上生效、
  换布局时结果重搜、各记各的窗口位置），侧栏外观为什么交给系统、「使用」为什么不是回车默认按钮、面板为什么不再先收起、
  预览为什么至少 200 点高、文本栈为什么手工搭，以及改面板之后两种布局各要实机看哪几处。
- [菜单栏歌词的绘制](Internal/MenuBarLyricsRendering.md) —— macOS 26/27 双轨状态栏（活跃屏实时 `CAContext` + 后台静态副本）机制，
  为什么 `NSTextField` 会引发空闲循环、为什么改用 `MenuBarMarqueeLabelCell` 位图加 5 层纯 `CALayer` 子图层驱动可把播放 CPU 从 ~44%
  压至 ~1% 并保留 60 fps，`MenuBarLyricsContentView` 手算容器为何移除隐藏按钮并改用固定长度，探针为什么必须经 LaunchServices 启动，
  以及什么时候显示占位文字。
- [状态栏菜单自定义行的对齐](Internal/StatusMenuTitleAlignment.md) —— 「歌词偏移」那一行的标签为什么改成在打开的菜单里
  量出标题位置再对齐（macOS 27 把有勾选列时的标题右移了 6 pt），参照项怎么挑，约束常数为什么要比标题的 frame 多 2 pt，
  逆向出的 AppKit 标题位置公式，以及量不到时退回的按版本常数表；还有同一行的偏移为什么按整百步进（歌词自带的
  偏移如酷狗的 51 ms 原先回不到 0），以及输入框为什么在代码里打开编辑、菜单里打字为什么要实机确认。
- [桌面小组件](Internal/DesktopWidget.md) —— 播放按钮为什么走 `AudioPlaybackIntent` 而不是 `openAppWhenRun`
  （后者每按一次就弹出设置窗口），歌词区为什么按剩下的高度挑行，以及放不下的行为什么要按顺序排在区外；刷新为什么
  攒着发（系统每 5 秒只执行一次 app 的刷新请求，这个限制写死在 `chronod` 里，私有接口也绕不开），小组件为什么没有自己的设置项（编辑过的小组件自成一套配置，
  其余的每次更新都晚 5 秒），每行歌词怎么对准（系统只在整秒换行，零头由动画延迟补足），一份 timeline 为什么排 75 秒，更新之后为什么要结束旧版本留下的扩展进程（否则小组件一直跑旧代码，配置方式一变就全黑），
  以及 app 退出时为什么清空快照。
- [桌面歌词](Internal/DesktopLyrics.md) —— 手形光标为什么不能用 cursor rect（开着允许拖放时，换行会让歌词框先横跳
  再单边收缩），为什么只还原自己设过的光标；日文注音为什么按段判断语言、一个假名为什么不算证据，「ヶ」「〆」和扩展区汉字
  为什么必须算汉字；同样的两行再次发布时为什么要主动清掉高亮、遮罩为什么只并入第一行的罗马音；以及没有自动化测试时怎么复查。

- [LRCX 的 Quick Look 预览](Internal/QuickLookPreview.md) —— 在 Finder 里按空格看歌词的扩展：为什么交回网页而不是视图、
  为什么 Release 不用描述文件、系统按什么认文件类型、和 App 显示的内容有哪些不同，以及改完怎么实机看、
  同一台 Mac 上有几份 LyricsX 时怎么确认系统用的是哪一份。
- [按播放器与输出设备的歌词偏移](Internal/PlaybackRouteLyricsOffset.md) —— 为什么按组合而不是按设备存（QQ 音乐对
  AirPlay 写死减 2.205 秒、网易云不补偿），播放器为什么按 bundle ID 认，AirPlay 设备为什么不能按 UID 认
  （每次连接都换一个，CoreAudio 里也没有接收端的名字）以及怎么复查，偏移为什么放在锁里，设置入口为什么不另起一行。
- [播放位置怎么算](Internal/PlaybackPosition.md) —— QQ 音乐每秒上报、系统却只转发差一秒以上的，所以最后留下的常是偏低的那条；
  歌放到一半时启动为什么要补 0.6 秒、重启后凭什么接着原来的位置走，哪些情况还会偏，以及怎么用系统日志算出歌词差了多少。
- [窗口与 Dock 图标](Internal/WindowsAndDockIcon.md) —— 什么时候有 Dock 图标与菜单栏、哪些窗口算数、三种启动方式各显示什么、
  再次打开走到哪，以及窗口为什么都要设成不可恢复。
- [设置窗口](Internal/SettingsWindow.md) —— SwiftUI 设置窗口怎么搭：侧栏 10 页与经典工具栏 6 页、两种样式共用的控件与页的对应、
  切换样式为什么关掉重建窗口；怎么写一页（加一项设置两种样式都要加、`@Setting`、`SettingsForm` 与经典页的 `Grid`、
  规则进 `LyricsSettings` 写测试、不在模型里的状态放哪）、三张弹出表、Debug 启动参数 `-LyricsXOpenSettingsPage`、
  `-LyricsXSettingsWindowStyle` 与后台截图、设置文案的本地化规矩、两种样式的窗口尺寸，以及改完窗口后逐页手工检查的清单。
- [设置的存储](Internal/SettingsStorage.md) —— 偏好存在 `Settings.json` 的哪里、哪些键为什么还留在 `UserDefaults`；
  为什么只在主线程写、后台读加锁快照、快照为什么在 `didSet` 里同步刷新又只挂在 store 采用的模型上；首次启动怎么迁移、
  降级会怎样、文件读不出时怎么办，默认值写进文件的后果，以后加一个设置要改哪几处，以及怎么用真实数据探针验证迁移。

## 术语

- [项目术语表](Glossary.md) —— 候选池、钉住、补充搜索、覆盖表、优先级窗口、Route B、
  歌词库缓存、手选标记、分数桶、同分容差、播放路由、正则引擎等本项目自造词，以及容易混淆的显示语言与目标语言。

## 工程实践

- [已裁决的 code review 发现](ReviewDecisions.md) —— 判定为误报、不值得修或暂缓修的发现及其理由。
  **每次 code review 先对照这份清单**，已裁决的不再重复走四问。
- [代码库体检账本](Reviews/CodebaseAudits/README.md) —— 定期全仓体检的模块轮转表、规则违规计数的趋势和每轮报告的索引；
  下一轮体检从这里接着审。

## 发布与版本

- [Beta 更新通道](BetaUpdateChannel.md) —— 此前只通过 Sparkle 推送正式版；这篇记录 beta 通道的引入。
- [Build 号方案](BuildNumberScheme.md) —— 从手工维护的单调递增整数改为编码方案。
  **改发版流程前必读**，build 号的编码规则影响 Sparkle 的版本比较。
