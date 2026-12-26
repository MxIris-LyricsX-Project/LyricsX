# 0005 - 快捷键库从 MASShortcut 换成 KeyboardShortcuts

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-08-11
- **最后更新**: 2026-12-14
- **所属愿景**: 无
- **关联提案**: [0001 切换到下一条歌词候选](0001-next-lyrics-candidate.md)（它新增的「下一条歌词候选」是当前 10 个快捷键之一，本提案连同它一起搬）；[0006 设置界面迁移到 SwiftUI](0006-swiftui-settings.md)（设置迁移分三步：本提案换快捷键库，之后换设置存储，最后 0006 换界面）
- **实现分支 / PR**: `feature/keyboard-shortcuts-library-swap`
- **配套文档**: 无（判断见决策日志）

## 摘要

把全局快捷键的录制与触发从 [MASShortcut](https://github.com/shpakovski/MASShortcut) 换成
[sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts)。
偏好设置「快捷键」页的 10 个录制控件由 `MASShortcutView` 换成 `KeyboardShortcuts.RecorderCocoa`，
全局触发由 `MASShortcutBinder` 换成监听 `KeyboardShortcuts.events(_:for:)` 的按下事件。

**不迁移已存的快捷键设置**：升级后用户设过的快捷键全部为空，需要重新设置一次。

一个必须先讲清的事实：**`RecorderCocoa` 不能直接放进 storyboard**，它的
`init?(coder:)` 是 `@available(*, unavailable)` 并直接 `fatalError`。可行的做法是在 storyboard
里留一个普通 `NSView` 占位、拉 outlet，在代码里把 recorder 塞进去 —— 这是库作者本人给的做法。

## 动机

**一、MASShortcut 已经归档，不再维护。** GitHub 仓库 `archived: true`，最后一次推送
2022-10-18（`gh api repos/shpakovski/MASShortcut` 实测）。它没有 Swift 6 并发适配，
也不会再有。

**二、它的录制控件是自绘的，所以外观不跟随系统。** `MASShortcutView.m` 的 `drawRect:`
里手工绘制圆角矩形与文字（`drawInRect:withTitle:alignment:state:`，第 202、226 行），
外观由这段绘制代码在 2022 年的样子固定下来。macOS 26 的控件外观已经改过，这个控件与偏好页里
其它系统控件放在一起明显不是一套东西。

**三、换过去以后这个问题不会再出现。** `KeyboardShortcuts.RecorderCocoa` 继承自
`NSSearchField`（`Sources/KeyboardShortcuts/RecorderCocoa.swift:31`），外观完全由系统提供，
系统改版它自动跟进 —— 这一点比「现在长得好看」更要紧。

## 前期调研

- **现状：触发** —— `AppDelegate.setupShortcuts()`（`LyricsX/Component/AppDelegate.swift:221-233`）
  用 `MASShortcutBinder.shared()` 绑定 10 个快捷键；辅助方法在同文件 `:602-620`
  的 `extension MASShortcutBinder`（三个重载：绑闭包、绑 `Selector`、绑「翻转某个 Bool 偏好」）。
- **现状：录制 UI** —— 「快捷键」页是一个 `NSGridView`（`Preferences.storyboard:1321`，
  10 行 × 2 列），第 2 列每格放一个 `customClass="MASShortcutView"` 的 `customView`，
  各带一条 `associatedUserDefaultsKey` 运行时属性指向偏好键（`:1351-1556`）。
  每个都被约束成固定 160 × 19。
- **现状：存储格式与声明不符** —— `Global.swift:205-215` 把 10 个键声明成 `Key<String>`，
  但 `MASShortcutBinder` 实际写入的是 `NSKeyedArchiver` 归档的 `MASShortcut` 对象。
  实测本机 `defaults read com.JH.LyricsX ShortcutShowLyricsWindow` 返回 135 字节的二进制 plist，
  解出来是 `$archiver: NSKeyedArchiver`。归档里两个字段：`"KeyCode"` 与 `"ModifierFlags"`
  （`MASShortcut.m:4-5`），后者是 Cocoa 的 `NSEventModifierFlags`。
- **KeyboardShortcuts 的现状** —— 最新 release `3.1.0`（2026-09-11），仓库活跃。
- **最低系统版本不成问题** —— 它的 `Package.swift` 声明 `.macOS(.v10_15)`，远低于 LyricsX 的 14.0。
- **工具链要求** —— 它的 `Package.swift` 是 `swift-tools-version:6.2`，并开启
  `.defaultIsolation(MainActor.self)` 等 upcoming feature。LyricsXPackage 已经是 Swift 6.2 工具链，
  不构成障碍；但这意味着**不能降级到更老的 Xcode 构建**。
- **`RecorderCocoa` 进不了 storyboard（已查证，不是推测）** ——
  `Sources/KeyboardShortcuts/RecorderCocoa.swift:216`（3.1.0）：

  ```swift
  @available(*, unavailable)
  public required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
  }
  ```

  作者在 issue [#14 "Allow to use in XIB"](https://github.com/sindresorhus/KeyboardShortcuts/issues/14)
  里明确拒绝支持：「I have decided to pass on this. SwiftUI is quickly maturing and I personally
  don't have any XIB/Storyboard usage left to warrant maintaining this.」
  同一条 issue 里他给出了替代做法：**在 Interface Builder 里放一个自定义视图占位，拉 outlet，
  在代码里 `addSubview` 一个 `RecorderCocoa`**。issue
  [#173](https://github.com/sindresorhus/KeyboardShortcuts/issues/173) 补了一个坑：
  不给 frame 或约束的话它会以零尺寸渲染，看起来像没加上。3.1.0 起 `init(for:)` 先给了
  130 × 24 的默认 frame（`RecorderCocoa.swift:187`），这个坑已经没有；但这里的占位视图运行时
  没有高度约束，仍要靠四边约束让 recorder 撑开它、并确定 recorder 的位置。
- **存储与 API** ——
  - 键名 `KeyboardShortcuts_<Name.rawValue>`，值是 `Shortcut` 的 JSON
    （`{"carbonKeyCode":…,"carbonModifiers":…}`），写死用 `UserDefaults.standard`
    （`KeyboardShortcuts.swift:589-612`）。LyricsX 这 10 个键本来就在 `.standard`，不冲突。
  - `Name` 的 `rawValue` 有合法性检查（`KeyboardShortcuts.isValidShortcutName`，`Name.swift:35`），不能含 `.`。
  - 触发可以用 `KeyboardShortcuts.onKeyDown(for:action:)` / `onKeyUp(for:action:)`，但库文档写明
    它们「将来会废弃，新代码请用 `events(for:)`」；`events(for:)` / `events(_:for:)`
    （`KeyboardShortcuts.swift:739`、`:840`）返回 `AsyncStream`，按名字监听，用户改了组合也跟着变
    （`KeyboardShortcuts.swift:556`、`:584`）。
  - 另有 `NSMenuItem.setShortcut(for:)`（`NSMenuItem++.swift:103`），能让菜单项自动显示并跟随
    用户设置的快捷键 —— 本提案不用，见非目标。

## 提议方案

### 一、10 个 `KeyboardShortcuts.Name`

在 `Global.swift` 旁边新开一个文件集中声明，`rawValue` 用与旧偏好键**不同**的名字，
避免两套存储在同一个键上互相踩：

```swift
extension KeyboardShortcuts.Name {
    static let toggleMenuBarLyrics = Self("ToggleMenuBarLyrics")
    // …其余 9 个
}
```

### 二、storyboard 保留占位视图，recorder 在代码里插入

10 个格子里的 `customView` **保留**（id、grid 位置、160pt 宽度约束不变），
去掉 `customClass="MASShortcutView"` 让它退回普通 `NSView`，去掉 `associatedUserDefaultsKey`
运行时属性（「搜索歌词」那格的 `isRemovedDuringMASReview` 留着）。高度约束改成只在
Interface Builder 里生效（`placeholder="YES"`，即「Remove at build time」），运行时占位的高度
由插进去的 recorder 决定。
`PreferenceShortcutViewController` 为这 10 个占位各拉一个 `@IBOutlet`，在 `viewDidLoad` 里
按「占位 → Name」的对应表创建 `RecorderCocoa` 并铺满占位（四边 0 约束）。

这样做而不是「删掉占位、让 view controller 自己造整个 grid」，是因为前者的差异只有
一行 `customClass` 与一段插入代码，布局、行标签、本地化全部不动。

### 三、触发改用 `events(_:for:)`

`setupShortcuts()` 保留同样的形状（一个方法、10 行、一眼看完），只把 binder 换掉。每行交给一个
私有辅助方法 `performOnKeyDown(of:action:)`，它开一个随 app 存活的 `Task`，在里面
`for await` 库的 `events(.keyDown, for:)`，每次按下就执行动作。不用 `onKeyDown(for:action:)`，
因为库文档写明它将来会废弃、新代码应该用 `events(for:)`：

```swift
performOnKeyDown(of: .toggleMenuBarLyrics) { defaults[.menuBarLyricsEnabled].toggle() }
```

`extension MASShortcutBinder` 里那三个重载随之删除。其余 8 个快捷键直接调用 `AppDelegate`
自己的动作方法（`showLyricsHUD(nil)` 之类），不再像 MASShortcut 时那样经 responder chain
按 selector 转发：这些方法都不看 `sender`，全仓也没有别的响应者实现同名 selector，
直接调用行为不变，还能让编译器检查方法名。

KeyboardShortcuts 的 API 是 main actor 隔离的，而 `AppDelegate` 没有被推断为 main actor，
所以 `setupShortcuts()` 标 `@MainActor`，在 `applicationDidFinishLaunching(_:)` 里经
`MainActor.assumeIsolated` 调用 —— 这个委托方法本来就在主线程上执行。

### 四、依赖增删

Xcode 项目里加 `KeyboardShortcuts`（`from: "3.1.0"`），移除 `MASShortcut`。

### 非目标

- **不迁移已有快捷键设置。** 用户明确选择重新设置（见决策日志）。技术上可行的迁移路径已在
  「替代方案考量」里留档，将来若改主意可以照着做。
- **不增删快捷键**，仍是现在这 10 个，功能一一对应。
- **不重画偏好页布局** —— 行、标签、顺序、本地化文案全部不动。
- **不接 `NSMenuItem.setShortcut(for:)`** —— 让主菜单项显示快捷键是一个独立的、用户可感知的
  改动（菜单会多出一列快捷键文字），值得单独判断，不塞进换库里。
- **不改这 10 个快捷键的默认值** —— 现在全部无默认值，保持不变。
  `Name(_:initial:)` 支持默认快捷键，但作者自己也提醒别用（抢用户已有的快捷键很讨厌）。
- **不删 `Global.swift` 里那 10 个旧键的声明** —— 见「数据与配置兼容」。

## 改动地图

| 文件 / 类型 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|
| `LyricsX.xcodeproj/project.pbxproj`、`…/swiftpm/Package.resolved` | 加 `KeyboardShortcuts`（`from: "3.1.0"`）；最后删 `MASShortcut` | 换库 | 1、5 |
| `LyricsX/Utility/KeyboardShortcutNames.swift`（新） | 声明 10 个 `KeyboardShortcuts.Name` | 名字集中在一处，`rawValue` 与旧键错开 | 2 |
| `LyricsX/Component/AppDelegate.swift` | `setupShortcuts()` 改为经 `performOnKeyDown(of:action:)` 监听 `events(.keyDown, for:)`；删 `extension MASShortcutBinder`；删 `import MASShortcut` | 触发换库 | 3、5 |
| `LyricsX/Supporting Files/Base.lproj/Preferences.storyboard` | 10 个 `customView` 去掉 `customClass` 与 `associatedUserDefaultsKey`，连 outlet；高度约束改为设计期占位 | `RecorderCocoa` 进不了 storyboard | 4 |
| `LyricsX/Preferences/PreferenceShortcutViewController.swift` | 10 个占位 outlet，`viewDidLoad` 里插入 `RecorderCocoa`；删 `import MASShortcut` | 同上 | 4、5 |
| `LyricsX/Utility/Global.swift` | 10 个 `shortcut*` 旧键标注「仅供降级」，类型从 `Key<String>` 改成与实际存储相符的 `Key<Data?>` | 旧键保留给降级 | 5 |
| `README.md` | 开源库列表里 MASShortcut 换成 KeyboardShortcuts | 致谢跟着依赖走 | 5 |
| `ReleaseNotes/<version>_en.md`、`_zh.md` | 写明「快捷键需要重新设置」 | 升级后快捷键为空 | 6 |

## 架构图

```text
LyricsX (app target) dependencies
- MASShortcut                       archived Objective-C library
+ KeyboardShortcuts 3.1.0

AppDelegate.setupShortcuts()
- MASShortcutBinder.shared().bindShortcut(withDefaultsKey: "Shortcut…")      ×10
+ performOnKeyDown(of: .toggleMenuBarLyrics) { … }                          ×10
+   Task { for await _ in KeyboardShortcuts.events(.keyDown, for: name) { action() } }

  PreferenceShortcutViewController : PreferenceViewController
    NSGridView                       (Preferences.storyboard, layout unchanged)
-     MASShortcutView ×10            customClass + associatedUserDefaultsKey
+     NSView placeholder ×10         @IBOutlet
+       KeyboardShortcuts.RecorderCocoa : NSSearchField   added in viewDidLoad

UserDefaults.standard
  "Shortcut…" ×10                    kept, never read again (downgrade only)
+ "KeyboardShortcuts_…" ×10          written by the library
```

## 详细设计

```swift
// LyricsX/Utility/KeyboardShortcutNames.swift（新文件）
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleMenuBarLyrics = Self("ToggleMenuBarLyrics")
    static let toggleKaraokeLyrics = Self("ToggleKaraokeLyrics")
    static let showLyricsWindow = Self("ShowLyricsWindow")
    static let increaseOffset = Self("IncreaseOffset")
    static let decreaseOffset = Self("DecreaseOffset")
    static let writeToiTunes = Self("WriteToiTunes")
    static let searchLyrics = Self("SearchLyrics")
    static let wrongLyrics = Self("WrongLyrics")
    static let nextLyricsCandidate = Self("NextLyricsCandidate")
    static let togglePreferences = Self("TogglePreferences")
}
```

```swift
// LyricsX/Preferences/PreferenceShortcutViewController.swift
class PreferenceShortcutViewController: PreferenceViewController {
    @IBOutlet var toggleMenuBarLyricsRecorderContainer: NSView!
    // …其余 9 个占位

    override func viewDidLoad() {
        super.viewDidLoad()
        // `RecorderCocoa` cannot be instantiated from a storyboard — its
        // `init?(coder:)` is unavailable — so Interface Builder holds an empty
        // container per row and the recorder is inserted here.
        for (container, name) in recorderContainersByShortcutName {
            install(KeyboardShortcuts.RecorderCocoa(for: name), in: container)
        }
    }

    /// Pins the recorder to all four edges of its container. The container's
    /// height constraint exists only in Interface Builder (it is removed at
    /// build time), so these constraints give the container the recorder's
    /// height and the recorder its place.
    private func install(_ recorder: KeyboardShortcuts.RecorderCocoa, in container: NSView) {
        recorder.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(recorder)
        NSLayoutConstraint.activate([
            recorder.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            recorder.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            recorder.topAnchor.constraint(equalTo: container.topAnchor),
            recorder.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}
```

```swift
// LyricsX/Component/AppDelegate.swift
@MainActor
private func setupShortcuts() {
    performOnKeyDown(of: .toggleMenuBarLyrics) { defaults[.menuBarLyricsEnabled].toggle() }
    performOnKeyDown(of: .toggleKaraokeLyrics) { defaults[.desktopLyricsEnabled].toggle() }
    performOnKeyDown(of: .showLyricsWindow) { [unowned self] in showLyricsHUD(nil) }
    // …
}

@MainActor
private func performOnKeyDown(of shortcutName: KeyboardShortcuts.Name, action: @escaping @MainActor () -> Void) {
    Task {
        for await _ in KeyboardShortcuts.events(.keyDown, for: shortcutName) {
            action()
        }
    }
}

// applicationDidFinishLaunching(_:)
MainActor.assumeIsolated { setupShortcuts() }
```

**占位视图的高度交给 recorder。** 原来的 19pt 贴合 `MASShortcutView` 的自绘尺寸，会把搜索框压扁。
`RecorderCocoa` 的固有宽度是 130pt、初始高度 24pt（`RecorderCocoa.swift:40`、`:187`），
固有高度跟随系统 `NSSearchField`，各系统版本不一样。所以高度约束只留在设计期（设成 24pt），
运行时去掉，占位视图被四边约束撑成 recorder 自己的高度；宽度仍固定 160pt。grid 行高是 30pt、
单元格纵向居中，放得下常规尺寸的搜索框，行高与页面高度都不用改。

## 替代方案考量

- **Fork MASShortcut，自己把 `MASShortcutView` 改成跟随系统外观** —— 等于接手维护一个已归档的
  Objective-C 库，而且「跟随系统外观」这件事只要还是自绘就永远做不到，下一次系统改版又要再改一遍。
- **KeyHolder（Clipy/KeyHolder）** —— 仍在维护（最后推送 2026-08-09），而且**原生支持 XIB**，
  在「不用改 storyboard」这一点上比 KeyboardShortcuts 强。否掉的理由是生态：424 stars
  对 2692，且 KeyboardShortcuts 已经跟进了 Swift 6 并发（`defaultIsolation(MainActor.self)`）。
  换库的目的是**以后不用再换**，这时维护活跃度与跟进速度比省一次 storyboard 改动重要。
- **用 SwiftUI 的 `KeyboardShortcuts.Recorder` + `NSHostingView`** —— 也能塞进现有 grid，
  但会为了 10 个控件在一个纯 AppKit 的偏好页里引入 SwiftUI 宿主，多一层尺寸协商；
  `RecorderCocoa` 本身就是 `NSView`，没有理由绕这一圈。
- **把 `RecorderCocoa` 直接填进 storyboard 的 `customClass`** —— **做不到**，
  `init?(coder:)` 不可用，运行到该页就崩。这条不是权衡，是硬约束。
- **迁移已存快捷键** —— 用户否决（就那么几个，重设即可）。留档可行路径，以备将来：
  读旧键的 `Data` → `NSKeyedUnarchiver` 解出 `MASShortcut` → 取 `KeyCode` 与
  `ModifierFlags`（Cocoa flags）→ `KeyboardShortcuts.setShortcut(Shortcut(carbonKeyCode:carbonModifiers:), for:)`。
  需要注意本机实测中存在**归档值为 nil**（用户清空过快捷键）的情况，迁移必须容忍。

## 影响

### 用户可见变化

- **所有自定义快捷键在升级后清空，需要重新设置一次。** 这是本次唯一的破坏性变化，
  必须在发布说明里写在最前面。共 10 项，位置不变（偏好设置 →「快捷键」）。
- 录制控件外观从自绘控件变成系统搜索框样式：未设置时显示「Record Shortcut」占位文字
  （该文案由库自带多语言，不再由 LyricsX 的字符串目录提供），点击后录制，已设置时右侧出现清除按钮。
- 录制时会提示冲突，而不是像现在这样静默接受：与 app 主菜单快捷键冲突的组合被拦下并提示；
  与系统快捷键冲突的组合弹出警告，用户仍可选择照样使用（库默认的 `ConflictPolicy`：
  `menuItem = .block`、`systemShortcut = .warn`，`ConflictPolicy.swift:52-55`）。
- 状态栏菜单开着时快捷键也会生效：库在菜单跟踪期间（`NSMenu.didBeginTrackingNotification`）
  改用按键事件触发快捷键，并吞掉这次按键（`HotKey.swift:180`、`:339`）。MASShortcut 走 Carbon
  热键，菜单跟踪期间多半收不到（未实测）。

### 可发现性

- 偏好页位置、行顺序、行标签全部不变，用户不需要重新找。
- 10 个快捷键**依旧没有默认值**（保持现状）。升级后一片空白配合发布说明即可，
  不做首次启动引导 —— 为一次性事件加引导流程不划算。

### 数据与配置兼容

- **旧的 10 个 `Shortcut*` 偏好键不删、不读、不写**，成为孤儿数据（每个几十到一百多字节）。
  保留的理由是降级：用户装回旧版本时，快捷键还在。
- 新数据写在 `KeyboardShortcuts_*` 系列键上，两套互不干扰。
- 之后设置存储即使改成 JSON 文件，快捷键也仍在 `UserDefaults.standard`：库写死了存储位置，不支持别的 suite 或自定义存储。
- 无迁移，因此没有「迁移失败」这个状态；用户看到的就是一页空白的快捷键设置。
- `Global.swift` 里那 10 个旧键的声明保留并加注释说明「仅供降级」，类型从 `Key<String>`
  改成 `Key<Data?>`，与 MASShortcut 实际存的归档数据一致。

### 平台与最低版本

不变（macOS 14+）。KeyboardShortcuts 要求 macOS 10.15，低于本项目。
构建侧要求 Swift 6.2 工具链（依赖的 `Package.swift` 是 `swift-tools-version:6.2`），
LyricsXPackage 已经满足。

### 发布

- 不需要新权限、entitlement 或隐私清单条目。全局快捷键走 Carbon HotKey，与现在相同。
- 不影响公证与 Sparkle 更新。
- **发布说明必须显著提示「快捷键需要重新设置」**，中英两份都要。这是本次唯一需要用户动手的事。

## 落地步骤

1. （已完成）Xcode 项目加 `KeyboardShortcuts`（`from: "3.1.0"`）依赖，**先不删 MASShortcut** ——
   这一步应能独立构建通过。
2. （已完成）新增 `KeyboardShortcutNames.swift`，声明 10 个 `Name`。此时无人使用，仍能独立构建。
3. （已完成）`setupShortcuts()` 改为监听 `KeyboardShortcuts.events(.keyDown, for:)`，删掉 `extension MASShortcutBinder`。
   此时快捷键可触发但还没有 UI 能设置它们 —— 可构建、可运行。
4. （已完成）storyboard 去掉 10 处 `customClass="MASShortcutView"` 与 `associatedUserDefaultsKey`
   运行时属性，为占位视图拉 outlet；`PreferenceShortcutViewController` 插入 recorder。
   10 条高度约束改为设计期占位（`placeholder="YES"`），运行时高度跟随 recorder。
5. （已完成）移除 `MASShortcut` 依赖与全部 `import MASShortcut`；`Global.swift` 的 10 个旧键加注释、类型改为 `Key<Data?>`；README 的开源库列表换成 KeyboardShortcuts。
6. （推迟到发版时）补发布说明的「快捷键需重新设置」提示（中英各一份）。下一版的版本号未定、发布说明文件还不存在，见后续项。
7. 手工验证：10 个快捷键逐个录制 → 触发 → 重启 app 后仍在；录一个与系统冲突的组合，
   确认弹出警告（可以选择照样使用）；录一个与主菜单冲突的组合，确认被拦下。

**收尾时必须判断两件事**（判断结果写进决策日志，不允许沉默跳过）：配套文章、新术语。
目前预判：**大概率需要一篇实现说明** —— 「`RecorderCocoa` 进不了 storyboard，所以 IB 里是空占位」
正是那种「下次维护会踩、代码本身看不出来」的决策。

## 实测结果

- **构建**：经 monorepo 的 workspace 做 Debug 构建通过（JH's Mac Studio Ultra，Xcode 27.2）。剩下 4 条警告都是 UIFoundation 资源目录的「Skipping duplicate build file」，不是本次引入的。
- **产物**：`LyricsX-Debug.debug.dylib` 里 `MASShortcut` 符号 0 个、`KeyboardShortcuts` 符号 2880 个；库的本地化资源包 `KeyboardShortcuts_KeyboardShortcuts.bundle` 在 `Contents/Resources` 里（录制控件的占位文字靠它）。
- **版本表**：项目与 workspace 两份 `Package.resolved` 都只是加了 `keyboardshortcuts` 3.1.0、去掉 `masshortcut`，没有别的依赖被带动。
- **自动化测试**：无。改动全在 app target 里，app 的 scheme 没有测试；`LyricsXPackage` 的测试不涉及这次改动的代码。
- **没做的**：第 7 步手工验证要用户操作界面和按键；Release 构建与签名留给发版前的 CI 试运行。

## 后续项

- 下一版的发布说明（`ReleaseNotes/<version>_en.md` 与 `_zh.md`）要在最前面写明「快捷键需要重新设置」。版本号还没定，发布说明文件随发版创建。
- 同一个组合录给两项时不拦截（两个动作都会执行）。拦截要加一条新的本地化提示，放到 0006 的 SwiftUI 快捷键页用 `validateShortcut` 一起做。
- 第 7 步的手工验证：逐个录制、触发、重启后仍在，录与系统、与主菜单冲突的组合看提示；顺带看快捷键页的录制控件高度与对齐。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-08-11 | Created as Draft | 起因：用户指出 MASShortcut 已无人维护，且其录制控件在 macOS 26 上与系统 UI 不匹配，要求换成 sindresorhus/KeyboardShortcuts。 |
| 2026-08-11 | 查证「支持 Storyboard」的说法 | 用户认为该库支持 Storyboard 与绑定。实测 `RecorderCocoa.init?(coder:)` 标了 `@available(*, unavailable)` 且 `fatalError`，**不能**直接放进 storyboard；作者在 issue #14 明确拒绝支持。可行的是作者本人给的替代做法：IB 里放空占位、代码里 `addSubview`。方案据此确定为「保留占位视图 + 代码插入」，storyboard 的布局与本地化因此仍然不用动。 |
| 2026-08-11 | 不做数据迁移 | 用户决定：快捷键只有 10 个，升级后重新设置即可，不值得为一次性迁移写解归档代码。可行的迁移路径已在「替代方案考量」留档。 |
| 2026-12-14 | 重新核对事实，作为设置迁移的第一步 | 用户决定把设置迁移拆成三份提案依次落地（换快捷键库 → 换设置存储 → 换设置界面），本提案先做。核对后结论不变：`RecorderCocoa` 仍是 `NSSearchField` 子类、仍进不了 storyboard；库升到 3.1.0，项目最低系统已是 14.0，行号随代码更新。「不迁移已存快捷键」的决定保留。 |
| 2026-12-14 | 可选工序 | 在当前会话里实现，不交给 subagent；不补验收：关键行为由构建与测试覆盖，快捷键页布局与按键触发要用户手动看。 |
| 2026-12-14 | 用户批准，开始实现 | 状态改 Accepted，实现分支 `feature/keyboard-shortcuts-library-swap`。 |
| 2026-12-14 | 触发直接调用 `AppDelegate` 的方法，`setupShortcuts()` 标 `@MainActor` | 原方案把「绑 Selector」的重载改写成辅助函数；实现时发现这些动作方法都不看 `sender`、也没有别的响应者实现同名 selector，直接调用更简单且有编译期检查。KeyboardShortcuts 的 API 是 main actor 隔离的，`AppDelegate` 不是，所以经 `MainActor.assumeIsolated` 调用。 |
| 2026-12-14 | 占位视图的高度约束改为设计期占位，不按渲染结果调整行高与页高 | 原方案要在实际渲染后调整 10 条高度约束、行高与页高；搜索框的高度随系统版本变，写死任何一个值都会在下一版系统上不对。改为只在 Interface Builder 里保留高度约束，运行时由 recorder 的固有高度撑开；30pt 的行高放得下常规尺寸的搜索框。 |
| 2026-12-14 | README 的开源库列表一并更新 | 改动地图原来没列 README；它的「Open Source Libraries」列着 MASShortcut，依赖换了致谢也要换。 |
| 2026-12-14 | 触发从 `onKeyDown(for:action:)` 换成 `events(.keyDown, for:)` | 自审发现库文档写明 `onKeyDown` 将来会废弃、新代码应该用 `events(for:)`；项目规则也要求优先用新的并发模型。两者都按名字监听，行为相同。 |
| 2026-12-14 | 同一组合录给两项时不拦截，留给 0006 | 自审指出用户把同一个组合录给两项时，按一次两个动作都会执行，录制时也不提示。很少有人这样录，结果用户自己看得见；要拦截就得加一条新的提示文案，放到 0006 的 SwiftUI 快捷键页一起做。已记入 `Documentations/ReviewDecisions.md`。 |
| 2026-12-14 | 自审后更正冲突处理与菜单打开时的行为描述 | 原文说库会「主动拦截」与系统冲突的组合；实际默认只警告、可以照样使用，只拦截与主菜单冲突的。另补上一条原文没写的行为差异：菜单打开期间快捷键也会触发。都是描述更正，代码不变。 |
| 2026-12-14 | 实现完成，待用户看过后收尾 | 自审两轮，第 2 轮判 clean；父仓库 workspace 的 `Package.resolved` 收尾时随子仓库指针一起提交。 |
| 2026-12-14 | 不另写实现说明、使用指南，术语表不变 | 「`RecorderCocoa` 进不了 storyboard，所以 IB 里是空占位」写在 `PreferenceShortcutViewController.viewDidLoad()` 的注释里，就在会踩到它的地方；这些占位视图到 0006 改成 SwiftUI 页时就整个去掉，单独成文不划算。用户面对的只是换了录制控件，不需要使用指南。没有新的项目术语。README 的开源库列表已同步。 |
| 2026-12-14 | 沿用编号 0005，不重新取号 | 这份提案 2026-08 按旧规则预先编了号，0006 与两份索引都按这个号链接；改号只会让这些链接全部变动。 |
| 2026-12-14 | Implemented | 用户看过后收尾，合进 develop 并推送。 |
