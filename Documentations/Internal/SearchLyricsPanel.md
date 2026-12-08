# 搜索歌词面板

「搜索歌词」面板（状态栏菜单 → 搜索歌词，或它的快捷键）在代码里搭建，有两种布局，由隐藏开关选择。这份说明记录从代码里
看不出来的取舍，以及改面板之后怎么检查。来龙去脉见提案 [搜索歌词面板改版](../Evolutions/draft-search-panel-redesign.md)；
预览怎样跟着播放走，见 [0032](../Evolutions/0032-search-panel-synced-preview.md)。

## 两种布局与开关

| 开关值 | 布局 | 样子 |
|---|---|---|
| 不设，或 `split` | 双栏（默认） | 系统侧栏里是两个搜索框、结果数与两行式结果列表；右边是封面、歌名、艺人、标签与预览；「使用」在右上角工具栏 |
| `stacked` | 精修 | 搜索框与搜索按钮在工具栏；上半是四列结果表与右侧封面，下半是圆角卡片里的预览；底栏是结果数、拖出提示与「使用」 |

```bash
defaults write com.JH.LyricsX LyricsSearchPanelLayout stacked   # Debug 构建是 dev.JH.LyricsX
defaults delete com.JH.LyricsX LyricsSearchPanelLayout          # 回到双栏
```

- **面板下次打开时生效**：`SearchLyricsWindowController.showWindow(_:)` 在面板关着时（窗口不可见、也没有最小化在 Dock 里）
  读开关，布局变了就在同一个窗口里换一个新的 `SearchLyricsViewController`，并换上那种布局的工具栏、窗口样式与 frame autosave
  名字。面板开着时改开关、再按快捷键，布局不变。歌词面板的背景变体（`AppleMusicLyricsBackdropVariant`）也是下次打开时生效；
  它的其余隐藏开关边播边读。这里不做运行中切换，因为那要在两棵视图树之间搬控件、保住选中与预览状态。
- **换布局会丢掉当前结果**：新控制器从空白开始，按正在播放的歌重新搜索；旧控制器经 `tearDown()` 停掉搜索、解除搜索框的绑定。
- **面板开着还是关着**由 `LyricsSearchPanelOpening`（纯函数，有测试）判断：窗口可见、或最小化在 Dock 里，都算开着。App 被隐藏
  （⌘H）时窗口不可见，开着的面板会被当成关着；菜单栏 App 很少被隐藏，触发还要先改开关，代价只是重搜一次，所以不另外判断。
- **两种布局各记各的窗口位置**（`SearchLyricsPanel.split` / `SearchLyricsPanel.stacked`），第一次打开时用默认尺寸居中。
  换布局时先把窗口的 autosave 名字清掉再改尺寸，否则改尺寸的那几步会存到旧布局的名字下。

## 结构

- `SearchLyricsViewController` 管逻辑：搜索、跟切歌、预览进度、应用、封面下载，与改版前相同。它持有一套
  `SearchLyricsPanelControls`，两种布局用的是同一套控件，布局（`SearchLyricsSplitLayout` / `SearchLyricsStackedLayout`）
  只决定控件放在哪、结果表长什么样，以及工具栏里有什么。
- 双栏是在面板控制器里嵌一个 `NSSplitViewController` 子控制器。2026-12-07 的小实验确认，嵌套与直接当窗口的内容控制器，
  侧栏样式与红绿灯位置都一样，所以控制器不必拆成两半。
- 结果表是 view-based：精修用四个列 cell（歌名、艺人、来源、评分），双栏用一个两行式 cell。列标识在 `Global.swift`。

## 为什么这样做

- **侧栏长什么样由系统决定**：双栏用 `NSSplitViewController` 的 sidebar，不自己画。macOS 26 上它是四周留边的浮动玻璃
  （效果图画的就是这种），macOS 27.2 上是贴边的一整块（比内容区略亮、有分隔线），macOS 14–15 是旧式侧栏。
- **「使用」不是回车默认按钮**：默认按钮能白送强调色与「在列表里按回车应用」，但搜索框里的回车与默认按钮的关系在后台测不全
  （app 不在前台时窗口当不了 key），出错就是「本想搜索却把歌词应用了」。强调样式改用 macOS 26 的 `tintProminence = .primary`，
  更早的系统用 `bezelColor = .controlAccentColor`；双击一行应用照旧。
- **面板不再先收起**：改版前面板打开时只有上半截，第一次选中结果才把窗口拉长。0032 之后预览区有占位文字，收起没有必要，
  还会让窗口跳动。
- **预览至少 200 点高**：`ScrollLyricsView` 的上下渐隐用 `fadeStripWidth / frame.height` 算遮罩位置，高度为 0 时除以 0，
  低于 48 点时渐变位置交叉；居中用的上下内缩也会变成负值。storyboard 时代靠场景里的高度约束兜底，代码里由两种布局各自加上。
- **预览的文本栈手工搭**：`ScrollLyricsView.init(frame:)` 自己搭 TextKit 1 栈再交给文本视图，因为 `NSTextView(frame:)` 从
  macOS 13 起建的是 TextKit 2。写这段时最低系统还是 macOS 12，能要 TextKit 1 的 `init(usingTextLayoutManager:)` 在 12 上不存在
  （头文件没标可用版本，编译器不报）；0034 把最低系统提到 14 之后它已可用，但手工搭栈照样成立，没有改。手工搭的栈由文本视图
  保住（10.12 起它强持有文本存储）。审查里一度怀疑这一点，裁决见 [已裁决清单](../ReviewDecisions.md)「搜索面板改版」一节。
- **标签放不下时整个隐去**：「逐字时间」「含翻译」在标签行放不下时一起隐去，来源与评分留着，不把标签切半。标签栈的
  clipping resistance 是 249：要低于拖窗口（510）、拖分隔线（490）和分栏项的 holding priority（250），否则它宁可撑开窗口、
  推开侧栏也不隐去标签；又要高于空标签行的宽度约束（50）。精修布局封面下那一行宽 200 点，放不下时同样整组隐去。
- **来源显示原来的服务名**（`QQMusic` 等）加一个色点，不做中文名：设置里的歌词源页也这样显示。

## 改面板之后怎么检查

包测试够得着的只有纯逻辑：开关（`LyricsSearchPanelLayoutTests`）、打开面板时换不换布局与焦点（`LyricsSearchPanelOpeningTests`）、
评分与标签（`LyricsSearchResultPresentationTests`）、
拖出导出（`LyricsFilePromiseProviderTests`），以及面板的选中与何时重搜（`LyricsSearchPanelResultsTests.swift` 里的测试）。界面要打开面板看，两种布局各走一遍：

1. 打开面板：光标在歌名框里；搜索框左侧是音符与人像图标；精修布局里歌名为空时搜索按钮不可点。
2. 回车搜索，转圈；结果的来源有色点，评分的加成是绿色。
3. 选中一条：封面、标签（双栏还有歌名、艺人、来源、评分）出现；预览跟着播放走，双击预览里的一行歌词跳到那里；双栏里拖动侧栏分隔线，
   正在唱的行仍在中间；窗口窄时双栏的「逐字时间」「含翻译」标签整个隐去、不被切半。
4. 双击一条结果或点「使用」应用歌词。
5. 把一条结果拖到 Finder，得到「歌名 - 歌手.lrcx」；拖进文本编辑的纯文本与富文本文稿，都得到 LRC 文本；拖进浮动歌词窗口照旧导入。
6. 挪动、缩放窗口，切到另一种布局再切回来，位置与大小还在；窗口拉到最窄时，工具栏项都还在、结果表四列都看得到。
