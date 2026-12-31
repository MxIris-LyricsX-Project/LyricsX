# 窗口与 Dock 图标

LyricsX 平时只在菜单栏里（`Info.plist` 的 `LSUIElement`）。歌词面板、设置、搜索歌词有一个开着时，它变成普通 App：
有 Dock 图标、有自己的菜单栏、能用 ⌘Tab 切换；全关了就变回去。提案见
[0016](../Evolutions/0016-lsuielement-tradeoff.md)。

## 谁在管

UIFoundation 的 `WindowLifecycleController` 跟踪窗口、切换图标、决定再次打开时怎么办。LyricsX 只回答两个问题，都在
`LyricsX/Component/AppDelegate+WindowLifecycle.swift`：哪些窗口算数，没有窗口时显示什么。

| 情形 | 结果 |
|---|---|
| 用户打开 LyricsX，上次退出时歌词面板开着 | 面板回来，在最前面 |
| 用户打开 LyricsX，上次面板关着 | 没有窗口，没有图标 |
| 登录时启动 | 没有窗口，没有图标，不管上次面板开没开 |
| LyricsXHelper 因为播放器打开而启动它 | 上次面板开着就回来，留在播放器后面 |
| 系统为了执行播放动作而启动它（快捷指令、小组件上残留的按钮） | 没有窗口，没有图标，不管上次面板开没开 |
| 再次打开，有窗口 | 带到最前面，最小化的还原 |
| 再次打开，没有窗口 | 显示设置 |

点桌面小组件的空白处，系统也按「打开 App」处理，走的是「再次打开」。三个播放按钮不是，见
[桌面小组件](DesktopWidget.md)。

## 哪些窗口算数

按窗口的 `windowController` 类型认，只有四种：两种样式的歌词面板、设置、搜索歌词。桌面歌词、提示条、关于面板、Sparkle
的窗口都不算，没列出来的一律不算。

不要改成和 `settingsWindowController`、`lyricsHUD` 这些属性比较：它们是 `lazy`，一读就会把没人打开过的窗口建出来。

## 要留意

- **AppKit 在 `applicationDidFinishLaunching(_:)` 之前就来问要不要显示窗口**，那时设置还没读。所以先回答 `.later`，
  启动做完后再让它问一次。
- **这几种窗口都要设 `isRestorable = false`。** 留着可恢复的状态，AppKit 下次启动就可能不来问，歌词面板便回不来。
  面板开没开由 `isShowLyricsHUD` 记着。
- **登录时启动、为执行播放动作而启动都不恢复面板**，靠的是 AppKit 这时不来问，没有另外判断。
- **`disableRelaunchOnLogin()` 不要去掉。** 有 Dock 图标的 App，用户关机时勾着「再次登录时重新打开窗口」，系统会在登录后
  把它当普通 App 打开，没有登录启动的标记，面板就弹出来了。LyricsX 是否随登录启动只看设置里的开关。
- **助手启动带参数 `-LyricsXLaunchedByHelper YES`。** 两边的字符串要一致，写在 `LyricsXHelper/AppDelegate.swift` 与
  `AppDelegate+WindowLifecycle.swift`。
- **助手启动时回答 `.nothing`，晚一轮先变成普通 App、再显示面板。** 三步都不能省：
  - 当场显示，控制器会把 LyricsX 带到最前面，挡住用户刚打开的播放器。
  - 先显示、让控制器来加图标，它会顺带请求一次激活。**鼠标指针正好在面板上时，系统会放行**，面板又大，很容易碰上。
- **有窗口时，后台查到的更新要等 LyricsX 下次到最前面才提示。** 这是 Sparkle 对普通 App 的做法，没有窗口时仍然立刻提示。
- **桌面歌词与提示条设了 `canHide = false`。** 有了菜单栏就有 ⌘H，它藏起 App 的全部窗口，而这两样不是窗口。
- **旧样式的歌词面板每次显示都要调 `addWindowsItem(_:title:filename:)`。** 它是 `NSPanel`，AppKit 不把面板列进「窗口」菜单，
  `isExcludedFromWindowsMenu` 本来就是 false，改它没有用。
- **主菜单在 `Main.storyboard`，译文在 `mul.lproj/Main.xcstrings`。** 菜单栏现在看得见了：加菜单项要补译文。

## 验证

`LyricsPanelRestorationTests` 覆盖启动时面板怎么恢复，`HelperLaunchArgumentTests` 核对助手与主程序写的参数一致。其余要用真的 App 看，系统怎么排前后，测试里看不到：

```bash
# 应用类型（Foreground 有图标，UIElement 没有）与最前面的 App
lsappinfo info -only ApplicationType "LyricsX"; lsappinfo front
```

- 关窗后再打开时，除了窗口与图标，也要看菜单栏是不是 LyricsX 的。
- 登录时启动不用真的重新登录：带 `keyAELaunchedAsLogInItem` 的「打开」事件（`NSWorkspace.OpenConfiguration.appleEvent`）
  效果一样。
- 从「终端」或访达 `open` 之前，先让别的 App 到最前面，否则看不出有没有抢前台。
