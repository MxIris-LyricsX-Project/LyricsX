# 设置窗口

> 配套提案见 [0006 设置界面迁移到 SwiftUI](../Evolutions/0006-swiftui-settings.md)。
> 本文记录**实际落地的实现**、与提案的差异，以及已知降级和改完窗口后要手工检查的地方。面向维护者。
> 设置存在哪里、怎么迁移，见[设置的存储](SettingsStorage.md)。

## 背景与目标

设置窗口是 UIFoundation 0.55.0 的 `SettingsWindowController`（`UIFoundationSettingsUI`），有两种样式，由「通用」页的
「Settings window style:」选：

- **侧栏样式**（`.sidebar`，默认）：左边 10 个页的侧栏，右边分组表单，有前进后退按钮（⌘[ / ⌘]）。
- **经典样式**（`.toolbar`）：旧窗口的 6 个工具栏标签，旧的分组、行序与文字，用 SwiftUI 重建，给习惯旧排布的人。

每页是一个 SwiftUI 视图，经 `@Setting` 直接读写 [0036](../Evolutions/0036-settings-persistent-storage.md) 的设置模型；
3 张弹出表也是 SwiftUI。两种样式改的是同一份设置，规则、带状态的控件与弹出表都只有一份，只是排布不同。
原来的 AppKit storyboard 窗口、它的视图控制器和 0036 为它留的 Cocoa Bindings 代理层都已删除，`OldSettingsWindowRemovalTests` 防止它们回来。

窗口用法与契约（配置项、页面导航、位置记忆、工具栏样式）以 UIFoundation 仓库 0.55.0 的 `Documentations/SettingsWindow.md` 为准，
这里只写 LyricsX 自己的部分。

## 结构

```
LyricsX/Settings/
├── LyricsXSettingsWindowController.swift   # the window in either style: init(style:), makeSidebarPages() / makeClassicPanes(), show(page:), currentPage, toggle(), onSettingsWindowClose / onSettingsWindowReopen; typealias Setting
├── SystemTranslationLanguageDownloader.swift  # System Translation's download prompt (macOS 26), kept in the Translation page's and the classic Lab pane's tree
├── NowPlayingApplication.swift             # an app's name and icon, for the two sheets that list apps
├── ClassicSettingsPaneScrollView.swift     # the vertical scroll view every classic pane is laid out in
├── Pages/                                  # the sidebar style: one SwiftUI view per page
├── ClassicPanes/                           # the classic toolbar style: Classic<Name>SettingsPane, one per old tab
├── Sheets/                                 # AITranslationSettingsSheet, NowPlayingApplicationsSheet, PlaybackRouteLyricsOffsetsSheet
└── Controls/                               # the shared controls both styles lay out (table below)
```

页 id 与两种样式之间的对应在包里（`LyricsXPackage/Sources/LyricsSettings/`），有测试：

- `SettingsPageIdentifier`：侧栏 10 页的 id，按侧栏顺序。
- `ClassicSettingsPaneIdentifier`：经典 6 页的 id，按旧窗口的工具栏顺序。
- `Policies/SettingsWindowPageMapping`：`classicPane(holding:)`（侧栏页的设置在哪个经典页）、`sidebarPage(for:)`（经典页切回侧栏时停在哪页）、
  `page(named:)`（把任一种 id 读成侧栏页，给启动参数用）。
- `SettingsWindowStyle`：样式设置 `general.settingsWindowStyle` 的类型，不认识的值读成 `.sidebar`。

带状态、带规则、要按时机存储或会弹出表的控件放在 `Controls/`，与排布无关，两种样式都用它们，页面只负责排布：

| 控件 | 装着什么 |
|---|---|
| `FontPickerButton(style:)` | 字体与系统字体面板的接线；`.button` 是「字体名 - 字号」按钮（侧栏），`.field(accessibilityLabel:)` 是只读字体框、右端嵌按钮（经典），VoiceOver 读调用方传的标签（经典 Display 页两处都传「Font:」） |
| `DesktopLyricsFontPicker(style:)` | 桌面歌词的字体，换字体时把旧字体推进回退列表（`DesktopLyricsFontFallbackPolicy`） |
| `DesktopLyricsFontFallbackRow` | 回退字体说明与移除按钮，列表为空时不显示 |
| `LyricsSavingLocationPicker` | 保存位置菜单、「Other…」的文件夹面板与书签、Finder 按钮、`BookmarkResolutionCache` |
| `LyricsSavingPathText` | 保存目录的完整路径，默认目录也写出来；单行、可选中，太长时中间省略、全文在提示里。它只有文字那么宽，靠哪边由排布定：侧栏放在 `LabeledContent` 下面、靠右（放进去的话，长路径会让这一行把菜单挤到标签下方），经典样式单独占网格的一行 |
| `GlobalLyricsOffsetEditor(style:)` | 全局偏移输入框（`GlobalLyricsOffsetField`）与按播放器/输出设备偏移表；`.grouped` 拆为两行（圆角边框输入框配 ±100 ms 步进器，下一行放「Configure…」入口），`.classic` 为经典单行 |
| `InterfaceLanguagePicker` | 界面语言菜单与 `SelectedLanguage` / `AppleLanguages` 的写入 |
| `MenuBarKaraokeColorRow` | 卡拉OK颜色与「Use Accent Color」（`MenuBarKaraokeProgressPolicy`），标签随取色器一起变灰 |
| `ConflictCheckedShortcutRecorder` | 一个录制器加重复拦截；10 项的名字与标签是 `SettingsShortcutActions.all` |
| `LyricsSourceOrderingModePicker` | 三个排序模式单选钮，连带写旧的 `LyricsSourcePriorityEnabled` |
| `LyricsSourceListEditor(showsPriorityColumn:)` | 源列表的拖拽排序与逐行开关；经典样式带表头与行号列 |
| `FilterKeywordListEditor(style:)` | 关键词列表、+ / − / Reset、改完即存（`FilterKeywordList`）；`.classic` 无表头、+ / − 贴在列表下沿、Reset 在右下角 |
| `LyricsSourceTokenTextField` | Musixmatch 与 Apple Music 令牌框（钥匙串，`LyricsSourceTokenField`） |
| `TranslationSettingsControls` | `DisplayLanguageField`、`EnginePicker`（含「Configure…」表）、`TargetLanguageField`、`StatusRow`，共用 `TranslationSettingsPageModel` |
| `AppleMusicSettingsControls` | `NameRecoveryToggle`（`AppleMusicNameRecoverySwitch`）、`OverrideTextField`（地区与歌词语言，`AppleMusicOverrideField`） |
| `AppleMusicTokenStatusView` | 令牌框下面的状态行，数据来自排布持有的 `AppleMusicSettingsPageModel` |
| `NowPlayingApplicationsButton` | 「Customize allows applications」与它的表 |
| `SearchLyricsPanelLayoutPicker` | 搜索面板布局菜单（`SearchLyricsPanelLayoutChoice`，`UserDefaults`，KVO） |
| `SettingsWindowStylePicker` | 「Settings window style:」菜单，只写设置 |
| `RadioButton` | AppKit 单选钮的 SwiftUI 包装，共用一个选中值的几个算一组；经典通用页的播放器盒子用 |
| `ButtonActionTarget` | 包装 AppKit 按钮的视图（`RadioButton`、经典字体框右端的按钮）共用的 target：作为 coordinator，`updateNSView` 里换上最新的动作 |

控件只画控件本身，行的标签由排布给：要标签的控件像 SwiftUI 的 `Picker`、`TextField` 一样收一个 `label` 闭包
（`InterfaceLanguagePicker { Text("Language (Requires Restart):") }`），侧栏样式照原样显示，经典样式把标签放在左列、给控件加 `.labelsHidden()`；
其余的由排布包一层 `LabeledContent` 或放进网格的一行。只绑一个字段的开关与菜单不抽，各排布各写一行。

`LyricsX/` 是文件系统同步的文件夹，新文件不用改 `project.pbxproj`。

页面背后的规则在包里，有测试：

- `LyricsXPackage/Sources/LyricsSettings/Policies/`：`PreferredPlayerPolicy`、`ShortcutConflictPolicy`、`FilterKeywordPolicy`、
  `FilterKeywordList`、`LanguageTagPolicy`、`LyricsSavingLocationOptions`、`InterfaceLanguagePolicy`、`DesktopLyricsFontFallbackPolicy`、
  `MenuBarKaraokeProgressPolicy`、`AppleMusicLyricsWindowSwitchPolicy`、`AppleMusicNameRecoveryPolicy` 与 `AppleMusicNameRecoverySwitch`、
  `NowPlayingApplicationListPolicy`、`BookmarkResolutionCache`、`SettingsWindowToggle`、`SettingsWindowPageMapping`；颜色绑定在
  `ArchivedColor+SwiftUI.swift`，保存目录书签的解析在 `LyricsCustomSavingDirectory.swift`。
- `LyricsPolicies` / `LyricsTranslation` / `LyricsUI` 里要用到它们自己类型的几个：`LyricsSourceList`、`AppleMusicTokenStatus`（`LyricsPolicies`），
  `LyricsTranslationSettingsPolicy`、`AILyricsTranslationSettingsForm`（`LyricsTranslation`），以及状态菜单两个勾选用的 `MenuItemSwitch`（`LyricsUI`）。

## 侧栏样式的十个页

侧栏顺序就是 `SettingsPageIdentifier` 的顺序。id 不随语言变，`-LyricsXOpenSettingsPage` 认它。

| id | 页（英文 / 中文） | 视图 | 内容 |
|---|---|---|---|
| `general` | General / 通用 | `GeneralSettingsPage` | 首选播放器、跟随播放器启动退出、歌词保存位置、从音乐文件加载与写回、忽略已存歌词、搜索选项、简繁转换、全局偏移与「Per Player & Output…」表、界面语言、开机启动、隐藏菜单栏项、beta 更新、设置窗口样式 |
| `desktopLyrics` | Desktop Lyrics / 桌面歌词 | `DesktopLyricsSettingsPage` | 单行、竖排、字体与回退字体、四个颜色、可拖动、何时隐藏 |
| `lyricsWindow` | Lyrics Window / 歌词窗口 | `LyricsWindowSettingsPage` | 字体、文字色、高亮色、Apple Music 风格窗口（macOS 15）、高清封面 |
| `menuBar` | Menu Bar / 菜单栏 | `MenuBarSettingsPage` | 合并图标、播放控制、暂停时隐藏、卡拉OK进度与颜色（macOS 26） |
| `shortcuts` | Shortcuts / 快捷键 | `ShortcutSettingsPage` | 10 个 `KeyboardShortcuts.Recorder`，拒绝已被别的动作占用的组合 |
| `lyricsSources` | Lyrics Sources / 歌词源 | `LyricsSourcesSettingsPage` | 排序模式、源列表（拖拽排序、逐个开关）、自家源加分、封面相似加分、Musixmatch 令牌 |
| `filter` | Filter / 歌词过滤 | `FilterSettingsPage` | 开关、关键词列表（改完即存）、+ / − / Reset |
| `translation` | Translation / 翻译 | `TranslationSettingsPage` | 显示语言、引擎与「Configure…」表、目标语言、状态行与「Download…」 |
| `appleMusic` | Apple Music | `AppleMusicSettingsPage` | 名称恢复（MusicKit 授权）、令牌与状态行、地区、歌词语言 |
| `lab` | Lab / 实验室 | `LabSettingsPage` | 系统级正在播放与允许的 App 表、日文注音与假名、罗马音、Touch Bar、写入「音乐」、搜索面板布局 |

## 经典样式的六个页

工具栏顺序就是 `ClassicSettingsPaneIdentifier` 的顺序，与旧窗口一样。页、分组、行的次序与文字照旧窗口；纵向间距——行高、行距、
各块之间的距离、页边距——也照旧窗口的 storyboard 与 `PreferenceLabViewController` 复原，数字写成各页的具名常量，注释注明出自哪个
`NSGridView` 或哪条约束。通用页的网格行各有旧行高，用 `classicGridRowHeight(_:yPlacement:)` 给（贴在 `GridRow` 上即作用于每个格子，
内容比旧行高时行跟着变高）。控件本身的尺寸按 SwiftUI 的默认，不追求与 storyboard 像素一致。

英文界面的内容高（macOS 27.2，窗口高减去标题栏与工具栏）：通用 833（旧 782，多出的 36 是旧窗口没有的「Settings window style:」一行，
另 15 是 SwiftUI `GroupBox` 的标签与边框比 `NSBox` 高）、显示约 383（旧 398：SwiftUI 的标签页外框矮 6，Karaoke 页里的控件合计矮约 9）、
快捷键 376（旧 376）、过滤 410（旧 408）、歌词源 413（旧 408：单选组与两段小字比旧控件高）；实验室超过 782 时在页里滚动。
通用页量完之后又多了两行，各占 26 pt（20 的行高加 6 的行距）：写回「音乐」内嵌歌词偏移的开关，和保存位置下面的完整路径；按行高推算是 885，没有重新量。
屏幕可见高减 100 pt 放不下页高时，页同样在窗口里滚动（测试用的 MacBook 上上限约 739，通用页在那里会滚）。

| id | 页（英文 / 中文） | 视图 | 内容 | 装着哪些侧栏页的设置 |
|---|---|---|---|---|
| `general` | General / 通用 | `ClassicGeneralSettingsPane` | 播放器盒子（6 列图标在上、单选钮在下）、保存与读取歌词、界面语言、全局偏移；搜索选项与简繁转换；开机启动、隐藏菜单栏项、beta 更新、设置窗口样式 | `general` |
| `display` | Display / 显示 | `ClassicDisplaySettingsPane` | 子标签 Karaoke（三个排布开关、「Disable lyrics when:」三项、字体框与回退、四个颜色井横排）与 Window（字体框、文字色、高亮色） | `desktopLyrics`、`lyricsWindow` |
| `shortcut` | Shortcut / 快捷键 | `ClassicShortcutSettingsPane` | 10 行右对齐标签加录制器 | `shortcuts` |
| `filter` | Filter / 歌词过滤 | `ClassicFilterSettingsPane` | 开关与说明、无表头的关键词列表、+ / −、Reset | `filter` |
| `lab` | Lab / 实验室 | `ClassicLabSettingsPane` | 顶部说明；系统级正在播放、日文注音、Touch Bar、写入「音乐」、菜单栏、Apple Music 风格窗口、高清封面、封面相似加分、搜索面板布局、Musixmatch 令牌；「Lyrics translation」与「Apple Music」两个盒子 | `menuBar`、`translation`、`appleMusic`、`lab`，以及歌词窗口页与歌词源页里旧窗口放在 Lab 的几项 |
| `source` | Source / 歌词源 | `ClassicSourceSettingsPane` | 排序模式与说明、带 Priority / Source 表头的源表（行号列、逐行开关）、自家源加分与说明 | `lyricsSources`（封面相似加分与 Musixmatch 令牌在经典 Lab 页，旧窗口就放在那里） |

工具栏图标沿用旧的 6 个符号；Display 的 `textformat` 用 `NSImage.latinTextFormatSymbol`（固定成拉丁字形的符号图片），
否则中文界面从 macOS 15 起画成「格式」。

## 两种样式的切换

- **切换即重建。** `AppDelegate` 在 `applicationDidFinishLaunching` 里订阅 `settingsWindowStyleChanges`，收到后在下一轮主队列里调
  `rebuildSettingsWindow(style:)`：记下旧窗口的 `currentPage`，关掉旧窗口（照常结束编辑、各页存下正在编辑的文字），按新样式建新的
  `LyricsXSettingsWindowController`；旧窗口开着的话，新窗口接着打开，`show(page:)` 停在装着同一组设置的页上。推迟一轮，是因为
  菜单的点击还在旧窗口的事件处理里，当场关窗会在 SwiftUI 更新中途拆掉视图。不在原窗口里拆装工具栏：UIFoundation 的样式只在构造时读一次。
- **页的对应**（`SettingsWindowPageMapping`）：

  | 侧栏页 | 经典页 | 经典页切回侧栏时 |
  |---|---|---|
  | `general` | `general` | `general` |
  | `desktopLyrics`、`lyricsWindow` | `display` | `desktopLyrics` |
  | `shortcuts` | `shortcut` | `shortcuts` |
  | `filter` | `filter` | `filter` |
  | `lyricsSources` | `source` | `lyricsSources` |
  | `menuBar`、`translation`、`appleMusic`、`lab` | `lab` | `lab` |

  `show(page:)` 与 `currentPage` 都用侧栏页说话：经典样式下 `show(page:)` 打开装着它的经典页，`currentPage` 把当前的经典页换回侧栏页。
- **经典样式保留切走的页。** UIFoundation 的工具栏样式用 `NSTabViewController`，切页不重建子视图（侧栏样式每次切页都重建详情区）。
  实测（0006 第 16 步）：切走的页照常跑 `onDisappear`，切回来 `onAppear` 再跑一次，新页的 `onAppear` 比旧页的 `onDisappear` 早约 3 ms；
  关窗再开时两者都不跑，与侧栏样式一样靠 `onSettingsWindowClose` / `onSettingsWindowReopen`。所以页面模型的 `start()` 都先判断是否已启动，
  能重复调用；文本框的存储时机在控件里，离开页面照常存。

## 怎么写一页

1. **加一项设置，两种样式都要加。** 侧栏样式加在 `Pages/` 里对应的页，经典样式加在装着它的经典页（看上面的对应表）。
   `bothStylesShowTheSameSettings` 读两边的源码，比较各自绑定的设置字段（`$general.strictSearchEnabled`）、用到的带设置的共用控件
   （按构造时的 key path 或令牌区分）和开机启动开关，只在一边出现的会列出来、变红。
2. **加一个侧栏页**：在 `SettingsPageIdentifier` 加一个 case，在 `LyricsXSettingsWindowController.makeSidebarPages()` 与
   `SettingsWindowPageMapping.classicPane(holding:)` 的 `switch` 里接上（都是穷尽的，漏了编译不过），再把它的设置放进那个经典页。
   经典样式的 6 页是旧窗口的标签，不再加页；真要加，同样改 `ClassicSettingsPaneIdentifier`、`makeClassicPanes()` 与 `sidebarPage(for:)`。
3. 页面是一个 `View`，带 `static var settingsPage: SettingsPage`：标题用 `String(localized:comment:)`，`id:` 写
   `SettingsPageIdentifier.<case>.rawValue` 或 `ClassicSettingsPaneIdentifier.<case>.rawValue`（UIFoundation 要求本地化的标题必须带显式 id）。
   两种样式都用 `plainSymbol:`、不传颜色：侧栏里由系统着色（强调色、选中行变白，和 Xcode 的设置窗口一样，UIFoundation 0.55.0 起），
   工具栏只画单色字形。不要改回 `symbol:`，那会画成带底色的方块。
4. **侧栏页**的内容是 `SettingsForm` 里的若干 `Section`。**经典页**照旧窗口两列：`Grid` 的左列是定宽、右对齐的标签，右列是控件，
   整行复选框与说明文字放右列、左列留空，分隔线是跨两列的 `Divider`，分组盒子用 `GroupBox`，Display 页的子标签用 `TabView`。
   不用 `Form(.columns)`：它定不了列宽，而旧窗口的列宽是定死的。
5. 模型经 `@Setting(\.desktopLyrics) private var desktopLyrics` 绑定，控件用 `$desktopLyrics.desktopLyricsColor`；只要一个字段时也可以直接
   `@Setting(\.menuBar.touchBarLyricsEnabled)`。`Setting<Value>` 是 `AppSettings<LyricsSettings.Settings, Value>` 的别名，带模块名是因为 SwiftUI 也有一个 `Settings`。
6. **判断规则写成包里的纯函数或值类型，并写测试**：哪些控件可用、选了一项要清掉哪些值、输入怎么校验。系统版本、授权状态这类
   当参数传进去（`MenuBarKaraokeProgressPolicy.controlStates(for:isAvailable:)`、`AppleMusicLyricsWindowSwitchPolicy.switchState(isAvailable:)`、
   `LyricsTranslationSettingsPolicy` 的 `isSystemTranslationAvailable`），测试才能覆盖低版本。规则只用设置模型的放 `LyricsSettings/Policies/`，要用 `LyricsPolicies` / `LyricsTranslation`
   类型的放对应子模块；`LyricsSettings` 不依赖 `LyricsFoundation`，两边都需要的规则各留一份，由一致性测试锁成一样
   （语言标签、保存位置下标）。两种样式调同一个规则，不各写一份。视图本身没有自动化测试。
7. **不在模型里的状态放 `@Observable` 模型**，由用它的共用控件放在 `@State` 里；几个控件共用的（翻译的
   `TranslationSettingsPageModel`、Apple Music 令牌检查的 `AppleMusicSettingsPageModel`）由页面持有、传给控件，经典 Lab 页与侧栏的翻译页、
   Apple Music 页各持有一份：
   - 留在 `UserDefaults` 的：搜索面板布局（`SearchLyricsPanelLayoutChoice`，KVO 跟着键走，`defaults write` 改了菜单也跟着变）、
     翻译状态行（`TranslationSettingsPageModel`）；界面语言直接放 `InterfaceLanguagePicker` 的 `@State`，改了写 `SelectedLanguage` 与 `AppleLanguages`。
   - 钥匙串里的令牌：`LyricsSourceTokenField`（Musixmatch 与 Apple Music 共用），AI 密钥经 `AILyricsTranslationSettingsForm`。
   - 来自 app 服务的：令牌检查（`AppleMusicSettingsPageModel`）、偏移表（`PlaybackRouteLyricsOffsetsSheetModel`）、
     允许的 App 表的名字与图标（`NowPlayingApplicationsSheetModel`）。
   - 文本框正在编辑的文字：全局偏移（`GlobalLyricsOffsetField`）、地区与歌词语言（`AppleMusicOverrideField`）。
   - **模型的构造器只设初值，不干活。** 页面或控件把模型放在 `@State` 里，SwiftUI 每次生成视图值都会求一遍初值、只留第一次的，
     所以读钥匙串、读设置或 `UserDefaults`、订阅、建下载器、取 app 的服务都放进 `start()` / `load()`，由持有它的视图在 `onAppear` 里调。
     `start()` 先判断是否已启动，经典样式切回一页时再调也不重复干活。文本框模型的 `load()`（`GlobalLyricsOffsetField`、
     `LyricsSourceTokenField`、`AppleMusicOverrideField`）只读一次，已读过（`storedOffset` / `storedText` 有值）就直接返回，
     经典样式切回一页时也不重读：这几个值在设置窗口之外没有写入者，不会在页面背后变。
     存储属性的默认值和构造器一起跑，同样只能是普通的值；要用 app 的服务就写成计算属性（偏移表模型的 `routeController`）。
     用 `onAppear` 而不用 `.task`：它在第一帧之前跑，文本框不会先空一下再填上。`SettingsPageModelStartTests` 读源码锁住这一条：
     它找出 `LyricsX/Settings/` 里所有放进 `@State` 的类（声明处给初值的，以及控件按参数经 `State(initialValue:)` 建的），
     查每个构造器（含 `init?`、`convenience init`）和每个存储属性的默认值。
8. **页面只写模型，不直接触发副作用。** 开关歌词源要重建歌词管理器、改「跟随播放器启动退出」要注册或注销 Helper 登录项、
   换设置窗口样式要重建窗口，这些由订阅快照的一方做（`LyricsProviderCoordinator` 订阅 `lyricsSourceSwitchChanges`，`AppDelegate` 订阅
   `launchAndQuitWithPlayerChanges` 与 `settingsWindowStyleChanges`），所以无论从哪种样式、状态菜单还是快捷键改，结果都一样。
9. **文本框只许写在 `Controls/` 里**，页面不声明自己的文本框。文本框沿用旧页面的存储时机：回车、失焦、离开、关窗时才存（`onSubmit`、
   `onChange(of:` 焦点`)`、`onDisappear`、`onSettingsWindowClose`），值变了才写，**这四个时机都写在控件里**：两种样式排布同一个控件，
   哪一种都不会漏接。关窗要单独接：关窗只是把窗口收起来，页面还在，文本框既不失焦也不消失；窗口控制器在窗口将要关闭时先结束编辑
   （输入法里没确认的字也就进了绑定），再发通知，`onSettingsWindowClose` 在通知发出时同步执行。页面只认自己所在窗口的通知：
   换样式会建第二个控制器，旧窗口的页若还没释放，不过滤的话新窗口关闭时会把它显示的旧内容写回去。做法是 modifier 在页面背后放一个空的
   `NSView`（`SettingsWindowAnchor`），通知来时才取它的 `window`（页面可能在挂进窗口之前就出现），只有通知的 `object`（发通知的控制器）
   的 `window` 正是它时才执行；`pagesHearOnlyTheirOwnSettingsWindow` 读源码锁住这一条。分组表单只创建屏幕上的行，
   控件所在的行滚出屏幕时 `onDisappear` 也会跑，这时存一次无妨。`SettingsTextFieldStoringTests` 读源码锁住这几条：它扫
   `LyricsX/Settings/` 下所有文件（弹出表除外），找到每个文本框所在的视图类型，要求回车的动作存的是这个框绑定的模型，
   且离开、关窗与该类型自己的 `@FocusState` 的变化都跑同一个动作；文本框出现在 `Controls/` 之外就变红。
   过滤词改完即存，不用接回车和失焦，但离开与关窗照样立即写一次：每次改动由 `onChange` 在下一次刷新时写，
   关窗时结束编辑交出的字赶不上已经离开屏幕的窗口的刷新。允许的 App 列表在弹出表里，每次改动立即存。
   关窗时页面不消失，所以页面在 `onDisappear` 里做的收尾也要接到 `onSettingsWindowClose`：翻译页与经典 Lab 页两处都停掉 AI 连接测试。
   反过来，窗口再打开时页面也不会再出现一次，`onAppear` 不跑；每次出现都要做的事接到 `onSettingsWindowReopen`：Apple Music 页
   出现时和窗口再打开时都重查令牌，和旧页面每次出现都查一样。经典 Lab 页同样接在 `onSettingsWindowReopen` 上，不用自己判断是不是选中的标签：
   这个修饰符随页面出现订阅、随页面消失退订，经典样式切走的页会消失，所以收不到重开通知，不会每次重开窗口都查一次网络。
10. 要求更高系统版本的项照旧显示、禁用：侧栏样式在开关下面多一行「Requires macOS 26 or later」这样的说明，经典样式把它放进开关的悬停提示（`.help`），
    不在旧排布里多加一行。
11. 文案按下面「本地化」一节加进目录，然后跑 `SettingsLocalizationTests`。

## 弹出表

三张表都由打开它的共用控件用 `.sheet(isPresented:)` 弹出（`GlobalLyricsOffsetEditor`、`TranslationSettingsControls.EnginePicker`、
`NowPlayingApplicationsButton`），保存位置的文件夹面板也由 `LyricsSavingLocationPicker` 弹出，页面自己不弹任何东西
（`SharedSettingsControlsTests`），所以两种样式弹的是同一张表。各表自己存自己的值。表开着时设置窗口关不掉：关闭按钮与 ⌘W 被窗口模态的表挡住，
全局快捷键按 `SettingsWindowToggle` 此时只把窗口带到最前（`SettingsWindowToggleTests`），所以表里的文本框不用接关窗：

- `AITranslationSettingsSheet`（翻译页或经典 Lab 页的「Configure…」）：端点、模型、API 密钥、提示词。密钥按端点的主机存钥匙串，换主机后密钥框清空；
  留空保留已存的密钥；三项一次写回。「Save and Test」存完交给 `onSave`，所在页重翻屏幕上的歌词并测连接，结果显示在状态行。
- `NowPlayingApplicationsSheet`（实验室页「Customize allows applications」）：加 App、加当前播放的 App、删选中的，每次改动立即存。
- `PlaybackRouteLyricsOffsetsSheet`（通用页「Per Player & Output…」）：当前播放组合的偏移，以及所有设过的偏移，表格里原地编辑、
  多选删除；数据经 `PlaybackRouteLyricsOffsetController`。偏移在回车或失焦时存，表只能由「Done」关上，它先结束编辑。
- AI 设置表的文本框只在点「Save」「Save and Test」时存，「Cancel」丢弃，这是有意的。

## 启动参数与截图

Debug 构建认两个启动参数，Release 不编译这段：

- `-LyricsXOpenSettingsPage <id>`：`applicationDidFinishLaunching` 末尾读 `UserDefaults.standard` 里的同名键（命令行参数进参数域），
  经 `SettingsWindowPageMapping.page(named:)` 认侧栏 10 页或经典 6 页的 id，打开设置窗口并停在当前样式里装着这些设置的页；
  id 不对就记一条错误日志、什么也不开。
- `-LyricsXSettingsWindowStyle sidebar|toolbar`：只决定这次启动时建的窗口用哪种样式，不写设置；之后设置一变，窗口照设置重建。
  值不对就记一条错误日志、照设置建。参数与存着的设置不一致时，在这个窗口里选回设置里已有的样式不会重建窗口（设置没变），
  要先选另一种再选回来。

不点菜单就能截一页的图，用来核对界面：

```bash
open -g -n <DerivedData>/Build/Products/Debug/LyricsX-Debug.app --args -LyricsXOpenSettingsPage translation
# The classic style: add -LyricsXSettingsWindowStyle toolbar (a classic id such as display works too).
# Another language: add -AppleLanguages '(ja)'.
```

然后照 `peekaboo-cli` skill 只截设置窗口（侧栏样式宽 820 pt，经典样式页宽 615 pt 加窗框；500×500 的是桌面歌词窗口），截完结束这个实例。注意：

- Debug 构建的设置文件都是 `~/Library/Application Support/dev.JH.LyricsX/Settings.json`。自己的 Debug 版开着时不要再起一个，
  两个实例会读写同一份设置。
- 分组表单只创建屏幕上的行，经典 Lab 页滚出视野的部分也不在截图里，用 `peekaboo see --tree` 读辅助功能树确认。
- 下载器挂上时日志（子系统 `com.JH.LyricsX.diagnostics`，类别侧栏样式是 `TranslationSettingsPage`、经典样式是 `ClassicLabSettingsPane`）会记一条
  「The System Translation language downloader is in the page's view tree.」（debug 级，`log stream --level debug` 才看得到），可用来确认下载器挂上了。

## 本地化

- 设置文案全在 app 的 `LyricsX/Supporting Files/Localizable.xcstrings`，**以英文原文作键**，不另开字符串表：另开的话每个字面量都要写
  `tableName:`，漏一个就显示键名。SwiftUI 控件的字符串字面量本身就是键；页标题、窗口标题这些在 `View` 之外取的用
  `String(localized:comment:)`；不该翻译的（播放器名、语言名）用 `Text(verbatim:)`。
- **新文案只补简体与繁体中文**，手工插进目录：按 `localizedStandardCompare` 的顺序放，`xcodebuild` 不会同步目录，
  `xcstringstool sync` 会把条目误标成过期。
- **意思没变就不要改英文措辞。** 简繁中文以外 14 种语言的译文挂在英文键上，改一个字就全丢了。0006 在设置文案里只改了三处意思不变的键
  （窗口标题「Settings」、「Highlight:」、「Show / Hide settings window:」），是在搬译文时连旧译文一起改名的。
- **经典样式**：同一个控件两种样式用同一个英文键、一份译文。只在旧排布里出现的文字（页名、子标签名、颜色井标签、表头、Lab 顶部说明等）
  用旧窗口的英文原文作键，译文从删除前的旧窗口目录（`0de42b3b` 的 `Preferences.xcstrings`）搬来；旧窗口的拼写错误「Hightlight:」不复原，
  用已改好的「Highlight:」；快捷键标签用 Settings 措辞。「Shortcut」的外语译文照搬旧窗口（个别语言是「文件快捷方式」的意思），中文保留「快捷键」。
- **唯一不以英文原文作键的是经典 Source 页的标题与表头**，用显式键 `classicSettings.lyricsSource`（`String(localized:defaultValue:)`，英文 "Source"），
  照旧窗口译作「歌词源 / 歌詞來源」：已有的「Source」键是搜索面板的列名、译作「来源」，同一个英文键只能有一种译文。
  显式键的英文值必须等于 `defaultValue`，测试会核对。
- `SettingsLocalizationTests` 读 `LyricsX/Settings/` 的源码（含 `ClassicPanes/`）和目录文本：`Text`、`Toggle`、`Button`、`Section`、`LabeledContent`、`Picker`、
  `TextField`、`SecureField`、`ColorPicker`、`TableColumn`、`help`、`alert`、`accessibilityLabel`、`helpText`、`String(localized:)`、
  `NSLocalizedString` 后面紧跟的字面量都要有键、有简繁中文、没被标成过期；经变量传进控件的字符串它看不到，要自己核对。
  `everyClassicPaneStringHasAnEnglishSourceKey` 另外确认 6 个经典页与 `Controls/` 都在扫描范围里、每个经典页都扫到了文字。
- 它还核对 0006 从旧窗口搬来的译文仍在：`LyricsSettingsTests/Fixtures/SettingsTranslationLocales.json` 冻结了每个带简繁中文以外译文的
  设置文案和它有译文的语言，测试逐键核对这些语言都还在，只看有没有、不比译文内容，所以改译文不受影响；改了英文键或误删一种语言会变红。
  有意新增或删掉这类文案时，用 `LYRICSX_RECORD_SETTINGS_TRANSLATION_LOCALES=1` 跑一次重录。重录会按当前目录整份重写 fixture，
  所以**提交前一定读 fixture 的 diff**：被删掉的行就是丢了的译文，没打算删的要先把译文补回目录再重录。
- 经典样式独有的文案另有一份 `Fixtures/ClassicOnlyTranslationLocales.json`（`classicOnlyStringsCarryTheOldTranslations`）：它取自旧窗口的目录，
  写的是经典样式应该有哪些语言，**不随当前目录重录**，也没有重录开关；经典样式不再显示其中某条、或丢了某种语言的译文，就变红。

## 窗口尺寸

**侧栏样式**

- **内容宽 820 pt**（185 pt 侧栏加 635 pt 页面）：10 页都在这个宽度下看过，不挤。宽度固定，用户只能改高度。
- **最小内容高 450 pt**：不滚动就该放下的最高一页是快捷键页，10 个录制器要 449 pt（409 pt 的 Section 加上下各 20 pt 的表单边距）；
  过滤页 427 pt。其余页更长，在表单里滚动。窗口不按页改高度。
- 过滤词列表固定 260 pt 高；歌词源列表按行数算高度、全部显示，因为可滚动的表单里再套一个滚动的列表很容易被忽略。

**经典样式**

- **页宽 615 pt**，旧窗口最宽的一页（Lab）的宽度。UIFoundation 在工具栏样式里也按 `contentWidth` 减 185 pt 侧栏宽给页宽，
  所以配置写的是 `contentWidth: 800`。
- **窗口按每页的理想高度伸缩，用户不能改大小**；切页时 `NSTabViewController` 保住窗口上沿。UIFoundation 把页高封顶在屏幕可见高度减
  100 pt（`SettingsToolbarPageHeightLayout`），超出的部分要页面自己滚，`minimumContentHeight` 在这种样式里不起作用。
- **6 个经典页都套在 `ClassicSettingsPaneScrollView` 里**：竖向的 `ScrollView`，内容放得下时和内容一样高、不回弹，打开时在顶部，不横向滚。
  经典页是 `Grid`，自己不会滚；不套的话小屏幕上（如 1440×900）约 782 pt 的 General 页底部会被裁掉，最后一行「Settings window style:」
  看不到，就切不回侧栏样式。套上前后 6 页的窗口高度不变（0006 自审第 2 轮实测）。`everyClassicPaneScrollsWhenTheScreenIsTooShort` 锁住每页都用它。
- **Lab 页另外封顶 782 pt**（旧窗口量不到 General 页时的回退高度），即使屏幕更高也在页里滚；下载器挂在滚动视图后面，不在滚动的行里。

**位置记忆**

- UIFoundation 按控制器的类名记位置（`String(describing: Self.self)`）：侧栏样式记在 `LyricsXSettingsWindowController` 下，
  经典样式记在 `LyricsXSettingsWindowController.toolbar` 下、只恢复左上角（存下的高度属于当时那一页）。两种样式各记各的，
  旧窗口记在「Preferences」下的位置不沿用，所以升级后、第一次换样式后各居中一次；以后**改 `LyricsXSettingsWindowController` 的类名也会让位置重置**。

## 关键设计决策

- **两种样式只差排布。** 设置的读写、联动规则、存储时机和弹出表都只有一份，放在共用控件与包里的规则里，换一种排布不会漏掉哪一条；
  控件不知道自己在哪种样式里，标签由排布给。经典样式也不带回旧窗口的行为：过滤词改完即存、「+」加空行、选 Swinsian 时的禁用、
  选「自动」时注销登录项，两种样式一样。
- **换样式就关掉重建窗口，不原地换。** UIFoundation 的样式只在构造时读一次；重建前照常关窗，正在编辑的文字因此存下。
- **经典页用 `Grid` 而不是 `Form(.columns)`**：旧窗口两列的列宽定死，`Form(.columns)` 定不了列宽。
- **播放器盒子用 `RadioButton`，不用 `Picker(.radioGroup)`。** `Picker` 总把圆钮画在每项标签前端、各项间距也定不了，图标摆不到单选钮上方。
  6 个 `RadioButton` 共用 `$general.preferredPlayerChoice`，点图标等于选它。
- **经典源表的表头手画在 `List` 上方，不用 SwiftUI `Table`。** `Table` 的行拖拽只能走 `dropDestination`，会和侧栏的 `onMove` 分成两条拖拽路径；
  现在两种样式共用 `LyricsSourceListEditor` 的一条。
- **子类多做几件事。** 一是 `showWindow` 之后 `NSApp.activate(ignoringOtherApps: true)`：除非自己的别的窗口正在最前面，要设置窗口时 LyricsX
  不是当前 app，不激活的话窗口开在别的 app 后面，UIFoundation 的控制器自己不激活。二是窗口将要关闭时结束编辑、发
  `LyricsXSettingsWindowController.willCloseNotification`，让页面存下正在编辑的文本框（见上文第 9 条）；UIFoundation 的控制器不是
  窗口的 delegate，所以它订阅窗口的 `NSWindow.willCloseNotification`。三是关过的窗口再显示时发 `didReopenNotification`，
  页面经 `onSettingsWindowReopen` 收到。两个 modifier 都订阅通知而不是用 `onReceive`，是为了让动作在通知发出时就做完，
  不等一个已经离开屏幕的窗口下一次刷新。四是全局快捷键走 `toggle()`：窗口上开着表时不关窗口，只带到最前，
  这样「表开着时窗口关不掉」在每条路径上都成立。所有系统版本都走这一个控制器，不用 macOS 26 才有的 `NSHostingSceneRepresentation`。
- **歌词保存位置的书签每份只解析一次，而且界面从不续期。** 保存位置菜单每次刷新都要算，解析 security-scoped 书签是文件系统操作，
  所以 `LyricsSavingLocationPicker` 把 `BookmarkResolutionCache.lyricsCustomSavingDirectory()` 放在 `@State` 里，存的书签变了才再解析；
  菜单下面的 `LyricsSavingPathText` 同样自己存一份。这个缓存经
  `LyricsCustomSavingDirectory.displayedDirectoryURL(resolving:)` 只解析不续期：控件盯着书签，在这里续期会写回书签、控件刷新、
  再解析新书签，系统一直报过期时就是一个自己触发的写入循环。续期照旧只发生在读写歌词的地方（`lyricsCustomSavingPath`），
  续期后的新书签算一次变化，控件再解析一次。选项与旧代码一样只有 `.withSecurityScope`（`LyricsCustomSavingDirectoryTests`）。
- **Apple Music 名称恢复开关全窗口共用一个 `AppleMusicNameRecoverySwitch`。** 开关显示存着的设置，只在等 MusicKit 授权时显示用户拨到的值；
  离开页面再回来时，新页面接着显示那次请求，请求结束后显示存下的结果；最后一次拨动算数，不论是在哪一个页面上拨的。
- **页面放 app target，规则放包里。** 页面大量依赖 app 的服务（令牌检查、翻译状态、歌词管理器重建、MusicKit、登录项、MediaRemote），
  放进包要再造一层注入接口；规则放包里才有测试。页 id 与对应表不依赖 app 的服务，所以也在包里。
- **两个可编辑列表是独立的 bordered `List`，不是表单的行。** 表单的行没有拖拽可接（辅助功能树里它只是一个滚动区），
  `.onMove` 只在 `List` 里起作用。歌词源列表只在用源顺序的排序模式里能拖，开关在各种模式下都能点。
- **系统翻译的下载器挂在滚动区外层**（侧栏翻译页是 `SettingsForm` 的 `.background`，经典 Lab 页是 `ScrollView` 的 `.background`）。
  弹系统下载框的唯一公开途径是窗口里一个 SwiftUI 视图的 `translationTask`；挂在会滚出屏幕的行里的话，行一离开就没了。
- **过滤词改完即存，又不吞掉正在填的行。** `FilterKeywordList` 给每行一个身份，只把去掉空白、丢掉空行后的结果写回，用户没动过的行照存着的原样写（旧窗口不裁空格，有人靠 `by ` 末尾的空格避开 `baby`）；存储值回来时，
  只要和编辑中的列表写回的结果一样就不替换行，否则刚加的空行和刚敲的空格会被冲掉。「+」加一个空行并聚焦，不再加字面的「keyword」
  （那会立刻滤掉含这个词的歌词行）。
- **字体经 `NSFontManager.shared.target` 收字体面板的改动。** `FontPanelTarget` 收到 `changeFont(_:)` 后 `convert` 再写回模型，
  只留字体名和整数字号，与旧窗口一样。`NSFontManager` 弱引用 target，所以它放在控件的 `@State` 里；控件消失时，面板若还在发给它就关掉面板。
  桌面歌词换字体时旧字体进回退列表，这条规则只在 `DesktopLyricsFontPicker` 里调用一次，两种样式都经它。
- **颜色用 `ColorPicker`，经 `Binding<ArchivedColor>.color` 读写**，色彩空间、catalog 颜色与透明度都无损（`ArchivedColorBindingTests`），
  只打开颜色面板不会改掉颜色。菜单栏卡拉OK颜色是可选的：没选时显示强调色，取色器写回的若仍是强调色就不存，免得把动态的强调色
  固定成今天的颜色；「Use Accent Color」把它写回 `nil`。
- **快捷键的名字 `.togglePreferences` 不改。** 名字就是 KeyboardShortcuts 的存储键，改名会丢掉用户录好的快捷键；菜单动作改叫
  `showSettings(_:)`、`toggleSettings(_:)`。录制时 `shortcutValidation` 查另外 9 项，被占用就拒绝并说出占用者（`ShortcutConflictPolicy`）。
- **状态菜单两个勾选由 `MenuItemSwitch` 驱动**：按 `Main.storyboard` 里已有的 tag 找到菜单项，勾选来自快照 publisher，点击写回设置。
  桌面歌词、歌词窗口、Touch Bar 原来的代码绑定改成订阅快照（`SettingsSubscriptionTests`）。
- **`SettingsWindowStyle` 自己的解码也宽容。** 字段上的 `@Default` 已把解码失败退回默认，类型自己把不认识的值读成 `.sidebar`，
  在别处解码也不抛错；新版写下的值降级后照样打得开窗口。

## 与提案的差异

- 歌词源列表与过滤词列表用独立的 `List`，不是直接在表单行上 `.onMove`（提案记的风险，实测表单行不能拖）。
- 下载器直接挂在表单外，用的是提案写的退路。
- 包旧页的 `LegacyPreferencePane` 在第 9 步就删了，没等到第 12 步：没有旧页可包后它只剩编译警告。
- 歌词保存位置选「Other…」时不先写下标，等文件夹面板返回才存；书签做不出来时设置不变。旧页选中即写下标，取消后界面显示默认目录、
  歌词却存进旧的自定义目录。
- Helper 登录项跟着设置本身注册或注销（`HelperLoginItem`，由 `AppDelegate` 订阅），开关歌词源后的重建由 `LyricsProviderCoordinator` 订阅，
  都不在页面里调用。
- Apple Music 令牌改用 `SecureField`；地区与歌词语言回车、失焦、离开页面、关窗时存，值变了才重建；名称恢复等授权期间又被关掉时，丢弃迟到的结果。
- 全局偏移从带数字格式的文本框改成普通文本框加 `GlobalLyricsOffsetField`：带格式的文本框只在回车或失焦时交出值，离开页面和关窗时拿不到
  正在编辑的文字。不是整数的输入退回存着的值。
- AI 设置的校验红字放在底部按钮旁；「Add Current Playing」照旧不设超时。
- 提案写的通用页页面模型没有建：界面语言是通用页唯一不在模型里的状态，放 `@State` 就够了。
- 最小内容高从 UIFoundation 默认的 400 pt 调到 450 pt，让快捷键页与过滤页打开时不用滚动。
- `StatusMessageRowView`（`LyricsUI`）与 `SecureColorUnarchiveTransformer` 在旧窗口删掉后没有 app 用处，连同各自的测试留着，记为提案的后续项。

## 验证

- 包测试，无界面，不到一秒：`cd LyricsXPackage && LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter "LyricsSettingsTests|LyricsFoundationTests"`。
  页面规则的测试按规则命名（`PreferredPlayerPolicyTests`、`FilterKeywordListTests`、`ShortcutConflictPolicyTests`、`GeneralSettingsPageTests`、
  `MenuBarKaraokeProgressPolicyTests`、`AppleMusicLyricsWindowSwitchPolicyTests`、`LyricsSourceListTests`、`LyricsTranslationSettingsPolicyTests`、
  `AILyricsTranslationSettingsFormTests`、`BookmarkResolutionCacheTests`……），样式设置与页的对应在 `SettingsWindowStyleTests`
  （默认侧栏、缺字段与不认识的值读成侧栏、6 个经典页照旧窗口的顺序、对应表来回一致、启动参数认两种 id），另有 `SettingsLocalizationTests`、
  `OldSettingsWindowRemovalTests`、`SettingsSubscriptionTests`、`SettingsTextFieldStoringTests`、`SharedSettingsControlsTests`、`SettingsPageModelStartTests`、
  `TranslationSettingsPageTests`。
- 页面、`AppDelegate` 以及 `LyricsAppCore` 里的协调器把设置接到哪里由读源码的测试锁住（`ApplicationSource`）：状态菜单两个勾选
  各读写哪项设置、开关歌词源后重建歌词管理器、Helper 登录项跟着设置注册、排序模式连带写旧的勾选键与从它播种、
  搜索面板布局写进 `UserDefaults`、歌词窗口页按规则禁用 Apple Music 风格窗口、文本框只在共用控件里且在回车失焦离开关窗时存、
  弹出表与文件夹面板只由共用控件弹出、模型构造器与默认值不干活、
  系统翻译下载器挂在滚动区外层、通用页按不续期的书签缓存解析保存目录、Apple Music 页显示存着的名称恢复设置并在窗口再打开时重查令牌、
  关窗停掉翻译页的连接测试、快捷键开着表时不关窗口。两种样式的接线在 `SettingsWindowStyleSourceTests`（`AppDelegate` 随样式变化在下一轮主队列重建窗口、
  Debug 启动参数只决定启动时的样式且不写设置、`bothStylesShowTheSameSettings`、经典窗口是工具栏样式与 800 pt 内容宽且 6 个图标照旧窗口、
  6 个经典页都在滚动容器里）与每个经典页一份的 `Classic<Name>SettingsPaneTests`
  （如播放器图标选中单选钮、Display 页两个子标签、源表的行号列、Lab 页封顶滚动与下载器挂载）。
  `ApplicationSource.text(of:)` 读 Swift 文件时一律去掉注释，只写在注释里的接线不算数；
  找函数按完整函数名，数括号时跳过注释和字符串；视图表达式把尾随闭包（含 `} label: {`）和链在视图上的 modifier 分开，
  label 里的 `.disabled` 不算在视图上（`ApplicationSourceTests` 锁住这几条）。只有查「某个名字哪里都不许出现」的测试
  （`OldSettingsWindowRemovalTests`、`MovedKeyLiteralTests`）连注释一起读原文。改了这些接线，对应的测试会变红，照新写法改测试前先确认行为没变。
- 界面没有自动化测试：改了窗口、页面或弹出表之后，用启动参数逐页截图（两种样式都截），再过一遍下面的清单。

## 改窗口之后手工检查

0006 实现时这些都只能实机点着看。改了相关的页就过一遍相关的条目，改了窗口本身就全部过一遍。
改了 `Controls/` 里的控件，两种样式里用到它的页都要看。

**窗口**

- [ ] 状态菜单「Settings…」、⌘,、全局快捷键、Dock 里重新打开，都能打开窗口，并把它带到最前。
- [ ] 各页的文本框（通用页全局偏移、歌词源令牌、两个翻译语言、Apple Music 令牌、地区、歌词语言）改了不按回车，
  分别用 ⌘W 和左上角关闭按钮关窗，再打开时改动都在；用拼音输入法打到一半（还有下划线）时关窗，确认的字也存下。
- [ ] 任一张表开着时 ⌘W 与关闭按钮关不掉设置窗口；按全局快捷键，窗口和表留在原处并被带到最前，表里打到一半的字还在。
- [ ] 侧栏 10 页齐全、顺序与上表一致；前进后退按钮与 ⌘[ / ⌘] 能用。
- [ ] 快捷键页与过滤页以最小高度打开时不用滚动；窗口关掉再开回到上次的位置。

**两种样式**

- [ ] 在任一样式的通用页换「Settings window style:」，窗口按新样式重开，停在装着同一组设置的页上。
- [ ] 在一个文本框里打了字不按回车就换样式，新窗口里这些字已存下。
- [ ] 在一种样式里改一项（如过滤词、某个开关、颜色），换到另一种样式看到的值一样。
- [ ] 经典样式关窗再开回到上次的位置，与侧栏样式的位置互不影响。

**经典样式**

- [ ] 工具栏 6 个标签依次是 General、Display、Shortcut、Filter、Lab、Source，标题跟着当前页；中文界面下 Display 的图标是「Aa」，不是「格式」。
- [ ] 窗口高度随页伸缩、不能拖动改大小；Lab 页到 782 pt 封顶、在页里滚动，滚到底是翻译与 Apple Music 两个盒子。
- [ ] 在矮屏幕上（如 1440×900，或把显示器调成更低的分辨率）打开经典 General 页：页面能滚到底，看得到「Settings window style:」；
  内容放得下的页不能滚、不回弹。
- [ ] 换一次样式后，在新窗口的文本框里改个值再关窗：再打开时是新值（旧窗口的页不会把旧值写回去）。
- [ ] 通用页与 1.10.0 的 General 页并排：盒子里图标在上、单选钮在下，行序、两条分隔线、三段说明一致。
- [ ] 点播放器图标选中它下面的单选钮；选 Auto 后「Auto launch & quit」变灰并关掉。
- [ ] Display 页 Karaoke 与 Window 两个子标签的排布与旧窗口一致，颜色井横排、名字在井下面。
- [ ] 字体框右端的按钮打开字体面板，换字体后桌面歌词跟着变、旧字体进 Font Fallback 行。
- [ ] 快捷键页 10 行显示已录的快捷键，录一个已被占用的组合被拒绝。
- [ ] 过滤页：说明、无表头交替底色的列表、+ / − 贴在列表下沿、Reset 在右下角。
- [ ] 源页：表头 Priority / Source 与两列对齐，有行号与交替底色；换到不按源顺序的模式后行号变灰、拖不动，开关仍能点。
- [ ] Lab 页：顶部说明与行序对照旧窗口，卡拉OK颜色行缩进在它的开关下面。
- [ ] Lab 页的「Download…」弹出系统下载框，令牌状态行与「Check Again」、「Configure…」表都照常。
- [ ] 以日语（`-AppleLanguages '(ja)'`）打开经典 Display 页与 Source 页：页名、Display 的子标签与 Source 的表头是旧窗口的译文（Source 显示「取得元」）。

**通用**

- [ ] 选 Spotify（或 Audirvana、Swinsian）时「从音乐文件加载」与两个「写回」变灰并被关掉；选「Auto」时「跟随播放器启动和退出」变灰并被关掉。
- [ ] 「Other…」选文件夹后，它出现在菜单里并被选中，下面的路径跟着变；在面板里取消，两者都不变。
- [ ] 保存位置的完整路径写在菜单下面，选默认目录时也有：侧栏样式里菜单、文件夹按钮与路径都贴着行的右边；经典样式里路径与其他说明文字左对齐，
  「Lyrics saving path:」仍与菜单齐平。换成一个很长的路径：中间省略，不把标签挤换行、不撑宽窗口，悬停显示全文。
- [ ] 开着通用页时在 Finder 里给保存目录改名：菜单仍显示原名，播一首歌（读写歌词续期书签）后变成新名字；页面不卡、CPU 不持续占用。
- [ ] 「Per Player & Output…」：改一行，留在原位；改成 0，这一行消失；多选删除一次删掉。
- [ ] 全局偏移填一个数，不按回车直接切到别的页、或直接 ⌘W 关窗，再打开时仍是新数；填非数字后回车，退回原来的值；侧栏样式点 ±100 ms 步进器立即更新并保存。

**桌面歌词 / 歌词窗口**

- [ ] 在字体面板里换字体，桌面歌词跟着变，回退字体变成旧字体；「Remove Font Fallback」能清掉。
- [ ] 在颜色面板里改颜色和透明度，桌面歌词、歌词窗口跟着变；竖排、单行、注音、可拖动也立即生效。
- [ ] macOS 15 以下「Use Apple Music-style lyrics window」禁用并带说明（0006 时没有实测）。

**菜单栏**

- [ ] 进度关着时颜色行与「Use Accent Color」变灰；颜色面板开着时点「Use Accent Color」，回到强调色并保持。
- [ ] macOS 26 以下整行禁用并带说明（0006 时没有实测）。
- [ ] 状态菜单「菜单栏歌词」「桌面歌词」两个勾选跟着设置页与快捷键变，点击能切换。

**快捷键**

- [ ] 10 个录制器显示已录的快捷键；给第二项录第一项已有的组合，被拒绝，提示写出占用它的那一项。

**歌词源**

- [ ] 拖动行能排序；切到「Rank by match score only」后拖不动；「Rank by source order first」下自家歌词加分变灰。
- [ ] 关掉一个源，下一次搜索就不再有它；粘贴 Musixmatch 令牌后回车，令牌存下。

**过滤**

- [ ] 列表行能选中、能编辑，改完即生效；+ 加一个空行并聚焦，− 删选中或正在编辑的那行，Reset 回到默认关键词。
- [ ] 用拼音输入法在一行里打到一半（还有下划线）时 ⌘W 关窗，再打开时确认的字已存下，桌面歌词也已按它过滤。

**翻译**

- [ ] 系统翻译缺语言时「Download…」弹出系统的下载框，下载完歌词重新翻译。
- [ ] 「Configure…」：换端点主机后密钥框清空；非 HTTPS 的端点报错；「Save and Test」之后状态行报告连接结果。
- [ ] 「Save and Test」后在结果出来前关窗：再打开时状态行不会冒出这次测试的结果（测试已取消）。
- [ ] 先让「Save」报一次错（例如非 HTTPS 端点），再点「Remove saved key」成功，红字消失。
- [ ] macOS 26 以下系统翻译不能选（0006 时没有实测）。

**Apple Music**

- [ ] 粘贴令牌后状态行变化，检查结束后出现「Check Again」。
- [ ] 停在 Apple Music 页（或经典 Lab 页）关窗，再从状态菜单或快捷键打开：状态行重新检查一次（先显示检查中，再显示结果）。
- [ ] 打开名称恢复时被拒绝授权，开关退回并提示去哪里打开权限。
- [ ] 在授权弹窗还没回答时切到别的页再切回来，开关仍是开着；回答「允许」后保持开着，回答「不允许」后退回关闭。

**实验室**

- [ ] 「Customize allows applications」：加 App、删 App、「Add Current Playing」，每次都立即存下，关掉表再开仍在。
- [ ] 换搜索面板布局，面板马上跟着换；终端里 `defaults write` 改 `LyricsSearchPanelLayout`，页面上的选项也跟着变。

**语言**

- [ ] 以简体中文和另一种语言（如 `-AppleLanguages '(ja)'`）各打开几页：搬过来的译文都在；新的页标题与 Section 标题在其他语言里是英文，属预期。

**升级**

- [ ] 用一份升级前的真实设置启动，逐页对照旧窗口里的值。

## 已知降级

- 新的页标题、Section 标题与改写过的说明只有英文与简繁中文，其他语言显示英文，等有译者再补。经典样式里新增的
  「Settings window style:」「Sidebar」「Toolbar」，以及旧窗口本来就没译过的经典独有文案，也一样。
- 「Shortcut」个别语言的旧译文是「文件快捷方式」的意思，经典样式照搬，以后有译者再改。
- 经典样式不与旧 storyboard 像素一致：间距照旧窗口，控件尺寸按 SwiftUI 的默认，所以各页高度与旧窗口差几到十几 pt（见「经典样式的六个页」）。
- 通用页的播放器名仍是「iTunes」：改成「Music」是新英文文案，会丢掉其他语言的译文，留作后续项。
- 低系统版本的禁用状态（macOS 14 上的 Apple Music 风格窗口开关，macOS 15 上的菜单栏卡拉OK进度与系统翻译）只有代码与规则测试
  （`AppleMusicLyricsWindowSwitchPolicyTests`、`MenuBarKaraokeProgressPolicyTests`、`LyricsTranslationSettingsPolicyTests`），两种样式都没在对应系统上看过。
- 窗口位置在升级后第一次打开、第一次换到经典样式时各重置一次。

## 延伸阅读

- [0006 设置界面迁移到 SwiftUI](../Evolutions/0006-swiftui-settings.md)（配套提案）
- [设置的存储](SettingsStorage.md)：模型、快照、迁移，以及加一个设置要改哪几处
- [歌词翻译使用说明](../LyricsTranslation.md)：翻译设置两种引擎面向用户的说明
- [搜索歌词面板](SearchLyricsPanel.md)：实验室页的布局选项
- UIFoundation 0.55.0 的 `Documentations/SettingsWindow.md`：`SettingsWindowController`、`SettingsConfiguration`、`SettingsNavigator`，
  以及工具栏样式（「Toolbar style」一节，UIFoundation 提案 0047）
