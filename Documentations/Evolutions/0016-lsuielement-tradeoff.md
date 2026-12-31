# 0016 - 有窗口时才出现 Dock 图标与菜单栏

- **状态**: In Progress
- **作者**: JH
- **创建日期**: 2026-09-12
- **最后更新**: 2026-12-31
- **所属愿景**: 无
- **关联提案**: [0014](0014-panel-full-screen-titlebar.md)（歌词面板全屏时收起标题栏，按「没有菜单栏」写的，这次要重看）；UIFoundation 的 `WindowLifecycleController` 提案（窗口生命周期）
- **实现分支 / PR**: `feature/dock-icon-with-windows`
- **配套文档**: 待定 —— 落地时登记
- **网页版**: 同目录同名的 `.html`

## 摘要

LyricsX 平时仍是菜单栏应用。歌词面板、设置、搜索歌词三种窗口有一个开着，就有 Dock 图标、菜单栏，也能用 ⌘Tab
切换；全关了就没有。再次打开 LyricsX 时，有窗口就带到最前面，没有才弹设置。开机自启时不弹窗口、不冒图标、
不抢前台。桌面歌词、菜单栏歌词、提示条和桌面小组件都不算窗口。

## 动机

`LSUIElement = true` 是从上游继承来的，那时 LyricsX 确实是纯菜单栏应用。现在它有了歌词面板这样的正经大窗口，
后台应用的身份开始付出代价：

- **窗口找不回来**。面板或设置被别的窗口盖住后，没有 Dock 图标、⌘Tab 里也没有，只能回到菜单栏里再点一次。
- **窗口拿不到系统默认的全屏**，歌词面板要手动声明（见 [0014](0014-panel-full-screen-titlebar.md)）。
- **第一次再次打开没有反应**。`applicationShouldHandleReopen` 用 `firstLaunchForShouldHanlderReopen` 跳过第一次，
  所以启动后头一回在访达里再双击 LyricsX，什么都不发生，要再来一次才弹设置。

## 前期调研

- **现状**（`LyricsX/Component/AppDelegate.swift`）
  - `applicationShouldHandleReopen`（320 行）除第一次外一律弹设置，不管歌词面板是不是开着。跳过第一次的写法来自
    2025-02 的 `e29d0f18`，提交里没有写理由。
  - 上次退出时歌词面板开着的，启动时恢复它（257 行，看 `isShowLyricsHUD`）。这一段对开机自启、由助手启动、用户手动启动
    一视同仁。
  - 显示窗口后自己激活 App 的有四处：歌词面板、关于、搜索、设置，都是 `NSApp.activate(ignoringOtherApps: true)`。
- **谁会启动 LyricsX**
  - 用户手动打开。
  - 「登录时打开」：LaunchAtLogin 登记主程序，启动事件带 `lgit`，AppKit 不会问 App 要不要新建窗口。
  - 「随播放器启动与退出」：助手 `LyricsXHelper` 发现播放器启动，用 `NSWorkspace.openApplication` 打开主程序。App 看不出
    这与用户打开有什么不同，而用户这时刚打开的是播放器。
  - 系统为了执行播放动作：LyricsX 没在运行时，在快捷指令里运行它的播放动作，系统会在后台启动它。15.5 与 27.2 实测，AppKit 同样不来问。
- **小组件**：播放按钮的三个 intent 遵循 `AudioPlaybackIntent`，不会打开 App（见
  [`DesktopWidget.md`](../Internal/DesktopWidget.md)）。点小组件的其他地方会打开 App，对正在运行的 LyricsX 就是一次再次打开。
- **切换 activation policy 时，`_NXIsBackgroundOnly()` 跟着变**（旧稿里没验证的前提）
  - 读代码：它每次都去 LaunchServices 读自己的 `ApplicationType`，没有缓存；`setActivationPolicy(_:)` 同步改那个值，
    返回时已经生效（macOS 14.0 到 27.3.1 都一样）。
  - 小实验：在 macOS 26.6.2 与 27.2 上用一个 `LSUIElement` 程序量。切成 `.regular` 之前
    `-[NSWindow _implicitlyAllowsFullScreenPrimary]` 为 false，之后立刻为 true，切换前就建好的窗口也一样；没有声明
    `.fullScreenPrimary` 的窗口能进全屏；切回 `.accessory` 后又立刻为 false。
- **激活**（同一批实验，macOS 15.5、26.6.2、27.2）
  - 用户点状态栏图标或它的菜单、按全局快捷键之后，App 用 `activate()` 就能到最前面。
  - 用户手动启动没有 Dock 图标的 App 时，系统不把它带到前面，也拒绝它的 `activate()`；`WindowLifecycleController`
    已经处理了这种情况。
- **主菜单并不齐**。旧稿写它有 35 项，是把状态栏菜单也数了进去。storyboard 里的主菜单只有三个：应用菜单只有「Quit
  Application」一项，隐藏两项放在「Window」里，没有关于、设置、检查更新。以前从不显示，露出来就很显眼。
- **⌘H 会把桌面歌词一起藏掉**：隐藏 App 会移走它的所有窗口，除非窗口的 `canHide` 为 false。以前几乎没有人会对 LyricsX
  按 ⌘H，有了菜单栏就会。
- **UIFoundation**：现在用 0.55.0。`WindowLifecycleController` 在它的功能分支上，发版后换成版本号。升级同时带来
  0.56 到 0.57.4 的改动，其中设置窗口有背景与侧栏的变化，要逐屏对照。

## 提议方案

- **Dock 图标跟着窗口走**：接入 `WindowLifecycleController`，打开它的 `automaticallyUpdatesActivationPolicy`。
  `Info.plist` 里的 `LSUIElement` 保留，启动时图标不会闪一下。
- **哪些窗口算**：按窗口的控制器列明，只有歌词面板（两种样式）、设置、搜索歌词。别的一律不算，以后新加窗口默认也不算，
  要算就加进这张单子。
- **再次打开**：有上面的窗口就带到最前面，最小化的还原；没有才弹设置。去掉跳过第一次的变量。
- **启动**：
  - 用户手动打开：上次退出时歌词面板开着，就恢复它并到最前面；否则什么都不显示。
  - 开机自启：什么都不显示。**上次开着的歌词面板也不恢复**。
  - 助手随播放器启动：歌词面板照旧恢复，但不抢前台。助手启动时带一个参数，主程序据此区分。主程序先把自己变成普通 App 再
    显示面板：反过来，控制器会在面板上屏后请求一次激活，鼠标指针正好在面板上时系统会放行。
  - 用户关机时勾着「再次登录时重新打开窗口」：不跟着重新打开（`disableRelaunchOnLogin()`）。有了 Dock 图标，系统会把它当普通
    App 打开，没有登录启动的标记，面板就弹出来了。
- **显示窗口的四处仍自己激活**，行为不变：窗口已经开着、只是在后面时，也要靠它带到前面。
- **三种窗口都不参与系统的状态恢复**（`isRestorable = false`）：它们有自己的恢复方式；留着的话，App 被强行结束后，
  下次启动时 AppKit 可能不再询问，歌词面板就不恢复了。
- **歌词面板的两种样式都叫「歌词窗口」**：有了「窗口」菜单和 Dock 菜单，没有标题的面板会显示成「未命名」。旧样式是 `NSPanel`，
  AppKit 不把它列进「窗口」菜单，显示时自己登记。
- **关掉自动标签页**：否则「窗口」菜单里会多出一组标签页的菜单项，LyricsX 没有能分标签的窗口。
- **主菜单补全**：应用菜单里放关于、检查更新、设置、服务、隐藏、隐藏其他、全部显示、退出，名字用 LyricsX；「窗口」里只留最小化、
  缩放、关闭、前置全部窗口。用词沿用状态栏菜单已有的翻译。
- **桌面歌词与提示条不随 ⌘H 隐藏**：它们不是窗口，用户隐藏的是面板和设置。

### 没问就定的假设

- 歌词面板的旧样式（小浮窗）也算窗口：它与新面板由同一个菜单项打开，关掉之前一直在。
- 「关于 LyricsX」与更新提示不算：是系统或 Sparkle 的面板，看完就关，出现时没有 Dock 图标，和现在一样。
- 点小组件（按钮以外的地方）按再次打开处理：有窗口带到最前面，没有就弹设置，后者与现在一样。

### 非目标

- **Dock 图标常驻或设成选项**：用户选的是「有窗口才出现」。
- **给 Dock 图标加右键菜单**：状态栏菜单里都有。
- **重做主菜单**：只把露出来以后缺的标准项补齐，不加新功能。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsXPackage/Package.swift`、`LyricsX.xcodeproj` · UIFoundation 依赖，两份 `Package.resolved` | 修改 | 指向 UIFoundation 的功能分支，发版后换成版本号 | `WindowLifecycleController` 还没发版 | 1、6 |
| `LyricsX/Component/AppDelegate+WindowLifecycle.swift` | 新增 | `WindowLifecycleController.Delegate`：哪些窗口算、各时机显示什么；转发 AppKit 的两个询问 | 接入点集中在一处 | 2 |
| `LyricsX/Component/AppDelegate.swift` · `AppDelegate` | 修改 | 建控制器；删掉旧的再次打开处理和跳过第一次的变量；启动时不再直接恢复歌词面板 | 同上 | 2、3 |
| `LyricsXPackage/Sources/LyricsPolicies/LyricsPanelRestoration.swift` · `LyricsPanelRestoration` | 新增 | 由「上次开着没有」「是不是助手启动的」算出启动时怎么恢复 | 规则放包里才有测试 | 3 |
| `LyricsXPackage/Tests/LyricsFoundationTests/LyricsPanelRestorationTests.swift` | 新增 | 每种启动方式一条 | 钉住规则 | 3 |
| `LyricsXPackage/Tests/LyricsFoundationTests/HelperLaunchArgumentTests.swift` | 新增 | 核对助手与主程序写的参数一致 | 两边没有共用的模块，写错了也能编过 | 3 |
| `LyricsXHelper/AppDelegate.swift` · `launchMainAndQuit()` | 修改 | 打开主程序时带上启动参数、不请求激活 | 让主程序认得出助手启动 | 3 |
| 歌词面板、搜索歌词、设置三个窗口控制器 | 修改 | `isRestorable = false`；歌词面板的两种样式都有标题，都进「窗口」菜单 | 见提议方案 | 2、4 |
| `LyricsX/Controller/KaraokeLyricsController.swift`、`LyricsX/View/TransientMessageWindowController.swift` | 修改 | `canHide = false` | ⌘H 不该藏掉桌面歌词 | 4 |
| `Main.storyboard` 主菜单、`mul.lproj/Main.xcstrings` | 修改 | 补全应用菜单与窗口菜单，补简繁中文 | 菜单栏露出来了 | 4 |
| `LyricsXPackage/Sources/LyricsUI/AppleMusicLyricsWindowConfiguration.swift`、[0014](0014-panel-full-screen-titlebar.md) | 修改（视实测） | 全屏相关的说明与做法 | 它按「没有菜单栏」写 | 5 |
| `Documentations/Internal/WindowsAndDockIcon.md` | 新增 | 实现说明：哪些窗口算、三种启动方式、不要去掉的几处 | 代码里看不全的约定 | 6 |
| `CLAUDE.md`、`AGENTS.md`、`Documentations/README.md`、`DesktopWidget.md`、`SettingsWindow.md` | 修改 | 说明 LyricsX 何时是普通 App；再次打开的新行为 | 原文写「一律弹设置」 | 6 |

## 架构图

```text
LyricsX (app target)
└── Component/
    ~ AppDelegate
    │   + windowLifecycleController : WindowLifecycleController   (UIFoundation)
    │   - firstLaunchForShouldHanlderReopen
    + AppDelegate+WindowLifecycle : WindowLifecycleController.Delegate
        + applicationShouldHandleReopen      ──▶ handleReopen()
        + applicationShouldOpenUntitledFile  ──▶ shouldOpenUntitledDocument()
        + isPrimaryWindow      lyrics panel | settings | search lyrics
        + presentationFor      .launch ──▶ LyricsPanelRestoration    (LyricsPolicies)
                               .reopen ──▶ settings window
LyricsXHelper
└── ~ launchMainAndQuit()  opens the app with -LyricsXLaunchedByHelper YES, without activating it
```

```text
  who launches LyricsX            AppKit asks?   lyrics panel was open last time   otherwise
  ------------------------------  -------------  --------------------------------  ---------
  the user                        yes            panel, in front                   nothing
  the helper, with the player     yes            panel, not in front               nothing
  login                           no             nothing                           nothing

  a primary window shows  ──▶ Dock icon, menu bar, ⌘Tab
  the last one closes     ──▶ menu bar app again, the previous app in front
```

## 界面原型图

没有新窗口，也不改窗口的布局；只有主菜单补全：

```text
  LyricsX                         Edit (unchanged)      Window
    About LyricsX                                         Minimize            ⌘M
    Check For Update...                                   Zoom
    ---                                                   Close               ⌘W
    Settings…              ⌘,                             ---
    ---                                                   Bring All to Front
    Services               ▸                              (open windows, by AppKit)
    ---
    Hide LyricsX           ⌘H
    Hide Others            ⌥⌘H
    Show All
    ---
    Quit LyricsX           ⌘Q
```

## 详细设计

- **启动时怎么恢复歌词面板**

  ```swift
  /// What becomes of the lyrics panel as the app is launched. A launch at login is not asked about.
  public enum LyricsPanelRestoration: Equatable, Sendable {
      /// The panel comes back in front.
      case restore
      /// The panel comes back without taking the focus from the player the user just opened.
      case restoreInBackground
      case none

      public init(wasPanelOpen: Bool, isLaunchedByHelper: Bool)
  }
  ```

- **`.restoreInBackground` 回答 `.nothing`，下一轮先调 `setActivationPolicy(.regular)`、再自己打开面板**：回答 `.nothing` 之后，
  控制器不再替 App 抢前台。可它给已经上屏的窗口加 Dock 图标时，仍会请求一次协作式激活，鼠标指针正好在这个窗口上，系统就
  放行。图标先有了，控制器就不再请求。
- **助手的参数**用 `NSWorkspace.OpenConfiguration.arguments`，主程序经 `UserDefaults` 的参数域读，不写进任何存储。
- **控制器在 `AppDelegate` 的存储属性里创建，不写成 `lazy`**：它从创建起才跟踪窗口。
- **认窗口用 `window.windowController` 的类型**，不去碰 `searchLyricsWC`、`settingsWindowController` 这些 `lazy` 属性：
  问一次「算不算」不该把窗口建出来。

## 影响

### 用户可见变化

- 开着歌词面板、设置或搜索歌词时，Dock 里有 LyricsX、左上角是它的菜单、⌘Tab 里有它；关掉最后一个窗口就都消失。
- 再次打开 LyricsX 时，第一次就有反应；歌词面板开着时带回面板，不再弹设置。
- 开机自启时不再恢复上次开着的歌词面板。
- 搜索歌词窗口的绿色按钮以前是放大，现在进全屏：普通 App 的窗口默认能进全屏。
- 有窗口开着、LyricsX 又不在最前面时，后台查到的更新等它下次到最前面才提示：Sparkle 对普通 App 就是这样。没有窗口时照旧立刻提示。
- 设置窗口随 UIFoundation 升级可能有外观变化，逐屏对照后单独列出。

### 数据与配置兼容

不新增、不改动任何设置。

### 平台与最低版本

不变（macOS 14）。

## 落地步骤

1. **UIFoundation 指向功能分支**
   - 行为：无代码行为；升级前后设置窗口两种样式逐屏对照，差异列出来
2. **接入窗口生命周期**
   - 行为：
     - 歌词面板、设置、搜索有一个开着时有 Dock 图标，全关了就没有
     - 桌面歌词、菜单栏歌词、提示条、关于面板出现时没有图标
     - 再次打开时有窗口带到最前面，最小化的还原，没有才弹设置，启动后第一次就有效
     - 换设置窗口样式（关掉旧的、建新的）时图标不闪
3. **三种启动方式**
   - 行为：
     - 用户手动打开：上次开着的歌词面板回到最前面，否则没有窗口
     - 登录时打开：没有窗口、没有图标、最前面的 App 不变
     - 助手启动：歌词面板恢复，最前面的 App 不变
4. **主菜单与 ⌘H**
   - 行为：
     - 应用菜单的每一项都能用，名字是 LyricsX
     - ⌘H 隐藏面板与设置，桌面歌词还在；再点 Dock 图标都回来
5. **全屏重看**
   - 行为：
     - 歌词面板进出全屏后没有黑条，标题栏能唤出、pin 按钮还在，全屏时 Dock 图标与菜单栏正常
     - 全屏时关掉面板，图标消失，不留空的 Space
6. **文档、版本号与发布前的对照**
   - 行为：无代码行为

验收：每步在虚拟机里用真 App 走一遍，看窗口清单、`lsappinfo` 报的应用类型、最前面的 App 与截图；登录启动用带 `lgit` 的启动事件，
助手启动用真的助手。

## 实测结果

在 macOS 15.5 与 27.2 的虚拟机里用真 App 走了一遍，看屏幕上的窗口清单、Dock 图标、最前面的 App、菜单栏归谁，并逐项截图。没有特别注明的，
两个系统结果一样。

| 做什么 | 结果 | 改之前 |
|---|---|---|
| 打开，上次面板关着 | 没有窗口，没有图标 | 一样 |
| 打开，上次面板开着 | 面板在最前面，有图标，菜单栏是 LyricsX 的 | 面板在别的窗口后面，没有图标 |
| 一个窗口都没有时再次打开 | 弹设置，在最前面，第一次就有效 | 第一次没反应；菜单栏仍是前一个 App 的 |
| 有窗口时再次打开 | 带回那个窗口，最小化的、⌘H 藏起来的都回来 | 从第二次起都弹设置 |
| 关掉最后一个窗口 | 图标消失，前一个 App 回到最前面 | — |
| 登录时启动，上次面板开着 | 没有窗口，没有图标，最前面不变 | 面板弹出来 |
| 助手随「音乐」启动，上次面板开着 | 面板回来，「音乐」留在最前面，指针停在面板下面也一样 | 一样 |
| 没在运行时，在快捷指令里运行播放动作 | 没有窗口，没有图标，最前面不变，上次面板开没开都一样；之后用户再打开，照常弹设置（这半句只在 15.5 上测过） | 没测 |
| 快捷键开关两种歌词面板、打开搜索与设置 | 开着就有图标，关掉就没有 | 没有图标 |
| 换设置窗口的样式 | 图标一直在，没有闪 | — |
| ⌘H | 面板与设置藏起来，桌面歌词还在 | — |
| 别的 App 全屏 | 桌面歌词照旧盖在上面，不管 LyricsX 有没有窗口 | 一样 |
| Apple Music 样式面板进出全屏 | 没有黑条，标题栏和菜单栏能滑下来；全屏时关掉面板，回到桌面，不留空的 Space | — |

- **升级 UIFoundation 没有改变设置窗口的样子**：侧栏样式 10 页、工具栏样式 6 页，两个系统各截一遍，升级前后只差光标闪烁与
  「实验室」页 1 点的高度抖动，后者升级前也有。
- **没有测的**：真的重新登录一次（用等效的启动事件代替）；从桌面小组件打开（没有正式签名，系统不让小组件用），它与再次打开是同一条路。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-09-12 | 开题记录，不与全屏黑条的修复混在一批 | 那是 bug 修复，这是应用性质的变更，两者的风险和回退成本不在一个量级 |
| 2026-09-12 | 切换 activation policy 的可行性待验证 | `_NXIsBackgroundOnly()` 查的是 LaunchServices 类型，与 activation policy 是否同步尚未坐实 |
| 2026-12-31 | Accepted，用运行时切换 activation policy | 用户选定「有窗口才出现」。否了维持现状（继续为每个原生窗口行为写补丁）与关掉 `LSUIElement`（Dock 常驻图标，开机自启时也冒出来） |
| 2026-12-31 | 前提成立 | 读代码与小实验都证实 `_NXIsBackgroundOnly()` 随 `setActivationPolicy(_:)` 立刻变 |
| 2026-12-31 | 开机自启时不恢复歌词面板 | 要求是开机自启不弹窗口、不冒图标，恢复面板两样都会发生 |
| 2026-12-31 | 助手启动时恢复歌词面板但不抢前台 | 「随播放器启动」的用户多半想看歌词；但他刚打开的是播放器，焦点该留在那里 |
| 2026-12-31 | 补全主菜单 | 旧稿以为它是齐的，实际应用菜单只有一项 |
| 2026-12-31 | 实现时发现再次打开后菜单栏仍是前一个 App 的，在 `WindowLifecycleController` 里修 | 系统只在最前面的 App 换人时决定菜单栏归谁；这是控制器的事，别的状态栏 App 也会碰到 |
| 2026-12-31 | 助手启动时先变成普通 App、再显示面板 | 真的助手实测，大面板恢复在鼠标指针下面时会抢到播放器前面；模拟的启动方式没有测出来 |
| 2026-12-31 | 不让系统在登录后重新打开 LyricsX | 以前是菜单栏应用，系统不会重新打开它；是否随登录启动只看设置里的开关 |
| 2026-12-31 | 三轮审查后做完，待合并 | 第三轮的一条一般级发现（快捷指令启动会抢前台）实测不成立，记入已裁决清单；审查后又改了两处小的：旧样式面板登记进「窗口」菜单、关掉自动标签页 |
| 2026-12-31 | 快捷指令启动的情形在 15.5 上补测 | 原先只在 27.2 上测过。面板开着、关着各 4 次，都留在后台；鼠标指针停在面板会出现的位置也一样 |
