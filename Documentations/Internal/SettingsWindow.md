# 设置窗口

> 配套提案见 [0006 设置界面迁移到 SwiftUI](../Evolutions/0006-swiftui-settings.md)。
> 本文记录**实际落地的实现**、与提案的差异，以及已知降级和改完窗口后要手工检查的地方。面向维护者。
> 设置存在哪里、怎么迁移，见[设置的存储](SettingsStorage.md)。

## 背景与目标

设置窗口是 UIFoundation 0.54.0 的 `SettingsWindowController`（`UIFoundationSettingsUI`）：左边 10 个页的侧栏，右边分组表单，
有前进后退按钮（⌘[ / ⌘]）。每页是一个 SwiftUI 视图，经 `@Setting` 直接读写 [0036](../Evolutions/0036-settings-persistent-storage.md) 的设置模型；
3 张弹出表也是 SwiftUI。原来的 AppKit storyboard 窗口、它的视图控制器和 0036 为它留的 Cocoa Bindings 代理层都已删除，
`OldSettingsWindowRemovalTests` 防止它们回来。

窗口用法与契约（配置项、页面导航、位置记忆）以 UIFoundation 仓库 0.54.0 的 `Documentations/SettingsWindow.md` 为准，这里只写 LyricsX 自己的部分。

## 结构

```
LyricsX/Settings/
├── LyricsXSettingsWindowController.swift   # the window: activation, the ten pages, show(page:), toggle(), onSettingsWindowClose / onSettingsWindowReopen; typealias Setting
├── SettingsPageIdentifier.swift            # the page ids, in sidebar order
├── SystemTranslationLanguageDownloader.swift  # System Translation's download prompt (macOS 26), kept in the Translation page's tree
├── NowPlayingApplication.swift             # an app's name and icon, for the two sheets that list apps
├── Pages/                                  # one SwiftUI view per page: the sidebar style's layout of the controls
├── Sheets/                                 # AITranslationSettingsSheet, NowPlayingApplicationsSheet, PlaybackRouteLyricsOffsetsSheet
└── Controls/                               # the shared controls both window styles lay out (table below)
```

带状态、带规则、要按时机存储或会弹出表的控件放在 `Controls/`，与排布无关，页面只负责排布：

| 控件 | 装着什么 |
|---|---|
| `FontPickerButton` | 「字体名 - 字号」按钮与系统字体面板的接线 |
| `LyricsSavingLocationPicker` | 保存位置菜单、「Other…」的文件夹面板与书签、Finder 按钮、`BookmarkResolutionCache` |
| `GlobalLyricsOffsetEditor` | 全局偏移输入框（`GlobalLyricsOffsetField`）与「Per Player & Output…」表 |
| `InterfaceLanguagePicker` | 界面语言菜单与 `SelectedLanguage` / `AppleLanguages` 的写入 |
| `DesktopLyricsFontFallbackRow` | 回退字体说明与移除按钮，列表为空时不显示 |
| `MenuBarKaraokeColorRow` | 卡拉OK颜色与「Use Accent Color」（`MenuBarKaraokeProgressPolicy`），标签随取色器一起变灰 |
| `ConflictCheckedShortcutRecorder` | 一个录制器加重复拦截；10 项的名字与标签是 `SettingsShortcutActions.all` |
| `LyricsSourceOrderingModePicker` | 三个排序模式单选钮，连带写旧的 `LyricsSourcePriorityEnabled` |
| `LyricsSourceListEditor` | 源列表的拖拽排序与逐行开关 |
| `FilterKeywordListEditor` | 关键词列表、+ / − / Reset、改完即存（`FilterKeywordList`） |
| `LyricsSourceTokenTextField` | Musixmatch 与 Apple Music 令牌框（钥匙串，`LyricsSourceTokenField`） |
| `TranslationSettingsControls` | `DisplayLanguageField`、`EnginePicker`（含「Configure…」表）、`TargetLanguageField`、`StatusRow`，共用 `TranslationSettingsPageModel` |
| `AppleMusicSettingsControls` | `NameRecoveryToggle`（`AppleMusicNameRecoverySwitch`）、`OverrideTextField`（地区与歌词语言，`AppleMusicOverrideField`） |
| `AppleMusicTokenStatusView` | 令牌框下面的状态行，数据来自排布持有的 `AppleMusicSettingsPageModel` |
| `NowPlayingApplicationsButton` | 「Customize allows applications」与它的表 |
| `SearchLyricsPanelLayoutPicker` | 搜索面板布局菜单（`SearchLyricsPanelLayoutChoice`，`UserDefaults`，KVO） |

控件只画控件本身，行的标签由排布给：要标签的控件像 SwiftUI 的 `Picker`、`TextField` 一样收一个 `label` 闭包
（`InterfaceLanguagePicker { Text("Language (Requires Restart):") }`），侧栏样式照原样显示，要把标签放在别处的排布加 `.labelsHidden()`；
其余的由排布包一层 `LabeledContent`。只绑一个字段的开关与菜单不抽，各排布各写一行。

`LyricsX/` 是文件系统同步的文件夹，新文件不用改 `project.pbxproj`。

页面背后的规则在包里，有测试：

- `LyricsXPackage/Sources/LyricsXSettings/Policies/`：`PreferredPlayerPolicy`、`ShortcutConflictPolicy`、`FilterKeywordPolicy`、
  `FilterKeywordList`、`LanguageTagPolicy`、`LyricsSavingLocationOptions`、`InterfaceLanguagePolicy`、`DesktopLyricsFontFallbackPolicy`、
  `MenuBarKaraokeProgressPolicy`、`AppleMusicLyricsWindowSwitchPolicy`、`AppleMusicNameRecoveryPolicy` 与 `AppleMusicNameRecoverySwitch`、
  `NowPlayingApplicationListPolicy`、`BookmarkResolutionCache`、`SettingsWindowToggle`；颜色绑定在 `ArchivedColor+SwiftUI.swift`，
  保存目录书签的解析在 `LyricsCustomSavingDirectory.swift`。
- `LyricsXFoundation` 里要用到它自己类型的几个：`LyricsSourceList`、`LyricsTranslationSettingsPolicy`、`AppleMusicTokenStatus`、
  `AILyricsTranslationSettingsForm`，以及状态菜单两个勾选用的 `MenuItemSwitch`。

## 十个页

侧栏顺序就是 `SettingsPageIdentifier` 的顺序。id 不随语言变，`-LyricsXOpenSettingsPage` 认的也是它。

| id | 页（英文 / 中文） | 视图 | 内容 |
|---|---|---|---|
| `general` | General / 通用 | `GeneralSettingsPage` | 首选播放器、跟随播放器启动退出、歌词保存位置、从音乐文件加载与写回、忽略已存歌词、搜索选项、简繁转换、全局偏移与「Per Player & Output…」表、界面语言、开机启动、隐藏菜单栏项、beta 更新 |
| `desktopLyrics` | Desktop Lyrics / 桌面歌词 | `DesktopLyricsSettingsPage` | 单行、竖排、字体与回退字体、四个颜色、可拖动、何时隐藏 |
| `lyricsWindow` | Lyrics Window / 歌词窗口 | `LyricsWindowSettingsPage` | 字体、文字色、高亮色、Apple Music 风格窗口（macOS 15）、高清封面 |
| `menuBar` | Menu Bar / 菜单栏 | `MenuBarSettingsPage` | 合并图标、播放控制、暂停时隐藏、卡拉OK进度与颜色（macOS 26） |
| `shortcuts` | Shortcuts / 快捷键 | `ShortcutSettingsPage` | 10 个 `KeyboardShortcuts.Recorder`，拒绝已被别的动作占用的组合 |
| `lyricsSources` | Lyrics Sources / 歌词源 | `LyricsSourcesSettingsPage` | 排序模式、源列表（拖拽排序、逐个开关）、自家源加分、封面相似加分、Musixmatch 令牌 |
| `filter` | Filter / 过滤 | `FilterSettingsPage` | 开关、关键词列表（改完即存）、+ / − / Reset |
| `translation` | Translation / 翻译 | `TranslationSettingsPage` | 显示语言、引擎与「Configure…」表、目标语言、状态行与「Download…」 |
| `appleMusic` | Apple Music | `AppleMusicSettingsPage` | 名称恢复（MusicKit 授权）、令牌与状态行、地区、歌词语言 |
| `lab` | Lab / 实验室 | `LabSettingsPage` | 系统级正在播放与允许的 App 表、日文注音与假名、罗马音、Touch Bar、写入「音乐」、搜索面板布局 |

## 怎么写一页

1. 在 `SettingsPageIdentifier` 加一个 case，在 `LyricsXSettingsWindowController.makePages()` 的 `switch` 里接上（switch 穷尽，漏了编译不过）。
2. 页面是一个 `View`，带 `static var settingsPage: SettingsPage`：标题用 `String(localized:comment:)`，`id:` 写
   `SettingsPageIdentifier.<case>.rawValue`（UIFoundation 要求本地化的标题必须带显式 id），`symbol:` 是 SF Symbol。
3. 内容是 `SettingsForm` 里的若干 `Section`。模型经 `@Setting(\.desktopLyrics) private var desktopLyrics` 绑定，控件用
   `$desktopLyrics.desktopLyricsColor`；只要一个字段时也可以直接 `@Setting(\.menuBar.touchBarLyricsEnabled)`。
   `Setting<Value>` 是 `AppSettings<LyricsXSettings.Settings, Value>` 的别名，带模块名是因为 SwiftUI 也有一个 `Settings`。
4. **判断规则写成包里的纯函数或值类型，并写测试**：哪些控件可用、选了一项要清掉哪些值、输入怎么校验。系统版本、授权状态这类
   当参数传进去（`MenuBarKaraokeProgressPolicy.controlStates(for:isAvailable:)`、`AppleMusicLyricsWindowSwitchPolicy.switchState(isAvailable:)`、
   `LyricsTranslationSettingsPolicy` 的 `isSystemTranslationAvailable`），测试才能覆盖低版本。规则只用设置模型的放 `LyricsXSettings/Policies/`，要用 `LyricsXFoundation`
   类型的放 `LyricsXFoundation`；`LyricsXSettings` 不依赖 `LyricsXFoundation`，两边都需要的规则各留一份，由一致性测试锁成一样
   （语言标签、保存位置下标）。视图本身没有自动化测试。
5. **不在模型里的状态放 `@Observable` 模型**，由用它的共用控件放在 `@State` 里；几个控件共用的（翻译的
   `TranslationSettingsPageModel`、Apple Music 令牌检查的 `AppleMusicSettingsPageModel`）由页面持有、传给控件：
   - 留在 `UserDefaults` 的：搜索面板布局（`SearchLyricsPanelLayoutChoice`，KVO 跟着键走，`defaults write` 改了菜单也跟着变）、
     翻译状态行（`TranslationSettingsPageModel`）；界面语言直接放 `InterfaceLanguagePicker` 的 `@State`，改了写 `SelectedLanguage` 与 `AppleLanguages`。
   - 钥匙串里的令牌：`LyricsSourceTokenField`（Musixmatch 与 Apple Music 共用），AI 密钥经 `AILyricsTranslationSettingsForm`。
   - 来自 app 服务的：令牌检查（`AppleMusicSettingsPageModel`）、偏移表（`PlaybackRouteLyricsOffsetsSheetModel`）、
     允许的 App 表的名字与图标（`NowPlayingApplicationsSheetModel`）。
   - 文本框正在编辑的文字：全局偏移（`GlobalLyricsOffsetField`）、地区与歌词语言（`AppleMusicOverrideField`）。
   - **模型的构造器只设初值，不干活。** 页面或控件把模型放在 `@State` 里，SwiftUI 每次生成视图值都会求一遍初值、只留第一次的，
     所以读钥匙串、读设置或 `UserDefaults`、订阅、建下载器、取 app 的服务都放进 `start()` / `load()`，由持有它的视图在 `onAppear` 里调，只做一次。
     存储属性的默认值和构造器一起跑，同样只能是普通的值；要用 app 的服务就写成计算属性（偏移表模型的 `routeController`）。
     用 `onAppear` 而不用 `.task`：它在第一帧之前跑，文本框不会先空一下再填上。`SettingsPageModelStartTests` 读源码锁住这一条：
     它找出 `LyricsX/Settings/` 里所有放进 `@State` 的类（声明处给初值的，以及控件按参数经 `State(initialValue:)` 建的），
     查每个构造器（含 `init?`、`convenience init`）和每个存储属性的默认值。
6. **页面只写模型，不直接触发副作用。** 开关歌词源要重建歌词管理器、改「跟随播放器启动退出」要注册或注销 Helper 登录项，
   这些由订阅快照的一方做（`AppController` 订阅 `lyricsSourceSwitchChanges`，`AppDelegate` 订阅 `launchAndQuitWithPlayerChanges`），
   所以无论从设置页、状态菜单还是快捷键改，结果都一样。旧页面在页面里直接调用，选「自动」时就漏了注销登录项。
7. 文本框沿用旧页面的存储时机：回车、失焦、离开、关窗时才存（`onSubmit`、`onChange(of:` 焦点`)`、`onDisappear`、
   `onSettingsWindowClose`），值变了才写。**这四个时机都写在文本框所在的共用控件里**，不写在页面上：两种样式排布同一个控件，
   哪一种都不会漏接。关窗要单独接：关窗只是把窗口收起来，页面还在，文本框既不失焦也不消失；窗口控制器在窗口将要关闭时先结束编辑
   （输入法里没确认的字也就进了绑定），再发通知，`onSettingsWindowClose` 在通知发出时同步执行。分组表单只创建屏幕上的行，
   控件所在的行滚出屏幕时 `onDisappear` 也会跑，这时存一次无妨。`SettingsTextFieldStoringTests` 读源码锁住这几条：它扫
   `LyricsX/Settings/` 下所有文件（弹出表除外），找到每个文本框所在的视图类型，要求回车的动作存的是这个框绑定的模型，
   且离开、关窗与该类型自己的 `@FocusState` 的变化都跑同一个动作；文本框只许出现在 `Controls/` 里。
   过滤词改完即存，不用接回车和失焦，但离开与关窗照样立即写一次：每次改动由 `onChange` 在下一次刷新时写，
   关窗时结束编辑交出的字赶不上已经离开屏幕的窗口的刷新。允许的 App 列表在弹出表里，每次改动立即存。
   关窗时页面不消失，所以页面在 `onDisappear` 里做的收尾也要接到 `onSettingsWindowClose`：翻译页两处都停掉 AI 连接测试。
   反过来，窗口再打开时页面也不会再出现一次，`onAppear` 不跑；每次出现都要做的事接到 `onSettingsWindowReopen`：Apple Music 页
   出现时和窗口再打开时都重查令牌，和旧页面每次出现都查一样。
8. 要求更高系统版本的项照旧显示、禁用，并在开关下面多一行「Requires macOS 26 or later」这样的说明。
9. 文案按下面「本地化」一节加进目录，然后跑 `SettingsLocalizationTests`。

## 弹出表

三张表都由打开它的共用控件用 `.sheet(isPresented:)` 弹出（`GlobalLyricsOffsetEditor`、`TranslationSettingsControls.EnginePicker`、
`NowPlayingApplicationsButton`），保存位置的文件夹面板也由 `LyricsSavingLocationPicker` 弹出，页面自己不弹任何东西
（`SharedSettingsControlsTests`）。各表自己存自己的值。表开着时设置窗口关不掉：关闭按钮与 ⌘W 被窗口模态的表挡住，
全局快捷键按 `SettingsWindowToggle` 此时只把窗口带到最前（`SettingsWindowToggleTests`），所以表里的文本框不用接关窗：

- `AITranslationSettingsSheet`（翻译页「Configure…」）：端点、模型、API 密钥、提示词。密钥按端点的主机存钥匙串，换主机后密钥框清空；
  留空保留已存的密钥；三项一次写回。「Save and Test」存完交给 `onSave`，翻译页重翻屏幕上的歌词并测连接，结果显示在状态行。
- `NowPlayingApplicationsSheet`（实验室页「Customize allows applications」）：加 App、加当前播放的 App、删选中的，每次改动立即存。
- `PlaybackRouteLyricsOffsetsSheet`（通用页「Per Player & Output…」）：当前播放组合的偏移，以及所有设过的偏移，表格里原地编辑、
  多选删除；数据经 `PlaybackRouteLyricsOffsetController`。偏移在回车或失焦时存，表只能由「Done」关上，它先结束编辑。
- AI 设置表的文本框只在点「Save」「Save and Test」时存，「Cancel」丢弃，这是有意的。

## 启动参数与截图

Debug 构建认 `-LyricsXOpenSettingsPage <id>`：`applicationDidFinishLaunching` 末尾读 `UserDefaults.standard` 里的同名键
（命令行参数进参数域），打开设置窗口并选中该页；id 不对就记一条错误日志、什么也不开。Release 不编译这段。

不点菜单就能截一页的图，用来核对界面：

```bash
open -g -n <DerivedData>/Build/Products/Debug/LyricsX-Debug.app --args -LyricsXOpenSettingsPage translation
# Another language: add -AppleLanguages '(ja)' after the page id.
```

然后照 `peekaboo-cli` skill 只截设置窗口（宽 820 pt 的那个，500×500 的是桌面歌词窗口），截完结束这个实例。注意：

- Debug 构建的设置文件都是 `~/Library/Application Support/dev.JH.LyricsX/Settings.json`。自己的 Debug 版开着时不要再起一个，
  两个实例会读写同一份设置。
- 分组表单只创建屏幕上的行，首屏以下的内容截图里没有，用 `peekaboo see --tree` 读辅助功能树确认。
- 打开翻译页时日志（子系统 `com.JH.LyricsX.diagnostics`，类别 `TranslationSettingsPage`）会记一条
  「The System Translation language downloader is in the page's view tree.」，可用来确认下载器挂上了。

## 本地化

- 设置文案全在 app 的 `LyricsX/Supporting Files/Localizable.xcstrings`，**以英文原文作键**，不另开字符串表：另开的话每个字面量都要写
  `tableName:`，漏一个就显示键名。SwiftUI 控件的字符串字面量本身就是键；页标题、窗口标题这些在 `View` 之外取的用
  `String(localized:comment:)`；不该翻译的（播放器名、语言名）用 `Text(verbatim:)`。
- **新文案只补简体与繁体中文**，手工插进目录：按 `localizedStandardCompare` 的顺序放，`xcodebuild` 不会同步目录，
  `xcstringstool sync` 会把条目误标成过期。
- **意思没变就不要改英文措辞。** 简繁中文以外 14 种语言的译文挂在英文键上，改一个字就全丢了。0006 在设置文案里只改了三处意思不变的键
  （窗口标题「Settings」、「Highlight:」、「Show / Hide settings window:」），是在搬译文时连旧译文一起改名的。
- `SettingsLocalizationTests` 读 `LyricsX/Settings/` 的源码和目录文本：`Text`、`Toggle`、`Button`、`Section`、`LabeledContent`、`Picker`、
  `TextField`、`SecureField`、`ColorPicker`、`TableColumn`、`help`、`alert`、`accessibilityLabel`、`helpText`、`String(localized:)`、
  `NSLocalizedString` 后面紧跟的字面量都要有键、有简繁中文、没被标成过期；经变量传进控件的字符串它看不到，要自己核对。
  它还核对 0006 从旧窗口搬来的译文仍在：`LyricsXSettingsTests/Fixtures/SettingsTranslationLocales.json` 冻结了每个带简繁中文以外译文的
  设置文案和它有译文的语言，测试逐键核对这些语言都还在，只看有没有、不比译文内容，所以改译文不受影响；改了英文键或误删一种语言会变红。
  有意新增或删掉这类文案时，用 `LYRICSX_RECORD_SETTINGS_TRANSLATION_LOCALES=1` 跑一次重录。重录会按当前目录整份重写 fixture，
  所以**提交前一定读 fixture 的 diff**：被删掉的行就是丢了的译文，没打算删的要先把译文补回目录再重录。

## 窗口尺寸

- **内容宽 820 pt**（185 pt 侧栏加 635 pt 页面）：10 页都在这个宽度下看过，不挤。宽度固定，用户只能改高度。
- **最小内容高 450 pt**：不滚动就该放下的最高一页是快捷键页，10 个录制器要 449 pt（409 pt 的 Section 加上下各 20 pt 的表单边距）；
  过滤页 427 pt。其余页更长，在表单里滚动。窗口不再按页改高度，旧窗口那套按 `fittingSize` 定尺寸的做法随旧窗口删掉了。
- 过滤词列表固定 260 pt 高；歌词源列表按行数算高度、全部显示，因为可滚动的表单里再套一个滚动的列表很容易被忽略。
- **窗口位置按控制器的类名记**（UIFoundation 用 `String(describing: Self.self)` 作 autosave 名）。旧窗口记在「Preferences」下，
  所以升级后第一次打开居中一次；以后**改 `LyricsXSettingsWindowController` 的类名也会让位置重置**。

## 关键设计决策

- **子类多做几件事。** 一是 `showWindow` 之后 `NSApp.activate(ignoringOtherApps: true)`：LyricsX 是菜单栏 app，要设置窗口时从来不是
  当前 app，不激活的话窗口开在别的 app 后面，UIFoundation 的控制器自己不激活。二是窗口将要关闭时结束编辑、发
  `LyricsXSettingsWindowController.willCloseNotification`，让页面存下正在编辑的文本框（见上文第 7 条）；UIFoundation 的控制器不是
  窗口的 delegate，所以它订阅窗口的 `NSWindow.willCloseNotification`。三是关过的窗口再显示时发 `didReopenNotification`，
  页面经 `onSettingsWindowReopen` 收到。两个 modifier 都订阅通知而不是用 `onReceive`，是为了让动作在通知发出时就做完，
  不等一个已经离开屏幕的窗口下一次刷新。四是全局快捷键走 `toggle()`：窗口上开着表时不关窗口，只带到最前，
  这样「表开着时窗口关不掉」在每条路径上都成立。所有系统版本都走这一个控制器，不用 macOS 26 才有的 `NSHostingSceneRepresentation`。
- **歌词保存位置的书签每份只解析一次，而且界面从不续期。** 保存位置菜单每次刷新都要算，解析 security-scoped 书签是文件系统操作，
  所以 `LyricsSavingLocationPicker` 把 `BookmarkResolutionCache.lyricsCustomSavingDirectory()` 放在 `@State` 里，存的书签变了才再解析。这个缓存经
  `LyricsCustomSavingDirectory.displayedDirectoryURL(resolving:)` 只解析不续期：控件盯着书签，在这里续期会写回书签、控件刷新、
  再解析新书签，系统一直报过期时就是一个自己触发的写入循环。续期照旧只发生在读写歌词的地方（`lyricsCustomSavingPath`），
  续期后的新书签算一次变化，控件再解析一次。选项与旧代码一样只有 `.withSecurityScope`（`LyricsCustomSavingDirectoryTests`）。
- **Apple Music 名称恢复开关全窗口共用一个 `AppleMusicNameRecoverySwitch`。** 开关显示存着的设置，只在等 MusicKit 授权时显示用户拨到的值；
  离开页面再回来时，新页面接着显示那次请求，请求结束后显示存下的结果；最后一次拨动算数，不论是在哪一个页面上拨的。
- **共用控件抽出来，页面只排布。** 两种窗口样式（侧栏与经典工具栏）排同一套控件：设置的读写、联动规则、存储时机和弹出表都只有一份，
  换一种排布不会漏掉哪一条。控件不知道自己在哪种样式里，标签由排布给。
- **页面放 app target，规则放包里。** 页面大量依赖 app 的服务（令牌检查、翻译状态、歌词管理器重建、MusicKit、登录项、MediaRemote），
  放进包要再造一层注入接口；规则放包里才有测试。
- **两个可编辑列表是表单里独立的 bordered `List`，不是表单的行。** 表单的行没有拖拽可接（辅助功能树里它只是一个滚动区），
  `.onMove` 只在 `List` 里起作用。歌词源列表只在用源顺序的排序模式里能拖，开关在各种模式下都能点。
- **系统翻译的下载器挂在表单外层（`SettingsForm` 的 `.background`）。** 弹系统下载框的唯一公开途径是窗口里一个 SwiftUI 视图的
  `translationTask`；分组表单只创建屏幕上的行，挂在行里的话滚出屏幕就没了。
- **过滤词改完即存，又不吞掉正在填的行。** `FilterKeywordList` 给每行一个身份，只把去掉空白、丢掉空行后的结果写回；存储值回来时，
  只要和编辑中的列表写回的结果一样就不替换行，否则刚加的空行和刚敲的空格会被冲掉。「+」加一个空行并聚焦，不再加字面的「keyword」
  （那会立刻滤掉含这个词的歌词行）。
- **字体按钮经 `NSFontManager.shared.target` 收字体面板的改动。** `FontPanelTarget` 收到 `changeFont(_:)` 后 `convert` 再写回模型，
  只留字体名和整数字号，与旧窗口一样。`NSFontManager` 弱引用 target，所以它放在按钮的 `@State` 里；按钮消失时，面板若还在发给它就关掉面板。
  桌面歌词换字体时旧字体进回退列表（`DesktopLyricsFontFallbackPolicy`）。
- **颜色用 `ColorPicker`，经 `Binding<ArchivedColor>.color` 读写**，色彩空间、catalog 颜色与透明度都无损（`ArchivedColorBindingTests`），
  只打开颜色面板不会改掉颜色。菜单栏卡拉OK颜色是可选的：没选时显示强调色，取色器写回的若仍是强调色就不存，免得把动态的强调色
  固定成今天的颜色；「Use Accent Color」把它写回 `nil`。
- **快捷键的名字 `.togglePreferences` 不改。** 名字就是 KeyboardShortcuts 的存储键，改名会丢掉用户录好的快捷键；菜单动作改叫
  `showSettings(_:)`、`toggleSettings(_:)`。录制时 `shortcutValidation` 查另外 9 项，被占用就拒绝并说出占用者（`ShortcutConflictPolicy`）。
- **状态菜单两个勾选由 `MenuItemSwitch` 驱动**：按 `Main.storyboard` 里已有的 tag 找到菜单项，勾选来自快照 publisher，点击写回设置。
  桌面歌词、歌词窗口、Touch Bar 原来的代码绑定改成订阅快照（`SettingsSubscriptionTests`）。

## 与提案的差异

- 歌词源列表与过滤词列表用表单里独立的 `List`，不是直接在表单行上 `.onMove`（提案记的风险，实测表单行不能拖）。
- 下载器直接挂在表单外，用的是提案写的退路。
- 包旧页的 `LegacyPreferencePane` 在第 9 步就删了，没等到第 12 步：没有旧页可包后它只剩编译警告。
- 歌词保存位置选「Other…」时不先写下标，等文件夹面板返回才存；书签做不出来时设置不变。旧页选中即写下标，取消后界面显示默认目录、
  歌词却存进旧的自定义目录。
- Helper 登录项跟着设置本身注册或注销（`HelperLoginItem`，由 `AppDelegate` 订阅），开关歌词源后的重建由 `AppController` 订阅，
  都不在页面里调用。
- Apple Music 令牌改用 `SecureField`；地区与歌词语言回车、失焦、离开页面、关窗时存，值变了才重建；名称恢复等授权期间又被关掉时，丢弃迟到的结果。
- 全局偏移从带数字格式的文本框改成普通文本框加 `GlobalLyricsOffsetField`：带格式的文本框只在回车或失焦时交出值，离开页面和关窗时拿不到
  正在编辑的文字。不是整数的输入退回存着的值。
- AI 设置的校验红字放在底部按钮旁；「Add Current Playing」照旧不设超时。
- 提案写的通用页页面模型没有建：界面语言是通用页唯一不在模型里的状态，放 `@State` 就够了。
- 最小内容高从 UIFoundation 默认的 400 pt 调到 450 pt，让快捷键页与过滤页打开时不用滚动。
- `StatusMessageRowView`（`LyricsXFoundation`）与 `SecureColorUnarchiveTransformer` 在旧窗口删掉后没有 app 用处，连同各自的测试留着，记为提案的后续项。

## 验证

- 包测试，无界面，不到一秒：`cd LyricsXPackage && LYRICSX_USE_LOCAL_DEPENDENCY=1 swift test --filter "LyricsXSettingsTests|LyricsXFoundationTests"`。
  页面规则的测试按规则命名（`PreferredPlayerPolicyTests`、`FilterKeywordListTests`、`ShortcutConflictPolicyTests`、`GeneralSettingsPageTests`、
  `MenuBarKaraokeProgressPolicyTests`、`AppleMusicLyricsWindowSwitchPolicyTests`、`LyricsSourceListTests`、`LyricsTranslationSettingsPolicyTests`、
  `AILyricsTranslationSettingsFormTests`、`BookmarkResolutionCacheTests`……），另有 `SettingsLocalizationTests`、`OldSettingsWindowRemovalTests`、
  `SettingsSubscriptionTests`、`SettingsTextFieldStoringTests`、`SharedSettingsControlsTests`、`SettingsPageModelStartTests`、`TranslationSettingsPageTests`。
- 页面、`AppDelegate`、`AppController` 在 app target 里，它们把设置接到哪里由读源码的测试锁住（`ApplicationSource`）：状态菜单两个勾选
  各读写哪项设置、开关歌词源后重建歌词管理器、Helper 登录项跟着设置注册、排序模式连带写旧的勾选键与从它播种、
  搜索面板布局写进 `UserDefaults`、歌词窗口页按规则禁用 Apple Music 风格窗口、文本框只在共用控件里且在回车失焦离开关窗时存、
  弹出表与文件夹面板只由共用控件弹出、模型构造器与默认值不干活、
  系统翻译下载器挂在表单外层、通用页按不续期的书签缓存解析保存目录、Apple Music 页显示存着的名称恢复设置并在窗口再打开时重查令牌、
  关窗停掉翻译页的连接测试、快捷键开着表时不关窗口。`ApplicationSource.text(of:)` 读 Swift 文件时一律去掉注释，只写在注释里的接线不算数；
  找函数按完整函数名，数括号时跳过注释和字符串；视图表达式把尾随闭包（含 `} label: {`）和链在视图上的 modifier 分开，
  label 里的 `.disabled` 不算在视图上（`ApplicationSourceTests` 锁住这几条）。只有查「某个名字哪里都不许出现」的测试
  （`OldSettingsWindowRemovalTests`、`MovedKeyLiteralTests`）连注释一起读原文。改了这些接线，对应的测试会变红，照新写法改测试前先确认行为没变。
- 界面没有自动化测试：改了窗口、页面或弹出表之后，用启动参数逐页截图，再过一遍下面的清单。

## 改窗口之后手工检查

0006 实现时这些都只能实机点着看。改了相关的页就过一遍相关的条目，改了窗口本身就全部过一遍。

**窗口**

- [ ] 状态菜单「Settings…」、⌘,、全局快捷键、Dock 里重新打开，都能打开窗口，并把它带到最前。
- [ ] 各页的文本框（通用页全局偏移、歌词源页 Musixmatch 令牌、翻译页两个语言、Apple Music 页令牌、地区、歌词语言）改了不按回车，
  分别用 ⌘W 和左上角关闭按钮关窗，再打开时改动都在；用拼音输入法打到一半（还有下划线）时关窗，确认的字也存下。
- [ ] 任一张表开着时 ⌘W 与关闭按钮关不掉设置窗口；按全局快捷键，窗口和表留在原处并被带到最前，表里打到一半的字还在。
- [ ] 侧栏 10 页齐全、顺序与上表一致；前进后退按钮与 ⌘[ / ⌘] 能用。
- [ ] 快捷键页与过滤页以最小高度打开时不用滚动；窗口关掉再开回到上次的位置。

**通用**

- [ ] 选 Spotify（或 Audirvana、Swinsian）时「从音乐文件加载」与「写回」变灰并被关掉；选「Auto」时「跟随播放器启动和退出」变灰并被关掉。
- [ ] 「Other…」选文件夹后，它出现在菜单里并被选中；在面板里取消，菜单不变。
- [ ] 开着通用页时在 Finder 里给保存目录改名：菜单仍显示原名，播一首歌（读写歌词续期书签）后变成新名字；页面不卡、CPU 不持续占用。
- [ ] 「Per Player & Output…」：改一行，留在原位；改成 0，这一行消失；多选删除一次删掉。
- [ ] 全局偏移填一个数，不按回车直接切到别的页、或直接 ⌘W 关窗，再打开时仍是新数；填非数字后回车，退回原来的值。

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
- [ ] 停在 Apple Music 页关窗，再从状态菜单或快捷键打开：状态行重新检查一次（先显示检查中，再显示结果）。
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

- 新的页标题、Section 标题与改写过的说明只有英文与简繁中文，其他语言显示英文，等有译者再补。
- 通用页的播放器名仍是「iTunes」：改成「Music」是新英文文案，会丢掉其他语言的译文，留作后续项。
- 低系统版本的禁用状态（macOS 14 上歌词窗口页的 Apple Music 风格窗口开关，macOS 15 上的菜单栏卡拉OK进度与系统翻译）只有代码与规则测试
  （`AppleMusicLyricsWindowSwitchPolicyTests`、`MenuBarKaraokeProgressPolicyTests`、`LyricsTranslationSettingsPolicyTests`），没在对应系统上看过。
- 窗口位置在升级后第一次打开时重置一次。

## 延伸阅读

- [0006 设置界面迁移到 SwiftUI](../Evolutions/0006-swiftui-settings.md)（配套提案）
- [设置的存储](SettingsStorage.md)：模型、快照、迁移，以及加一个设置要改哪几处
- [歌词翻译使用说明](../LyricsTranslation.md)：翻译页两种引擎面向用户的说明
- [搜索歌词面板](SearchLyricsPanel.md)：实验室页的布局选项
- UIFoundation 0.54.0 的 `Documentations/SettingsWindow.md`：`SettingsWindowController`、`SettingsConfiguration`、`SettingsNavigator`
