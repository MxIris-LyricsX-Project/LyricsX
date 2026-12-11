# 0035 - 搜索歌词面板改版：双栏与精修两种布局，可切换比较

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-07
- **最后更新**: 2026-12-11
- **所属愿景**: 无
- **关联提案**: [0032 搜索面板跟播放预览](0032-search-panel-synced-preview.md)（预览的行为照它，本提案只改外观与布局）；
  [Draft 拆分 LyricsXFoundation](draft-split-lyricsx-foundation.md)（若它先落地，本提案在 `LyricsXFoundation` 新增的
  五个纯类型（含 `LyricsSearchPanelOpening`、`LyricsSearchPanelLayoutSwitch`）进 `LyricsPolicies`，`SecureColorUnarchiveTransformer`、`LyricsFilePromiseProvider` 与 `LyricsSearchResultsTable` 进 `LyricsUI`）
- **实现分支 / PR**: `feature/search-panel-redesign`（LyricsX），功能树 `.worktrees/MxIris-LyricsX-Project-SearchPanelRedesign`（父仓库），2026-12-11 合进 `develop`
- **配套文档**: [搜索歌词面板](../Internal/SearchLyricsPanel.md)（实现说明）
- **网页版**: 同目录同名的 `.html`

## 摘要

「搜索歌词」面板从 storyboard 搬到代码里搭建，做成两种布局，在设置的「实验室」页选择（存在 `UserDefaults` 键
`LyricsSearchPanelLayout` 里），改了马上生效，方便并排比较：

- **双栏**（`split`，默认）：左侧是系统侧栏（`NSSplitViewController` 的 sidebar），上面两个搜索框，下面两行式的结果列表
  （歌名 / 评分，艺人 + 来源色点 / 加成）；右侧是选中结果的封面、歌名、艺人和标签，下面是跟着播放走的预览；
  「使用」放在右上角工具栏。
- **精修**（`stacked`）：保持现在的上下结构，只换外观——两个搜索框进工具栏，结果表去掉网格线、选中行圆角、来源带色点、
  评分用等宽数字并把加成单独标成绿色，封面圆角加阴影、下面带标签，预览放进圆角卡片，底栏左边是结果数与拖出提示、
  右边是强调色的「使用」按钮。

两种布局共用一套逻辑（搜索、跟切歌、预览、应用、拖出导出都不变），面板一打开就是完整大小，不再「先收起、选中后再展开」。
同一条分支上顺带消掉 LyricsX 自己的四条弃用 API 警告：拖出导出改用 `NSFilePromiseProvider`，颜色偏好的绑定改用安全解档。

## 动机

- **面板的外观停在十年前的样子**：两个输入框前面是「歌曲:」「艺人:」标签，表格带竖网格线和老式列头，选中行是直角，
  封面贴边没有圆角，「使用」「搜索」是 `texturedRounded` 的小按钮（`Main.storyboard` 场景 `hFt-BA-jFS`，
  `LyricsX/Supporting Files/Base.lproj/Main.storyboard:646-987`）。同一个 app 里的歌词面板已经对齐了 Music 26.6，
  两者放在一起很不协调。用户看过两版效果图（`/tmp/LyricsXSearchPanelMockups/a-split.html`、`b-refined.html`）后决定两版都做。
- **评分一列看不清加成**：`qualityDisplayText(for:)`（`LyricsX/Search/SearchLyricsViewController.swift:545`）把总分和加成拼成
  一个字符串 `1.24 (+0.25)`，加成和总分一样颜色、一样字重。
- **窗口会跳**：面板刚打开时只有上半截，第一次选中结果时 `expandPreview()`（`:603`）把窗口往下拉高 200 多点。
  0032 之后预览区有了占位文字，「收起」已经没有必要。
- **构建有四条弃用警告**（2026-12-07 在 Ultra 上编干净的 `develop`，`swift-xcode-build build --warnings`）：
  - `SearchLyricsViewController.swift:569`、`:571`：`'filePromise' was deprecated in macOS 10.14`（拖出导出）；
  - `Observation.swift:112`：`'keyedUnarchiveFromDataTransformerName' was deprecated in macOS 10.14`；
  - `Preferences.storyboard`：`Binding transformer name NSKeyedUnarchiveFromData is deprecated since macOS 10.14`（六个颜色井）。

## 前期调研

- **面板现在怎么搭的**：`SearchLyricsWindowController.init()`（`LyricsX/Search/SearchLyricsWindowController.swift:7`）
  用 `SearchLyricsViewController.create()` 从 Main.storyboard 取控制器，再 `NSWindow(contentViewController:)`。控制器有七个
  outlet（`artworkView`、`tableView`、`searchButton`、`progressIndicator`、`lyricsPreviewView`、两条约束），两个输入框经 Cocoa
  binding 绑到 `searchTitle` / `searchArtist`（连续更新），回车经 `control(_:textView:doCommandBy:)` 触发搜索（`:595`）。
  表格是 cell-based（`tableView(_:objectValueFor:row:)`，`:520`），四列的标识在 `Global.swift:88-91`。
- **场景里的文字都有 17 种语言的翻译**：在 `mul.lproj/Main.xcstrings`，键是对象 id（`FMI-7E-tCo.title` = `Title:`、
  `l8J-1r-dIZ.title` = `Artist:`、`eb9-fE-Lgq.title` = `Search`、`RGl-MT-MQb.title` = `Apply`，以及四个列头）。
  搬到代码里，这些翻译要原样复制到 `Localizable.xcstrings` 的新键下，不能丢。`Localizable.xcstrings` 里已有
  `Search`（17 种语言），没有 `Title`、`Artist`、`Source`、`Score`、`Apply`。`Main.xcstrings` 的条目比 `Localizable.xcstrings`
  多一个 `base` 语言（storyboard 的原文），复制时不带它。
- **预览视图只能从 storyboard 建**：`ScrollLyricsView` 的初始化全在 `awakeFromNib()`（`LyricsX/View/ScrollLyricsView.swift:142`），
  文本视图是对 `documentView` 的强制转换（`:74-77`），代码里 `ScrollLyricsView(frame:)` 拿不到 `LyricsTextView`。
- **歌词源的名字**：`metadata.service` 存的是 `LyricsProviders.ServiceID.displayName`（`QQMusic`、`Kugou`、`NetEase`……，
  `LyricsKit/Sources/LyricsService/Provider/Service.swift:20`），没有本地化；设置里的歌词源页也直接显示它。
- **标签要的信息现成**：`Lyrics.Metadata.attachmentTags` 是各行附件种类的并集（`LyricsKit/Sources/LyricsCore/Lyrics.swift:15`），
  `.timetag` 表示行内时间标签，`.synchronizedTextTiming` 是 Apple Music TTML 的逐音节时间（`Lyrics+TTML.swift:283`），
  `hasTranslation`（`LyricsMetadata.swift:13`）表示带翻译。
- **隐藏开关的先例**：歌词面板的几个变体都是「隐藏的 `UserDefaults` 键 + `resolve(from:)`」。背景变体
  `AppleMusicLyricsBackdropVariant`（`LyricsXPackage/Sources/AppleMusicLyricsPanel/ArtworkBackdropVariant.swift:23`）在窗口下次打开时生效，
  其余的边播边读（`AppleMusicLyricsScrollView.swift:88-100`、`SyncedLyricsLineContentLayer.swift:196-206`）。
- **颜色偏好怎么存的**：七个颜色键都是 `Key<NSColor>(…, transformer: .keyedArchive)`（`LyricsX/Utility/Global.swift:129`、`:191-201`），
  GenericID 用非安全的 `NSKeyedArchiver.archivedData(withRootObject:)` 写、`unarchiveTopLevelObjectWithData` 读；偏好设置的颜色井与
  `bind(_:to:withDefaultName:)`（`Observation.swift:104`）都经 `NSKeyedUnarchiveFromData` 变换器读写同一份数据。
  `NSSecureUnarchiveFromDataTransformer` 默认只放行 `NSArray`、`NSString` 等基础类型，不含 `NSColor`；而且遇到白名单以外的类时
  它**抛 Objective-C 异常**（`Object of class NSColorSpaceColor is not among allowed top level class list`，测试进程以 signal 6 退出），
  不是返回空值——偏好里一条坏数据就能让 app 崩溃。所以新的变换器直接继承 `ValueTransformer`，用会抛 Swift 错误的
  `NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from:)` 解档，读不出颜色就是空值；按名字注册后供绑定使用。
- **拖出导出**：`tableView(_:writeRowsWith:to:)` 声明 `.string` 和已弃用的 `.filePromise` 两种类型，
  `tableView(_:namesOfPromisedFilesDroppedAtDestination:forDraggedRowsWith:)` 写文件（`:567-590`）。替代做法是
  `tableView(_:pasteboardWriterForRow:)` 返回 `NSFilePromiseProvider`；它的子类可以在 `writableTypes(for:)` 里再加 `.string`，
  拖进文本编辑器时照样拿到 LRC 文本。`NSFilePromiseProvider.fileType` 必须是遵循 `public.data` 的类型，否则抛异常
  （`NSFilePromiseProvider.h:22`）；app 的 `Info.plist` 导出了 `org.lyricsx.lrcx`（遵循 `public.text`、`public.data`），
  但包测试进程里没有这条声明，所以类型由调用方传入。
- **工具栏**：UIFoundation 0.47.0（workspace 钉住的版本）有工具栏 builder：`NSToolbar.View(_:view:)`、`NSToolbar.Button(_:button:)`、
  `NSToolbar.box.sidebarTrackingSeparator`、`NSToolbar.box.flexibleSpace`。带自定义视图的工具栏项，宽度由视图的约束量出，
  要给搜索框写明最小、最大宽度（appkit-internals 的 toolbar-item-sizing 参考）。
- **按钮的强调样式**：macOS 26 起 `NSButton.tintProminence`（`.primary`）给按钮强调色玻璃外观，更早的系统用 `bezelColor = .controlAccentColor`
  （MacOSX27.2.sdk 的 `NSButton.h:124`、`NSTintProminence.h`）。
- **验证过什么**
  - **小实验：把 `NSSplitViewController` 作为子控制器嵌进窗口的内容控制器，侧栏样式和红绿灯位置与直接当内容控制器一样吗？**
    —— 做法：两个窗口（`.fullSizeContentView`、unified 工具栏、`sidebarTrackingSeparator`），一个嵌套、一个直接用，后台启动后各截一张；
    结论：两张截图肉眼看不出差别，侧栏从窗口顶边开始、红绿灯落在侧栏里，所以面板控制器可以照旧当内容控制器、把分栏嵌进去；
    另外，macOS 27.2 上侧栏是贴边的一整块（比内容区略亮、有分隔线），不是效果图里 macOS 26 那种四周留边的浮动玻璃，
    这是系统画的，代码不仿造；证据：`swiftc` 编 `/tmp/spikes/NestedSidebar/main.swift` → 退出码 0，
    `peekaboo see --window-id …` 截下 `/tmp/peekaboo/spike-embedded.png` 与 `spike-direct.png`；与项目代码无关，放在 `/tmp/spikes/`。
  - **小实验：把「使用」设成回车默认按钮，会不会让搜索框里的回车误触应用？** —— 做法：窗口里放一个委托截下
    `insertNewline:` 的搜索框、一个 `keyEquivalent = "\r"` 的按钮和一个表格，经窗口自己的 `sendEvent` 送回车；
    结论：焦点在搜索框时只触发搜索；焦点在表格时默认按钮也没被触发——app 不在前台、窗口当不了 key，默认按钮走的那条路
    测不到，结论不完整，所以方案不用默认按钮，强调样式改用上一条的 API；证据：`open -W --stdout … DefaultButtonReturn.app` →
    `search field focused: ["search"]`、`table focused: []`、`keyWindow is window: false`。

## 提议方案

1. **开关**：`LyricsXFoundation` 新增 `LyricsSearchPanelLayout`（`split`、`stacked`），键 `LyricsSearchPanelLayout`，没设或不认识的值
   都按 `split`。实验室页有一行「搜索歌词布局」弹出菜单（「左右分栏」「上下排列」）读写这个键。`SearchLyricsWindowController`
   用 KVO 观察它（终端里的 `defaults write` 也听得到），布局一变就在**同一个窗口**上换一个新的面板控制器（`contentViewController`），
   并换上那种布局的工具栏、样式与 autosave 名字；新控制器从空白开始，按正在播放的歌重新搜索、光标放进歌名框。
   窗口全屏或缩在 Dock 里时先不换，等它退出全屏或还原再换（`LyricsSearchPanelLayoutSwitch`）。
   `showWindow(_:)` 打开面板时再对一次，布局与设置不符就照样换。（步骤 6 原本只在面板关着、下次打开时换，步骤 7 改成马上生效。）
2. **面板改用代码搭建**：`SearchLyricsViewController` 去掉 storyboard，`init(layout:)`，`loadView()` 里先建一套共用的控件（两个搜索框、
   搜索按钮、转圈、结果表、封面、标签、预览、占位文字、「使用」按钮、结果数文字），再交给对应布局摆放。逻辑部分（搜索、跟切歌、
   预览进度、应用、封面下载）照旧。表格改成 view-based，cell 各自子类化。两个搜索框仍用 Cocoa binding 绑到 `searchTitle` / `searchArtist`
   （代码里 `bind(.value, to: self, withKeyPath:, options: [.continuouslyUpdatesValue: true])`，与 storyboard 里的绑定选项相同），
   所以 `reloadKeyword()` 与跟切歌时的直接赋值照旧会写回搜索框。
3. **精修布局**（`SearchLyricsStackedLayout`）：工具栏放两个搜索框（左图标是 SF Symbols 的 `music.note` / `person`，占位文字「歌曲」「艺人」）
   和搜索按钮、转圈；内容区上半是四列结果表（`.inset` 样式，交替底色，无网格线；各列从最小宽度起步，「来源」「评分」有上限，见步骤 8）与右侧 200 pt 圆角封面、封面下的标签；
   下半是圆角卡片里的预览；底栏是结果数与拖出提示、强调色「使用」。
4. **双栏布局**（`SearchLyricsSplitLayout`）：面板控制器嵌一个 `NSSplitViewController` 子控制器。侧栏（最小 260 pt，不可折叠）：
   两个搜索框、一行「N 条结果」与转圈、单列两行式结果表（`.sourceList` 样式）；详情：96 pt 圆角封面、歌名、艺人、标签
   （来源、评分与加成、逐字时间、含翻译），分隔线，预览，底部一行灰字「跟着播放预览 · 双击一行跳到那里」。窗口 `.fullSizeContentView`，
   工具栏是 `sidebarTrackingSeparator`、弹性空白、「使用」。**双栏不放搜索按钮**（效果图里也没有），在任一搜索框里按回车搜索；
   共用控件里的搜索按钮照样建好、照样跟着歌名是否为空启用，只是不放进视图树。
5. **共用的小部件**：评分文字拆成总分和加成两段（`LyricsSearchResultScoreText`，纯函数），加成为零时不显示；标签由
   `LyricsSearchResultFeatures`（纯函数）从 `attachmentTags` 算出；来源由 `LyricsProviders.ServiceID(serviceName:)`（纯函数）
   从 `metadata.service` 的显示名反查，色点按来源取色（QQ 音乐绿、酷狗蓝、网易云红、Musixmatch 橙、Apple Music 粉、LRCLIB 灰），
   反查不到的来源不画点。
6. **窗口**：两种布局各用自己的 frame autosave 名字和默认尺寸（双栏 880×700，精修 720×760），各有最小尺寸；
   `titleVisibility = .hidden`，窗口标题仍是「搜索歌词」（窗口菜单和辅助功能用）。不再收起、展开。
7. **拖出导出**：`LyricsFilePromiseProvider`（`NSFilePromiseProvider` 子类，自己当自己的 delegate）带文件名、LRC 文本和文件类型
   （app 传 `org.lyricsx.lrcx`），`tableView(_:pasteboardWriterForRow:)` 返回它；拖到 Finder 写出文件，拖到文本编辑器得到文本，与现在一样。
8. **颜色偏好**：`SecureColorUnarchiveTransformer`（`ValueTransformer` 子类，用安全解档只读出 `NSColor`）在启动时注册，
   `Observation.swift` 与 `Preferences.storyboard` 的六个颜色井改用它的名字。读的还是同一份数据。

**没有询问就采用的假设**（用户看效果时可以推翻）：

- 「把警告消掉，都是弃用 api 的警告」按字面理解为 LyricsX 自己的弃用警告（上面四条）。构建里其余 12 条不是弃用警告、也不在
  LyricsX 的代码里（LyricsKit 的 `try` 多余、UIFoundation 的资源重复、TouchBarHelper 的伞头文件、Main.storyboard 一个没有入口的
  旧「Preferences」场景），不在本提案里改，列进后续项。
- 默认布局取双栏：效果图阶段推荐的是它。
- 布局改了马上生效，做法是整个换掉面板控制器、按正在播放的歌重搜，不在两棵视图树之间搬控件。起初照歌词面板背景变体的先例
  只在下次打开时生效，用户试用时改了键却不见变化，于是把选项放进实验室页、改成马上生效（步骤 7）。
- 来源显示原来的服务名（`QQMusic` 等），不做中文名：设置里的歌词源页也这样显示，改名属于另一件事。
- 效果图 A 右上角的「导出」按钮不做：拖出导出已经能做到，另加按钮是新功能。
- 「使用」不设成回车默认按钮（见小实验）；双击一行应用照旧。
- 两种布局都去掉「先收起、选中后再展开」。

### 非目标

- 不改搜索、排序、跟切歌、预览进度、应用的任何逻辑（0032、0033 定下的行为照旧）。
- 不仿造 macOS 26 的浮动侧栏外观；侧栏长什么样由系统决定（macOS 14–15 是旧式侧栏，26 起是玻璃）。
- 换布局时不保留当前结果与选中：整个换掉面板控制器，按正在播放的歌重搜。
- 不本地化歌词源名字，不加导出按钮。
- 不碰 LyricsKit、UIFoundation 等依赖里的警告。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsXPackage/Sources/LyricsXFoundation/LyricsSearchPanelLayout.swift` · `LyricsSearchPanelLayout` | 新增 | 两种布局、键名、`resolve(from:)`；步骤 7 加 `store(in:)` | 布局开关 | 1、7 |
| `LyricsXPackage/Sources/LyricsXFoundation/LyricsSearchResultPresentation.swift` · `LyricsSearchResultScoreText`、`LyricsSearchResultFeatures`、`LyricsProviders.ServiceID.init?(serviceName:)` | 新增 | 评分拆两段；从附件种类算标签；从显示名反查来源 | 两种布局共用、可测 | 1 |
| `LyricsXPackage/Tests/LyricsXFoundationTests/LyricsSearchPanelLayoutTests.swift`、`LyricsSearchResultPresentationTests.swift` | 新增 | 步骤 1 的行为清单 | 钉住开关与显示规则 | 1 |
| `LyricsXPackage/Sources/LyricsXFoundation/SecureColorUnarchiveTransformer.swift` · `SecureColorUnarchiveTransformer` | 新增 | 只读出 `NSColor` 的安全解档变换器（读不出时是空值、不抛异常）、注册 | 替代弃用的 `NSKeyedUnarchiveFromData` | 2 |
| `LyricsXPackage/Tests/LyricsXFoundationTests/SecureColorUnarchiveTransformerTests.swift` | 新增 | 旧数据能读、写回旧版本能读、非颜色读成空 | 偏好不能读坏 | 2 |
| `LyricsX/Utility/Observation.swift` · `NSObject.bind(_:to:withDefaultName:options:)` | 修改 | 变换器名改为新的 | 消警告 | 2 |
| `LyricsX/Supporting Files/Base.lproj/Preferences.storyboard` | 修改 | 六个颜色井的 `NSValueTransformerName` 改为新名字 | 消警告 | 2 |
| `LyricsX/Component/AppDelegate.swift` · `applicationDidFinishLaunching(_:)` | 修改 | 启动时注册变换器 | 绑定按名字找它 | 2 |
| `LyricsXPackage/Sources/LyricsXFoundation/LyricsFilePromiseProvider.swift` · `LyricsFilePromiseProvider` | 新增 | 文件名 + 文本，写文件，另带 `.string` | 替代弃用的 `.filePromise` | 3 |
| `LyricsXPackage/Tests/LyricsXFoundationTests/LyricsFilePromiseProviderTests.swift` | 新增 | 文件名、写出内容、文本类型、写失败报错 | 拖出导出不能变 | 3 |
| `LyricsX/Search/SearchLyricsViewController.swift` · 拖出两方法 | 修改 | 换成 `tableView(_:pasteboardWriterForRow:)` | 消警告 | 3 |
| `LyricsX/View/ScrollLyricsView.swift` · `ScrollLyricsView` | 修改 | 加 `init(frame:)`：建好 TextKit 1 的文本栈与 `LyricsTextView` 文档视图，属性照 storyboard（不可编辑、不可选、不画背景、竖向可伸长、宽度跟随、非连续布局），滚动视图不画背景、不带滚动条；`awakeFromNib` 与它共用一个配置方法 | 面板改用代码搭建 | 4 |
| `LyricsX/Search/SearchLyricsViewController.swift` · `SearchLyricsViewController` | 修改 | 去掉 storyboard 与 outlet，`init(layout:)`，建共用控件，view-based 表格，去掉收起展开 | 两种布局共用逻辑 | 5、6 |
| `LyricsX/Search/SearchLyricsPanelControls.swift` · `SearchLyricsPanelControls` | 新增 | 共用控件的创建与样式（搜索框、按钮、封面、标签、预览） | 两种布局复用同一套控件 | 5 |
| `LyricsX/Search/SearchResultCellViews.swift` · `SearchResultTextCellView`、`SearchResultSourceCellView`、`SearchResultScoreCellView`、`SearchResultSummaryCellView` | 新增 | 精修的三种列 cell；双栏的两行式 cell | view-based 表格，一律子类化 cell | 5、6 |
| `LyricsX/Search/SearchResultTagsView.swift` · `SearchResultTagsView` | 新增 | 一排圆角标签，放不下时功能标签整组隐去 | 两种布局都显示 | 5、6 |
| `LyricsX/Search/SearchLyricsStackedLayout.swift` · `SearchLyricsStackedLayout` | 新增 | 精修布局的视图树与工具栏；步骤 8 起结果表的样式与列交给 `LyricsSearchResultsTable`；步骤 9 起工具栏的转圈项设 `isBordered = false` | 方案 B | 5、6、8、9 |
| `LyricsX/Search/SearchLyricsSplitLayout.swift` · `SearchLyricsSplitLayout` | 新增 | 双栏布局：分栏子控制器、侧栏与详情、工具栏 | 方案 A | 6 |
| `LyricsXPackage/Sources/LyricsXFoundation/LyricsSearchPanelOpening.swift` · `LyricsSearchPanelOpening`，及 `LyricsSearchPanelOpeningTests.swift` | 新增 | 打开面板时换不换布局、要不要把焦点放进歌名框（最小化算开着；步骤 7 起布局不符就换，不论开着与否） | 整体自审要求这条判断可测；照 `LyricsWindowPresentationDecision` 的先例 | 6、7 |
| `LyricsX/Search/SearchLyricsWindowController.swift` · `SearchLyricsWindowController` | 修改 | 按开关建控制器与窗口外观，换布局时换控制器，各自的 autosave 名字与尺寸；步骤 7 起观察开关、马上换 | 切换比较 | 5、6、7 |
| `LyricsX/Supporting Files/Base.lproj/Main.storyboard` · 场景 `hFt-BA-jFS` | 删除 | 整个搜索面板场景 | 改由代码搭建 | 5 |
| `LyricsX/Supporting Files/mul.lproj/Main.xcstrings` | 修改 | 场景的八条文字标成 `stale` | 照 Xcode 的做法，不删 | 5 |
| `LyricsX/Supporting Files/Localizable.xcstrings` | 修改 | 按下面的对照表复制五条旧翻译到新键；新增结果数（带复数）、拖出提示、两个标签、评分标签、预览说明，只补简繁中文 | 文字从 storyboard 搬到代码 | 5、6 |
| `LyricsX/Utility/Global.swift` · `NSUserInterfaceItemIdentifier` | 修改 | 加双栏的列标识 | view-based 表格 | 6 |
| `LyricsXPackage/Sources/LyricsXFoundation/LyricsSearchPanelLayoutSwitch.swift` · `LyricsSearchPanelLayoutSwitch`，及 `LyricsSearchPanelLayoutSwitchTests.swift` | 新增 | 布局不符就换，窗口全屏或在 Dock 里时等它回来 | 设置改了马上换，这条判断要可测 | 7 |
| `LyricsXPackage/Sources/LyricsXFoundation/LyricsSearchResultsTable.swift` · `LyricsSearchResultsTable`，及 `LyricsSearchResultsTableTests.swift` | 新增 | 精修结果表的样式与四列：各列从最小宽度起步，「来源」「评分」设上限 | 列比表格宽时 AppKit 当成横向滚动，选中行没有圆角、评分列压在滚动条下 | 8 |
| `LyricsX/Utility/Global.swift` · `UserDefaults.DefaultsKeys.lyricsSearchPanelLayout` | 新增 | 布局键，供观察 | 改了马上生效 | 7 |
| `LyricsX/Preferences/PreferenceLabViewController.swift` · `insertSearchPanelLayoutRow()` | 修改 | 在 Musixmatch 那行之上插入「搜索歌词布局」弹出菜单，读写布局键，并跟着键的变化更新 | 开关进设置 | 7 |
| `LyricsX/Supporting Files/Localizable.xcstrings` · 实验室页三条 | 修改 | 新增「搜索歌词布局：」「左右分栏」「上下排列」，只补简繁中文 | 新文字 | 7 |
| `Documentations/Internal/SearchLyricsPanel.md` | 新增 | 两种布局、开关、为什么不收起、为什么不用默认按钮、侧栏外观因系统而异、怎么检查；步骤 8 补列为什么从最小宽度起步；步骤 9 补转圈为什么不进玻璃 | 实现说明 | 6、8、9 |
| `LyricsX/CLAUDE.md` · Build Commands、Architecture | 修改 | `LyricsXFoundationTests` 覆盖清单补上新类型；App Internal Structure 补 `Search/` 一条 | 项目指令列着每个策略测试与目录 | 1、2、3、6、7、8 |
| `Documentations/README.md`、`Documentations/Evolutions/README.md` | 修改 | 登记本提案与实现说明；步骤 7 把 `Documentations/README.md` 里的「隐藏开关、下次打开生效」改成「实验室页选、马上生效」 | 索引 | 1、6、7 |
| `Documentations/ReviewDecisions.md` ·「App 被隐藏时，开着的搜索面板会被当成关着」 | 修改 | 开关进了设置界面，触发条件成立，补一段重新裁决 | 已裁决清单 | 7 |


旧文字的去向（`Main.xcstrings` 的键 → `Localizable.xcstrings` 的键；复制时去掉 `base`）：

| 旧键 | 原文 | 去向 |
|---|---|---|
| `RGl-MT-MQb.title` | Apply | 新键 `Apply`（「使用」按钮） |
| `eb9-fE-Lgq.title` | Search | 不复制，用已有的 `Search`（搜索按钮的标题与提示） |
| `jWT-S5-YXM.headerCell.title` | Title | 新键 `Title`（列头与歌名搜索框的占位文字） |
| `HMU-fa-17B.headerCell.title` | Artist | 新键 `Artist`（列头与艺人搜索框的占位文字） |
| `1xI-G4-Fsc.headerCell.title` | Source | 新键 `Source`（列头） |
| `Qs1-Vk-9Pd.headerCell.title` | Score | 新键 `Score`（列头）；双栏的评分标签另用新键 `Score %@`（「评分 1.24」，数字嵌在句中），只补简繁中文 |
| `FMI-7E-tCo.title`、`l8J-1r-dIZ.title` | Title:、Artist: | 不复制：标签换成了占位文字 |

## 架构图

改了什么：

```text
SearchLyricsWindowController
├── - SearchLyricsViewController.create()        - from Main.storyboard
├── + layout = LyricsSearchPanelLayout.resolve() + read on every showWindow
├── + KVO on the layout key (step 7)             + rebuild at once, search for the playing track
└── + window chrome per layout                    + toolbar, style mask, autosave name, sizes

SearchLyricsViewController (logic unchanged: search, follow track, preview, apply, artwork)
├── - IBOutlets, expandPreview()
├── ~ field bindings to searchTitle / searchArtist   ~ made in code, same options
├── + init(layout:), loadView()
├── + SearchLyricsPanelControls                  + one set of controls, shared by both layouts
│   ├── titleField / artistField (NSSearchField) + SF Symbol icons, placeholders
│   ├── resultsTableView (view-based)            ~ was cell-based
│   ├── artworkView, SearchResultTagsView
│   ├── ScrollLyricsView(frame:)                 + built in code
│   └── applyButton (accent / tintProminence)
├── + SearchLyricsStackedLayout                  + B: toolbar fields, table + artwork, preview card, bottom bar
└── + SearchLyricsSplitLayout                    + A: child NSSplitViewController
    ├── sidebar: fields, count, SearchResultSummaryCellView list
    └── detail: artwork, names, tags, preview

LyricsXFoundation
├── + LyricsSearchPanelLayout                    + split (default) | stacked
├── + LyricsSearchResultScoreText                + "1.24" and "+0.25" / nil
├── + LyricsSearchResultFeatures                 + word timing, translation
├── + ServiceID(serviceName:)                     + source of a result, for its colour dot
├── + LyricsFilePromiseProvider                  + replaces .filePromise drag
└── + SecureColorUnarchiveTransformer            + replaces NSKeyedUnarchiveFromData; nil, not an exception, on bad data
```

打开面板时：

```text
AppDelegate.searchLyrics(_:)
└── SearchLyricsWindowController.showWindow(_:)
    ├── LyricsSearchPanelLayout.resolve(from: .standard)
    ├── layout != viewController.layout ?                 # step 7: open or not, unless full screen or in the Dock; step 6 only when closed
    │   └── install(SearchLyricsViewController(layout:))   # same window: new controller, toolbar, style, autosave
    ├── super.showWindow(_:)
    └── viewController.reloadKeyword()                     # search for the playing track, as before
```

## 详细设计

```swift
// LyricsXFoundation
public enum LyricsSearchPanelLayout: String, CaseIterable, Sendable {
    case split
    case stacked

    public static let userDefaultsKey = "LyricsSearchPanelLayout"
    public static let `default`: LyricsSearchPanelLayout = .split

    public static func resolve(from userDefaults: UserDefaults) -> LyricsSearchPanelLayout
    public func store(in userDefaults: UserDefaults)    // step 7: what the Lab pane writes
}

// Step 7: when the panel is rebuilt in the selected layout.
public struct LyricsSearchPanelLayoutSwitch: Equatable, Sendable {
    public var layoutToInstall: LyricsSearchPanelLayout?   // nil while full screen or in the Dock
    public init(currentLayout:, selectedLayout:, isWindowInFullScreen:, isWindowMiniaturized:)
}

public struct LyricsSearchResultScoreText: Equatable, Sendable {
    /// The score the result was ranked by, two decimals.
    public var score: String
    /// The part of `score` the bonuses contributed, signed, or nil when they add nothing.
    public var bonus: String?

    public init(score: Double, bonus: Double)
}

public struct LyricsSearchResultFeatures: OptionSet, Sendable {
    public static let wordTiming: LyricsSearchResultFeatures
    public static let translation: LyricsSearchResultFeatures

    public init(attachmentTags: Set<LyricsLine.Attachments.Tag>)
}

public final class SecureColorUnarchiveTransformer: ValueTransformer {
    public static let name: NSValueTransformerName   // "LyricsXSecureColorUnarchiveTransformer"
    public static func register()                     // idempotent
    // transformedValue: try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from:) — nil, never an exception
    // reverseTransformedValue: NSKeyedArchiver.archivedData(withRootObject:requiringSecureCoding: true)
}

public final class LyricsFilePromiseProvider: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
    /// `fileType` must conform to public.data: the app passes "org.lyricsx.lrcx",
    /// which its Info.plist exports; the package tests pass "public.utf8-plain-text".
    public init(fileName: String, contents: String, fileType: String)
    // super.init(), then fileType = …, delegate = self (the delegate is weak).
    // NSFilePromiseProviderDelegate: fileNameForType → fileName; writePromiseTo → contents as UTF-8,
    // on an operation queue of its own, a failed write logged and handed back.
    // writableTypes(for:) puts .string first, before the promise's types, as the old drag did;
    // writingOptions(forType: .string) → [] (written at once); pasteboardPropertyList(forType: .string) → contents
}

extension LyricsProviders.ServiceID {
    /// The source a result's `metadata.service` names — the name each
    /// provider writes for itself, matched against `displayName` — or nil for
    /// a name no service has.
    public init?(serviceName: String)
}
```

`Preferences.storyboard` 只改六处 `<string key="NSValueTransformerName">` 的值。`SecureColorUnarchiveTransformer.register()`
在 `applicationDidFinishLaunching(_:)` 第一行调用（早于 `KaraokeLyricsController` 的绑定），`Observation.swift` 的绑定方法里也调用一次
（幂等），免得调用顺序出错。

## 替代方案考量

- **保留 storyboard，加第二个场景**：两个场景各一套 outlet 和 binding，逻辑控制器要认两套界面；工具栏、分栏、macOS 26 的 API
  在 storyboard 里也要靠代码补。否。
- **自己画浮动侧栏**（`NSGlassEffectView` 包一块圆角面板）：Apple 要求用 `NSSplitViewController` 的 sidebar 拿系统材质；小实验显示
  macOS 27 的侧栏本来就不是浮动样式，仿造会和系统其他 app 对不上。否。
- **换布局时保留结果**：要在两个视图树之间搬控件、保留选中与预览状态，代码多一倍；换布局后按正在播放的歌重搜就够了。否。
- **「使用」做成回车默认按钮**：强调样式和「在列表里按回车应用」都白送，但搜索框的回车与默认按钮的关系在后台测不全（见小实验），
  出错就是「本想搜索却把歌词应用了」。否。
- **SwiftUI 重写**：预览是 AppKit 的 `ScrollLyricsView`，逻辑是 Combine 与 AppKit 表格，写提案时最低系统是 macOS 12（0034 之后是 14）；重写的风险远大于收益。否。

## 影响

### 用户可见变化

- 搜索歌词面板换成双栏布局；在实验室页的「搜索歌词布局」选「上下排列」换成精修布局，马上生效。也可以
  `defaults write com.JH.LyricsX LyricsSearchPanelLayout stacked`（Debug 构建的 bundle id 是 `dev.JH.LyricsX`）。
- 「歌曲:」「艺人:」标签换成搜索框里的图标与占位文字。
- 评分的加成单独显示成绿色；来源前面多一个色点；选中结果后显示「逐字时间」「含翻译」标签。
- 面板打开就是完整大小，不再先收起。
- 搜索、应用、双击应用、拖出导出、预览跟播放，用法都不变。

### 可发现性

- 双栏布局默认开启：它是效果图阶段推荐的那版。精修布局在实验室页选，用于比较，比较完再决定留哪个。

### 数据与配置兼容

- 颜色偏好读的还是原来那份归档数据：新变换器能读旧版本写的数据，写回的数据旧版本也能读（步骤 2 的测试）。
- 窗口位置与大小改用新的 autosave 名字，第一次打开时用默认尺寸居中（原来的窗口没有 autosave，本来就不记位置）。

### 平台与最低版本

- 本提案不改最低系统。写提案时是 macOS 12，同期落地的 0034 把它提到了 14，合进来之后以 14 为准。侧栏外观随系统：macOS 14–15
  旧式侧栏，26 起系统玻璃；`tintProminence` 只在 26 起用，更早的系统用 `bezelColor`。SF Symbols 需要 macOS 11，满足。

### 发布

- 不需要新的权限、entitlement 或隐私清单条目，不影响公证与 Sparkle。

## 落地步骤

下文「改动地图里标 N 的行」指改动地图「步骤」一栏含 N 的各行。

1. **骨架：开关与显示规则**（已完成）—— 改动地图里标 1 的行
   - 依赖：无
   - 行为：`没设开关时用双栏布局`；`开关写 stacked 时用精修布局`；`开关写了不认识的值时用双栏布局`；
     `评分显示两位小数的总分`；`加成为零时不显示加成`；`加成为正时显示带加号的两位小数`；`加成为负时显示带减号的两位小数`；
     `带行内时间标签的歌词标为逐字时间`；`带 Apple Music 音节时间的歌词标为逐字时间`；`带翻译（带不带语言码都算）的歌词标为含翻译`；`带逐字时间又带翻译的歌词两个标签都有`；`没有附件的歌词不带标签`；
     `每个歌词源写进结果的名字都能反查到它`；`参数表列全了所有歌词源`；`不认识的名字反查不到来源`；`键名就是 LyricsSearchPanelLayout`
   - 验收：`swift test --filter "LyricsSearchPanelLayoutTests|LyricsSearchResultPresentationTests"`（workspace 的版本表，`LYRICSX_USE_LOCAL_DEPENDENCY=1`）
     → 先红（类型不存在编不过或断言失败），实现后退出码 0、15 个用例全过
   - 证据：先红——测试先于实现写好，`swift test --filter …` 退出码 1，`error: cannot find 'LyricsSearchPanelLayout' in scope`；
     实现后退出码 0，`Test run with 15 tests in 2 suites passed`（参数化的来源反查算一个测试、六组参数）。审查关两轮：
     第一轮一条必须修（新取的名字 `serviceID` 用了缩写，改成 `serviceIdentifier`）和五条建议，四条照改（钉住键名、来源反查改用
     各歌词源自己写进结果的名字、补两个标签用例、CLAUDE.md 那句的语法），加成小于 0.005 显示 `+0.00` 一条不改（加成只来自两个
     固定常量）；第二轮两位审查者都判 clean，剩下的三条建议（来源反查的注释措辞、一个测试名、清单与测试一一对应）并入步骤 2

2. **颜色偏好改用安全解档**（已完成；颜色井那条「要你看」留给用户）—— 改动地图里标 2 的行
   - 依赖：无
   - 行为：`旧版本非安全归档的 sRGB 颜色读出来不变`；`旧版本非安全归档的 Display P3 与带透明度的颜色读出来不变`；
     `app 注册的默认颜色读出来不变`；`写回的数据用非安全解档也能读`；`存的不是颜色时读出空值、不抛异常`；`注册后能按名字取到变换器`
   - 验收：`swift test --filter SecureColorUnarchiveTransformerTests` → 先红后绿；`swift-xcode-build build --warnings`（workspace）
     的输出里没有 `keyedUnarchiveFromDataTransformerName` 和 `NSKeyedUnarchiveFromData`；
     要你看：偏好设置「显示」页的颜色井显示原来的颜色，改一个颜色、关掉重开仍是新颜色，桌面歌词跟着变
   - 证据：先红——先放一版直接继承 `NSSecureUnarchiveFromDataTransformer`、不放行 `NSColor` 的变换器，`swift test --filter
     SecureColorUnarchiveTransformerTests` 退出码 1：`dataHoldingSomethingOtherThanAColourReadsAsNothing` 失败（读出了字符串），随后读颜色时
     `NSInvalidArgumentException: Object of class NSColorSpaceColor is not among allowed top level class list`、测试进程以 signal 6 退出——
     由此改成继承 `ValueTransformer`（见决策日志）。实现后三个套件 `Test run with 22 tests in 3 suites passed`，退出码 0。workspace 构建
     `** BUILD SUCCEEDED **`、退出码 0，`--warnings` 里已没有 `keyedUnarchiveFromDataTransformerName` 与 `NSKeyedUnarchiveFromData`。
     审查关一轮：两位审查者都判 clean，建议（补 CMYK 与显示器 profile 颜色、几种坏数据与写回往返的测试，收窄一处注释，
     给「带变换器的键都是颜色」加 Debug 断言，同步提案里一处过时的签名注释）并入步骤 3。
     要你看：偏好设置「显示」页的颜色井显示原来的颜色，改一个颜色、关掉重开仍是新颜色，桌面歌词跟着变

3. **拖出导出改用 NSFilePromiseProvider**（已完成；「要你看」留给用户）—— 改动地图里标 3 的行
   - 依赖：无
   - 行为：`拖出的文件用给它的名字`（是哪个名字——这条结果的歌词文件名——由 app 算，在包测试之外，归「要你看」）；
     `剪贴板上先是文本、再是文件承诺`；`拖到文件夹写出的文件内容是 LRC 文本`；`拖到文本编辑器得到 LRC 文本`；
     `写文件失败时把错误交回`（失败时还记一条日志，只经代码审查、不进测试）
   - 验收：`swift test --filter LyricsFilePromiseProviderTests` → 先红后绿；`build --warnings` 的输出里没有 `filePromise`；
     要你看：把一条结果拖到 Finder 得到以「歌名 - 歌手.lrcx」命名的文件；拖进文本编辑的纯文本与富文本两种文稿，都得到 LRC 文本；
     拖进浮动歌词窗口照旧导入
   - 证据：先红——实现先不带 `.string`，`droppingOnATextEditorGivesTheLRCText` 失败（`writableTypes … contains(.string)` 不成立），退出码 1；
     审查后改成文本排在文件承诺之前，用旧顺序跑，新加的 `thePasteboardIsPromisedAFileAfterTheText` 失败（`writableTypes.first == .string`
     不成立），恢复后四个套件 `Test run with 28 tests in 4 suites passed`，退出码 0。workspace 构建 `** BUILD SUCCEEDED **`，`--warnings`
     里已没有 `filePromise`，也没有 LyricsX 自己的警告。审查关两轮：第一轮两位审查者合计九条建议（文件名测试是同义反复、没钉住文件承诺
     类型、文本那条没走真实剪贴板、类型顺序与旧代码相反、写失败丢了日志、断言没查值是颜色、详细设计缺两项、漏了浮动歌词窗口的拖入、
     证据未填），全部照改；第二轮两位都判 clean，剩下的建议里文档类（CLAUDE.md 措辞、清单注明日志不进测试）当即改了，
     日志里错误描述会带出文件名、应标私有这一条并入步骤 4

C1. **检查点：弃用警告清零**（已通过） —— 依赖：步骤 2、3
   - 验收：workspace 的 `swift-xcode-build build --warnings` → 退出码 0；警告里不再有 LyricsX 代码或 storyboard 的弃用警告，
     其余警告与基线（16 条）相比只少不多
   - 证据：在 agent 自己的构建目录上 `xcodebuild … clean` 后全量重编，`swift-xcode-build build --warnings` 退出码 0、
     `** BUILD SUCCEEDED **`；警告从基线的 16 条降到 12 条，少的正是 LyricsX 的四条弃用警告，没有新增。剩下的 12 条：UIFoundation 四处
     资源重复、TouchBarHelper 两处伞头文件、LyricsKit `RegexPattern.swift` 五处多余的 `try`、Main.storyboard 里没有入口的「Preferences」场景

4. **预览视图支持代码创建**（已完成；「要你看」留给用户）—— 改动地图里标 4 的行
   - 依赖：无
   - 行为：`代码创建的预览视图带着歌词文本视图`；`浮动歌词窗口的双击跳转和右键菜单照旧`
   - 验收：workspace 构建退出码 0。两条行为都在 app target 里、包测试够不着，并入后面的「要你看」：代码创建的那个要到步骤 5
     装进面板才看得到（预览不可编辑、不可选中文字、没有底色、跟着播放滚动）；这一步只要你看浮动歌词窗口双击一行跳到那里、右键菜单照旧
   - 证据：workspace 构建 `** BUILD SUCCEEDED **`、退出码 0，没有 LyricsX 的警告；两条行为在 app target 里，包测试够不着，留在「要你看」。
     审查关三轮：第一轮一条必须修（手工搭的 TextKit 1 栈似乎无人持有）与三条建议；改用 `init(usingTextLayoutManager: false)` 后，
     第二轮查实那条是误报（头文件写明 10.12 起文本视图强持有文本存储），而新用的初始化方法 macOS 13 才有、在 12 上会崩，于是退回
     手工搭栈，并照建议一开始就打开 layer、显式设容器尺寸、`minSize` 归零、关掉自动内容内缩，日志里的错误描述标私有；第三轮
     两位都判 clean，剩下的文档措辞当即改了。所用 API 在 12.0.1、12.7、13.0 的系统缓存里都核对过

5. **面板改用代码搭建：精修布局**（已完成；界面各条「要你看」留给用户）—— 改动地图里标 5 的行（窗口控制器这一步固定用精修布局；`init(layout:)` 收到 `.split` 时也先摆成
   精修布局，步骤 6 再接上双栏，所以这一步能单独编过）
   - 依赖：步骤 1、3、4
   - 行为：`搜索框在工具栏里，带音符与人像图标和「歌曲」「艺人」占位文字`；`在搜索框里按回车开始搜索`；
     `歌名为空时搜索按钮不可点`；`切歌后搜索框换成新歌的名字并重新搜索`；`搜索时工具栏里转圈`；`结果表四列：歌曲、艺人、来源色点加名字、评分加绿色加成`；
     `选中一条结果后显示圆角封面和它下面的标签`；`预览在圆角卡片里，没选中时显示占位文字`；`预览至少 200 点高`；
     `底栏显示结果数和拖出提示，右边是强调色的「使用」`；`双击一行或点「使用」应用歌词`；`面板打开就是完整大小`；
     `从 storyboard 搬过来的文字在 17 种语言里都还有翻译`
   - 验收：workspace 构建退出码 0、`--warnings` 不多出警告；`Main.storyboard` 里不再有 `hFt-BA-jFS`；脚本核对对照表里五个新键在
     `Localizable.xcstrings` 里的语言集合，等于 `Main.xcstrings` 原键去掉 `base` 后的集合，译文逐字相同；
     要你看：`defaults write <bundle id> LyricsSearchPanelLayout stacked` 后打开面板，逐条看上面的行为；另看打开面板时光标在歌名框里、
     按 Tab 从歌名框跳到艺人框、搜索框获得与失去焦点之后左侧仍是音符与人像图标、点搜索框里的 × 清空歌名后工具栏的
     搜索按钮变灰、窗口拉到最窄（600 点）时两个搜索框和搜索按钮都还在工具栏里、结果表四列都看得到、表格列拖窄后悬停截断的歌名显示全文
   - 证据：workspace 构建 `** BUILD SUCCEEDED **`、退出码 0，`--warnings` 没有 LyricsX 的新警告；`Main.storyboard` 里已没有 `hFt-BA-jFS`；
     脚本核对：对照表里五个新键在 `Localizable.xcstrings` 的语言集合等于 `Main.xcstrings` 原键去掉 `base`（各 17 种），译文逐字相同，
     原有 125 条的内容与顺序都没变，`Main.xcstrings` 八条标 stale。审查关三轮：第一轮 12 条建议（尺寸、约束歧义、评分列压缩、
     打开时焦点、悬停全文、选中详情刷新、对照表、句号、工具栏 label 等）照改；第二轮一条必须修（搜索框的理想宽度约束优先级 250
     高过工具栏测量用的 200，最小最大宽度都被量成 260）与十余条建议，照改；第三轮两条必须修（最窄 600 点时四列最小宽度之和
     放不下、评分列被切掉——改成各列一起收缩并调低最小宽度；加成固定位少算了文本框内边距——改按同字体标签的 intrinsic 宽度）
     与若干建议（无歌时清空也先结束编辑、面板已开时不抢焦点、点选结果后把焦点交给表格以应对 macOS 27、Tab 顺序、选中行上的
     来源色点加白圈、空标签行的宽度、恢复的窗口尺寸夹到最小值、提案里被插断的表格），都改了，第三轮的修复没再复审，留给整体自审

6. **双栏布局与切换**（已完成；界面各条「要你看」留给用户）—— 改动地图里标 6 的行
   - 依赖：步骤 5
   - 行为：`没设开关时打开的是双栏布局`；`侧栏上方是两个搜索框，下面是「N 条结果」与两行式结果列表`；
     `结果行显示歌名与评分、艺人与来源色点和加成`；`预览至少 200 点高`；`选中后右侧显示封面、歌名、艺人和来源、评分、逐字时间、含翻译标签`；
     `「使用」在右上角工具栏`；`在搜索框里按回车开始搜索，切歌后搜索框换成新歌的名字`；
     `改开关后下次打开面板换成对应布局，面板开着（含最小化在 Dock 里）时改开关不换`（步骤 7 起不再成立，改了马上换）；`两种布局各记各的窗口位置`
   - 验收：workspace 构建退出码 0、`--warnings` 不多出警告；开关的解析由步骤 1 的单元测试覆盖，关着才换、最小化算开着由
     `LyricsSearchPanelOpeningTests` 覆盖（整体自审时补上）；
     要你看：删掉开关打开面板看双栏，写成 `stacked` 关掉重开看精修，再删掉看回双栏；面板开着时写开关、再按快捷键，布局不变（步骤 7 起不再成立）；
     双栏里拖动侧栏分隔线，正在唱的行仍在中间；窗口窄时双栏的「逐字时间」「含翻译」标签整个隐去、不被切半；
     双栏工具栏里「使用」按钮在 macOS 26 以上的玻璃底里看起来正常
   - 证据：workspace 构建 `** BUILD SUCCEEDED **`、退出码 0，`--warnings` 没有 LyricsX 的新警告；开关的解析由步骤 1 的测试覆盖。
     审查关三轮：第一轮两条必须修（换布局时窗口还挂着旧布局的 autosave 名字、改尺寸会覆盖旧布局的位置——先清名字；详情区垂直
     stack 的 hugging 与歌名压缩阻力打平——stack 降到 248）与十条建议（最小化算开着、`tearDown()` 补齐、两行式 cell 无色点时
     的空白、`rowSizeStyle`、拖分隔线后重新居中、工具栏 label、标签放不下整组隐去等），照改；第二轮两条必须修（标签栈的 clipping
     resistance 是默认 required、隐去不生效；实现说明把开关生效时机说成与歌词面板所有开关一致），照改；第三轮一条必须修
     （clipping resistance 750 仍高过拖窗口与拖分隔线，标签会撑开窗口——改成 249）与文档建议，照改，第三轮的修复没再复审，
     留给整体自审。整体自审第一轮又把「关着才换、最小化算开着」抽成 `LyricsSearchPanelOpening`：先用忽略最小化的写法跑
     `swift test --filter LyricsSearchPanelOpeningTests`，退出码 1，`aPanelInTheDockCountsAsOpenAndKeepsItsLayout` 失败（步骤 7 改名为 `aPanelInTheDockCountsAsOpenAndKeepsItsFocus`）；恢复后退出码 0，
     `Test run with 6 tests in 1 suite passed`

C2. **检查点：两种布局都能用**（自动化部分已通过；界面要你看）—— 依赖：步骤 5、6、C1
   - 验收：workspace 构建退出码 0；本提案新增的五个测试套件与 `LyricsSearchPanelResultsTests` 一起跑，退出码 0；
     要你看：两种布局下各走一遍「搜索 → 选中 → 预览跟播放 → 双击一行预览跳转 → 应用」；各把一条结果拖到 Finder 与文本编辑；
     各把窗口挪个位置、改个大小，切到另一种布局再切回来，位置大小还在
   - 证据：workspace 构建退出码 0；`swift test --filter "LyricsSearchPanelLayoutTests|LyricsSearchPanelOpeningTests|LyricsSearchResultPresentationTests|SecureColorUnarchiveTransformerTests|LyricsFilePromiseProviderTests|LyricsSearchPanelResultsTests"`
     退出码 0，`Test run with 46 tests in 5 suites passed`（`LyricsSearchPanelResultsTests.swift` 里是不带 suite 的测试，一并跑到）。
     界面那几条要你看：搜索面板要点菜单才打开，agent 不做交互操作，没有实机走查

7. **布局选项进设置、改了马上生效**（已完成；界面「要你看」留给用户）—— 改动地图里标 7 的行
   - 依赖：步骤 6
   - 行为：`实验室页有「搜索歌词布局」一行，选项是「左右分栏」「上下排列」，选中的是当前设置`；
     `在实验室页换一个选项，开着的面板马上换成那种布局，按正在播放的歌重搜，光标在歌名框里`；
     `在终端 defaults write 这个键，面板与实验室页的选项都马上跟着变`；`面板关着时改了，下次打开就是新布局`；
     `打开面板时布局与设置不符就换，开着的面板也一样`；`窗口全屏或缩在 Dock 里时先不换，退出全屏或还原后再换`；`选项写进键的值就是 defaults write 用的 split / stacked`
   - 验收：`swift test --filter LyricsSearchPanel`（workspace 的版本表，`LYRICSX_USE_LOCAL_DEPENDENCY=1`）退出码 0；workspace 构建退出码 0、
     没有 LyricsX 的新警告；要你看：实验室页那一行的样子与对齐，面板开着时在实验室页来回切换，以及终端改键
   - 证据：小实验先确认 KVO 听得到别的进程写进偏好的值：一个进程观察临时域的键，另一个进程 `defaults write` 两次，两次都收到，
     而 `UserDefaults.didChangeNotification` 一次也没收到；GenericID 的 `publisher(for:)` 底层就是 KVO。先红：测试先写好，
     这时新加的 `store(in:)` 测试编译不过；补上 `store(in:)`、打开策略仍是旧实现时，把 `LyricsSearchPanelOpeningTests` 里「开着的面板保持旧布局」
     改成「换成选中的布局」，跑 `swift test --filter LyricsSearchPanel`，退出码 1，`anOpenPanelStillInAnotherLayoutTakesUpTheSelectedOne`
     两处期望失败；改打开策略后退出码 0。完整验证：workspace 构建退出码 0、没有 LyricsX 的新警告；
     `LyricsXFoundationTests`（跳过窗口配置测试与各个 Probes）308 个用例全过。代码审查建议全屏与 Dock 里的窗口先不换：
     先把 `LyricsSearchPanelLayoutSwitch` 接上、不加等待条件，`swift test --filter LyricsSearchPanel` 退出码 1，四条「等它回来」的测试
     （两个套件各两条）失败；加上后退出码 0，`LyricsXFoundationTests` 314 个用例全过、workspace 构建退出码 0。一度另写了「设置改变时」的策略类型，只让开着的面板重搜；
     写文档时发现 App 被隐藏时开着的窗口也不可见，会被当成关着、换完是空面板，于是去掉这个类型，改成一律重搜

8. **精修结果表的列从最小宽度起步**（已完成；界面「要你看」留给用户）—— 改动地图里标 8 的行
   - 依赖：步骤 5
   - 起因：用户看到精修布局的选中行没有圆角，评分列的加成被滚动条挡住一截。原因是四列的初始宽度加起来比表格在默认窗口下的
     可见宽度还宽，AppKit 把它当成横向滚动的表格，不再缩列，并把每一行画满整行宽、选中行画成直角
   - 行为：`面板以最窄、默认与较宽的尺寸第一次摆出来，滚动条浮动或常驻，表格都不比可见宽度宽，选中行两端内缩、是圆角`；
     `之后把窗口拉宽、缩窄，表格一直放得下`
   - 验收：`swift test --filter LyricsSearchResultsTableTests` 先红后绿；workspace 构建退出码 0、没有 LyricsX 的新警告；
     要你看：精修布局刚打开时选中行的圆角与评分列
   - 证据：小实验照面板的配置建表，从比列宽窄的宽度开始量，表格停在 506 点、比可见宽度多 30 点（滚动条常驻时 47 点），渲染出的选中行
     顶到最左边；窗口拉宽到超过 506 点之后才贴合。把表格的样式与列原样搬进 `LyricsSearchResultsTable`、写好测试，这时
     `swift test --filter LyricsSearchResultsTableTests` 退出码 1，356 与 476 点两种宽度、两种滚动条下「放得下」「选中行内缩」各失败一次，
     共八处；改成从最小宽度起步、给「来源」「评分」设上限后退出码 0

9. **精修工具栏的转圈不进玻璃**（已完成；界面「要你看」留给用户）—— 改动地图里标 9 的行
   - 依赖：步骤 5
   - 起因：用户看到 macOS 26 上精修布局的搜索按钮是一块左边空着的玻璃，放大镜挤在右边
   - 行为：`搜索按钮单独一块玻璃，只包着放大镜`；`转圈不在玻璃里，搜索时出现在按钮左边`；`macOS 26 以前不变`
   - 验收：workspace 构建退出码 0、没有 LyricsX 的新警告；要你看：精修布局工具栏里的搜索按钮与转圈
   - 证据：小实验照面板的工具栏建一个屏幕外的真窗口，打出工具栏的视图树：转圈与搜索按钮同在一个 `NSToolbarPlatterView`（64 点宽）里，
     转圈停着时隐藏，左边空出它的位置。比较几种改法：去掉转圈或给转圈项显式设 `isBordered = false`，按钮的玻璃都缩到 36 点、只包按钮，
     后者的转圈直接放在工具栏上；插空白项或把转圈挪到按钮后面不行，前者给转圈单独一小块空玻璃，后者仍在同一块里；把转圈包进普通
     `NSView` 也一样进玻璃。转圈项的 `isBordered` 不设时读出来也是 `false`，要显式设一次才起作用。没写自动测试：工具栏要放在真窗口里，
     包测试不在进程里建窗口（macOS 27.2 上从终端启动会在 Dock 留下图标），这一条列进实现说明的实机检查清单

**收尾时的判断**：配套文档写实现说明（步骤 6，从代码看不出的取舍：为什么不收起、为什么不用默认按钮、侧栏外观随系统、
开关的 bundle id）；步骤 7 同步了实现说明、CLAUDE.md、文档索引与已裁决清单；步骤 8 同步了实现说明与 CLAUDE.md；步骤 9 只改实现说明（没有新测试，CLAUDE.md 的测试清单不变）；术语表不新增（「双栏」「精修」只是两种布局的名字，代码里是 `split` / `stacked`）。

### 后续项

- 构建里其余 12 条非弃用警告（LyricsKit `RegexPattern.swift` 五处多余的 `try`、UIFoundation 四处资源重复、TouchBarHelper 两处伞头文件、
  Main.storyboard 里没有入口的旧「Preferences」场景）。
- 比较完两种布局后删掉落选的那个、开关和实验室页的选项。
- 拆分提案（draft-split-lyricsx-foundation）按文件列出了各模块收哪些文件，本提案在 `LyricsXFoundation` 新增的七个文件没有登记进去；
  拆分动手时照本提案头部写的去向补上（那份提案在主检出里另有未提交的改动，本分支不去碰它）。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-07 | Created as Draft | 用户看过三版 HTML 效果图后，要求把双栏与精修两版都做出来，并消掉弃用 API 的警告 |
| 2026-12-07 | 批准方式 | 用户调用 `implement-feature` 即批准，提案由 agent 起草、用户事前未审阅 |
| 2026-12-07 | 可选工序 | 用了带验收、做小实验、走不通就停 |
| 2026-12-07 | 小实验 | 做了两个（嵌套分栏、回车默认按钮），结论见前期调研 |
| 2026-12-07 | 审提案 | 新开的审查者审了一轮：🔴 1、🟡 10、🔵 4。改了：落地步骤改按改动地图的「步骤」一栏引用（原来的行号对不上）；写明搜索框仍用 binding、跟切歌的行为进清单；双栏不放搜索按钮；换布局在同一窗口、只在窗口不可见时换；「17 种语言」只指搬过来的文字，核对时去掉 `base`；加旧键去向对照表；步骤 4 的行为并入「要你看」并列出要照搬的属性；C2 补拖出与窗口位置的检查；来源反查做成纯函数并进步骤 1 的测试；`LyricsFilePromiseProvider` 的文件类型由调用方传入；更正四处过时行号；步骤 5 写明 `.split` 先摆成精修。没改：网页版按流程在交付时生成；`/tmp` 里的效果图与截图含用户的截图，不搬进仓库，结论已写进本提案 |
| 2026-12-07 | 开始实现 | |
| 2026-12-07 | 步骤 1 行为清单加一条 | 写测试时发现 Apple Music 的逐音节时间存在 `synchronizedTextTiming` 附件里，不是 `.timetag`；两者都算「逐字时间」 |
| 2026-12-07 | 步骤 1 的三条遗留建议并入步骤 2 | 第二轮审查判 clean 后剩下的建议（来源反查的注释、一个测试名、键名单独一个测试与清单一一对应）不为它单开第三轮，放进步骤 2 的改动里受审 |
| 2026-12-07 | 步骤 2 改继承 `ValueTransformer` | 写测试时发现 `NSSecureUnarchiveFromDataTransformer` 对白名单以外的类抛 Objective-C 异常而不是返回空值；原设计是它的子类，改成直接继承 `ValueTransformer`、用会抛 Swift 错误的安全解档，行为清单那条改成「读出空值、不抛异常」 |
| 2026-12-07 | 步骤 4 的文本栈 | 审查先指出手工搭的 TextKit 1 栈似乎无人持有，曾改用 `init(usingTextLayoutManager: false)`；下一轮审查查实两点：头文件写明 macOS 10.12 起文本视图强持有文本存储（原写法没有问题，那条是误报），而这个初始化方法 macOS 13 才有、在 macOS 12 上会崩。所以退回手工搭栈，裁决记进已裁决清单 |
| 2026-12-07 | 步骤 5 的预览最小高度 | 步骤 4 的审查提醒：代码建的预览没有 storyboard 那样的最小高度约束，高度为 0 时渐隐遮罩要除以 0，居中用的上下内缩会变成负值。步骤 5 的两种布局都给预览加 ≥ 200 pt 的高度下限 |
| 2026-12-08 | 整体自审第一轮 | 判断「打开面板时换不换布局、要不要把焦点放进歌名框」原来写在窗口控制器里、没有测试，抽成 `LyricsXFoundation` 的 `LyricsSearchPanelOpening`（照 `LyricsWindowPresentationDecision` 的先例）并补测试；App 被隐藏时开着的面板会被当成关着，判为不修（菜单栏 App 很少被隐藏，触发还要先改隐藏开关，代价是重搜一次），记进已裁决清单与实现说明；拆分提案的文件清单留作后续项 |
| 2026-12-08 | 整体自审第二、三轮 | 第二轮三条都在提案文字上（步骤 6 与 C2 的证据没跟上新加的测试、文件数、决策日志缺一行），照改；第三轮只剩头部日期一条建议，照改，按多轮审查的规则结束 |
| 2026-12-08 | 实现完成，待用户看过后收尾 | 完整验证：workspace 构建退出码 0、没有 LyricsX 的新警告；`LyricsXFoundationTests`（跳过会在进程里建窗口的两个窗口配置测试与各个 Probes）307 个用例全过。文档判断：写了实现说明 `Internal/SearchLyricsPanel.md`（从代码看不出的取舍与实机检查清单），不需要使用指南；没有新术语。界面各条「要你看」未做实机走查 |
| 2026-12-08 | 合入 0034 | 用户提交了主检出里 Xcode 27 重存的工程与 storyboard 后要求合并；先把含 0034（最低系统提到 macOS 14、LyricsKit 改用 RegexBuilder）的 `develop` 合进功能分支，`ReviewDecisions.md` 两边各加的一节都保留。最低系统的说法改成 14；文本栈仍手工搭——`init(usingTextLayoutManager:)` 在 14 上已可用，但原写法照样成立，不改代码。步骤 4 证据里核对 macOS 12 系统缓存的那句是当时的记录，保留 |
| 2026-12-08 | 布局选项进设置、改了马上生效（步骤 7） | 用户用 `defaults write` 改了键，面板开着所以不见变化，要求加设置。实验室页加「搜索歌词布局」弹出菜单；面板用 KVO 观察这个键（终端改键也马上生效），布局一变就换控制器、按正在播放的歌重搜。打开面板时布局不符也照样换，不再只限关着的面板。已裁决清单里「App 被隐藏时开着的面板被当成关着」的触发条件（开关进设置界面）成立，重新裁决为仍不修：换不换布局已与开着关着无关，只剩焦点会放回歌名框 |
| 2026-12-08 | 步骤 7 的审查 | 文档审查一条必须修（「不做的事」里还写着不把开关放进设置界面）与若干建议，照改。代码审查没有必须修的，两条建议都采纳：实验室页那一行改成与 Musixmatch 行一样垂直居中，不用基线对齐（行对齐会让单元格的垂直摆放退回网格的 fill）；窗口全屏或缩在 Dock 里时先不换布局，等它回来再换，判断抽成 `LyricsSearchPanelLayoutSwitch` 并补测试，顺带补上审查者指出的「窗口控制器里的判断没有测试」 |
| 2026-12-08 | 步骤 7 第二轮复核 | 判 clean，上一轮的修复都已落地；五条建议照改四条（两处文件计数、改动地图里多记的一个索引、调用树缺全屏与 Dock 的条件、`install` 的注释），另一条「切到上下排列时光标可能放不进工具栏里的搜索框」是推测、没有复现，不改代码，列进实现说明的实机检查清单 |
| 2026-12-09 | 精修结果表的列从最小宽度起步（步骤 8） | 用户指出精修布局的选中行没有圆角，原因在列宽：四列的初始宽度加起来比表格在默认窗口下还宽，AppKit 当成横向滚动的表格。改成各列从最小宽度起步，多出的宽度平分，「来源」「评分」设上限，好让歌名和艺人拿到大部分；表格的样式与列搬进 `LyricsXFoundation` 的 `LyricsSearchResultsTable`，以便无窗口测试。之前误把双栏侧栏的表改成 `.inset`，用户指出不该改，已撤回 |
| 2026-12-09 | 精修工具栏的转圈不进玻璃（步骤 9） | 用户指出 macOS 26 上搜索按钮的玻璃左边空着。原因是转圈与按钮被放进同一块玻璃，转圈停着时隐藏。小实验比较了几种改法，选给转圈项显式设 `isBordered = false`：转圈仍在工具栏里、就在按钮旁边，不改原设计；去掉转圈要另找地方放它，插空白项会多出一小块空玻璃 |
| 2026-12-11 | Implemented | 用户在实机上看过界面，指出的两处问题（步骤 8、9）修好后要求收尾。最终验证：合进 `develop` 后的代码多了 Xcode 27 重存的工程、scheme 与 Main.storyboard，在它上面重跑 workspace 构建，退出码 0、没有 LyricsX 的新警告；包测试沿用步骤 8 之后那次——之后只改了 app target 的工具栏，`LyricsXFoundationTests`（跳过窗口配置测试与各个 Probes）316 个用例全过。文档判断：实现说明 `Internal/SearchLyricsPanel.md` 已随各步骤同步，不需要使用指南（布局选项在实验室页，用法即所见）；没有新术语。没做的事都在后续项：其余 12 条非弃用警告、比较完删掉落选的布局、拆分提案的文件清单 |
