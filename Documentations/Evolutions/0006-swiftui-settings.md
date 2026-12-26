# 0006 - 设置界面迁移到 SwiftUI

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-08-11
- **最后更新**: 2026-12-16
- **所属愿景**: 无
- **关联提案**: [0005 换快捷键库](0005-keyboard-shortcuts-library-swap.md)（设置迁移第一步，留下「同一组合录给两项」的拦截）；[0036 设置存储迁到 PersistentSettings](0036-settings-persistent-storage.md)（第二步，本提案用它的模型，并删掉它为旧窗口留的绑定代理层）
- **实现分支 / PR**: `feature/swiftui-settings`
- **配套文档**: [实现说明：设置窗口](../Internal/SettingsWindow.md)
- **网页版**: 同目录同名的 `.html`

## 摘要

把偏好设置窗口从 AppKit storyboard 改写成 UIFoundation 的 SwiftUI 设置窗口：左侧侧栏、右侧分组表单，
从 6 个工具栏标签重新分成 10 页，「实验室」里与实验无关的翻译、Apple Music、菜单栏等搬到各自的页。
3 张弹出表一起改成 SwiftUI。设置的含义、默认值和存储都不变；菜单项与窗口标题改叫「Settings / 设置…」。
做完后删掉旧 storyboard、旧视图控制器和 0036 为旧窗口留的绑定代理层。
「通用」里加一个「设置窗口样式」：默认是新的侧栏样式，也可以选回旧窗口的工具栏样式——6 个工具栏标签、旧的分组与排布，用 SwiftUI 重建，
两种样式改的是同一份设置。

## 动机

这是设置迁移三步里的最后一步（0005 换快捷键库 → 0036 换存储 → 本提案换界面），方向已在 0036 定下。这一步自己的理由：

- **改一项设置要动四五个地方，而且没有编译期保护。** 加一个复选框要在 `Preferences.storyboard`（2211 行）里加网格行与单元格、
  手算设计期高度、按对象 ID 往 `Preferences.xcstrings` 插条目，交互稍复杂就要拉 outlet、在视图控制器里写代码。
  绑定的键名是字符串，拼错了运行时静默绑空。
- **「实验室」成了杂物间。** `PreferenceLabViewController.swift` 922 行，网格被整个塞进滚动视图；里面除了真正的实验功能，
  还有翻译、Apple Music 令牌、菜单栏外观、写入「音乐」、搜索面板布局，大部分是在代码里插进网格的行（见前期调研）。
- **0036 为旧窗口留了一层过渡代码。** `SettingsBindingValues` 等按旧 `UserDefaults` 键名把模型伪装成 KVC 对象，只为让 storyboard
  与 Cocoa Bindings 继续工作；新窗口直接用 `@AppSettings` 绑定模型，这层就可以删掉。
- **0005 留下的问题要在这里解决。** 同一组合录给两项快捷键时两个动作都会触发；`KeyboardShortcuts.Recorder` 的 `shortcutValidation`
  能在录制时拒绝。
- **大部分新文案只有简繁中文译文。** 设置相关代码里的 76 个 `NSLocalizedString` 键，除简繁中文外每种语言只译了 23 个。
  重写时把所有设置文案收进一个按英文原文作键的目录，以后补译文只有一处。
- **老用户熟悉旧窗口的排布。** 10 页侧栏把很多项换了位置；用了多年工具栏样式的人要重新找。UIFoundation 的设置窗口已支持经典的工具栏标签样式
  （UIFoundation 提案 0047），只要用 SwiftUI 把旧的 6 页重建出来，就能让用户自己选，而设置的读写、规则与弹出表两种样式共用。

## 前期调研

- **现在的窗口**：`LyricsX/Preferences/PreferenceWindowController.swift` 继承 `AutoActivateWindowController`（`showWindow` 后
  `NSApp.activate(ignoringOtherApps: true)`，菜单栏 app 要靠它把窗口带到前台）与 `StoryboardWindowController`，从 storyboard 加载，
  标题 "Preferences"、`frameAutosaveName` "Preferences"、不可缩放。内容是 `PreferenceTabViewController`（`tabStyle="toolbar"`），
  标签顺序：通用、显示、快捷键、过滤、实验室、歌词源；切换标签时按该页的 fitting size 改窗口高度（`PreferenceViewController.swift:24-95`）。
  打开它的地方：`AppDelegate.swift:97`（懒加载）、`:209`（Dock 重新打开）、`:356` `showPreferences`（`Main.storyboard:363` 的
  「Preferences...」⌘,）、`:360` `togglePreferences`（全局快捷键）。`Main.storyboard:475` 还有一个没有 segue 指向的 Preferences 占位。
- **6 个页与 3 张弹出表**（逐控件的盘点以下面几条为准）：
  - 通用（`PreferenceGeneralViewController.swift`，188 行）：首选播放器单选组（每个选项旁有图标按钮），联动规则写在代码里——选「自动」
    禁用并清掉「随播放器启动退出」，选 Spotify / Audirvana / Swinsian 禁用并清掉「从音乐文件加载歌词」与「写回」（`:166-185`；
    `viewDidLoad` 里漏了 Swinsian，`:43-59`）；「随播放器启动退出」还要注册或注销 Helper 登录项（`:107-125`）；歌词保存位置弹出菜单
    （默认 / 用户目录 / 其他… 选文件夹存书签）与「在 Finder 中显示」；忽略已存歌词；从音乐文件加载 / 写回；界面语言（写 `UserDefaults`
    的 `selectedLanguage` 与 `AppleLanguages`，`:150-160`）；全局偏移与「按播放器和输出设备…」按钮（弹偏移表）；严格搜索、去掉标题括号、
    偏好双语、简繁转换；开机启动（LaunchAtLogin 包）、隐藏菜单栏项、接收 beta 更新。
  - 显示（71 行）：嵌套标签「卡拉OK」（单行、竖排、字体 `FontSelectTextField`、字体回退标签与移除按钮、4 个颜色井其中两个带透明度、
    可拖动、暂停 / 截屏 / 鼠标经过时隐藏）与「窗口」（字体、文字色、高亮色——界面上拼成 "Hightlight"）。
  - 快捷键（53 行）：10 行标签加 `KeyboardShortcuts.RecorderCocoa`。
  - 过滤（59 行）：开关、说明、可编辑关键词表（`NSArrayController`）、+ / − / 重置；只在 `viewWillDisappear` 时保存。
  - 实验室（922 行）：系统级正在播放与「自定义允许的 App」（弹 App 列表）；日文注音、来源假名、罗马音；Touch Bar 歌词与「自定义 Touch Bar」；
    写入「音乐」三项；菜单栏四项与代码插入的卡拉OK颜色行（macOS 26）；Apple Music 风格窗口（macOS 15）、封面加分、高清封面；
    搜索面板布局弹出菜单（`UserDefaults` 的 `LyricsSearchPanelLayout`）；Musixmatch 令牌（钥匙串）；代码插入的翻译盒子（显示语言、
    引擎、「配置…」、目标语言、状态、「下载…」与隐藏的 `SystemTranslationLanguageDownloader`）；Apple Music 盒子（名称恢复要申请
    MusicKit 授权、令牌、令牌状态行、地区、歌词语言）。
  - 歌词源（240 行）：排序模式单选组（同时写旧的 `lyricsSourcePriorityEnabled`）；可拖拽排序、逐行开关的表格；播放器自家歌词源加分。
  - 弹出表：AI 翻译设置（`AILyricsTranslationSettingsViewController.swift`，605 行，代码搭建，API 密钥按端点主机存钥匙串，
    「保存并测试」回到实验室页跑连接测试）、正在播放 App 列表（308 行，`NSOpenPanel` 加 App、经 MediaRemote 探测当前播放的 App、
    关闭时保存，"Now Playing Applications" 与 "Close" 没本地化）、按播放器和输出设备的偏移（330 行，数据经 `PlaybackRouteLyricsOffsetController.shared`）。
  - 平台限制：macOS 15（Apple Music 风格窗口）、26（卡拉OK进度与颜色、系统翻译、下载器）、26.4（高保真下载）。设置代码里没有 `#if DEBUG`。
- **本地化**：storyboard 文案在 `LyricsX/Supporting Files/mul.lproj/Preferences.xcstrings`，18 个语言区（含 base），158 条按对象 ID
  作键（`0gT-Nz-7Jw.title`），其中 105 条有效、47 条过期；英语与简繁中文齐全，其他语言约 146 条。代码里的文案在
  `Localizable.xcstrings`（17 个语言区，139 条），设置相关 76 个键，简繁中文齐全、其他语言只有 23 个。2026-08 的统计是 152 个对象 ID
  键对应 102 个源字符串、4 组译文冲突（Shortcut 的简体两种译法、两条繁体（香港 / 台湾）全半角括号不一、一条陈旧条目），storyboard 之后
  改过，实现时要重新统计。项目惯例：新文案只补简繁中文、`.xcstrings` 手工插入。`crowdin.yml` 与 `.bartycrouch.toml` 已于 2026-06-13
  删除（`2adf6851`），CLAUDE.md 的 Localization 一节还写着它们。
- **UIFoundation 0.53.1 的设置窗口**（`UIFoundationSettingsUI`，`Settings` trait 已打开，app 还没链接这个产品）：
  `open class SettingsWindowController: XiblessWindowController<SettingsWindow>`，`init(configuration:navigator:pages:)`；
  `SettingsPage(_:id:symbol:tint:content:)` / `plainSymbol:`，标题本地化时必须给显式 `id`；`@SettingsPageBuilder` 支持 `if` / `for`；
  `SettingsForm`（分组表单）；`AppSettings<Root: PersistentSettings, Value>`，经 `Root.store` 拿到的就是 0036 的 live 模型，
  写入照常走分支 `didSet` 刷新快照；`SettingsNavigator.navigate(to:)` 能在显示前选页；`SettingsConfiguration`（标题、内容宽度、
  最小高度、侧栏宽度与图标大小、前进后退按钮）。控制器自己不激活 app。窗口内容宽度固定、表单可滚动，不再按页的 fitting size 改高度。
  文档：UIFoundation 仓库 0.53.1 的 `Documentations/SettingsWindow.md`。
- **KeyboardShortcuts 3.1.0**：SwiftUI 的 `KeyboardShortcuts.Recorder(_:name:)`，`.shortcutValidation { shortcut in … }` 返回
  `.disallow(reason:)` 时拒绝录入（`Recorder.swift:336`）。**LaunchAtLogin**（Legacy 5.0.2）带 SwiftUI 的 `LaunchAtLogin.Toggle`。
- **0036 的绑定代理层还被设置窗口之外用着**：`Main.storyboard:270,280`（状态菜单「菜单栏歌词」「桌面歌词」两个勾选）、
  `KaraokeLyricsController` 9 处与 `LyricsHUDViewController` 4 处、`TouchBarLyricsController` 1 处 `bind(_:toSetting:)`。
  `FontSelectTextField` 与 `AlphaColorWell` 只在设置窗口里用。
- **小实验：颜色经 SwiftUI 往返会不会走样** —— 做法：sRGB、calibrated RGB、Display P3、灰度、系统动态色（catalog）各带透明度，
  经 `NSColor` → `Color` → `NSColor` 再归档解档；再把真的 `ColorPicker(supportsOpacity: true)` 放进窗口，找出它底下的
  `NSColorWell` 双向改值；结论：全部无损（色彩空间、分量、透明度、catalog 颜色都保留），`ColorPicker` 底下就是 `NSColorWell`
  （`PlatformColorWell`），两个方向都通；证据：`/tmp/spikes/SwiftUISettingsControls/run.sh` → 颜色与取色器 17 项 PASS。不建分支。
- **小实验：SwiftUI 页里能否驱动字体面板** —— 做法：把 `NSFontManager.shared.target` 指向一个实现 `changeFont(_:)` 的对象，不经第一响应者，
  `sendAction()`；结论：动作能送到指定目标，这正是现在 `FontSelectTextField` 用的机制（`showFontPanel` 设 target，`changeFont` 里
  `manager.convert`）；`convert` 要用户真在面板里选了才生效，命令行模拟不出来，实现时当「要你看」验收；证据：同一脚本，
  `font: the panel's action reaches an explicit target` PASS。

以下两条为经典样式而查（2026-12-16）：

- **UIFoundation 的工具栏样式**（UIFoundation 提案 0047，`Documentations/Evolutions/0047-settings-toolbar-style.md`；
  调研时只在 main 上，第 14 步发成 `0.54.0`）：
  - 开关是 `SettingsConfiguration.style`（`.sidebar` 默认 / `.toolbar`），控制器构造时读一次，之后不变；换样式要重建控制器。
  - `SettingsWindowController` 的工具栏样式用内部的 `SettingsTabViewController : NSTabViewController`（`tabStyle = .toolbar`），
    窗口 `toolbarStyle = .preference`、不可缩放、没有 `.fullSizeContentView`；每页一个 `NSHostingController`，窗口按该页的理想高度伸缩，
    顶边不动；窗口标题是当前页的标题。
  - 页宽固定为 `contentWidth − sidebarWidth`；页高取页面的理想高度，上限是屏幕可见高度减去标题栏与工具栏，超出时在页里滚动。
  - 工具栏图标只画单色模板图：`.symbol` / `.plainSymbol` 画裸 SF Symbol，`.image` 取剪影；不是系统符号的名字退回同名资源图。
  - 位置记忆：侧栏样式的保存名不变，工具栏样式另用 `<类型名>.toolbar`，只恢复左上角。
  - 切走的页保留视图（`NSTabViewController` 留着子控制器），侧栏样式切页则重建详情区。没有后退 / 前进按钮，`showsNavigationControls` 不起作用。
  - 0.53.1 之后 main 上还有一处与 LyricsX 相关的改动：`NSToolbar` 构建器只对起了完整名字的工具栏开自动保存（搜索面板的两个工具栏都起了名字）。
- **旧窗口的界面**（`0de42b3b` 上的 `Preferences.storyboard` 与 `LyricsX/Preferences/*`，逐控件盘点）：
  - 窗口：`NSTabViewController` 的工具栏标签，顺序 General、Display、Shortcut、Filter、Lab、Source；图标 `gearshape`、`textformat`、
    `keyboard`、`line.3.horizontal.decrease`、`flask`、`list.bullet`。`textformat` 按 app 的语言会画成「格式」，旧代码用
    `withLocale(Locale(identifier: "en"))` 固定成 "Aa"（macOS 14 起有 `withLocale`，15 起才有按文字的变体）。
  - 尺寸：切页时按该页的 fitting size 改窗口高度、顶边不动、不做动画；宽约 600–615 pt。英文下窗口 General 611×870、Display 600×486、
    Shortcut 600×464、Filter 600×496、Lab 615 宽且高度封顶为 General 页的内容高（量不到时 782 pt），超出在页里滚动（`PreferenceWindowSizing.md`）。
  - 排布：General、Shortcut、Lab 是 `NSGridView` 两列——左列标签右对齐、右列控件左对齐，整行复选框放在右列（General 列宽 200 + 354，
    Shortcut 300 + 250，Lab 150 + 350）；子选项与说明文字和上一行左对齐，不缩进。Display 与 Filter、Source 是绝对布局。
  - General：顶部「Preferred music player」盒子里 6 个 52 pt 播放器图标各配一个单选钮横排（点图标等于点单选钮）；下面依次是随播放器启动退出、
    「Lyrics saving path:」弹出菜单与 Finder 图标按钮、忽略已存歌词与说明、从音乐文件加载、写回、「Language (Requires Restart):」、
    「Global offset (ms):」与「Per Player & Output…」；分隔线；严格搜索与说明、去掉标题括号与说明、偏好双语、「Auto Chinese conversion:」；
    分隔线；开机启动、隐藏菜单栏项、接收 beta 更新。
  - Display：页里套一个顶部标签的 `NSTabView`，分「Karaoke」「Window」。Karaoke：Draggable、One line mode、Vertical mode、
    「Disable lyrics when:」后接鼠标经过 / 不在播放 / 截屏三项；分隔线；「Font:」只读字体框（右端嵌字体面板按钮）、「Font Fallback: %@」与移除按钮、
    4 个颜色井横排、下面各一个标签（Background、Lyrics、Progress、Shadow）。Window：「Font:」、「Text:」、「Hightlight:」（原文拼错）。
  - Shortcut：10 行「标签: 录制器」。Filter：开关、两行说明、单列无表头的关键词表（560×260，交替底色）、表下 + / −、右下角 Reset。
  - Lab：顶部居中两行说明；系统级正在播放与「Customize allows applications」、日文注音、来源假名、罗马音、Touch Bar 与「Customize TouchBar」、
    「Write lyrics to iTunes:」三项、菜单栏四项与卡拉OK颜色行、Apple Music 风格窗口、封面相似加分、高清封面、「Search Lyrics layout:」、
    「Musixmatch Lyrics:」；「Lyrics translation」盒子（显示语言、引擎与「Configure…」、目标语言、状态行与「Download…」）；
    「Apple Music」盒子（名称恢复、「User Token:」与状态行、「Storefront:」、「Lyrics Language:」）。
  - Source：排序模式 3 个单选钮、说明、两列带表头的源表（Priority 行号 / Source 开关，560×216，可拖拽）、播放器自家源加分与缩进 16 pt 的说明。
  - 三张弹出表是代码搭的，0006 第 10 步已改写成 SwiftUI，两种样式共用。
  - 文案：旧窗口里有一批只在旧排布里出现的文字（分组与行标签、「Karaoke」「Window」、颜色井标签、表头、Lab 顶部说明等），
    它们的译文在 `0de42b3b` 的 `mul.lproj/Preferences.xcstrings`（按对象 ID 作键），第 11 步只搬了新页用到的文案。

## 提议方案

### 窗口

- 新增 `LyricsXSettingsWindowController: SettingsWindowController`，覆写 `showWindow` 补上 `NSApp.activate(ignoringOtherApps: true)`
  （和现在的 `AutoActivateWindowController` 一样），所有 macOS 版本都走这一条路径；不走 macOS 26 的 `NSHostingSceneRepresentation`。
- `AppDelegate` 的懒加载属性、`showPreferences`、`togglePreferences`、Dock 重新打开都换成它。菜单项改为「Settings…」，
  ⌘, 与全局快捷键 `.togglePreferences` 不变；窗口标题「Settings」（中文「设置」）。删掉 `Main.storyboard` 里无人引用的 Preferences 占位。
- 窗口用 UIFoundation 的固定内容宽度、表单可滚动，不再按页改高度。位置记忆的名字随新控制器变化，升级后第一次打开居中一次。
- Debug 构建认一个启动参数 `-LyricsXOpenSettingsPage <页 id>`：启动后直接打开设置窗口并选中该页，给后台截图验收用；Release 不认。

### 分页

10 页，每页给显式 `id`（不随语言变）。设置项的含义与默认值不变，只是换位置（逐项去向见详细设计）：

| id | 标题 | 内容 |
|---|---|---|
| `general` | 通用 | 首选播放器、随播放器启动退出、歌词保存位置、从音乐文件加载与写回、忽略已存歌词、界面语言、全局偏移与按播放设备的偏移、搜索选项、简繁转换、偏好双语、开机启动、隐藏菜单栏项、接收 beta 更新 |
| `desktopLyrics` | 桌面歌词 | 显示方式、字体与回退、四个颜色、可拖动、何时隐藏 |
| `lyricsWindow` | 歌词窗口 | 字体、文字色、高亮色、Apple Music 风格窗口、高清封面 |
| `menuBar` | 菜单栏 | 合并图标、播放控制、暂停时隐藏、卡拉OK进度与颜色 |
| `shortcuts` | 快捷键 | 10 个录制器 |
| `lyricsSources` | 歌词源 | 排序模式、源列表（拖拽、开关）、播放器自家源加分、封面相似加分、Musixmatch 令牌 |
| `filter` | 过滤 | 开关、关键词列表、重置 |
| `translation` | 翻译 | 显示语言、引擎、AI 设置（弹出表）、目标语言、状态与下载 |
| `appleMusic` | Apple Music | 名称恢复、令牌与状态、地区、歌词语言 |
| `lab` | 实验室 | 系统级正在播放与允许的 App（弹出表）、日文注音与假名、罗马音、Touch Bar、写入「音乐」、搜索面板布局 |

### 两种窗口样式

- **一项新设置**：`general.settingsWindowStyle`，`.sidebar`（默认，上面的 10 页）或 `.toolbar`（经典样式，下面的 6 页）。存在
  `Settings.json` 里，与其他设置一样；不认识的值读成 `.sidebar`，新版写下的值降级后也打得开窗口。
- **开关在哪**：两种样式的「通用」页都有一个弹出菜单「Settings window style:」，选项「Sidebar」「Toolbar」。侧栏样式放在「App」组，
  经典样式放在最后一组（开机启动等三项之后）。
- **切换即生效**：`AppDelegate` 订阅这项设置，变了就在下一轮主队列里重建设置窗口：先关旧窗口（照常结束编辑、各页存下正在编辑的文字），
  按新样式建新的 `LyricsXSettingsWindowController`，旧窗口开着的话新窗口接着打开，停在对应的页上（见详细设计的对应表）。
  不在原窗口里拆装工具栏：UIFoundation 的样式只在构造时读一次。
- **对应的页**：`show(page:)` 与 `-LyricsXOpenSettingsPage` 照旧收侧栏的 10 个 id；经典样式下换成装着那项设置的那一页
  （如 `translation` → Lab）。Debug 的 `-LyricsXOpenSettingsPage` 也收经典样式 6 页的 id；另有 Debug 启动参数
  `-LyricsXSettingsWindowStyle toolbar|sidebar`，只决定这次启动用哪种样式、不写设置，给后台截图用。
- **经典样式的窗口**：UIFoundation 的 `.toolbar` 样式，页宽固定 615 pt（旧窗口最宽的 Lab 页；`contentWidth` 设为 185 + 615 = 800），
  窗口按每页的理想高度伸缩、不可缩放，标题跟着当前页，菜单项与快捷键照旧叫 Settings。位置按 UIFoundation 的工具栏样式保存名单独记，
  第一次打开居中；不沿用旧窗口记在「Preferences」下的位置。
- **经典样式的 6 页**：顺序、标签、图标、分组、行的次序与文字照旧窗口（逐控件的清单见前期调研），用 SwiftUI 重建：
  - 两列的页（General、Shortcut、Lab 和两个盒子）用 `Grid`：左列 `gridColumnAlignment(.trailing)` 的标签，右列控件，列宽照旧；
    整行复选框与说明文字放在右列；分隔线是跨两列的 `Divider`。分组盒子用 `GroupBox`。不用 `Form(.columns)`：它定不了列宽。
  - Display 页里套一个 `TabView`（Karaoke / Window），在工具栏样式的页里它落成 `NSTabView` 的顶部标签，与旧窗口一样。
  - General 顶部的播放器盒子：6 列「图标按钮 + 单选钮」横排，点图标等于选它。先用 `Picker(.radioGroup)` 加 `horizontalRadioGroupLayout()`，
    `Picker` 总把圆钮画在每项标签前端、各项间距也定不了，图标摆不到单选钮上方，所以用 `RadioButton`（`NSViewRepresentable` 包
    `NSButton(radioButtonWithTitle:target:action:)`），6 个共用 `$general.preferredPlayerChoice`。
  - 字体框照旧画成只读文本框、右端嵌字体面板按钮：`FontPickerButton` 加一种外观，字体面板的接线不变。颜色井照旧横排、下面各一个标签。
  - 6 页的内容都放在一个共用的滚动容器里：UIFoundation 把页高封顶在屏幕可见高度减 100 pt，超出时指望页面自己滚，而 `Grid` 不会滚，
    小屏幕上 General 页底部的样式菜单会被裁掉。内容放得下时不滚、窗口照旧按内容高度伸缩；Lab 页另外封顶 782 pt（旧窗口量不到
    General 页时的回退值），超出在页里滚动。
  - 工具栏图标沿用旧的 6 个符号；`textformat` 用固定成英文的符号图片（`.image`），免得中文界面画成「格式」。
- **两种样式共用一套规则与控件**：
  - 设置的读写、联动规则、弹出表、页面模型都只有一份。带状态、带规则或要按时机存储的控件从现在的 10 页里抽成与排布无关的共用视图
    （放 `LyricsX/Settings/Controls/`，清单见详细设计），两种样式都用它们；只绑一个字段的开关与菜单，两种样式各写一行。
  - 文本框的存储时机（回车、失焦、离开页面、关窗）随共用控件走，不再写在页面的 `storePendingEdits()` 里，
    `SettingsTextFieldStoringTests` 相应改为逐个控件检查。
  - 经典样式切走的页会保留视图，再切回来时 `onAppear` 会再跑：页面模型的 `start()` 已经能重复调用（都先判断是否已启动），
    文本框模型的 `load()` 只读一次（`guard storedText == nil`），切回来不重读：这几个值在设置窗口之外没有写入者。切页时 `onDisappear` 是否照常触发要在第 16 步实测，结论写进实测结果；
    实测（第 16 步）：切走的页照常跑 `onDisappear`，切回来 `onAppear` 再跑一次（新页的 `onAppear` 先于旧页的 `onDisappear` 约 3 ms）；
    关窗再开时两者都不跑，与侧栏样式一样靠 `onSettingsWindowClose` / `onSettingsWindowReopen`。
  - 新守卫：两种样式显示的设置字段要一样多，侧栏样式里加了一项，经典样式里没加就变红。

### 页面写法

- 页面放 app target 的 `LyricsX/Settings/`：它们大量依赖 app 里的服务（`AppController` 的令牌检查与翻译状态、歌词管理器重建、
  MusicAuthorization、登录项、MediaRemote 探测、`PlaybackRouteLyricsOffsetController`），放进包里要再造一层注入接口。
- 每页是 `SettingsForm` 里的若干 `Section`，模型字段经 `typealias Setting<Value> = AppSettings<LyricsXSettings.Settings, Value>`
  绑定（`@Setting(\.desktopLyrics) var desktopLyrics`）。留在 `UserDefaults` 的（界面语言、搜索面板布局、翻译状态）和钥匙串里的令牌，
  各自用小的 `@Observable` 页面模型读写。
- 页面里的判断规则抽成 `LyricsXSettings` 里的纯函数并写包测试：首选播放器联动（哪些项禁用、要清掉哪些值，Swinsian 与 Spotify、Audirvana
  一视同仁）、快捷键重复判断、过滤词整理（去首尾空白、丢空行）、显示语言标签校验、歌词保存位置的选项列表。视图本身没有自动化测试。
- 控件：
  - 颜色：`ColorPicker(supportsOpacity:)`，`Binding<Color>` 在 `ArchivedColor` 与 `Color` 之间转换（小实验证实无损）。
  - 字体：`FontPickerButton`（SwiftUI 按钮，显示「字体名 - 字号」），点开时把 `NSFontManager.shared.target` 指向它的协调对象，
    `changeFont(_:)` 里 `convert` 后写回模型；桌面歌词换字体时把旧字体推进回退列表，与现在相同。
  - 快捷键：`KeyboardShortcuts.Recorder`，`shortcutValidation` 里查另外 9 项，已有同一组合就 `.disallow(reason:)`。
  - 过滤词：`List` 里的可编辑 `TextField`，改完即存；+ / − / 重置。
  - 歌词源：`List` + `ForEach` 的 `.onMove` 拖拽排序（只在用源顺序的模式里可拖），每行一个开关。
  - 开机启动：`LaunchAtLogin.Toggle`。
  - 首选播放器：`Picker(.radioGroup)` 风格的单选，每项带播放器图标。
  - 平台限制照旧：Apple Music 风格窗口 macOS 15、卡拉OK进度与系统翻译 macOS 26，低版本显示为禁用并带说明文字。
- 系统翻译的下载器（`SystemTranslationLanguageDownloader`，隐藏的 SwiftUI `translationTask` 宿主）挪进翻译页的视图树里，保持「页面打开时就在」。

### 弹出表

三张都改写成 SwiftUI，用 `.sheet` 从页面弹出，行为不变：AI 翻译设置（端点、模型、按端点主机存钥匙串的 API 密钥与「移除」、提示词、
「保存并测试」）、正在播放 App 列表（加 App、移除、「添加当前播放的 App」，改为即改即存）、按播放器和输出设备的偏移（当前路由、偏移输入、
可编辑表格、移除）。两处没本地化的文案一并本地化。

### 本地化

- 设置文案全部进 app 现有的 `Localizable.xcstrings`，以英文原文作键，不另开字符串表（另开的话每个字面量都要写 `tableName:`，漏一个就显示键名）。
- 现有译文用一次性脚本搬过去：`Preferences.xcstrings` 按对象 ID 存的有效条目先经 storyboard 换成英文原文，再按原文合并到新键；
  `Localizable.xcstrings` 里已有的设置键保留。18 个语言区都保留；过期条目丢掉；冲突的几组列出来由用户裁决。**脚本写好先给用户看，用户同意再跑**。
- 新增或改了措辞的文案（页标题、Section 标题、搬家后改短的说明）只补简繁中文。
- 经典样式：同一个控件两种样式用同一个英文键，一份译文；只在旧排布里出现的文字（分组与行标签、子标签名、颜色井标签、表头、Lab 顶部说明）
  用旧窗口的英文原文作键，译文从 `0de42b3b` 的 `Preferences.xcstrings` 按第 11 步同样的办法搬过来（一次性脚本，**先给用户看再跑**）。
  旧窗口的拼写错误「Hightlight:」不复原，用第 11 步已改好的「Highlight:」；快捷键标签用 Settings 措辞，与侧栏样式一致。
  新增的「Settings window style:」「Sidebar」「Toolbar」只补简繁中文。经典 Source 页的标题与表头用显式键 `classicSettings.lyricsSource`（英文默认值 "Source"），
  照旧窗口译作「歌词源 / 歌詞來源」：已有的「Source」键是搜索面板的列名、译作「来源」，同一个英文键只能有一种译文。

### 收尾清理

- 删掉 `Preferences.storyboard`、`mul.lproj/Preferences.xcstrings`、`LyricsX/Preferences/` 里的视图控制器、`FontSelectTextField`、
  `AlphaColorWell`。
- 删掉 0036 的绑定代理层：`SettingsBindingValues`、`SettingsBindingController`、`SettingsBindingKey`、`bind(_:toSetting:)`；`Main.storyboard`
  的两个状态菜单勾选、`KaraokeLyricsController`、`LyricsHUDViewController`、`TouchBarLyricsController` 的绑定改成订阅快照 publisher
  并在代码里写回。`LegacySettingsKey` 只留迁移要用的部分。

### 迁移方式

在一条功能分支上分步做：第一步新窗口先用 `NSViewControllerRepresentable` 包住旧的 6 个页，之后每做完一页新页就把它加进侧栏，
旧页的内容全部有了新家才把旧页撤掉；过渡期新旧两页可能显示同一项设置，两边写的是同一个模型。这层包装只在功能分支上存在。

### 非目标

- **不改设置的含义、默认值与存储**：模型是 0036 的，这里只换界面。
- **不新增设置项**：只搬家和改写，唯一的例外是选窗口样式的那一项；有意的行为变化逐条列在「影响 › 用户可见变化」。
- **经典样式不追求与 storyboard 像素一致**：页、分组、行的次序与文字照旧，行高、行距、块间距与页边距也照旧窗口的网格与约束；
  控件本身的尺寸按 SwiftUI 的默认。
- **经典样式不带回旧窗口的行为**：过滤词改完即存、「+」加空行、选 Swinsian 时的禁用、选「自动」时注销登录项等有意的变化，两种样式一样。
- **弹出表不分两种样式**：三张 SwiftUI 表两种样式共用，不照旧表的外观再做一套。
- **不在打开的窗口里原地换样式**：UIFoundation 的样式在构造时定下，切换时关掉重建。
- **不走 `NSHostingSceneRepresentation`**：那要 macOS 26，低版本还得保留另一条路径。
- **不给其他语言补新文案的译文**：项目惯例只补简繁中文。
- **不接入 AppKitPlus**：与本次迁移无关。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsX.xcodeproj/project.pbxproj` | 修改 | app target 链接 `UIFoundationSettingsUI` 产品；加 `LyricsX/Settings/` 下的文件（同步文件夹则无需） | 用上设置窗口 | 1 |
| `LyricsX/Settings/LyricsXSettingsWindowController.swift` · `LyricsXSettingsWindowController` | 新增 | 子类、`showWindow` 激活、页面列表、`Setting` 类型别名 | 新窗口 | 1 |
| `LyricsX/Settings/SettingsPageIdentifier.swift` · `SettingsPageIdentifier` | 新增 | 10 个页 id | 显式 id、启动参数用 | 1 |
| `LyricsX/Settings/LegacyPreferencePane.swift` · `LegacyPreferencePane` | 新增，最后删除 | `NSViewControllerRepresentable` 包旧页 | 过渡 | 1、9 |
| `LyricsX/Component/AppDelegate.swift` | 修改 | 换控制器、启动参数打开指定页、菜单动作 | 入口 | 1 |
| `LyricsX/Supporting Files/Base.lproj/Main.storyboard` | 修改 | 菜单项改「Settings…」、删 Preferences 占位；两条绑定删掉 | 入口、删代理层 | 1、12 |
| `LyricsX/Supporting Files/mul.lproj/Main.xcstrings` | 修改 | 菜单项「Settings…」的英文与简繁中文 | 入口 | 1 |
| `LyricsX/Supporting Files/Base.lproj/Preferences.storyboard` | 修改，最后删除 | 6 个页加 `storyboardIdentifier`，好让 `LegacyPreferencePane` 单独实例化 | 过渡 | 1、12 |
| `LyricsXPackage/Sources/LyricsXSettings/Policies/*` · `PreferredPlayerPolicy`、`ShortcutConflictPolicy`、`FilterKeywordPolicy`、`LanguageTagPolicy`、`LyricsSavingLocationOptions` | 新增 | 页面里的判断规则 | 可测 | 2 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/*Policy*Tests.swift` | 新增 | 规则测试 | 包测试是唯一关口 | 2 |
| `LyricsX/Settings/Pages/FilterSettingsPage.swift` | 新增 | 过滤页 | 页面 | 3 |
| `LyricsXPackage/Sources/LyricsXSettings/Policies/FilterKeywordList.swift` · `FilterKeywordList`、`FilterKeywordListTests.swift` | 新增 | 编辑中的关键词行：每行身份、何时写回、何时被存储值替换、重置 | 「改完即存」可测 | 3 |
| `LyricsX/Settings/Pages/ShortcutSettingsPage.swift` | 新增 | 快捷键页与重复拦截 | 页面、0005 后续项 | 4 |
| `LyricsXPackage/Sources/LyricsXSettings/Policies/ShortcutConflictPolicy.swift` | 修改 | 加拒绝提示引用的标签（去掉结尾冒号） | 提示文字可测 | 4 |
| `LyricsX/Settings/Controls/FontPickerButton.swift` | 新增 | 字体按钮 | 控件 | 5 |
| `LyricsXPackage/Sources/LyricsXSettings/ArchivedColor+SwiftUI.swift`、`Policies/DesktopLyricsFontFallbackPolicy.swift` 及测试 | 新增 | 颜色与 SwiftUI `Color` 的转换、换字体时回退列表的规则 | 可测 | 5 |
| `LyricsXPackage/Sources/LyricsXSettings/Policies/AppleMusicLyricsWindowSwitchPolicy.swift` 及测试 | 新增 | Apple Music 风格窗口开关的 macOS 15 门槛 | 可测（自审后补） | 5 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/ApplicationSource.swift`、`LabSettingsPageTests`、`LyricsSourceOrderingModeLegacyKeyTests` 等 | 新增 / 修改 | 读 app 源码锁住接线的守卫：状态菜单两项、歌词源开关触发重建、登录项、旧排序键、布局写入 `UserDefaults`；真实数据探针恢复走 `SettingsAccess.load` | 自审后补 | 6–8、12 |
| `LyricsX/Utility/Global.swift` | 修改 | 回退字体上限改为引用规则里的常量 | 一处定义 | 5 |
| `LyricsX/Settings/Pages/DesktopLyricsSettingsPage.swift`、`LyricsWindowSettingsPage.swift` | 新增 | 两页 | 拆「显示」 | 5 |
| `LyricsX/Settings/Pages/LyricsSourcesSettingsPage.swift` | 新增 | 歌词源页 | 页面 | 6 |
| `LyricsXPackage/Sources/LyricsXFoundation/LyricsSourceList.swift` · `LyricsSourceList`、`LyricsSourceOrderingPolicy.swift` 及测试 | 新增 / 修改 | 源列表的合并、重排、开关；排序模式对应的旧键值 | 可测，复用已有排序与开关规则 | 6 |
| `LyricsXPackage/Sources/LyricsXSettings/SettingsSnapshot.swift` · `lyricsSourceSwitchChanges`、`LyricsX/Component/AppController.swift` | 修改 | 开关歌词源时由 `AppController` 订阅快照重建歌词管理器 | 页面只写模型 | 6 |
| `LyricsX/Settings/Pages/GeneralSettingsPage.swift` | 新增 | 通用页 | 页面 | 7 |
| `LyricsX/Component/HelperLoginItem.swift`、`AppDelegate.swift` | 新增 / 修改 | Helper 登录项随「跟随播放器启动和退出」这项设置注册或注销（订阅快照） | 选「自动」时也会注销 | 7 |
| `LyricsXPackage/Sources/LyricsXSettings/Policies/InterfaceLanguagePolicy.swift`、`SettingsSnapshot.swift` 及 `GeneralSettingsPageTests` | 新增 / 修改 | 界面语言菜单与写入值、`launchAndQuitWithPlayerChanges`、`preferredPlayerChoice` | 可测 | 7 |
| `LyricsX/Settings/Pages/MenuBarSettingsPage.swift`、`LabSettingsPage.swift` | 新增 | 两页 | 拆「实验室」 | 8 |
| `LyricsXPackage/Sources/LyricsXSettings/Policies/MenuBarKaraokeProgressPolicy.swift` 及测试、`ArchivedColor+SwiftUI.swift` | 新增 / 修改 | 卡拉OK进度行的可用性与「使用强调色」；可选颜色的绑定 | 可测，系统版本作为参数传入 | 8 |
| `LyricsX/Settings/Pages/TranslationSettingsPage.swift`、`AppleMusicSettingsPage.swift`、`AppleMusicTokenStatusView.swift` | 新增 | 两页与令牌状态行 | 拆「实验室」 | 9 |
| `LyricsX/Settings/Sheets/AITranslationSettingsSheet.swift`、`NowPlayingApplicationsSheet.swift`、`PlaybackRouteLyricsOffsetsSheet.swift` | 新增 | 三张弹出表 | 改写 | 10 |
| `LyricsXPackage/Sources/LyricsXFoundation/AILyricsTranslationSettingsForm.swift`、`LyricsXSettings/Policies/NowPlayingApplicationListPolicy.swift`、`PlaybackRouteLyricsOffsets.swift` 及测试 | 新增 / 修改 | AI 设置表单的校验、按主机读写密钥与连接测试；允许的 App 去重与即改即存；偏移的原位编辑与多选删除 | 可测，钥匙串用内存替身 | 10 |
| `LyricsX/Settings/NowPlayingApplication.swift`、`LyricsX/Component/AITranslationService.swift`、`PlaybackRouteLyricsOffsetController.swift` | 新增 / 修改 | 从旧表文件搬出模型；钥匙串适配；偏移的批量写入 | 新表不依赖 `Preferences/` | 10 |
| `LyricsX/Preferences/SystemTranslationLanguageDownloader.swift` | 移动 | 挪到 `LyricsX/Settings/`，改成 `@Observable` 模型加 SwiftUI 视图，挂在表单外层 | 跟着翻译页 | 9 |
| `LyricsXPackage/Sources/LyricsXFoundation/LyricsTranslationSettingsPolicy.swift`、`AppleMusicTokenStatus.swift`、`LyricsXSettings/Policies/AppleMusicNameRecoveryPolicy.swift` 及测试 | 新增 | 翻译页的可用性与按钮、令牌检查到状态行的映射、名称恢复的授权与回滚 | 可测，系统版本与授权状态作为参数传入 | 9 |
| `LyricsX/Settings/LegacyPreferencePane.swift` | 删除 | 旧页全部有了新家 | 过渡结束 | 9 |
| `LyricsX/Supporting Files/Localizable.xcstrings` | 修改 | 设置文案按英文原文作键并入，搬入现有译文 | 本地化 | 11 |
| `/tmp` 下的一次性迁移脚本 | 新增，不入库 | 对象 ID → 原文 → 合并 | 本地化 | 11 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/SettingsLocalizationTests.swift` | 新增 | 设置页每条文案都有英文原文键与简繁中文；旧窗口的译文都已搬过来；快捷键标签用 Settings 措辞 | 本地化可测 | 11 |
| `LyricsX/Supporting Files/Base.lproj/Preferences.storyboard`、`mul.lproj/Preferences.xcstrings`、`LyricsX/Preferences/*`、`LyricsX/View/FontSelectTextField.swift` | 删除 | 旧窗口 | 收尾 | 12 |
| `LyricsXPackage/Sources/LyricsXSettings/SettingsBindingValues.swift`、`LegacySettingsKey.swift`（绑定部分） | 删除 / 修改 | 绑定代理层 | 0036 后续项 | 12 |
| `LyricsX/Controller/KaraokeLyricsController.swift`、`LyricsX/LyricsHUD/LyricsHUDViewController.swift`、`LyricsX/Controller/TouchBarLyricsController.swift`、`LyricsX/Utility/Observation.swift` | 修改 | 代码绑定改订阅快照 publisher | 删代理层 | 12 |
| `LyricsXPackage/Sources/LyricsXFoundation/MenuItemSwitch.swift`、`LyricsXSettings/SettingsSnapshot.swift` · `colorPublisher(for:)`、`AppDelegate.swift` | 新增 / 修改 | 状态菜单两项的勾选来自快照、点击写回设置；颜色订阅 | 取代 Main.storyboard 的两条绑定 | 12 |
| `OldSettingsWindowRemovalTests.swift`、`SettingsSubscriptionTests.swift` | 新增 | 旧窗口与绑定不再存在的守卫；原 14 处绑定都改成订阅 | 可测 | 12 |
| `LyricsX/Controller/AutoActivateWindowController.swift` | 删除 | 只有旧设置窗口用 | 收尾 | 12 |
| `CLAUDE.md` | 修改 | Preferences 一节改为 Settings；Localization 一节去掉 Crowdin / BartyCrouch | 指令随改动同步 | 13 |
| `Documentations/Internal/SettingsWindow.md` | 新增 | 实现说明：分页、页面写法、启动参数、手工检查清单 | 维护者 | 13 |
| `Documentations/Internal/SettingsStorage.md` | 修改 | 删掉「过渡期的旧设置窗口」一节 | 代理层已删 | 13 |
| `Documentations/Internal/PreferenceWindowSizing.md` | 修改 | 改成指向新说明的短指针，写明全文从 git 历史取回 | 旧窗口已删，0018、0020 还链到它 | 13 |
| `README.md`、`AGENTS.md`、`Documentations/LyricsTranslation.md`、`Glossary.md` 与几份实现说明、代码注释 | 修改 | 「Preferences > Lab > …」等旧路径改成新页名 | 文档随改动同步 | 13 |
| `Documentations/README.md`、`Documentations/Evolutions/README.md` | 修改 | 登记 | 索引 | 13 |
| UIFoundation 仓库 | 打 tag | 在含 0047 的 main 提交上打 `0.54.0` | 工具栏样式还没发版 | 14 |
| `LyricsXPackage/Package.swift`、`LyricsX.xcodeproj/project.pbxproj`（UIFoundation 包引用）、两份 `Package.resolved`（工程与父仓库 workspace） | 修改 | UIFoundation 改 `from: "0.54.0"`，只动 UIFoundation 一行 | 用上工具栏样式 | 14 |
| `LyricsXPackage/Sources/LyricsXSettings/SettingsAccess.swift` | 修改 | 读不出设置文件时挪开旧文件后调 `store.resumeSaving()` | 0.54.0 读不出存储时会暂停保存 | 14 |
| `LyricsX/Settings/Controls/*`（新增 `LyricsSavingLocationPicker`、`GlobalLyricsOffsetEditor`、`InterfaceLanguagePicker`、`DesktopLyricsFontFallbackRow`、`MenuBarKaraokeColorRow`、`ConflictCheckedShortcutRecorder`、`LyricsSourceOrderingModePicker`、`LyricsSourceListEditor`、`FilterKeywordListEditor`、`LyricsSourceTokenTextField`、`TranslationSettingsControls`、`AppleMusicSettingsControls`、`NowPlayingApplicationsButton`、`SearchLyricsPanelLayoutPicker`；`AppleMusicTokenStatusView` 从 `Pages/` 挪来） | 新增 | 从 10 页里抽出的共用控件，各自带存储时机与弹出表；经典样式才用的外观（列表的经典样式、行号列）在用到它的第 19、20 步再加 | 两种样式共用一份逻辑 | 15 |
| `LyricsX/Settings/Controls/FontPickerButton.swift` | 修改 | 加一种「只读字体框」外观（`NSTextField` 包装，右端嵌按钮） | 经典样式的字体框 | 18 |
| `LyricsX/Settings/Controls/DesktopLyricsFontPicker.swift` | 新增 | 桌面歌词字体与回退列表规则，两种样式共用 | 规则只调用一处 | 18 |
| `LyricsX/Settings/Pages/*` | 修改 | 改用共用控件，外观与行为不变 | 同上 | 15 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/SettingsTextFieldStoringTests.swift` | 修改 | 逐个控件检查存储时机，覆盖两种样式 | 存储时机随控件走 | 15 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/SharedSettingsControlsTests.swift`；`SettingsPageModelStartTests`、`GeneralSettingsPageTests`、`LabSettingsPageTests`、`TranslationSettingsPageTests`、`AppleMusicSettingsPageTests`、`AppleMusicNameRecoveryPolicyTests`、`LyricsSourceOrderingModeLegacyKeyTests` | 新增 / 修改 | 共用控件自带弹出表与存储时机的守卫；读源码的守卫改读控件所在的文件 | 控件搬了家 | 15 |
| `LyricsXPackage/Sources/LyricsXSettings/SettingsWindowStyle.swift` · `SettingsWindowStyle`、`Settings+Branches.swift` · `General.settingsWindowStyle`、`SettingsSnapshot.swift` · `settingsWindowStyleChanges` | 新增 / 修改 | 样式设置、宽容的解码、变化的 publisher | 新设置 | 16 |
| `LyricsX/Settings/SettingsPageIdentifier.swift` → `LyricsXPackage/Sources/LyricsXSettings/SettingsPageIdentifier.swift` · `SettingsPageIdentifier`、`ClassicSettingsPaneIdentifier`、`Policies/SettingsWindowPageMapping.swift` | 移动 / 新增 | 两套页 id 与双向对应 | 切换后停在对应页，可测 | 16 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/SettingsWindowStyleTests.swift`、`LegacySettingsKeyTests.swift` 等按字段数写死的测试 | 新增 / 修改 | 默认值、未知值、对应表；「迁移之后新增的字段」名单加上 `settingsWindowStyle` | 可测 | 16 |
| `LyricsX/Settings/LyricsXSettingsWindowController.swift` | 修改 | `init(style:)` 按样式选配置与页；`currentPage`；`show(page:)` 经对应表 | 两种样式 | 16 |
| `LyricsX/Component/AppDelegate.swift` | 修改 | 订阅样式变化、重建窗口；Debug 启动参数 `-LyricsXSettingsWindowStyle`，`-LyricsXOpenSettingsPage` 收两套 id | 切换即生效 | 16 |
| `LyricsX/Settings/Controls/SettingsWindowStylePicker.swift` | 新增 | 「Settings window style:」弹出菜单，两种样式的通用页都放 | 开关 | 16 |
| `LyricsX/Settings/ClassicPanes/ClassicGeneralSettingsPane.swift` | 新增 | 经典通用页（播放器盒子与两列网格） | 经典样式 | 16、17 |
| `LyricsX/Settings/ClassicPanes/ClassicDisplaySettingsPane.swift` | 新增 | 经典显示页（Karaoke / Window 子标签） | 经典样式 | 16、18 |
| `LyricsX/Settings/ClassicPanes/ClassicShortcutSettingsPane.swift`、`ClassicFilterSettingsPane.swift` | 新增 | 经典快捷键页与过滤页 | 经典样式 | 16、19 |
| `LyricsX/Settings/ClassicPanes/ClassicSourceSettingsPane.swift` | 新增 | 经典歌词源页（带表头的两列源表） | 经典样式 | 16、20 |
| `LyricsX/Settings/ClassicPanes/ClassicLabSettingsPane.swift` | 新增 | 经典实验室页（两个分组盒子、封顶滚动） | 经典样式 | 16、21 |
| `LyricsX/Settings/Controls/RadioButton.swift` | 新增 | `NSViewRepresentable` 包单选钮，6 个共用一个选中值 | 播放器盒子：`Picker` 摆不出图标在上的样子 | 17 |
| `LyricsX/Settings/ClassicSettingsPaneScrollView.swift`、`LyricsX/Settings/Controls/ButtonActionTarget.swift` | 新增 | 6 个经典页共用的滚动容器；字体框按钮与单选钮共用的 target | 小屏幕上经典页要能滚；去掉重复的类 | 自审 |
| `LyricsX/Settings/Pages/*` 的 `settingsPage`、`LyricsXPackage/Package.swift`、`project.pbxproj`、两份 `Package.resolved` | 修改 | 侧栏 10 页的图标改用 `plainSymbol:`；UIFoundation 升到 `0.55.0` | 用户要求侧栏图标像 Xcode 那样：单色线条、强调色、选中变白 | 用户验收 |
| `LyricsX/Settings/LyricsXSettingsWindowController.swift` · `SettingsWindowNotificationAction` | 修改 | 页面只响应自己所在窗口的控制器发的关窗、重开通知（页面背后的 `SettingsWindowAnchor` 取到窗口） | 样式切换后旧窗口的页不再写回过时内容 | 自审 |
| `LyricsX/Utility/Extension.swift` · `MusicPlayerName.preferredPlayerTitle` | 修改 | 播放器品牌名，两种样式的通用页共用 | 一处定义 | 17 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/SettingsWindowStyleSourceTests.swift` | 新增 | 读源码的守卫：`AppDelegate` 随样式重建窗口；两种样式显示的设置字段一样 | 接线与两套界面不走样 | 16、C3 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/Classic{General,Display,Shortcut,Filter,Source,Lab}SettingsPaneTests.swift` | 新增 | 每个经典页一份读源码的守卫：行序、共用控件与规则只有一份 | 经典页不走样 | 17–21 |
| `LyricsX/Supporting Files/Localizable.xcstrings`、`LyricsXSettingsTests/Fixtures/SettingsTranslationLocales.json` | 修改 | 经典样式独有文案与搬来的译文；冻结清单重录 | 本地化 | 22 |
| `LyricsXPackage/Tests/LyricsXSettingsTests/SettingsLocalizationTests.swift`、`Fixtures/ClassicOnlyTranslationLocales.json` | 修改 / 新增 | 扫描范围覆盖经典页与显式键；经典独有文案的旧译文冻结清单（取自旧窗口，不重录） | 本地化可测 | 22 |
| `/tmp` 下的一次性迁移脚本 | 新增，不入库 | 从 `0de42b3b` 的 `Preferences.xcstrings` 取经典样式独有文案的译文 | 本地化 | 22 |
| `Documentations/Internal/SettingsWindow.md`、`SettingsStorage.md`、`PreferenceWindowSizing.md`、`CLAUDE.md`、`AGENTS.md`、`README.md`、`Documentations/LyricsTranslation.md`、`Glossary.md`、`Documentations/README.md` | 修改 | 两种样式、经典 6 页、切换与启动参数、手工检查清单；新字段；经典样式下翻译设置在 Lab | 文档随改动同步 | 23 |

## 架构图

改了什么：

```text
before                                                  after
------                                                  -----
AppDelegate                                             AppDelegate
  PreferenceWindowController (storyboard)                 LyricsXSettingsWindowController : SettingsWindowController   (UIFoundationSettingsUI)
    PreferenceTabViewController (toolbar tabs)              SettingsRootView: sidebar (10 SettingsPage) + SettingsForm
      6 NSViewControllers + 3 AppKit sheets                   10 SwiftUI pages + 3 SwiftUI sheets  (LyricsX/Settings/)
        Cocoa Bindings values.<OldKey>                          @Setting(\.branch) = AppSettings<Settings, Value>
          SettingsBindingController ─> SettingsBindingValues  ─────────────> Settings.store (0036, unchanged)
            (0036 proxy)                         -  deleted
Main.storyboard menu items ── values.<OldKey> ──┘       Main menu / status menu items ── snapshot publisher + code write-back
Karaoke / LyricsHUD / TouchBar ── bind(_:toSetting:)    Karaoke / LyricsHUD / TouchBar ── snapshot publisher(for:)
Preferences.xcstrings (object-ID keys)          -       Localizable.xcstrings (English source keys)
```

一次设置改动怎么传开（与 0036 相同，只是入口换了）：

```text
SwiftUI control ──Binding──> AppSettings ──> Settings.store.value.<branch>.<field> = …
  └─ Settings.<branch>.didSet ─> SettingsChangeRelay ─> snapshot ─> publishers ─> desktop lyrics, menu bar, AppController …
  └─ SettingsStore auto-save ─1 s─> Settings.json
```

两种窗口样式（第 14–23 步）：

```text
AppDelegate
~ settingsWindowController                                   rebuilt when general.settingsWindowStyle changes
~   LyricsXSettingsWindowController(style:)
      .sidebar ─> SettingsConfiguration(style: .sidebar, contentWidth: 820)    10 SettingsPage   LyricsX/Settings/Pages/
+     .toolbar ─> SettingsConfiguration(style: .toolbar, contentWidth: 800)     6 SettingsPage   LyricsX/Settings/ClassicPanes/
                    (UIFoundation 0.54.0 SettingsTabViewController, page width 615)

~ Pages/*SettingsPage ───────┐
+ ClassicPanes/*SettingsPane ┼─> + Controls/ shared controls (state, rules, storing, sheets)
                             └─> @Setting(\.branch) ─> Settings.store (unchanged)

LyricsXSettings
+ SettingsWindowStyle                         .sidebar (default) | .toolbar; unknown value -> .sidebar
~ Settings.General.settingsWindowStyle
~ SettingsSnapshot.settingsWindowStyleChanges
~ SettingsPageIdentifier                      moved from the app target
+ ClassicSettingsPaneIdentifier               general, display, shortcut, filter, lab, source
+ SettingsWindowPageMapping                   page <-> pane
```

切换样式：

```text
SettingsWindowStylePicker (General page / General pane)
  └─ settings.general.settingsWindowStyle = .toolbar
       └─ settingsSnapshot.settingsWindowStyleChanges
            └─ AppDelegate.rebuildSettingsWindow(style:)               next main-queue turn
                 page = old.currentPage                                 a pane maps back to its sidebar page
                 old.close()                                            editing ends, pages store what is typed
                 settingsWindowController = LyricsXSettingsWindowController(style: .toolbar)
                 if old was visible: settingsWindowController.show(page:)   pane via SettingsWindowPageMapping
```

## 界面原型图

窗口（以「通用」页为例）：

```text
┌─ + LyricsXSettingsWindowController : SettingsWindowController ── "Settings" ─────────────────────────┐
│ ┌─ sidebar (SettingsRootView) ─┐ ┌─ [<][>] General ────────────────────────────────────────────────┐ │
│ │ + General         gearshape  │ │ + GeneralSettingsPage : View  in SettingsForm                    │ │
│ │ + Desktop Lyrics  text.word… │ │ ┌ Section "Music Player" ──────────────────────────────────────┐ │ │
│ │ + Lyrics Window   macwindow  │ │ │ Picker(.radioGroup) Auto/Music/Spotify/Vox/Audirvana/Swinsian │ │ │
│ │ + Menu Bar        menubar…   │ │ │ Toggle "Launch and quit with the player"                     │ │ │
│ │ + Shortcuts       keyboard   │ │ └───────────────────────────────────────────────────────────────┘ │ │
│ │ + Lyrics Sources  list.num…  │ │ ┌ Section "Lyrics Files" ──────────────────────────────────────┐ │ │
│ │ + Filter          line.3…    │ │ │ Picker "Save lyrics to"  [Show in Finder]                     │ │ │
│ │ + Translation     translate  │ │ │ Toggle × 3 (ignore saved / load from music file / write back) │ │ │
│ │ + Apple Music     music.note │ │ └───────────────────────────────────────────────────────────────┘ │ │
│ │ + Lab             flask      │ │ ┌ Section "Search & Display" … Section "App" … ─────────────────┐ │ │
│ └──────────────────────────────┘ └──────────────────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

层级树：

```text
+ LyricsXSettingsWindowController : SettingsWindowController        showWindow → NSApp.activate
+   SettingsRootView (UIFoundation)                                   navigator: SettingsNavigator
+     SettingsPage "general"        GeneralSettingsPage              @Setting(\.general); GeneralPageModel (language, login item)
+       Section Music Player          Picker(.radioGroup)            PreferredPlayerPolicy on change
+       Section Lyrics Files          Picker + Button "Show in Finder"; .fileImporter for "Other…"
+       Section Search & Display      Toggle × 3, Picker (Chinese conversion), TextField (global offset) + Button → .sheet PlaybackRouteLyricsOffsetsSheet
+       Section App                   Picker (language), LaunchAtLogin.Toggle, Toggle × 2
+     SettingsPage "desktopLyrics"  DesktopLyricsSettingsPage        @Setting(\.desktopLyrics); FontPickerButton; ColorPicker × 4
+     SettingsPage "lyricsWindow"   LyricsWindowSettingsPage         @Setting(\.lyricsWindow); FontPickerButton; ColorPicker × 2; Toggle × 2
+     SettingsPage "menuBar"        MenuBarSettingsPage              @Setting(\.menuBar); ColorPicker + Button "Use Accent Color" (macOS 26)
+     SettingsPage "shortcuts"      ShortcutSettingsPage             KeyboardShortcuts.Recorder × 10 + shortcutValidation
+     SettingsPage "lyricsSources"  LyricsSourcesSettingsPage        Picker (ordering), List + .onMove + Toggle per row, SecureField (Musixmatch)
+     SettingsPage "filter"         FilterSettingsPage               List of TextField, Button + / − / Reset
+     SettingsPage "translation"    TranslationSettingsPage          Picker (engine), Button "Configure…" → .sheet AITranslationSettingsSheet; SystemTranslationLanguageDownloader
+     SettingsPage "appleMusic"     AppleMusicSettingsPage           Toggle (name recovery → MusicAuthorization), SecureField, AppleMusicTokenStatusView
+     SettingsPage "lab"            LabSettingsPage                  Toggle …, Button → .sheet NowPlayingApplicationsSheet, Picker (search panel layout)
- PreferenceWindowController : AutoActivateWindowController
-   PreferenceTabViewController : NSTabViewController (toolbar)
-     6 Preference*ViewController (storyboard) + 3 AppKit sheets
```

经典样式（以「General」页为例；宽 615 pt，高随内容）：

```text
┌─ ~ LyricsXSettingsWindowController (style .toolbar) ── title: "General" ── not resizable ───┐
│  + [gearshape General] [Aa Display] [keyboard Shortcut] [≡ Filter] [flask Lab] [• Source]   │
├─────────────────────────────────────────────────────────────────────────────────────────────┤
│ + ClassicGeneralSettingsPane : View                                                          │
│ ┌ GroupBox "Preferred music player" ──────────────────────────────────────────────────────┐ │
│ │  [icon]     [icon]     [icon]     [icon]     [icon]      [icon]      Button → select   │ │
│ │ (•)Auto   ( )iTunes  ( )Spotify  ( )Vox   ( )Audirvana ( )Swinsian   radio, one value  │ │
│ └─────────────────────────────────────────────────────────────────────────────────────────┘ │
│ Grid  col 0: 200 pt trailing labels │ col 1: 354 pt controls                                 │
│                                     │ [x] Auto launch & quit with music player               │
│             Lyrics saving path:     │ [LyricsX (Default) ▾] [folder]   LyricsSavingLocationPicker │
│                                     │ [ ] Always ignore saved lyrics…  + caption             │
│                                     │ [x] Load lyrics from music file…                       │
│                                     │ [ ] Allow writing changes back…                        │
│   Language (Requires Restart):      │ [Auto ▾]                         InterfaceLanguagePicker │
│             Global offset (ms):     │ [   0   ] [Per Player & Output…]  GlobalLyricsOffsetEditor │
│ ─────────────────────────────────── Divider (2 columns) ──────────────────────────────────── │
│                                     │ [x] Strict Search + caption · [x] Strip brackets + caption │
│                                     │ [x] Prefer bilingual lyrics                            │
│        Auto Chinese conversion:     │ [No Conversion ▾]                                      │
│ ─────────────────────────────────── Divider (2 columns) ──────────────────────────────────── │
│                                     │ [ ] Launch at login · [ ] Hide Menu Bar Items · [ ] Receive beta updates │
│ +         Settings window style:    │ [Toolbar ▾]                      SettingsWindowStylePicker │
└─────────────────────────────────────────────────────────────────────────────────────────────┘
```

经典样式的「Lab」页（内容封顶 782 pt，超出滚动）：

```text
┌─ "Lab" ─────────────────────────────────────────────────────────────────────────────────────┐
│ + ClassicLabSettingsPane : View   ScrollView, max height 782                                 │
│      Here are some experimental features that may not be stable…   (centered)               │
│ Grid  col 0: 150 pt trailing │ col 1: 350 pt                                                 │
│                              │ [x] Use system wide now playing application                   │
│                              │ [Customize allows applications]    NowPlayingApplicationsButton │
│                              │ [x] furigana · [x] source kana · [x] romaji                   │
│                              │ [x] Enable Touch Bar lyrics · [Customize TouchBar]            │
│      Write lyrics to iTunes: │ [x] With translation · [ ] Convert to plain LRC · [x] Automatically │
│                              │ [x] Combine menubar icon… · [x] playback controls · [ ] hide when paused │
│                              │ [ ] Show karaoke progress… · [■■] [Use Accent Color]  MenuBarKaraokeColorRow │
│                              │ [ ] Apple Music-style window · [ ] cover boost · [ ] high-res cover │
│        Search Lyrics layout: │ [Side by Side ▾]                    SearchLyricsPanelLayoutPicker │
│           Musixmatch Lyrics: │ [Enter usertoken            ]       LyricsSourceTokenTextField │
│ ┌ GroupBox "Lyrics translation" ─ Grid 138 │ 338 ────────────────────────────────────────┐ │
│ │ Display language: [        ] · Translation: [Off ▾][Configure…] · Target language: [  ] │ │
│ │                   status text (small)  [Download…]      TranslationSettingsControls    │ │
│ └─────────────────────────────────────────────────────────────────────────────────────────┘ │
│ ┌ GroupBox "Apple Music" ─ Grid 138 │ 338 ───────────────────────────────────────────────┐ │
│ │ [ ] Recover original names via MusicKit · User Token: [   ] + AppleMusicTokenStatusView │ │
│ │ Storefront: [   ] · Lyrics Language: [   ]                AppleMusicSettingsControls   │ │
│ └─────────────────────────────────────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────────────────────────┘
```

经典样式的层级树（`·` 表示同一行里的几项）：

```text
+ LyricsXSettingsWindowController(style: .toolbar) : SettingsWindowController     configuration contentWidth 800 (page width 615)
+   SettingsTabViewController (UIFoundation, NSTabViewController .toolbar)          navigator: SettingsNavigator
+     SettingsPage "general"  ClassicGeneralSettingsPane     @Setting(\.general)
+       GroupBox  6 × (Button icon · radio)                  $general.preferredPlayerChoice
+       Grid      Toggle … · LyricsSavingLocationPicker · InterfaceLanguagePicker · GlobalLyricsOffsetEditor → .sheet PlaybackRouteLyricsOffsetsSheet
+                 Divider · Toggle × 3 + captions · Picker (Chinese conversion) · Divider · LaunchAtLogin.Toggle · Toggle × 2 · SettingsWindowStylePicker
+     SettingsPage "display"  ClassicDisplaySettingsPane     @Setting(\.desktopLyrics), @Setting(\.lyricsWindow)
+       TabView   "Karaoke": Grid Toggle × 3 · "Disable lyrics when:" Toggle × 3 · Divider · FontPickerButton(.field) · DesktopLyricsFontFallbackRow · HStack 4 × (ColorPicker · Text)
+                 "Window":  Grid FontPickerButton(.field) · ColorPicker "Text:" · ColorPicker "Highlight:"
+     SettingsPage "shortcut" ClassicShortcutSettingsPane    Grid 10 × (Text label · ConflictCheckedShortcutRecorder)
+     SettingsPage "filter"   ClassicFilterSettingsPane      @Setting(\.filter); Toggle · Text · FilterKeywordListEditor(style: .classic) (+ / − below, Reset at the bottom right)
+     SettingsPage "lab"      ClassicLabSettingsPane         ScrollView · Grid (see the wireframe) · GroupBox × 2 · SystemTranslationLanguageDownloader in the background
+     SettingsPage "source"   ClassicSourceSettingsPane      @Setting(\.lyricsSources); Picker(.radioGroup) · Text · LyricsSourceListEditor(showsPriorityColumn: true) · Toggle + caption
```

## 详细设计

### 设置项的去向

每一项设置的字段与默认值都不变；下表只列换了页的（其余在同名页里原样保留）。

| 原位置 | 设置 | 新页 |
|---|---|---|
| 显示 › 卡拉OK | 全部 | 桌面歌词 |
| 显示 › 窗口 | 全部 | 歌词窗口 |
| 实验室 | Apple Music 风格窗口、高清封面 | 歌词窗口 |
| 实验室 | 合并菜单栏图标、播放控制、暂停时隐藏、卡拉OK进度与颜色 | 菜单栏 |
| 实验室 | 封面相似加分、Musixmatch 令牌 | 歌词源 |
| 实验室 › 翻译盒子 | 全部 | 翻译 |
| 实验室 › Apple Music 盒子 | 全部 | Apple Music |
| 实验室 | 系统级正在播放、日文注音、来源假名、罗马音、Touch Bar、写入「音乐」、搜索面板布局 | 实验室（留下） |

### 主要类型

```swift
// LyricsX/Settings/LyricsXSettingsWindowController.swift
import UIFoundationSettingsUI
import LyricsXSettings

typealias Setting<Value> = AppSettings<LyricsXSettings.Settings, Value>

final class LyricsXSettingsWindowController: SettingsWindowController {
    init(navigator: SettingsNavigator? = nil)          // configuration: title "Settings", 10 pages with SettingsPageIdentifier ids
    override func showWindow(_ sender: Any?)           // super, then NSApp.activate(ignoringOtherApps: true)
    func show(page: SettingsPageIdentifier)            // navigator.navigate(to:), then showWindow
}

enum SettingsPageIdentifier: String, CaseIterable {
    case general, desktopLyrics, lyricsWindow, menuBar, shortcuts, lyricsSources, filter, translation, appleMusic, lab
}

// LyricsX/Settings/Controls/FontPickerButton.swift
struct FontPickerButton: View {
    init(fontName: Binding<String>, fontSize: Binding<Int>, onChange: ((_ oldFont: NSFont, _ newFont: NSFont) -> Void)? = nil)
}

// LyricsXPackage/Sources/LyricsXSettings/ArchivedColor+SwiftUI.swift
extension Binding where Value == ArchivedColor {
    var color: Binding<Color> { get }                  // Color(nsColor: archived.color) / ArchivedColor(NSColor(newColor))
}
extension Binding where Value == ArchivedColor? {
    func color(fallback: NSColor) -> Binding<Color>    // menu bar karaoke colour: nil shows the accent colour
}
```

### 规则（`LyricsXSettings`，有测试）

```swift
public struct PreferredPlayerAdjustments: Equatable, Sendable {
    public var disablesLaunchAndQuitWithPlayer: Bool
    public var disablesLyricsBesideTrack: Bool
}
public enum PreferredPlayerPolicy {
    public static let automaticPlayerIndex = -1
    /// Automatic (and an index no player has) disables launch-and-quit;
    /// Spotify (1), Audirvana (3), Swinsian (4) disable loading and writing back lyrics beside the track.
    public static func adjustments(forPlayerIndex playerIndex: Int) -> PreferredPlayerAdjustments
    /// Sets the index and clears what it disables; what stays enabled keeps its value.
    public static func choosePlayer(atIndex playerIndex: Int, in general: inout Settings.General)
}
public enum ShortcutConflictPolicy {
    /// The first of `names`, in page order, other than `recordingName`, already holding `shortcut`.
    public static func conflictingName<Name: Equatable, Shortcut: Equatable>(
        for shortcut: Shortcut, recordingName: Name, among names: [Name], shortcutForName: (Name) -> Shortcut?
    ) -> Name?
}
public enum FilterKeywordPolicy {
    public static func normalized(_ keywords: [String]) -> [String]   // trims, drops empty lines, keeps order and duplicates the user typed
}
public enum LanguageTagEntry: Equatable, Sendable { case blank, languageTag(String), invalid }
public enum LanguageTagPolicy {
    public static func entry(for text: String) -> LanguageTagEntry   // blank means "use the default"
    public static func normalizedLanguageTag(_ text: String) -> String?
}
public struct LyricsSavingLocationOptions: Equatable, Sendable {
    public enum Option: Hashable, Sendable { case lyricsXFolder, userFolder(URL), otherFolder }
    public let options: [Option]                 // userFolder only while the bookmark resolves
    public let selectedOption: Option            // where lyrics are actually saved
    public init(storedPopUpIndex: Int, customFolderURL: URL?)
    public static func storedPopUpIndex(for option: Option) -> Int?   // nil for otherFolder until the panel returns
}
```

快捷键冲突的判断放在规则里，`KeyboardShortcuts.Shortcut` 只在 app 侧拿来比较（规则对 `Equatable` 泛型，不让设置模块依赖 KeyboardShortcuts）。
语言标签与保存位置下标的规则在 `LyricsXFoundation` 里另有一份（`AILyricsTranslationPolicy.normalizedLanguageIdentifier`、`LyricsSavingLocation(popUpIndex:)`），
`LyricsXSettings` 不依赖它，由一致性测试把两份锁成一样。

### 启动参数

`-LyricsXOpenSettingsPage <id>`（`#if DEBUG`）：`applicationDidFinishLaunching` 末尾读 `UserDefaults.standard.string(forKey: "LyricsXOpenSettingsPage")`
（命令行参数进参数域），有值就 `settingsWindowController.show(page:)`。

### 两种窗口样式

```swift
// LyricsXPackage/Sources/LyricsXSettings/SettingsWindowStyle.swift
public enum SettingsWindowStyle: String, CaseIterable, Codable, Sendable {
    case sidebar
    case toolbar
    public init(from decoder: any Decoder) throws      // a value this build does not know reads as .sidebar
}

// Settings+Branches.swift, Settings.General
@Default(SettingsWindowStyle.sidebar)
public var settingsWindowStyle: SettingsWindowStyle

// SettingsSnapshot.swift
public var settingsWindowStyleChanges: AnyPublisher<SettingsWindowStyle, Never>   // dropFirst + removeDuplicates

// LyricsXPackage/Sources/LyricsXSettings/SettingsPageIdentifier.swift (moved from the app target)
public enum SettingsPageIdentifier: String, CaseIterable, Sendable {
    case general, desktopLyrics, lyricsWindow, menuBar, shortcuts, lyricsSources, filter, translation, appleMusic, lab
}
public enum ClassicSettingsPaneIdentifier: String, CaseIterable, Sendable {
    case general, display, shortcut, filter, lab, source           // the old window's toolbar order
}

// Policies/SettingsWindowPageMapping.swift
public enum SettingsWindowPageMapping {
    /// The classic pane that holds the page's settings.
    public static func classicPane(holding page: SettingsPageIdentifier) -> ClassicSettingsPaneIdentifier
    /// The sidebar page a classic pane opens on when the style switches back.
    public static func sidebarPage(for pane: ClassicSettingsPaneIdentifier) -> SettingsPageIdentifier
    /// A sidebar page or classic pane id, as `-LyricsXOpenSettingsPage` takes it, read as the sidebar page.
    public static func page(named identifier: String) -> SettingsPageIdentifier?
}

// LyricsX/Settings/LyricsXSettingsWindowController.swift
final class LyricsXSettingsWindowController: SettingsWindowController {
    let style: SettingsWindowStyle
    init(style: SettingsWindowStyle, navigator: SettingsNavigator? = nil)   // .toolbar: contentWidth 800, the 6 classic panes
    var currentPage: SettingsPageIdentifier { get }                         // a classic pane maps back to its sidebar page
    func show(page: SettingsPageIdentifier)                                 // .toolbar: the pane holding the page
}
```

页的对应：

| 侧栏页 | 经典页 | 经典页切回侧栏时 |
|---|---|---|
| `general` | `general` | `general` |
| `desktopLyrics`、`lyricsWindow` | `display` | `desktopLyrics` |
| `shortcuts` | `shortcut` | `shortcuts` |
| `filter` | `filter` | `filter` |
| `lyricsSources` | `source` | `lyricsSources` |
| `menuBar`、`translation`、`appleMusic`、`lab` | `lab` | `lab` |

共用控件（`LyricsX/Settings/Controls/`）。每个只画控件本身，标签由所在的排布给；文本框的存储时机（回车、失焦、`onDisappear`、
`onSettingsWindowClose`）都在控件里：

| 控件 | 装着什么 |
|---|---|
| `LyricsSavingLocationPicker` | 保存位置菜单、「其他…」的文件夹面板与书签、Finder 按钮、`BookmarkResolutionCache` |
| `GlobalLyricsOffsetEditor` | 全局偏移输入框（`GlobalLyricsOffsetField`）与「Per Player & Output…」表 |
| `InterfaceLanguagePicker` | 界面语言菜单与 `SelectedLanguage` / `AppleLanguages` 的写入 |
| `FontPickerButton(style:)` | 现有字体按钮，加 `.field` 外观（只读字体框，右端嵌按钮） |
| `DesktopLyricsFontPicker(style:)` | 桌面歌词的字体按钮或字体框，换字体时把旧字体推进回退列表（`DesktopLyricsFontFallbackPolicy`） |
| `DesktopLyricsFontFallbackRow` | 回退字体说明与移除按钮，列表为空时不显示 |
| `MenuBarKaraokeColorRow` | 卡拉OK颜色与「Use Accent Color」（`MenuBarKaraokeProgressPolicy`） |
| `ConflictCheckedShortcutRecorder` | 一个录制器加重复拦截；10 项的名字与标签放一张共用的表 |
| `LyricsSourceOrderingModePicker` | 排序模式单选，连带写旧键 `LyricsSourcePriorityEnabled` |
| `LyricsSourceListEditor(showsPriorityColumn:)` | 源列表的拖拽排序与逐行开关；经典样式带表头与行号列 |
| `FilterKeywordListEditor(style:)` | 关键词列表、+ / −、改完即存（`FilterKeywordList`）；经典样式无表头、交替底色 |
| `LyricsSourceTokenTextField` | Musixmatch 与 Apple Music 令牌框（钥匙串） |
| `TranslationSettingsControls` | 显示语言框、引擎菜单与「Configure…」表、目标语言框、状态行与「Download…」，共用 `TranslationSettingsPageModel`；下载器由所在页挂在表单或网格外层 |
| `AppleMusicSettingsControls` | 名称恢复开关（`AppleMusicNameRecoverySwitch`）、地区与歌词语言框（`AppleMusicOverrideField`） |
| `NowPlayingApplicationsButton` | 「Customize allows applications」与它的表 |
| `SearchLyricsPanelLayoutPicker` | 搜索面板布局菜单（`UserDefaults`，KVO） |
| `SettingsWindowStylePicker` | 「Settings window style:」菜单 |

切换时机：`AppDelegate` 在 `applicationDidFinishLaunching` 里订阅 `settingsWindowStyleChanges`，收到后 `DispatchQueue.main.async` 再重建——
菜单的点击还在旧窗口的事件处理里，当场关窗会在 SwiftUI 更新中途拆掉视图。Debug 的 `-LyricsXSettingsWindowStyle` 只影响启动时建的那个控制器。

### 本地化迁移脚本（一次性，`/tmp`，先给用户看）

```text
for every active entry in mul.lproj/Preferences.xcstrings (key "<objectID>.<property>"):
    source = the storyboard attribute text for objectID.property
    group entries by source; if translations of one source differ in a language -> conflict list (for the user)
for every page string (English source) used by the new pages:
    take translations from the grouped storyboard entries, else from Localizable.xcstrings' existing key, else none
write the merged entries into Localizable.xcstrings (states: translated / new), print a report: moved, conflicts, missing
```

## 影响

### 用户可见变化

- 设置窗口换成 System Settings 式样：左侧 10 个页的侧栏、右侧分组表单，有前进后退按钮（⌘[ / ⌘]）。很多项换了页，去向见详细设计；
  Lab 里的翻译、Apple Music、菜单栏设置各自有了页。
- 菜单项与窗口标题从「Preferences / 偏好设置」改为「Settings / 设置」，⌘, 与全局快捷键照旧。
- 有意的行为变化：
  - 同一组合录给两项快捷键时录制会被拒绝并说明被谁占用（以前两个动作都触发）；
  - 过滤词与允许的 App 列表改完即存（以前要关页面或点关闭）；允许的 App 列表不再收重复项；
  - 过滤页的「+」加一个空行并聚焦（以前加字面「keyword」，会立刻滤掉含这个词的歌词行）；
  - 选 Swinsian 时「从音乐文件加载歌词」在页面初次显示时也是禁用的（以前只在切换后才禁用）；
  - 首选播放器选「自动」时会注销 Helper 登录项（以前关掉了设置却没注销）；
  - 歌词保存位置选「其他…」后取消，或书签做不出来时，设置保持原样（以前界面显示默认目录、实际仍存进旧的自定义目录）；
  - 字体面板只显示字体、字号与集合三项（旧代码本意如此，但一直没生效）；
  - Apple Music 令牌框改为密码框；地区与歌词语言回车、失焦或离开页面时才存，值没变不重建歌词源；
  - 窗口位置记忆重置一次，升级后第一次打开居中；快捷键页的「显示 / 隐藏偏好设置窗口」改叫「设置窗口」。
- 文案调整后的个别说明、新的页标题与 Section 标题只有英文与简繁中文；其他语言里已有的译文照搬。
- 「通用」里多一项「Settings window style:」，可以选回工具栏样式：6 个工具栏标签，分组与排布同旧窗口，窗口高度随页变化、不可缩放。
  切换后窗口立刻按新样式重开，停在对应的页。两种样式改的是同一份设置，上面的行为变化两种样式都有。
- 工具栏样式的窗口位置单独记，第一次打开居中；它的 Lab 页超过 782 pt 时在页里滚动。

### 可发现性

页面重新分组后，原先藏在「实验室」里的翻译与 Apple Music 设置在侧栏里直接可见；没有设置项的默认值变化。
习惯旧排布的用户要知道「通用」里有样式开关：发布说明写明。

### 发布

- 不新增权限或 entitlement；app 多链接 `UIFoundationSettingsUI`（静态），发版前照常手动跑一次 CI 试运行。
- UIFoundation 要先发 0.54.0（工具栏样式）；发版前照 CLAUDE.md 的依赖顺序核对 `Package.resolved` 只动了 UIFoundation。
- 发布说明写一句「设置窗口改版，部分设置换了位置」，再按上面「有意的行为变化」挑用户会注意到的几条（快捷键重复被拒、改完即存、选「自动」注销登录项），
  加一句「在通用里可以换回旧的工具栏样式」，与 0005、0036 要写的两条放在一起。

## 落地步骤

1. **新窗口外壳，先包住旧的 6 个页**（完成） —— 改动地图步骤 1 的各行
   - 依赖：无
   - 行为：settingsWindowOpensFromMenuShortcutAndDock；settingsWindowActivatesTheApp；debugLaunchArgumentOpensAPage；eachLegacyPaneShowsInsideTheNewWindow
   - 验收：Debug 构建退出码 0；后台启动 Debug app 带 `-LyricsXOpenSettingsPage general`，peekaboo 只截设置窗口 → 看到侧栏与旧通用页
     （本机若开着同 bundle ID 的 Debug 版就改为要你看）；要你看：⌘, 与 Dock 重新打开都能打开、窗口到最前
   - 证据：`swift-xcode-build build --workspace … --configuration Debug` → 退出码 0；`LyricsXSettingsTests` → 退出码 0，59 个测试通过（两个 storyboard 的绑定守卫）；
     四条行为都在 app target 里、没有测试 seam，由构建与界面验收覆盖；产物里 zh-Hans 菜单为「设置…」、窗口标题「设置」。
     要你看：同 bundle ID 的 Debug 版在运行，没有启动截图——`-LyricsXOpenSettingsPage general` 应看到侧栏 6 页、右边旧通用页；⌘,、Dock、全局快捷键都能打开并带到最前
2. **页面规则抽进 `LyricsXSettings` 并写测试**（完成） —— 改动地图步骤 2 的各行
   - 依赖：无
   - 行为：autoPlayerClearsLaunchAndQuit；playersWithoutTrackFilesClearBesideTrackOptions（含 Swinsian）；aShortcutHeldByAnotherNameConflicts；
     filterKeywordsDropEmptyLinesAndKeepOrder；invalidLanguageTagsAreRejected；savingLocationOptionsShowTheUserFolderOnlyWithABookmark
   - 验收：`LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter LyricsXSettingsTests` → 退出码 0，上述测试名都在通过列表里
   - 证据：`swift test --filter LyricsXSettingsTests` → 退出码 0，`Test run with 82 tests … passed`（新增 23 个，六个命名测试都在通过列表里）；
     占位实现下六条行为全部失败；语言标签与保存位置另有与 `LyricsXFoundation` 逐项比对的一致性测试。
3. **过滤页**（完成） —— 步骤 3 的行
   - 依赖：步骤 1、2
   - 行为：filterKeywordEditsSaveImmediately；resetRestoresTheDefaultKeywords
   - 验收：构建退出码 0；后台截图 `-LyricsXOpenSettingsPage filter` → 开关、说明、关键词列表、三个按钮都在
   - 证据：Debug 构建 → 退出码 0；`LyricsXSettingsTests` → 退出码 0，`89 tests … passed`，两条行为测试在 `FilterKeywordListTests`（占位实现下失败）。
     要你看：同 bundle ID 的 Debug 版在运行，没有截图——过滤页的开关与说明、关键词列表、+ / − / Reset，以及表单里的列表能否选中、编辑
4. **快捷键页**（完成） —— 步骤 4 的行
   - 依赖：步骤 1、2
   - 行为：tenRecordersShowTheStoredShortcuts（app 里的视图，没有测试 seam，由截图与「要你看」覆盖）；recordingAShortcutHeldByAnotherActionIsRefused
   - 验收：构建退出码 0；后台截图 shortcuts 页 → 10 个录制器；要你看：给两项录同一组合，第二次被拒并显示原因
   - 证据：Debug 构建 → 退出码 0；`LyricsXSettingsTests` → 退出码 0，`91 tests … passed`，含 `recordingAShortcutHeldByAnotherActionIsRefused`（占位实现下失败）。
     要你看：同 bundle ID 的 Debug 版在运行，没有截图——快捷键页 10 个录制器显示已录的快捷键；给两项录同一组合，第二次被拒，提示写出占用它的那一项
5. **桌面歌词页与歌词窗口页（拆「显示」），撤掉旧的显示页**（完成） —— 步骤 5 的行
   - 依赖：步骤 1
   - 行为：colourPickersRoundTripArchivedColours；changingTheDesktopFontPushesTheOldOneToTheFallbacks；appleMusicWindowToggleIsDisabledBelowMacOS15
   - 验收：构建退出码 0；两页各一张后台截图；要你看：在字体面板里换字体、在颜色面板里改透明度，桌面歌词跟着变
   - 证据（MacBook）：`xcodebuild … CODE_SIGNING_ALLOWED=NO build` → `BUILD SUCCEEDED`；`LyricsXSettingsTests` → 退出码 0，`99 tests … passed`（颜色往返 7 例与 4 条字体回退测试占位下失败）。
     截图 desktopLyrics：侧栏 7 页、旧「显示」不在，三个开关、「字体: Optima-Regular - 24」、四个颜色；lyricsWindow 页由实现者截过。macOS 15 以下的禁用状态由自审后补的 `AppleMusicLyricsWindowSwitchPolicyTests` 覆盖，没有实机看过。
     要你看：字体面板里换字体，桌面歌词跟着变、备用字体变成旧字体；颜色面板里改透明度，效果跟着变
6. **歌词源页，撤掉旧的歌词源页**（完成） —— 步骤 6 的行
   - 依赖：步骤 1
   - 行为：dragReorderIsOnlyAvailableInModesUsingSourceOrder；togglingASourceRebuildsTheLyricsManager；orderingModeStillWritesTheLegacyKey
   - 验收：构建退出码 0；后台截图；要你看：拖动排序、切换排序模式后拖动被禁用
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`swift test --filter 'LyricsXFoundationTests|LyricsXSettingsTests'` → 退出码 0，`343 tests … passed`，三条行为测试占位下失败。
     截图 lyricsSources：侧栏 7 页，三个排序单选、拖拽说明、6 个歌词源各带序号与勾选框；两个加分开关与 Musixmatch 令牌框在首屏以下，辅助功能树里都在。
     要你看：拖动行能排序；切到「仅按匹配分数排序」后拖不动；「优先按歌词源顺序」下自家歌词加分变灰；粘贴 Musixmatch 令牌回车后存下
7. **通用页，撤掉旧的通用页**（完成） —— 步骤 7 的行
   - 依赖：步骤 2
   - 行为：choosingAPlayerAppliesPreferredPlayerPolicy；otherFolderStoresASecurityScopedBookmark；languageChoiceWritesAppleLanguages；loginItemFollowsLaunchAndQuit
   - 验收：构建退出码 0；后台截图；要你看：选 Spotify 时两项变灰并被清掉，「其他…」选文件夹后显示在菜单里
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests` → 退出码 0，`107 tests … passed`，四条行为测试占位下失败。
     截图 general：侧栏 7 页，首选播放器 6 个单选各带图标、跟随播放器启动和退出、歌词文件保存地址菜单与文件夹按钮；其余两组在辅助功能树里都在。
     要你看：选 Spotify 时两项变灰并被关掉；「其他…」选文件夹后出现在菜单里并选中，取消则不变
8. **菜单栏页与实验室页**（完成） —— 步骤 8 的行
   - 依赖：步骤 1
   - 行为：karaokeProgressRowIsDisabledBelowMacOS26；useAccentColorClearsTheCustomColour；searchPanelLayoutStillWritesUserDefaults
   - 验收：构建退出码 0；两页后台截图
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`swift test --filter 'LyricsXSettingsTests|LyricsSearchPanelLayoutTests'` → 退出码 0（117 + 5 个通过，菜单栏规则的新测试占位下失败）；`searchPanelLayoutStillWritesUserDefaults` 由自审后补的 `LabSettingsPageTests` 覆盖。
     截图 menuBar：三个开关与卡拉OK进度，进度关时颜色行与「使用强调色」变灰；lab：说明、系统正在播放与允许的 App、注音与假名、罗马音、触控栏、写入 iTunes，搜索面板布局在辅助功能树里。
     要你看：两个按钮弹出的 AppKit 表能打开；颜色面板开着时点「使用强调色」回到强调色并保持
9. **翻译页与 Apple Music 页，撤掉旧的实验室页**（完成） —— 步骤 9 的行
   - 依赖：步骤 8
   - 行为：systemTranslationIsDisabledBelowMacOS26；downloaderStaysInTheViewTree（源码守卫 `theDownloaderStaysInTheTranslationPagesViewTree`，自审后补）；tokenStatusFollowsTheTokenCheck；nameRecoveryRollsBackWhenMusicKitIsDenied
   - 验收：构建退出码 0；两页后台截图；要你看：系统翻译缺语言时「下载…」弹出系统下载框；粘贴令牌后状态行变化
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests` 等 → 退出码 0（120 + 20 个通过，新测试占位下失败）；打开翻译页时日志「The System Translation language downloader is in the page's view tree.」。
     截图 translation：侧栏 10 页、旧实验室页已撤，显示语言、引擎、「配置…」、目标语言；appleMusic：名称恢复、令牌框、状态行、地区与歌词语言。
     要你看：「下载…」弹出系统下载框；粘贴令牌后状态行变化并出现「再次检查」；名称恢复被拒时开关退回；「配置…」与「保存并测试」

C1. **检查点：10 页都是 SwiftUI，旧的视图控制器不再被引用**（完成） —— 依赖：步骤 3–9
   - 验收：`rg 'LegacyPreferencePane\(' LyricsX` → 0 处；10 页各截一张图；要你看：逐页对照升级前的值
   - 证据（MacBook）：`rg 'LegacyPreferencePane\(' LyricsX` → 0 处；`LyricsXFoundationTests|LyricsXSettingsTests` → 退出码 0（353 + 120 个通过）；Debug 构建 `BUILD SUCCEEDED`。
     10 页逐一以 `-LyricsXOpenSettingsPage` 启动截图，侧栏 10 页、每页内容齐全、简体中文；窗口默认 820×452，快捷键与过滤页要滚动。
     要你看：在你自己的设置上逐页对照升级前的值

10. **三张弹出表改 SwiftUI**（完成） —— 步骤 10 的行
   - 依赖：C1
   - 行为：aiSettingsSaveAndTestRunsTheConnectionTest；apiKeyIsStoredPerEndpointHost；nowPlayingAppListSavesOnEachChange；routeOffsetsEditInPlace
   - 验收：构建退出码 0；要你看：三张表各打开一次、改一项、关闭后再打开仍在
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXFoundationTests|LyricsXSettingsTests` → 退出码 0（362 + 123 个通过，新测试占位下失败）；`presentLegacySheet` 已无引用。
     要你看：AI 设置换主机后密钥框清空、非 HTTPS 报错、「保存并测试」后翻译页报结果；允许的 App 增删即存；偏移表改一行留在原位、改成 0 消失、多选删除
11. **本地化迁移**（完成） —— 步骤 11 的行
   - 依赖：步骤 10
   - 行为：everySettingsStringHasAnEnglishSourceKey；existingTranslationsCarryOver（第 12 步删掉旧目录后改为 carriedOverTranslationsStayInTheCatalog）；theSettingsWindowShortcutLabelSaysSettings（「Show / Hide preferences window:」改为 Settings 措辞，其他语言沿用原译文，与菜单项一样）
   - 验收：脚本与冲突清单先给用户看，用户同意后再跑；跑完的报告 → 搬入条数、冲突、缺失；以中文运行截图一页（`-AppleLanguages '(zh-Hans)'`）
   - 证据：用户批准后运行，`--write` 前的报告：14 种语言各补 81 条共 1134 条，冲突 7 处全部有裁决，0 处留空；写入后逐项核对只新增译文、没有改动已有译文。
     MacBook：`LyricsXFoundationTests|LyricsXSettingsTests` → 退出码 0（362 + 126 个），`existingTranslationsCarryOver` 写入前缺 1134 条、写入后通过；Debug 构建 `BUILD SUCCEEDED`。
     截图：MacBook 本身是简体中文（C1 的 10 张）；另以 `-AppleLanguages '(ja)'` 打开快捷键页，搬过来的日语标签都在，只有新页标题是英文
12. **删旧窗口与绑定代理层**（完成） —— 步骤 12 的行
   - 依赖：步骤 11
   - 行为：noStoryboardOrViewControllerOfTheOldWindowRemains；statusMenuTogglesFollowTheModel；karaokeAndLyricsWindowStyleFollowTheModel
   - 验收：构建与 `LyricsXSettingsTests` 退出码 0；`rg 'SettingsBindingValues|bind\(.*toSetting:|Preferences.storyboard' LyricsX LyricsXPackage` → 0 处；
     要你看：状态菜单两个勾选、桌面歌词颜色与字体、歌词窗口字体随设置变化
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（111 + 362 个，守卫与接线测试在旧代码上失败）；`rg 'SettingsBindingValues|bind\(.*toSetting:|Preferences.storyboard' LyricsX LyricsXPackage` → 0 处。
     截图 shortcuts：窗口 820×502，10 个录制器不用滚动。
     要你看：状态菜单两个勾选跟着设置与快捷键变、点击能切换；桌面歌词颜色、字体、竖排、注音、可拖动，歌词窗口字体与颜色跟着设置变
13. **文档**（完成） —— 步骤 13 的行
   - 依赖：步骤 12
   - 行为：claudeMdDescribesTheSettingsWindow；implementationNoteListsTheManualChecks
   - 验收：文档里提到的类型、文件、启动参数都能在代码里找到（`rg` 逐个核对）
   - 证据：新实现说明与 CLAUDE.md、AGENTS.md、Documentations 改动行里的 229 个反引号名字逐个 `rg`：都在代码里，或是文件名、测试文件、有意提到的外部名称；
     顺带改正 CLAUDE.md 旧有的一处错名（`AITranslationService` 是文件不是类型）。`SettingsWindow.md` 的手工检查清单 25 条，取自各步的「要你看」

C2. **检查点：整体**（完成） —— 依赖：步骤 12、13
   - 验收：Debug 与 Release 构建、`LyricsXSettingsTests` 退出码 0；10 页截图；要你看：实现说明里的手工检查清单逐项过一遍
   - 证据（MacBook，`CODE_SIGNING_ALLOWED=NO`）：Debug 与 Release 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（111 + 362 个）。
     10 页逐一启动截图：窗口 820×502，各页内容齐全、简体中文，过滤页一屏放下。
     要你看：`Documentations/Internal/SettingsWindow.md` 的 25 条手工检查

以下为经典样式（工具栏）的步骤。构建、测试与截图照前面各步在 MacBook 上做。旧窗口的对照：1.10.0 正式版（`com.JH.LyricsX`，
与 Debug 版的设置互不影响）没有打开指定设置页的启动参数，切页要点击，所以只截得到它的 General 页——启动后再 `open` 一次，
`applicationShouldHandleReopen` 会打开偏好设置窗口；其余 5 页对照前期调研的逐控件清单与 `0de42b3b` 的 storyboard，并列进「要你看」。

14. **UIFoundation 发 0.54.0，依赖跟上**（完成） —— 步骤 14 的行
   - 依赖：无
   - 行为：settingsConfigurationTakesTheToolbarStyle（能编译即证明）；searchPanelToolbarsStillWork（0.54.0 改了工具栏自动保存）
   - 验收：UIFoundation 在含 0047 的 main 提交上打 `0.54.0` 并推送（照它自己的发版规矩）；两份 `Package.resolved` 的 diff 只有 UIFoundation 一行；
     Debug 构建与 `LyricsXSettingsTests|LyricsXFoundationTests` 退出码 0；`ToolbarSearchFieldProbes` 通过
   - 证据（MacBook）：UIFoundation `0.54.0` 已推送；工程、父仓库 workspace 两份 `Package.resolved` 只动 UIFoundation 两行，`-resolvePackageDependencies` 后不变；Debug 构建 `BUILD SUCCEEDED`；
     `LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（153 + 362 个），`ToolbarSearchFieldProbes` → 退出码 0。`anUnreadableFileIsMovedAsideAndTheOldValuesMigrated` 只升依赖时变红，补 `resumeSaving()` 后通过；
     `SettingsConfiguration(style: .toolbar)` 在 MacBook 上 `swiftc -typecheck` 通过（换成不存在的样式名时报错），长期由第 16 步的使用覆盖
15. **共用控件抽出来，侧栏样式不变**（完成，截图对比待补） —— 步骤 15 的行
   - 依赖：步骤 14
   - 行为：sidebarPagesLookAsBefore；textFieldControlsStoreWhenEditingEnds（守卫改为逐个控件，旧写法下删掉任一时机会变红）；
     sharedControlsOwnTheirSheets
   - 验收：10 页以 `-LyricsXOpenSettingsPage` 截图，与第 15 步之前的截图逐张对比没有差别；`LyricsXSettingsTests` 退出码 0
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（155 + 362 个）；新守卫在旧代码上 4 个全红，
     逐个删掉控件的存储时机（回车、离开、关窗、焦点）守卫都变红。10 页前后截图对比没做：MacBook 锁屏；改动前后的构建已存在 MacBook 的
     `/tmp/claude-0006/step15-before/`、`step15-after/`，解锁后补。要你看：侧栏 10 页与改动前一样
16. **样式设置与切换，经典样式先放 6 个空壳页**（完成，截图待补） —— 步骤 16 的行
   - 依赖：步骤 15
   - 行为：settingsWindowStyleDefaultsToSidebar；aFileWithoutTheStyleReadsAsSidebar；anUnknownStyleReadsAsSidebar；
     everySidebarPageHasAClassicPane；everyClassicPaneLeadsBackToASidebarPage；aPaneMappedBackAndForthStaysTheSame；
     appDelegateRebuildsTheSettingsWindowWhenTheStyleChanges；debugLaunchArgumentPicksTheStyle
   - 验收：`LyricsXSettingsTests` 退出码 0、上述测试在通过列表里；`-LyricsXSettingsWindowStyle toolbar -LyricsXOpenSettingsPage display` 截图 →
     工具栏 6 个标签、标题「Display」、Display 选中；临时日志确认经典样式切页时页面的 `onAppear` / `onDisappear` 各在什么时候跑（结论写进实测结果，
     必要时按「两种窗口样式」一节改用 navigator 驱动）；要你看：在通用页切换样式，窗口按新样式重开并停在通用页
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（167 + 362 个），读源码守卫与字段数测试在旧代码上变红；
     经典样式启动 `display` 的日志：标题 Display、选中 display；临时定时器切页与写样式（测完已删）→ 切页跑 `onDisappear` / `onAppear`，改样式后旧窗口撤下、新窗口停在 shortcuts。
     MacBook 锁屏没截图，构建存在 `/tmp/claude-0006/step16-after/`。要你看：工具栏 6 个标签、中文下 Display 图标是「Aa」、在通用页切换样式
17. **经典通用页**（完成，截图待补） —— 步骤 17 的行
   - 依赖：步骤 16
   - 行为：classicGeneralPaneShowsTheOldLayout；choosingAPlayerIconSelectsItsRadioButton
   - 验收：构建退出码 0；经典 general 页与 1.10.0 的 General 页同语言截图并排，分组、行序、文字一致；要你看：点播放器图标选中对应单选钮
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（168 + 362 个），`choosingAPlayerIconSelectsItsRadioButton`（读源码守卫）实现前变红；
     经典 general 页以英文后台启动，窗口宽与侧栏样式同比例（锁屏下量到的尺寸都是实际的约 0.9 倍），日志无约束冲突。MacBook 锁屏没截图，构建在 `/tmp/claude-0006/step17-after/`。
     要你看：与 1.10.0 的 General 页并排——盒子里图标在上、单选钮在下，行序、两条分隔线、三段说明；点图标选中单选钮，选 Auto 后「Auto launch & quit」变灰并关掉
18. **经典显示页**（完成，截图待补） —— 步骤 18 的行
   - 依赖：步骤 16
   - 行为：classicDisplayPaneHasKaraokeAndWindowTabs；fontFieldOpensTheFontPanel
   - 验收：构建退出码 0；两个子标签各截一张，对照旧窗口的清单；要你看：字体框打开字体面板、换字体后桌面歌词跟着变
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（172 + 362 个），两条行为测试与两条一致性守卫实现前变红；
     经典 display 页以英文后台启动，标题 Display、日志无约束冲突。MacBook 锁屏没截图，构建在 `/tmp/claude-0006/step18-after/`。
     要你看：Karaoke 与 Window 两个子标签的排布；字体框的按钮打开字体面板，换字体后桌面歌词跟着变、旧字体进 Font Fallback 行
19. **经典快捷键页与过滤页**（完成，截图待补） —— 步骤 19 的行
   - 依赖：步骤 16
   - 行为：classicShortcutPaneListsTenRecorders；classicFilterPaneEditsTheSameKeywords
   - 验收：构建退出码 0；两页各截一张，对照旧窗口的清单；要你看：快捷键重复照样被拒，过滤词在一种样式里改、另一种样式里看到
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（174 + 362 个），两条读源码守卫实现前变红；
     两页以英文后台启动，标题 Shortcut、Filter，按锁屏 0.9 倍换算内容高约 376 / 406（旧窗口 376 / 408），日志无约束冲突。构建在 `/tmp/claude-0006/step19-after/`。
     要你看：快捷键页 10 行与重复被拒；过滤页的说明、无表头交替底色列表、+ / − 与 Reset 的位置；一种样式里改过滤词，另一种样式里看到
20. **经典歌词源页**（完成，截图待补） —— 步骤 20 的行
   - 依赖：步骤 16
   - 行为：classicSourcePaneShowsPriorityNumbers；dragIsDisabledOutsideSourceOrderModes
   - 验收：构建退出码 0；截图对照旧窗口的清单；要你看：拖拽排序、切排序模式后行号变灰且拖不动
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（177 + 362 个），三条读源码守卫实现前变红；
     以英文后台启动 source 页，标题 Source，按锁屏 0.9 倍换算内容高约 413（旧窗口 408），日志无约束冲突。构建在 `/tmp/claude-0006/step20-after/`。
     要你看：表头 Priority / Source 与下面两列对齐、行号与交替底色；换排序模式后行号变灰且拖不动、开关仍能点；侧栏歌词源页外观不变
21. **经典实验室页**（完成，截图待补） —— 步骤 21 的行
   - 依赖：步骤 16
   - 行为：classicLabPaneScrollsPastTheCap；translationDownloaderIsMountedOnTheClassicLabPane
   - 验收：构建退出码 0；顶部与滚到底各截一张，对照旧窗口的清单；日志里有下载器挂上的那一条；
     要你看：「Download…」弹系统下载框，令牌状态行与「Check Again」，「Configure…」表
   - 证据（MacBook）：Debug 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（182 + 362 个），四条经典 Lab 守卫实现前变红；
     以英文后台启动 lab 页，日志（`log stream --level debug`）有「The System Translation language downloader is in the page's view tree.」，窗口高在 782 封顶处。构建在 `/tmp/claude-0006/step21-after/`。
     要你看：顶部说明与行序、卡拉OK颜色行的缩进、滚到底的两个盒子；「Download…」弹系统下载框、令牌状态行与「Check Again」、「Configure…」表

C3. **检查点：经典样式 6 页齐了**（完成，截图待补） —— 依赖：步骤 17–21
   - 验收：`bothStylesShowTheSameSettings` 守卫通过；6 页英文与简体中文各截一张；要你看：两种样式下改同一项，另一种样式里看到的值一致
   - 证据（MacBook）：`bothStylesShowTheSameSettings` → 通过（经典 Lab 页还是空壳时它报出 Lab 的那些项、变红）；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（182 + 362 个）；
     6 页都以英文后台启动过，标题对、日志无约束冲突。MacBook 14:02 仍锁屏，6 页截图未做。要你看：两种样式下改同一项，另一种样式里看到的值一致

22. **经典样式的本地化**（完成，截图待补） —— 步骤 22 的行
   - 依赖：C3
   - 行为：everyClassicPaneStringHasAnEnglishSourceKey（`SettingsLocalizationTests` 读 `ClassicPanes/` 与 `Controls/`）；
     classicOnlyStringsCarryTheOldTranslations
   - 验收：脚本与报告先给用户看，同意后再跑；报告 → 搬入条数、冲突、缺失；冻结清单重录后读 fixture 的 diff，只有新增的行；
     以日语打开经典 Display 与 Source 页截图（经典独有的文案在这两页）
   - 证据：用户看过并批准后运行脚本：dry-run 报 5 个键 × 14 种语言共 70 条、冲突 14 处（目录原样保留）、11 个键无旧译文，`--write` 后目录只增不删；
     冻结清单重录 +108 行、0 删除，另冻结 `ClassicOnlyTranslationLocales.json`。MacBook：`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（185 + 362 个），Debug 构建成功，
     产物 `ja.lproj` 里 Display=表示、Shortcut=ショートカット、`classicSettings.lyricsSource`=取得元。锁屏没截图，构建在 `/tmp/claude-0006/step22-after/`。要你看：以日语打开经典 Display 与 Source 页
23. **文档**（完成） —— 步骤 23 的行
   - 依赖：步骤 22
   - 行为：settingsWindowNoteDescribesBothStyles；manualChecklistCoversTheClassicStyle
   - 验收：文档里提到的类型、文件、启动参数逐个 `rg` 能在代码里找到
   - 证据：文档改动行里的 234 个反引号名字逐个 `rg` / `find`：208 个直接命中代码，其余 26 个是测试名、命名模式、提交号或有意提到的外部名称，都已核对；
     `SettingsWindow.md` 手工检查清单加「两种样式」4 条、「经典样式」12 条

C4. **检查点：两种样式整体**（完成，截图待补） —— 依赖：步骤 22、23
   - 验收：Debug 与 Release 构建、`LyricsXSettingsTests|LyricsXFoundationTests` 退出码 0；两种样式各页截图；
     要你看：`SettingsWindow.md` 手工检查清单里经典样式的几条
   - 证据（MacBook，`CODE_SIGNING_ALLOWED=NO`）：Debug 与 Release 构建 `BUILD SUCCEEDED`；`LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（185 + 362 个）。
     行为名与测试名不同的：`settingsConfigurationTakesTheToolbarStyle` 由第 16 步的实际使用与构建覆盖；`searchPanelToolbarsStillWork` 是 `ToolbarSearchFieldProbes`；
     `sidebarPagesLookAsBefore` 只能截图，待补；文档的两条由第 23 步的名字核对覆盖。MacBook 锁屏，两种样式的截图都待补

## 实测结果

- 构建与测试都在 MacBook Pro（M2 Pro，macOS 27.2.1，Xcode 27.2）上跑，用户要求不在常用那台上测；构建不签名（`CODE_SIGNING_ALLOWED=NO`）。
- 最终代码上：Debug 与 Release 构建 `BUILD SUCCEEDED`；`swift test --filter 'LyricsXFoundationTests|LyricsXSettingsTests'` 退出码 0，`LyricsXSettingsTests` 153 个、`LyricsXFoundationTests` 362 个全部通过（开工前分别是 59 个与 343 个）。
- 10 页以 `-LyricsXOpenSettingsPage` 逐一启动截图（C2）：窗口 820×502，各页内容齐全；另以日语启动看过快捷键页，搬过来的译文生效。
- 本地化迁移：14 种语言各补 81 条共 1134 条，已有译文一条没改。
- 改动规模：约 130 个文件，Swift 新增约 6300 行，删掉旧窗口约 3900 行 Swift 与 2 万行 storyboard 和字符串目录。
- 整体自审 3 轮（每轮 app 侧与包和文档各一位审查者）：第 1 轮 9 条（修 8 条，1 条后来推翻改修），第 2 轮 14 条全修，第 3 轮 14 条修 11 条、不修 1 条、基线问题 1 条记后续项、1 条由主会话改提案；第 3 轮的修复没有再审。
- 没做的：界面交互（点击、输入、拖拽、系统面板与弹出框）都要人手，见 `Documentations/Internal/SettingsWindow.md` 的手工检查清单；macOS 15 以下的禁用状态只有规则测试，没在旧系统上看过。
- 以上是第 1–13 步（侧栏样式）的结果。2026-12-16 在公司那台的 Debug 与 1.10.0 正式版两份真实配置上重跑 `realDefaults` 探针（MacBook）：
  搬走的 9 个与 16 个键全部 0 不一致。
- 经典样式（第 14–23 步），最终代码上（MacBook Pro M2 Pro，macOS 27.2.1，Xcode 27.2，`CODE_SIGNING_ALLOWED=NO`）：Debug 与 Release 构建 `BUILD SUCCEEDED`，
  只有第三方包 TouchBarHelper 的 4 条旧警告；`LyricsXSettingsTests` 190 个、`LyricsXFoundationTests` 362 个全部通过（开工前 153 与 362）。
- 经典样式窗口：6 页都以英文后台启动过，标题与选中页对、日志无约束冲突；锁屏下读到的窗口尺寸约为实际的 0.9 倍（侧栏 739 对 820），
  经典页宽 615，内容高换算后 Display 约 463、Shortcut 约 376、Filter 约 406、Source 约 413（旧窗口 486 / 376 / 408 / 408），Lab 停在 782 封顶处。
  套上滚动容器前后 6 页窗口高度不变。经典样式切页时 `onDisappear` / `onAppear` 照常触发；样式切换后新窗口停在对应页。
- 间距照旧窗口复原后（用户看过后要求），英文内容高：通用 833（旧 782，加新增的样式行 36 应为 818，多出的 15 是 SwiftUI `GroupBox` 比 `NSBox` 高）、
  显示约 383（旧 398，SwiftUI 的标签页外框与复选框更矮）、快捷键 376（旧 376）、过滤约 410（旧 408）、歌词源约 413（旧 408）；实验室内容 1115，在 782 处封顶滚动。
  `LyricsXSettingsTests` 191 个、`LyricsXFoundationTests` 362 个通过，Debug 构建成功。
- 收尾时的最终验证（侧栏改用 `plainSymbol:`、UIFoundation 0.55.0 之后的最终代码，MacBook，`CODE_SIGNING_ALLOWED=NO`）：Release 与 Debug 构建 `BUILD SUCCEEDED`，
  `LyricsXSettingsTests|LyricsXFoundationTests` → 退出码 0（191 + 362 个）。界面由用户在本机看过两种样式后收尾；截图因 MacBook 锁屏一直没做。
- 本地化：70 条旧窗口译文搬进目录（5 个键 × 14 种语言），只增不删；经典 Source 页的显式键译文取自旧窗口。
- 整体自审 3 轮（每轮 app 侧与包和文档各一位审查者）：第 1 轮 10 条（修 5 条、不修 3 条、1 条疑似误报后在第 2 轮改判为修、1 条截图待补），
  第 2 轮 10 条（修 8 条、1 条已裁决条目复审后仍不修、1 条截图待补），第 3 轮 app 侧 clean、包与文档 6 条（文档与注释 4 条已改、1 条不修、网页版重新生成）。
  第 3 轮的文档与注释改动没有再审。
- 没做的：MacBook 从 12:19 起一直锁屏，所有截图（侧栏 10 页改动前后对比、经典 6 页、与 1.10.0 的 General 页并排、日语 Display 与 Source 页）
  都没做；锁屏下 SwiftUI 不建 AppKit 视图，「关窗时存下正在编辑的文字」「页面只收自己窗口的通知」也没能在运行时确认，只有读源码的守卫。
  各步构建都留在 MacBook 的 `/tmp/claude-0006/step<N>-after/`，解锁后可补。

## 后续项

- **通用页播放器名「iTunes」改叫「Music」**：要新英文文案，会丢掉其他语言的译文，等有译者时一起改。
- **只剩测试在用的两个类型**：`StatusMessageRowView`（`LyricsXFoundation`）与 `SecureColorUnarchiveTransformer` 在旧设置窗口删掉后没有 app 用处，连同测试删除或另找用途。
- **带地区的界面语言名**：`InterfaceLanguagePolicy.displayName(for:)` 与旧页一样把连字符后的部分当文字代码，以后加 `pt-BR` 这类本地化时菜单会显示标识符；旧页在这里会强制解包崩溃，现在只是退回标识符。
- **其他语言的新文案**：新页标题、Section 标题与改写过的说明只有简繁中文，等有译者再补。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-08-11 | Created as Draft | 起因：用户要求把设置页迁到 SwiftUI，参照 RuntimeViewer 的设计模型。 |
| 2026-08-11 | 最低系统提到 macOS 14 | 用户在三个选项（保持 12 / 提到 13 / 提到 14）中选 14。理由：只有 14 才同时拿到 `Form(.grouped)`、`LabeledContent`、`NavigationSplitView` 与 `@Observable`，写法与 RuntimeViewer 完全一致。代价是放弃 macOS 12/13 用户；实测确认 Sparkle 的 `minimumSystemVersion` 由 xcconfig 自动派生，老用户会停在最后一个兼容版本而非收到装不上的更新。 |
| 2026-08-11 | 逐页迁移，两套并存 | 用户在「逐页迁」与「一次性全换」中选前者。据此把终态的 `NavigationSplitView` 推迟到第 8 步 —— 它无法在增量中途成立，因为 `NavigationSplitView` 托管不了 AppKit 标签页。 |
| 2026-08-11 | 存储不跟随 RuntimeViewer 换成 JSON | RuntimeViewer 把设置存成 Application Support 里的 `settings.json`。LyricsX 不能照抄：偏好要跨主 app、非沙盒的 LyricsXHelper、沙盒的 LyricsXWidget 三个进程共享（`Global.swift:27-42` 已注释说明为何必须用两个不同的 suite），且迁移期间 SwiftUI 页与 Cocoa Bindings 页必须读写同一份数据。改为保留 `UserDefaults`，只照搬模型层的形状（`@Observable` + `@AppSettings`）。 |
| 2026-08-11 | 本地化必须自建，不能照抄 | RuntimeViewer 的设置界面**零本地化**（全项目无字符串目录），而 LyricsX 有 16 种语言约 2100 条译文。实测 152 个按对象 ID 的键对应 102 个源字符串，42 组重复可自动合并、4 组译文冲突需人工裁决。另注意 SPM target 里的 `LocalizedStringKey` 解析的是 `Bundle.module`，字符串目录必须随 target 走。 |
| 2026-08-11 | 不引入 swift-dependencies / MetaCodable / SwiftUIIntrospect | RuntimeViewer 用它们分别解决 DI 纪律、JSON 前向兼容、锁死侧边栏。LyricsX 不存 JSON、已有单例约定、可折叠侧边栏可接受，三个依赖都不划算。 |
| 2026-12-14 | 存储改为 UIFoundation 的 `PersistentSettings`，推翻 2026-08-11 「存储留在 `UserDefaults`」的决定 | 用户决定接入 UIFoundation 的设置层（模型与设置窗口），设置页用 SwiftUI。当初的跨进程理由已不成立：小组件只从 App Group 读 `WidgetDataStore` 的数据快照（外加一个调试用的补偿时长），不读任何用户设置；Helper 读的 `launchAndQuitWithPlayer`、`preferredPlayerIndex`、`launchHelperTime` 一直是 `AppDelegate` 主动写进 `sharedDefaults` 的，换了存储照样能写。设置迁移拆成三份提案依次落地：0005 换快捷键库 → 另起一份提案把存储换成 `PersistentSettings` → 本提案按 UIFoundation 的 `SettingsWindowController` 重写界面。本提案正文（自建 `LyricsXSettingsUI`、存储留在 `UserDefaults`、不引入 swift-dependencies / MetaCodable）待存储提案定稿后整体修订。 |
| 2026-12-15 | 正文按 0036 与 UIFoundation 0.53.1 的设置窗口整体重写 | 存储（0036）已落地，swift-dependencies 与 MetaCodable 已随它引入；最低系统已是 14；窗口改用 UIFoundation 的 `SettingsWindowController`，不再自建设置界面模块，也不再推迟侧栏——新窗口第一步就先包住旧页，逐页替换。按完整档走：两轮澄清提问后重写。 |
| 2026-12-15 | 可选工序：用了带验收、独立方案对比、做小实验 | 逐页改界面、步骤多，能用 Debug 启动参数后台截图；完整档推荐独立方案对比；颜色与字体能否用纯 SwiftUI 控件决定显示页的写法。 |
| 2026-12-15 | 小实验：颜色经 SwiftUI 无损、字体面板能由 SwiftUI 驱动 | 显示页用 `ColorPicker` 与 SwiftUI 按钮，不包 AppKit 控件。 |
| 2026-12-15 | 独立方案对比：差异 9 处，问用户 2 处、查证吸收 5 处、两版都没把握记为风险 2 处 | 问用户的是分页与弹出表；吸收的是文案进 `Localizable.xcstrings` 不另开表、Swinsian 不一致一并修、窗口位置记忆重置、`LaunchAtLogin.Toggle`、本地化统计要重跑；风险是表单里的拖拽排序、下载器嵌进表单后能否弹出。菜单与标题改叫 Settings 两版一致。 |
| 2026-12-15 | 重新分成 10 页 | 用户定的。否掉了独立方案的「沿用 6 页、实验室分 Section」：实验室已有 6 块、要滚动，侧栏放得下更多页；代价是老用户要重新找位置、改了措辞的文案只有简繁中文。 |
| 2026-12-15 | 三张弹出表一起改写成 SwiftUI | 用户定的。否掉了「保留 AppKit、只从 SwiftUI 页弹出」：那样设置里仍留约 1240 行 AppKit 界面，以后还要再迁一次。 |
| 2026-12-15 | 页面放 app target，规则抽进 `LyricsXSettings` 测试；迁移期间用 `NSViewControllerRepresentable` 包旧页，只在功能分支上存在 | 页面依赖大量 app 服务；视图没有自动化测试，规则有；中间每一步都能用。 |
| 2026-12-15 | 风险：表单里的拖拽排序、下载器嵌进表单 | 两项都要真的点才能验证，实现时验收；拖拽在表单里不行就把歌词源列表换成独立的 `List` 或包 AppKit 表格，下载器不弹就改为在翻译页外层挂载。 |
| 2026-12-15 | 可选工序（实现）：每步交给 subagent、照提案跑验收并写证据 | 13 步加 2 个检查点，一个会话装不下；每步都有现成的验收命令，界面能用 Debug 启动参数后台截图。 |
| 2026-12-15 | Accepted | 用户批准，开始实现；功能分支 `feature/swiftui-settings`，从 develop 切出。 |
| 2026-12-15 | 步骤 1：旧页借用将来接手它的新页 id（旧「显示」用 `desktopLyrics`），侧栏照最终顺序排 | 启动参数从第一步起就用最终 id；第 8 步新的 `lab` 页加进来时，旧实验室页要换一个临时 id，免得撞。 |
| 2026-12-15 | 步骤 1：菜单动作改名 `showSettings(_:)`、`toggleSettings(_:)`，快捷键名 `.togglePreferences` 不变 | 快捷键名就是它的存储键，改名会丢掉用户录好的快捷键。 |
| 2026-12-15 | 步骤 1：内容宽度暂定 820 pt | 旧页最宽 615 pt 加 185 pt 侧栏；新页全部替换后再定。 |
| 2026-12-15 | 步骤 1：菜单标题只改英文与简繁中文，其他语言保留原来「偏好设置」的译文 | 照非目标，不给其他语言补新译文；旧译文意思仍对。 |
| 2026-12-15 | 步骤 2：旧页不改为调用新规则 | 旧页在第 7、9 步删除；首选播放器规则在那之前暂时有两份，Swinsian 的不一致由第 7 步的新页修掉。 |
| 2026-12-15 | 步骤 2：`ShortcutConflictPolicy` 改用有序名称数组加取值闭包，约束放宽为 `Equatable` | 同一组合被两项占着时结果确定（按页面顺序报第一个）。 |
| 2026-12-15 | 步骤 2：语言标签与保存位置下标的规则在 `LyricsXSettings` 里各留一份，用一致性测试锁成与 `LyricsXFoundation` 一样 | 设置模块不依赖 `LyricsXFoundation`；照 `theEngineRuleMatchesLyricsTranslationEnginePolicy` 的先例。 |
| 2026-12-15 | 步骤 2：保存位置选「其他…」时不立即写下标，等文件夹面板返回 | 旧页选中即由绑定写入下标 3，取消后界面显示默认目录、模型仍是 3，歌词实际存进旧的自定义目录；新页不再有这个不一致。 |
| 2026-12-15 | 步骤 3：编辑中的关键词行做成包里的值类型 `FilterKeywordList` | 改完即存要求每改一次都写回，又不能把正在填的空行、刚敲的空格吞掉；把这套规则放进包里才能测。 |
| 2026-12-15 | 步骤 3：「+」加空行并聚焦，不再加字面「keyword」 | 旧页加的「keyword」会立刻滤掉含它的歌词行；空行不写入，敲了字才存。 |
| 2026-12-15 | 步骤 3：新增「Add Keyword」「Remove Keyword」两条文案（无障碍名称与悬停提示），其余沿用旧英文 | 只补简繁中文。 |
| 2026-12-15 | 步骤 4：拒绝提示引用占用者的标签，去掉标签结尾的冒号；这段映射放进 `ShortcutConflictPolicy` 测试 | 标签沿用旧英文（带冒号）以保住译文。 |
| 2026-12-15 | 步骤 4：「Show / Hide preferences window:」这一步不改措辞，改名放到第 11 步 | 现在改英文会丢掉其他语言的译文；第 11 步搬译文时改成 Settings 措辞，其他语言沿用原译文，与第 1 步的菜单项一致。 |
| 2026-12-15 | 步骤 5：颜色转换与回退字体规则放进 `LyricsXSettings`（因此它 import SwiftUI，不重新导出） | 放在包里才有测试；回退判断照搬旧代码：字体名不同，或旧字体有 family 且 family 不同，上限 1。 |
| 2026-12-15 | 步骤 5：带透明度的颜色照旧：桌面歌词的背景与阴影、歌词窗口的文字与高亮；「Hightlight:」改为「Highlight:」 | 与旧 storyboard 和 `AlphaColorWell` 一致；拼写修正算改了措辞的文案。 |
| 2026-12-15 | 验证改到 MacBook 上做 | 用户要求不在本机测：构建、包测试、启动截图都在 MacBook 的同路径克隆里跑（`CODE_SIGNING_ALLOWED=NO`），未提交的改动经 `wip/swiftui-settings-step<N>` 临时分支同步；第 5 步的实现者在这之前已在本机截过图。 |
| 2026-12-15 | 步骤 6：源列表用表单里独立的 bordered `List`，不直接在 `SettingsForm` 的行上 `.onMove` | 实测设置表单在辅助功能树里只是滚动区，没有表格拖拽可接；与过滤页的列表一致。提案记的风险据此落地。 |
| 2026-12-15 | 步骤 6：开关歌词源后的重建改由 `AppController` 订阅 `lyricsSourceSwitchChanges` | 页面只写模型，旧页里直接调用重建的耦合去掉；排序不触发重建，排名每次比较时读顺序。 |
| 2026-12-15 | 步骤 6：Musixmatch 令牌框的页面模型 `LyricsSourceTokenField`（回车、失焦、离开页面时存，值变了才写钥匙串并重建） | 第 9 步的 Apple Music 令牌复用它。 |
| 2026-12-15 | MacBook 到 GitHub 的 SSH 不通时，MacBook 改用匿名 HTTPS 取代码（命令行去掉 SSH 改写，不改任何配置） | 公开仓库读不需要凭据；网络设置不动。第 6 步的实现者曾经 SSH 直接把几 KB 的快照推到 MacBook 的检出。 |
| 2026-12-15 | 步骤 7：Helper 登录项跟着设置本身注册或注销，由 `AppDelegate` 订阅快照 | 旧页选「自动」时关掉了设置却没注销登录项；最低系统 14，去掉 macOS 13 以下的分支。 |
| 2026-12-15 | 步骤 7：「按播放器和输出设备…」暂时把旧的 AppKit 偏移表作为设置窗口的 sheet 弹出（`showPlaybackRouteLyricsOffsets()`） | 第 10 步只换这一个函数。 |
| 2026-12-15 | 步骤 7：「其他…」用 `.fileImporter` 选文件夹，书签做不出来时设置不变；界面语言查不到名字时显示标识符，不再强制解包 | 旧页在书签失败时仍选中该文件夹却没存书签。 |
| 2026-12-15 | 步骤 7：播放器名照旧显示「iTunes」，第一个 Section 标题沿用「Preferred music player」 | 改英文会丢掉其他语言的译文；把 iTunes 改叫 Music 留作后续项。 |
| 2026-12-15 | 步骤 8：旧实验室页临时用 `translation` 的 id，第 9 步撤掉；过渡期侧栏有两个「实验室」 | 照第 1 步「借将来接手者的 id」。 |
| 2026-12-15 | 步骤 8：仍是 AppKit 的表经 `LyricsXSettingsWindowController.presentLegacySheet(_:)` 弹出，通用页与实验室页共用 | 第 10 步改写成 SwiftUI 时一起删。 |
| 2026-12-15 | 步骤 8：没有自定义卡拉OK颜色时，取色器写回的若仍是强调色就不存 | 颜色面板的回写不把动态强调色固定成一个具体颜色。 |
| 2026-12-15 | 步骤 8：「Write lyrics to iTunes:」的简体译文两处不一（半角 / 全角冒号），留给第 11 步裁决 | 现在两页共用快捷键页那一条。 |
| 2026-12-15 | 步骤 9：下载器直接挂在表单外（`SettingsForm` 的 `.background`），改成纯 SwiftUI | 分组表单的行只在屏幕上时才创建；提案记的退路直接采用。 |
| 2026-12-15 | 步骤 9：`LegacyPreferencePane` 在这一步删掉，不等第 12 步 | 没有旧页可包后它会产生「never executed」警告。 |
| 2026-12-15 | 步骤 9：Apple Music 令牌改用 `SecureField`；地区与歌词语言回车、失焦、离开页面时存，值变了才重建；名称恢复等授权期间又关掉时丢弃迟到的结果 | 旧代码每次都重建，且有这个竞态。 |
| 2026-12-15 | C1：窗口内容宽度保持 820 pt，最小内容高度在第 12 步调大，并改掉「旧页换掉后再定」的注释 | 10 页截图里 820 宽合适；默认 452 高让快捷键与过滤页一打开就要滚动。 |
| 2026-12-15 | 步骤 10：旧的三个 AppKit 表文件留到第 12 步删 | 旧通用页与旧实验室页还在编译并引用它们。 |
| 2026-12-15 | 步骤 10：AI 设置的三项一次写回、校验红字放在底部按钮旁；偏移多选删除一次写入；「添加当前播放」照旧不设超时 | 与旧行为一致或更稳；超时不在本提案范围。 |
| 2026-12-15 | 步骤 11：迁移脚本经用户批准后运行；「Write lyrics to iTunes:」的阿拉伯、德、法、荷、葡语用旧快捷键页的译文 | 用户定的：更贴近原意，和已定的简体译文同源。「Font:」的葡语取真正翻译过的那条。 |
| 2026-12-15 | 步骤 11：改名映射还带上旧窗口标题「Preferences」→「Settings」与「Hightlight:」→「Highlight:」；快捷键标签改为「Show / Hide settings window:」 | 意思没变的改名保住其他语言的旧译文，与第 1 步的菜单项一致。 |
| 2026-12-15 | 步骤 12：最小内容高度 450 pt，`contentWidth: 820` 的注释写明理由 | 快捷键页实测要 449 pt，过滤页 427 pt。 |
| 2026-12-15 | 步骤 12：状态菜单两项由 `MenuItemSwitch`（放 `LyricsXFoundation`）按 storyboard 已有的 tag 找到，勾选来自快照、点击写回设置 | Main.storyboard 不再绑定任何设置。 |
| 2026-12-15 | 步骤 12：`StatusMessageRowView`、`SecureColorUnarchiveTransformer` 只剩各自的测试，这一步不删 | 记为后续项。 |
| 2026-12-15 | 步骤 12：`LegacySettingsKey` 只留迁移与比对要用的部分；`existingTranslationsCarryOver` 改为 `carriedOverTranslationsStayInTheCatalog` | 旧目录已删，测试改为核对新目录里的译文仍在。 |
| 2026-12-15 | 步骤 13：旧尺寸说明 `PreferenceWindowSizing.md` 改成短指针，不删 | 0018 与 0020 链到它，提案不改。术语表不加新词：代码没有引入项目自造的术语。 |
| 2026-12-15 | 步骤 13：历史记录不改（`docs/superpowers/`、其他提案、`ReleaseNotes/`、`ReviewDecisions.md`、`Reviews/CodebaseAudits/`） | 它们记的是当时的状态。 |
| 2026-12-15 | 自审第 1 轮：两位审查者分看 app 侧与包和文档；修了缺测试的两条行为、只测抄本的接线（改为读源码的守卫）、真实数据探针丢掉的 `load` 路径、缩写命名、过时的注释与文档，以及本分支留下的无用声明 | `carriedOverTranslationsStayInTheCatalog` 只守数量，登记为不修。 |
| 2026-12-15 | 自审第 2 轮：书签只在存的数据变了时解析；全局偏移与各文本框在关窗时也提交（`onSettingsWindowClose`）；页面模型的构造器不做事、页面出现时才启动；名称恢复开关显示存着的设置；删掉旧窗口留下的图片资源与无人用的「Lyrics translation」文案；译文测试改为逐键核对冻结清单 | 推翻第 1 轮「只守数量」的不修裁决：Crowdin 已于 2026-06 删除，只核对语言在不在不会冻结译文。 |
| 2026-12-15 | 提案「影响 › 用户可见变化」补全有意的行为变化 | 原先只列四处，实际还有六处，见该节。 |
| 2026-12-15 | 自审第 3 轮：页面只解析保存目录、不续期书签；窗口再次显示时重查 Apple Music 令牌（`onSettingsWindowReopen`）；过滤页接上关窗提交；窗口开着表时快捷键只把它带到最前（`SettingsWindowToggle`）；关窗时取消 AI 连接测试；源码守卫统一去注释读源码、查属性默认值、按字段配对 | 录制冻结清单时整份重生成登记为不修；界面语言名取法与基线相同，记为后续项。 |
| 2026-12-15 | 实现完成，待用户看过后收尾 | 功能分支已推送，并在本地合进 LyricsX 的 develop（不推送）；文档同步见第 13 步与三轮自审的修复。 |
| 2026-12-16 | 加经典样式：「通用」里可选回旧窗口的工具栏样式，旧的 6 页用 SwiftUI 重建；新增第 14–23 步与 C3、C4，回到实现 | 用户要求保留旧窗口的样式、由用户自己选；UIFoundation 0047 已支持工具栏样式。按用户要求加进本提案，没有另起一份（批准后扩大范围本应另起），落地步骤因此超过 20 个。 |
| 2026-12-16 | 经典样式的取舍：默认仍是侧栏；切换即重建窗口；两种样式共用规则、控件与弹出表，只是排布不同；不带回旧窗口的行为 | 新样式是本提案的方向，经典样式给习惯旧排布的人；UIFoundation 的样式只在构造时读一次；逻辑只留一份，免得两种样式的行为分叉。 |
| 2026-12-16 | 经典页用 `Grid` 而不用 `Form(.columns)` | 旧窗口两列的列宽是定死的（200 + 354 等），`Form(.columns)` 定不了列宽。 |
| 2026-12-16 | 用户批准加经典样式的修订，从第 14 步接着实现 | 状态仍是 In Progress，功能分支不变。 |
| 2026-12-16 | 可选工序（经典样式）：每步交给 subagent、照提案跑验收并写证据；UIFoundation 0.54.0 现在就发 | 8 步加 2 个检查点，一个会话装不下；经典页能和 1.10.0 的旧窗口截图对照。现在发版，LyricsX 直接依赖 `from: "0.54.0"`，不用临时钉提交再改回。 |
| 2026-12-16 | 旧窗口的对照截图只做 General 页，其余 5 页对照清单并列进「要你看」 | 1.10.0 没有打开指定设置页的启动参数，切页要点击，而本次不做交互式界面操作。 |
| 2026-12-16 | 第 14 步：`SettingsAccess.load` 读不出设置文件时，挪开旧文件后调 `store.resumeSaving()` | UIFoundation 0.54.0 读不出存储时会暂停保存，不恢复就再也不写盘；0036 的注释与 `SettingsStorage.md` 早已写明越过 0.53.1 要补这一句。 |
| 2026-12-16 | 共用控件在第 15 步只按侧栏样式的外观抽出；字体框、过滤词列表与源列表的经典外观挪到用到它们的第 18–20 步 | 第 15 步的验收是侧栏样式截图不变，没人用的外观在这一步验不到。 |
| 2026-12-16 | 第 15 步：多抽一个 `LyricsSourceOrderingModePicker`；`AppleMusicTokenStatusView` 挪进 `Controls/`；文本框只许写在 `Controls/` 里，页面不再有 `storePendingEdits()` | 排序模式要连带写旧键，属于带规则的控件；文本框都在控件里，存储时机的守卫才能逐个控件检查。 |
| 2026-12-16 | 第 15 步的截图对比推迟到 MacBook 解锁后补，先接着做后面的步骤 | MacBook 锁屏，截不了图；代码与测试已通过，改动前后的构建都留着。 |
| 2026-12-16 | 第 16 步：经典样式切页时页面的 `onDisappear` / `onAppear` 照常触发，存文字不改由 navigator 驱动；加 `SettingsWindowPageMapping.page(named:)` 给启动参数解析两种 id | 实测见提议方案「两种窗口样式」。 |
| 2026-12-16 | 第 16 步：`SettingsWindowStyle` 留着自定义解码 | MetaCodable 的 `@Default` 在字段上已把解码失败退回默认，类型自己的解码让它在别处解码也不抛错。 |
| 2026-12-16 | 第 17 步：播放器单选钮用 `RadioButton`（AppKit 单选钮的 SwiftUI 包装） | `Picker(.radioGroup)` 摆不出图标在单选钮上方的样子。 |
| 2026-12-16 | 第 18 步：换字体时推回退列表的规则收进共用的 `DesktopLyricsFontPicker`；「Karaoke」「Window」的译文照旧窗口目录取（简体「逐行」与繁体「卡拉OK」不一致，照搬） | 规则只调用一处；第 22 步搬旧译文时不冲突。 |
| 2026-12-16 | 第 19 步：过滤页说明用侧栏页已有的整句键，一个 `Text`；Reset 留在 `FilterKeywordListEditor` 里，经典外观把它放到右下角 | 旧 storyboard 里就是一句话；清空选中等逻辑只留一份。 |
| 2026-12-16 | 第 20 步：经典源表的表头手画在 `List` 上方，不用 SwiftUI `Table` | `Table` 的行拖拽只能走 `dropDestination`，会和侧栏的 `onMove` 分成两条拖拽路径。 |
| 2026-12-16 | 第 21 步：经典 Lab 页只在自己是选中的标签时随窗口再打开重查令牌 | 经典样式保留切走的页，不这样的话切走的 Lab 页在每次重开窗口时都会查一次网络。 |
| 2026-12-16 | 第 22 步：「Shortcut」的外语译文照搬旧窗口，中文保留「快捷键」 | 用户决定：与老用户以前看到的一样，个别语言译成「文件快捷方式」的意思，以后有译者再改。 |
| 2026-12-16 | 第 22 步：经典 Source 页的标题与表头另用显式键 `classicSettings.lyricsSource`，显示旧窗口的「歌词源」 | 用户决定：照旧窗口、意思更清楚；代价是这两处不以英文原文作键，`SettingsLocalizationTests` 核对显式键的英文值等于 `defaultValue`。 |
| 2026-12-16 | 自审第 1 轮（app 侧、包与文档各一位）：补经典通用页的行序守卫 `classicGeneralPaneShowsTheOldLayout`、经典字体框的辅助功能标签；删掉经典 Lab 页多余的 `isOnScreen`（取代第 21 步「只在自己是选中的标签时重查令牌」的做法）；改动地图补漏列的文件；三条不修登记进 `ReviewDecisions.md` | 切走的页本来就收不到重开通知（修饰符随页面出现与消失订阅、退订）。 |
| 2026-12-16 | 自审第 2 轮：页面只收自己所在窗口的关窗、重开通知；6 个经典页都套 `ClassicSettingsPaneScrollView`；加守卫锁住经典窗口的配置与图标；删掉没人用的 `@Loggable`，合并两个一样的 target 类；改正文档里与代码不符的几处；重新裁决「读不出设置文件时恢复保存」，仍不修 | 第 1 轮「旧页收到新窗口通知」的疑似误报裁决被两位审查者推翻；UIFoundation 只在 `Form` 时由页面自己滚，经典页是 `Grid`。 |
| 2026-12-16 | 自审第 3 轮（最后一轮）：app 侧 clean；包与文档只剩文档与注释——0036 那条后续项注明已由本提案完成、决策日志注明取代第 21 步的做法、对应表的注释改成与代码一致；滚动容器守卫放行 `fixedSize` 一条登记为不修 | 这一轮的改动只有文档与注释，按规则不开第 4 轮。 |
| 2026-12-16 | 经典样式实现完成，待用户看过后收尾 | 截图与几项运行时检查因 MacBook 锁屏未做，列在实测结果里；文档同步见第 23 步与三轮自审。 |
| 2026-12-16 | 经典页的纵向间距改为照旧窗口：网格的行高、行距与行内边距、各块之间的距离与页边距都取自旧 storyboard 与旧代码，写成有出处注释的常量 | 用户看过后说其余都对，只是各行挤在一起；原先按 SwiftUI 默认间距，内容高度比旧窗口矮了约 90 pt（General）。 |
| 2026-12-16 | 侧栏 10 页的图标从带底色的 `symbol:` 改成 `plainSymbol:`，UIFoundation 升到 `0.55.0` | 用户要求像 Xcode 的设置窗口；为此 UIFoundation 让不传颜色的 `plainSymbol` 交给系统侧栏着色（它的提案 draft-sidebar-plain-symbol-tint），发了 0.55.0。 |
| 2026-12-16 | Implemented | 用户看过两种样式后收尾：功能分支合进 develop 并推送。配套文档是实现说明 `Documentations/Internal/SettingsWindow.md`（已写两种样式与手工检查清单），不另写使用指南；术语表不加新词——「经典样式」只是设置窗口的一种排布，实现说明里已说清。 |
