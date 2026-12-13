# 搜索歌词面板

「搜索歌词」面板（状态栏菜单 → 搜索歌词，或它的快捷键）在代码里搭建，有两种布局，在设置的「实验室」页选择。这份说明记录从代码里
看不出来的取舍，以及改面板之后怎么检查。来龙去脉见提案 [0035 搜索歌词面板改版](../Evolutions/0035-search-panel-redesign.md)；
预览怎样跟着播放走，见 [0032](../Evolutions/0032-search-panel-synced-preview.md)。

## 两种布局与开关

设置 → 实验室 →「搜索歌词布局」：「左右分栏」是双栏，「上下排列」是精修。它写的是 `LyricsSearchPanelLayout` 键，也可以直接改：

| 键值 | 布局 | 样子 |
|---|---|---|
| 不设，或 `split` | 双栏（默认） | 系统侧栏里是两个搜索框、结果数与两行式结果列表；右边是封面、歌名、艺人、标签与预览；「使用」在右上角工具栏 |
| `stacked` | 精修 | 搜索框与搜索按钮在工具栏；上半是四列结果表与右侧封面，下半是圆角卡片里的预览；底栏是结果数、拖出提示与「使用」 |

```bash
defaults write com.JH.LyricsX LyricsSearchPanelLayout stacked   # Debug 构建是 dev.JH.LyricsX
defaults delete com.JH.LyricsX LyricsSearchPanelLayout          # 回到双栏
```

- **改了马上生效**：`SearchLyricsWindowController` 用 KVO 观察这个键（GenericID 的 `publisher(for:)`），所以在终端里
  `defaults write` 也一样马上生效；`UserDefaults.didChangeNotification` 只报本进程的改动，听不到终端。布局变了就在同一个窗口里
  换一个新的 `SearchLyricsViewController`，换上那种布局的工具栏、窗口样式与 frame autosave 名字，窗口跳到那种布局记下的位置。
  布局并不在两棵视图树之间搬控件，而是整个换掉控制器。窗口全屏或缩在 Dock 里时先不换：挪位置、改大小这两种状态都接不住，
  等窗口退出全屏或从 Dock 还原再换。什么时候换由 `LyricsSearchPanelLayoutSwitch`（纯函数，有测试）判断。
- **换布局会丢掉当前结果**：新控制器从空白开始，旧控制器经 `tearDown()` 停掉搜索、解除搜索框的绑定。新控制器随即按正在播放的歌
  重新搜索，光标放进歌名框，和打开面板时一样。关着的面板也照样重搜、放光标：分辨开着还是关着只能看窗口是否可见，而 App 被隐藏
  （⌘H）时开着的窗口也不可见，会被误判成关着、换完是个空面板；对真正关着的面板，这样做只多一次搜索。
- **打开面板时**由 `LyricsSearchPanelOpening`（纯函数，有测试）决定：窗口可见、或最小化在 Dock 里算开着，开着的面板保留结果与焦点；
  布局与设置不符时（观察漏掉了改动）照样换掉，新控制器的光标放进歌名框。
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
- **精修结果表的列从最小宽度起步**：`.inset` 表格第一次摆出来时，几列加起来若比可见宽度还宽，AppKit 就把它当成横向滚动的表格：
  不再按 `uniform` 缩列，评分列压在滚动条下，每一行画满整行宽、选中行是直角，直到窗口拉宽到超过列宽一次才恢复。原来的初始宽度
  （150、110、100、96 点，连同间距和两侧内边距共 506 点）在默认窗口下就超了（表格可见宽度 476 点，滚动条常驻时 459 点）。现在四列
  都从最小宽度起步，最窄的面板（356 点，滚动条常驻时 339 点）也放得下；多出的宽度由自动调整平分，「来源」到 100 点、「评分」到 96 点
  为止，其余都给歌名和艺人。配置在 LyricsXFoundation 的 `LyricsSearchResultsTable`，双栏的单列表不受影响。
- **精修工具栏的转圈不进玻璃**：macOS 26 把相邻的工具栏项放进同一块玻璃，转圈与搜索按钮挤在一块 64 点宽的玻璃里，转圈停着时
  隐藏，按钮左边就空一截。转圈那一项显式设 `isBordered = false`：读出来本来就是 `false`，但不设就会进玻璃；设了之后它和搜索框
  一样直接放在工具栏上，搜索按钮单独一块 36 点的玻璃。用空白项把两者隔开不行，转圈会自带一小块空玻璃。macOS 26 以前没有玻璃，
  转圈也没有 `isBordered`，这一行不起作用。
- **精修工具栏的搜索框要自带边框**：macOS 26 起，工具栏对放在普通视图项里的搜索框什么也不画，只剩文字和图标。
  给视图项设 `isBordered` 也不会进玻璃：这个值会转交给搜索框本身，画出来是旧式的直角方框、文字还上移。所以有两种做法，
  用 `LyricsSearchPanelSearchFieldBorder` 键切换（`glass`，默认；`outline`），面板开着时改了会当场换一个工具栏。实验室页在
  「搜索歌词布局」下面有一行「搜索框边框」写这个键，只在 macOS 26 起出现，面板是双栏布局时变灰：
  `glass` 把搜索框放进系统搜索项（`NSSearchToolbarItem`，经 UIFoundation 的 `NSToolbar.Search`），得到系统自己的搜索框外观；
  `outline` 仍用普通视图项，由 `LyricsSearchPanelSearchField.showsOutline` 自己画胶囊描边和浅底。两种都在两个框之间放一个
  固定空白，否则工具栏让它们贴在一起。搜索项会把自己设成搜索框的 delegate，所以面板建完工具栏后要把 delegate 设回自己。
  macOS 26 以前搜索框自带边框，这些都不起作用。定下一种之后删掉另一种、这个键和实验室页的那一行。
- **搜索框的符号图标要在改尺寸后重设**：搜索框的控件尺寸一变，`NSSearchFieldCell` 就把搜索按钮换回放大镜，而且不经过
  `resetSearchButtonCell()`；macOS 26 起工具栏把里面的控件都改成大号，精修布局的音符、人像图标因此一直显示成放大镜。
  `LyricsSearchPanelSearchField` 的 cell 在 `controlSize` 设置之后、以及 `resetSearchButtonCell()` 之后重新套用符号。

## 改面板之后怎么检查

包测试够得着的是纯逻辑，外加精修结果表的列宽（`LyricsSearchResultsTableTests`，在无窗口的滚动视图里量表格宽度、渲染选中行）：开关的读写（`LyricsSearchPanelLayoutTests`、`LyricsSearchPanelSearchFieldBorderTests`）、什么时候换布局（`LyricsSearchPanelLayoutSwitchTests`）、打开面板时换不换布局与焦点（`LyricsSearchPanelOpeningTests`）、
评分与标签（`LyricsSearchResultPresentationTests`）、
拖出导出（`LyricsFilePromiseProviderTests`），以及面板的选中与何时重搜（`LyricsSearchPanelResultsTests.swift` 里的测试）。界面要打开面板看，两种布局各走一遍：

1. 打开面板：光标在歌名框里；搜索框左侧是音符与人像图标（精修布局在工具栏里也是）；macOS 26 起精修布局的两个搜索框各有边框、
   中间隔开，在实验室页的「搜索框边框」或用 `defaults write <bundle-id> LyricsSearchPanelSearchFieldBorder outline` 与 `glass`
   之间切换时面板当场跟着变、实验室页的选项也跟着变，
   切换后在框里打字、回车照常搜索；精修布局里歌名为空时搜索按钮不可点，macOS 26 起搜索按钮的玻璃
   只包着放大镜、左边不空，搜索时转圈出现在按钮左边的玻璃外面。
2. 回车搜索，转圈；结果的来源有色点，评分的加成是绿色。
3. 选中一条：封面、标签（双栏还有歌名、艺人、来源、评分）出现；预览跟着播放走，双击预览里的一行歌词跳到那里；双栏里拖动侧栏分隔线，
   正在唱的行仍在中间；窗口窄时双栏的「逐字时间」「含翻译」标签整个隐去、不被切半。
4. 双击一条结果或点「使用」应用歌词。
5. 把一条结果拖到 Finder，得到「歌名 - 歌手.lrcx」；拖进文本编辑的纯文本与富文本文稿，都得到 LRC 文本；拖进浮动歌词窗口照旧导入。
6. 挪动、缩放窗口，切到另一种布局再切回来，位置与大小还在；窗口拉到最窄时，工具栏项都还在、结果表四列都看得到。
   精修布局刚打开时（默认大小，系统设置里滚动条设成「始终」也一样），选中行两端是圆角，评分列不压在滚动条下。
7. 面板开着时在实验室页换布局：面板马上换样子、按正在播放的歌重搜，光标在歌名框里（换到「上下排列」时搜索框在工具栏里，
   尤其要看光标进没进去）；在终端 `defaults write` 改键，面板和实验室页的选项都跟着变；面板全屏时改设置，退出全屏后才换。
