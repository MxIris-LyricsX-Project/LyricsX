# 0037 - 菜单栏歌词改为纯 CALayer 渲染并简化状态栏视图树

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-19
- **最后更新**: 2026-12-20
- **所属愿景**: 无
- **关联提案**: [0017 菜单栏歌词改为自绘，不再用 NSTextField](0017-menu-bar-lyrics-without-text-field.md)；[0027 菜单栏歌词的卡拉OK进度](0027-menu-bar-karaoke-progress.md)
- **实现分支 / PR**: `feature/menu-bar-lyrics-layer-rendering`
- **配套文档**: [菜单栏歌词的绘制](../Internal/MenuBarLyricsRendering.md)（实现说明）、[项目术语表](../Glossary.md)
- **网页版**: 同目录同名的 `.html`

## 摘要

macOS 26/27 的状态栏条目在活跃屏幕上实际由核心动画（Core Animation）的 `CAContext` 直接合成，只有后台副屏与过渡态依赖截图副本（replicant）。当前菜单栏歌词每帧触发 `NSView.needsDisplay`，把原本零重绘开销的 60 fps 动画强行拖入每秒上百次 CPU 截图与 Auto Layout 重排，导致 LyricsX 与 WindowServer 均高占用甚至系统动画掉帧。本提案将 `MenuBarMarqueeLabel` 改为纯 `CALayer` 子图层渲染与动画，并简化 `MenuBarLyricsController` 的状态栏视图树为手算 frame 与固定宽度：在不降低 60 fps 流畅度、保持外观逐像素一致的前提下，把播放期间菜单栏歌词的 CPU 占用压至 ~1%。

## 动机

在 Mac Studio（M3 Ultra，macOS 27.2.1，Studio Display 5K 60Hz）上日常播放音乐且仅开启菜单栏歌词（含卡拉OK进度）与桌面小组件时，系统全局动画出现明显掉帧：

- **进程占用异常**：`WindowServer` 持续占用 ~45% CPU、12.5% GPU；LyricsX（Release 1.10.0）仅在唱菜单栏歌词时持续占用 25%–51% CPU，每 2 秒向 WindowServer 发出约 2,000 条 Mach 消息。
- **主线程采样定位到精确瓶颈**（3 秒采样，1,777 帧，其中活跃 1,307 帧）：
  - `MenuBarMarqueeLabel.draw(_:)` 本身仅占 1.8% 墙钟（2.4% 活跃），`displayLinkDidFire(_:)` 仅占 0.5%。
  - **`-[NSStatusItem _updateReplicantsUnlessMenuIsTracking:]` 占 38.5% 墙钟（52.3% 活跃）**：每帧对 2 个后台副本执行 CPU 级 `cacheDisplayInRect:toBitmapImageRep:`、4 次外观来回翻转和 2 次半径 5.0 的 CPU 阴影模糊（`_NSCreateStatusItemShadowImage`）。
  - **`CA::Transaction::commit()` 占 31.6% 墙钟（43.0% 活跃）**：每秒数百次重新光栅化与提交主窗口和两个副本窗口的图层。
  - **Auto Layout 重排占 26.8% 墙钟（36.5% 活跃）**：尽管播放控制按钮未开启，`HStackView` 中隐藏的三个 `MenuBarControlButton` 仍留在 `_subviews` 中，每次外观翻转都会唤醒 `NSButtonAppearanceBasedVisualProvider.layout` 与 `NSTextFieldCell.cellSizeForBounds:`。
- **降帧率不可接受**：30 fps 视觉上明显卡顿，必须完整保留 60 fps 与设备像素步进的丝滑观感。

## 前期调研

- **现状代码路径**：
  - `LyricsXPackage/Sources/LyricsXFoundation/MenuBarMarqueeLabel.swift:121-139`：`scrollPosition` 与 `sungWidth` 的 `didSet` 每帧写入 `needsDisplay = true`，`draw(_:)`（`:301-343`）在主线程绘图上下文中裁切并拷贝缓存位图。
  - `LyricsX/Controller/MenuBarLyricsController.swift:47-68, 277-299, 437-445`：使用 `UIFoundation.HStackView` 与 `SnapKit` 约束承载歌词与三个 `MenuBarControlButton`；关闭播放按钮时仅设 `isHidden = true`；状态栏条目使用 `NSStatusItem.variableLength`，且在每次 `NSWorkspace.didActivateApplicationNotification` 时调用 `layoutSubtreeIfNeeded()` 并重设 `button.frame`。
- **逆向结论（AppKit 27.2 Build 26B123 与 MenuBarAgent Build 26B131）**：
  - `NSSceneStatusItem` 启用 `NSStatusItemUseControlCenter`（macOS 26+ 默认）后，走的是 **FrontBoard `FBScene` + `NSHostedViewScene` + `CAContext`（`CALayerHost`）双轨管线**，而非单纯的 XPC 位图推送。
  - `NSStatusItemHost` 为每个条目维护 1 个实时 **`primaryPresentation`**（直接托管 App 的 `NSStatusBarWindow.contentView` 的 `CAContext` 图层树，该内容视图默认开启 `wantsLayer = YES`）与 2 个静态快照副本（`ActiveSnapshot`、`InactiveSnapshot`）。
  - 在活跃屏幕上，`NSStatusItemVariantPresentationView` 的 `displayMode == 2`，**直接由 WindowServer GPU 合成 `primaryPresentation` 的实时 `CALayer` 树**；2 个快照副本仅服务于非活跃屏幕与切换过渡态。
  - `-[NSStatusBarWindow _viewAttaching:]` 仅向子视图注册了两条 `NSView` 通知：`NSViewNeedsDisplayInRectNotification`（由 `setNeedsDisplayInRect:` 触发）与 `NSViewGeometryInWindowDidChangeNotification`，**不监听 `CALayer` 属性变化**。只要动画不触发 `NSView.needsDisplay` 和几何变化，就不会触发 `_updateReplicantsUnlessMenuIsTracking:`，而活跃屏幕仍能以 60 fps 实时呈现图层变化。
  - `-[NSStackView _removesDetachedViewsFromSubviews]` 默认返回 `NO`（因 `detachesHiddenViews` 默认为 `YES` 且取反），隐藏按钮仍留在 `_subviews` 中；`-[NSView _viewDidChangeAppearance:]` 递归遍历全部 `_subviews`（不跳过隐藏视图），导致每次副本外观翻转都会触发隐藏按钮布局。
  - `-[NSStatusBarWindow setVariableLength:]` 会将状态栏宽度约束优先级从 `750` 降至 `501`，改用固定正数 `statusItem.length` 可保持高优先级并避免布局抖动。
- **被证伪或放弃的替代方案**：
  - **更新 `button.image`**：`-[NSStatusItem _statusBarButtonDidSetImage]` 会调用 `_adjustLength` → 同步 `layoutIfNeeded` + `setNeedsDisplay:YES`，直接触发全套 2× 副本重绘，开销更高。
  - **空白 `NSStatusItem` + 独立悬浮 `NSWindow`**：虽然 `button.window.frame` 能拿到真实屏幕原点，但无法参与全屏菜单栏下滑弹簧动画、刘海/隐私指示灯裁剪、`Cmd` 拖拽重排、弹出菜单层级管理与录屏可见性，且原生状态栏条目本身已是实时 GPU `CAContext`，无需绕行。
  - **旧接口 `statusItem.view = ...`**：会置位 `_flags.customView = 1`，每次副本截图额外执行同步 `[CATransaction flush]`；继续挂载在 `statusItem.button` 下更优。
  - **用 `CAKeyframeAnimation` 替代 `CADisplayLink`**：纯 `CALayer` + `CADisplayLink` 已将 CPU 压至 ~1%，改用 `CAKeyframeAnimation` 最多再省不足 0.9%，却会引入 `CAMediaTiming` 暂停/恢复、重锚定、失去设备像素对齐与离屏 `cacheDisplay` 模型层同步等高复杂度风险，性价比不成立。
- **可行性小实验（前期已于临时分离工作树验证，现已清理）**：
  - **小实验：纯 `CALayer` 子图层驱动滚动与卡拉OK进度能否在真实菜单栏实时 60 fps 更新并消除副本重绘** —— 做法：将 `MenuBarMarqueeLabel` 改为 `wantsUpdateLayer = true` + 5 层 `CALayer` 子图层树，逐帧只更新子图层 `position`/`bounds`、不置 `needsDisplay = true`；结论：活跃屏幕真实菜单栏 60 fps 实时流畅更新（经实机 2×8 秒肉眼预览确认），副本重绘归零，CPU 降幅 96.8%–98.0%，离屏卡拉OK比对 36/36 全过、静止空闲 0/9 异常重绘、CoreGraphics 日志 0 报错；证据：`StatusItemKaraokeCostProbes` 从 34.8%/43.9% 降至 1.1%/1.1%（`0.0 draws/s`），`StatusItemScrollCostProbes` 从 44.3%/44.0% 降至 1.0%/0.9%（`0.0 draws/s`）。

## 提议方案

### 1. `MenuBarMarqueeLabel` 改为纯 `CALayer` 渲染与动画

- **保留 `NSControl` + `MenuBarMarqueeLabelCell` 身份与全部外部 API**：继续使用 `MenuBarMarqueeLabelCell` 渲染位图并按外观/缩放/色彩空间/已唱状态缓存，确保文字排版、字距、emoji 裁剪与阴影/外观适配与原实现逐像素一致；不改对外方法与属性签名。
- **切到 `wantsUpdateLayer = true` 的图层托管模式**：移除 `draw(_:)`，覆盖 `wantsUpdateLayer` 返回 `true`；初始化时启用 `wantsLayer = true` 与 `clipsToBounds = true`（遵循 AppKit layer-backing 约定，不直接写 `layer?.masksToBounds = true`）；覆盖 `intrinsicContentSize` 返回 `(NSView.noIntrinsicMetric, NSView.noIntrinsicMetric)`，避免在任何布局路径中意外触发 `cellSizeForBounds:`。
- **5 层 `CALayer` 子图层结构**（全部关闭隐式动画 `actions`、使用 `.nearest` 缩放滤波、`edgeAntialiasingMask = []`、`contentsGravity = .resize`）：
  - `textContainerLayer`：承载整行歌词文本区域，对齐 `textFrame`，水平滚动只更新其 `position`。
  - `sungClipLayer` + `sungImageLayer`：位于左半侧（锚点 `(0, 0)`），宽度等于 `sungWidth`（设备像素对齐），裁切并显示已唱颜色位图。
  - `unsungClipLayer` + `unsungImageLayer`：位于右半侧（锚点 `(1, 0)`，`position.x = width`，`bounds.origin.x = sungEdge`），裁切并显示原色位图；无进度或进度为 0 时直接隐藏 `sungClipLayer`、展开 `unsungClipLayer` 占满整行。
- **精准区分「实时动画更新」与「静态快照同步」**：
  - **每帧动画推进**（`scrollPosition` / `sungWidth` 变化）：只关闭 Core Animation 隐式事务动画并更新子图层 `position` / `bounds` / `isHidden`（首次进入已唱状态时懒加载已唱位图），**绝不调用 `needsDisplay = true`**。活跃屏幕通过 `CAContext` 由 GPU 以 60 fps 实时呈现，且不惊动任何后台副本。
  - **低频内容/配置变化**（`setStringValue` 换新行、`discardSungBitmaps` 换强调色/自定义进度色、`setFrameSize`、`viewDidChangeBackingProperties`、以及从播放切到暂停且已发生位移或进度推进）：更新子图层内容与几何，并触发一次 `needsDisplay = true`，让后台非活跃屏幕的静态副本在换行、换色或暂停时保持同步。
  - **外观变化**（`viewDidChangeEffectiveAppearance()`）：静默按最新 `effectiveAppearance` 更新子图层 `contents`，**绝不触发 `needsDisplay = true`**，防止 AppKit 副本截图翻转外观时陷入无限循环。
  - **`updateLayer()`**：调用 `drawingObserver?()`（让探针继续准确统计视图级重绘次数），确保子图层挂接并同步当前外观位图与几何，使离屏 `cacheDisplay(in:to:)` 快照与实机呈现完全一致。

### 2. 简化 `MenuBarLyricsController` 状态栏视图树与固定长度

- **用轻量手算布局容器 `MenuBarLyricsContentView` 替代 `HStackView` + `SnapKit`**：移除状态栏条目内部的 `NSStackView` 与 Auto Layout 约束，使用 `translatesAutoresizingMaskIntoConstraints = true`、`autoresizingMask = [.width, .height]` 的普通 `NSView` 子类，在 `layout()` 中直接给 `marqueeLabel`（183 × 24）和三个播放按钮（各 24 × 24，歌词与按钮间距 6 pt，按钮间距 4 pt）设置垂直居中于 `bounds.height` 的 `frame`（视觉排布与现有一致，且消除 22 pt 菜单栏高度下 24 pt 子视图的约束冲突）。
- **隐藏播放按钮时真正从视图树移除**：当 `controlsVisible == false` 时，对 `previousButton`、`playPauseButton`、`nextButton` 执行 `removeFromSuperview()`；开启时再添加回容器视图，彻底避免隐藏按钮被外观翻转唤醒布局。
- **使用固定正数 `statusItem.length` 并仅在变化时更新**：按 `controlsVisible` 计算目标宽度（183 pt 或 269 pt），创建及更新状态栏条目时直接赋予固定正数长度；在 `layoutLyricStatusItemContents()` 中仅当容器未挂载、按钮显示状态改变、或目标宽度与当前长度不一致时才修改视图树与 `statusItem.length`，消除每次切换 App（`didActivateApplicationNotification`）时的无效布局与几何通知。

### 3. 更新探针断言并补齐无头单元测试

- 新增无头单元测试 `MenuBarMarqueeLabelLayerTests`，锁定 `wantsUpdateLayer == true`、`intrinsicContentSize` 为无固有尺寸、动画推进 `scrollPosition`/`sungWidth` 不置位 `needsDisplay` 且不触发 `drawingObserver`，而换行/换色仍同步置位 `needsDisplay`。
- 更新真实状态栏探针：
  - `StatusItemDrawingErrorProbes` 改为断言初始沉淀阶段发生过绘制（`settleDrawCount > 0`）、测量窗口内进度确实推进（`positionUpdates.count > 0`）、推进期间视图级重绘为 0（`drawCountsBySource` 总和为 0），且 CoreGraphics 日志无报错。
  - `StatusItemKaraokeCostProbes` 与 `StatusItemScrollCostProbes` 增加断言：在真实菜单栏推进期间，`MenuBarMarqueeLabel` 不触发任何逐帧视图级重绘（`drawsPerSecond == 0`），确保后续改动不会退回副本截图风暴。

### 非目标

- **不调整桌面浮动歌词窗口的隐藏方式**：`KaraokeLyricsController` 在暂停隐藏时保留透明可见窗口而非 `orderOut`，属于桌面歌词模块，与菜单栏渲染解耦，另行跟进。
- **不改动 `MediaRemoteAdapter` 或播放器轮询机制**：媒体状态读取不在菜单栏绘制链路内，避免扩大回归面。
- **不改动桌面小组件刷新策略**：桌面小组件由 `WidgetKit` / `chronod` 驱动，与菜单栏状态栏条目完全独立。
- **不改动 macOS 26 以下的 `MarqueeLabel` 路径**：旧系统不走 macOS 26+ 的双轨场景状态栏，保持原样。
- **不改变「菜单栏卡拉OK进度」设置的默认值与位置**：是否在大幅降耗后默认开启该开关属于产品决策，不在本次渲染重构内捆绑更改。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `LyricsXPackage/Sources/LyricsXFoundation/MenuBarMarqueeLabel.swift` · `MenuBarMarqueeLabel` | 修改 | 改为 `wantsUpdateLayer = true` + 5 层 `CALayer` 子图层树；逐帧仅改图层几何不置 `needsDisplay`；覆写 `intrinsicContentSize` 与 `viewDidChangeEffectiveAppearance`；移除 `draw(_:)` 与 `deviceScale(of:)` | 绕开 `NSStatusBarWindow` 副本重绘通知，保持 60 fps 实时 GPU 合成与逐像素一致 | 1 |
| `LyricsXPackage/Tests/LyricsXFoundationTests/MenuBarMarqueeLabelLayerTests.swift` · `MenuBarMarqueeLabelLayerTests` | 新增 | 单元测试验证 `wantsUpdateLayer`、`intrinsicContentSize`、滚动与进度推进不置 `needsDisplay`、换行/换色/暂停同步 `needsDisplay` | 快速无头回归测试，锁死零逐帧重绘不变量 | 2 |
| `LyricsXPackage/Tests/MenuBarLyricsTests/StatusItemDrawingErrorProbes.swift` · `StatusItemDrawingErrorProbes` | 修改 | 改为检查 `settleDrawCount > 0`、`positionUpdates.count > 0`、推进期间零视图重绘及零 CoreGraphics 报错 | 原断言依赖每帧触发 `draw(_:)`，纯图层模式下推进期重绘次数变为 0 | 2 |
| `LyricsXPackage/Tests/MenuBarLyricsTests/StatusItemKaraokeCostProbes.swift` · `StatusItemKaraokeCostProbes` | 修改 | 新增推进期间 `drawCountsBySource` 总和为 0 的断言 | 锁死卡拉OK进度推进不再触发副本重绘 | 2 |
| `LyricsXPackage/Tests/MenuBarLyricsTests/StatusItemScrollCostProbes.swift` · `StatusItemScrollCostProbes` | 修改 | 滚动比较中补充断言 `MenuBarMarqueeLabel` 每次移动的重绘次数为 0 | 锁死长句滚动不再触发副本重绘 | 2 |
| `LyricsXPackage/Sources/LyricsXFoundation/MenuBarLyricsContentView.swift` · `MenuBarLyricsContentView` | 新增 | 手算 frame 容器：布局歌词与按钮、关闭按钮时 `removeFromSuperview()`、非按钮区域 `hitTest` 穿透 | 消除 Auto Layout 与隐藏按钮外观翻转开销，并纳入包内单测 | 3 |
| `LyricsXPackage/Tests/LyricsXFoundationTests/MenuBarLyricsContentViewTests.swift` · `MenuBarLyricsContentViewTests` | 新增 | 无头单测验证固定宽度、隐藏移除、居中布局与点击穿透（含 flipped 宿主） | 锁死手算容器布局与事件路由不变量 | 3 |
| `LyricsXPackage/Tests/StatusItemProbeSupport/StatusItemFixedLengthProbe.swift` + `StatusItemProbeProtocol.swift` + `StatusItemProbeHost.swift` + `MenuBarLyricsTests/StatusItemFixedLengthProbes.swift` | 新增 / 修改 | 真实固定长度状态栏探针：验证正数 `statusItem.length`（183/269）自动尺寸、flipped `NSStatusBarButton` 点击穿透及重复刷新与推进零重绘 | 在真实 macOS 27 状态栏条目上实证固定长度与手算容器行为 | 3 |
| `LyricsX/Controller/MenuBarLyricsController.swift` · `MenuBarLyricsController` | 修改 | 移除 `HStackView`、`SnapKit` 与 `UIFoundation` 导入；接入 `MenuBarLyricsContentView`；改用固定正数 `statusItem.length` 仅在变化时更新（不再手动写 `button.frame`） | 简化状态栏视图树并消除切换 App 时的无效重排 | 3 |
| `Documentations/Internal/MenuBarLyricsRendering.md` | 修改 | 更正 macOS 26/27 双轨渲染机制说明，记录纯 `CALayer` 结构、手算容器、探针变化与最新实测数据 | 保持实现说明与真实实现一致 | 4 |
| `Documentations/Glossary.md` | 修改 | 更新「截图副本（replicant）」词条，区分活跃屏实时 `CAContext` 与后台副本角色 | 消除术语表中的过时假设 | 4 |
| `CLAUDE.md` | 修改 | 同步 `MenuBarLyricsTests` 相关测试说明 | 保持项目协作指南与测试断言同步 | 4 |

## 架构图

### 每帧动画管线对比（改造前 vs 改造后）

```text
BEFORE (CPU Snapshot Storm, ~35–44% CPU, 286–1228 draws/s)
==========================================================
CADisplayLink (60 Hz)
  └─> MenuBarMarqueeLabel.advanceMotion()
        └─> scrollPosition / sungWidth didSet
              └─> needsDisplay = true
                    └─> NSViewNeedsDisplayInRectNotification
                          └─> NSStatusBarWindow._viewAttaching observer
                                └─> -[NSStatusItem _updateReplicantsUnlessMenuIsTracking:]
                                      ├─> ActiveSnapshot:   flip appearance x2 -> layoutSubtreeIfNeeded x2 -> cacheDisplay + CPU blur
                                      ├─> InactiveSnapshot: flip appearance x2 -> layoutSubtreeIfNeeded x2 -> cacheDisplay + CPU blur
                                      └─> Main window + 2 replicant windows -> displayIfNeeded -> CA::Transaction::commit()

AFTER (Pure CALayer Live GPU Compositing, ~1% CPU, 0 draws/s)
=============================================================
CADisplayLink (60 Hz)
  └─> MenuBarMarqueeLabel.advanceMotion()
        └─> scrollPosition / sungWidth didSet
              └─> CATransaction (disableActions = true)
                    └─> update sublayer position / bounds / isHidden ONLY (NO needsDisplay)
                          └─> NSStatusBarWindow.contentView CAContext (primaryPresentation)
                                └─> WindowServer GPU composites live CALayerHost at 60 fps

Low-frequency events (setStringValue / discardSungBitmaps / setFrameSize / backing change / pause):
  └─> update sublayer contents & geometry + needsDisplay = true (1x)
        └─> syncs background ActiveSnapshot / InactiveSnapshot for inactive displays
```

### `MenuBarMarqueeLabel` 内部 5 层 `CALayer` 树

```text
MenuBarMarqueeLabel : NSControl  (wantsLayer = true, wantsUpdateLayer = true, clipsToBounds = true)
  └─ backing CALayer (clipped to 183 x 24)
       + └─ textContainerLayer : CALayer  (anchorPoint=(0,0), position=textFrame.origin, bounds=(0,0,w,h))
            + ├─ sungClipLayer : CALayer  (masksToBounds=true, anchorPoint=(0,0), position=(0,0), bounds=(0,0,s,h))
            + │    └─ sungImageLayer : CALayer   (contents=sung CGImage, contentsGravity=.resize, filter=.nearest)
            + └─ unsungClipLayer : CALayer (masksToBounds=true, anchorPoint=(1,0), position=(w,0), bounds=(s,0,w-s,h))
            +      └─ unsungImageLayer : CALayer (contents=plain CGImage, contentsGravity=.resize, filter=.nearest)
```

## 界面原型图

### 状态 A：仅歌词（`controlsVisible == false`，宽度 183 pt）

```text
┌─ NSStatusItem (length = 183) ───────────────────────────────┐
│ ┌─ NSStatusBarButton (183 x thickness) ───────────────────┐ │
│ │ ┌─ + MenuBarLyricsContentView : NSView (183 x height) ┐ │ │
│ │ │ ┌─ ~ marqueeLabel : MenuBarMarqueeLabel (183 x 24)┐ │ │ │
│ │ │ │  [textContainerLayer -> sung/unsung CALayers]   │ │ │ │
│ │ │ └─────────────────────────────────────────────────┘ │ │ │
│ │ └─────────────────────────────────────────────────────┘ │ │
│ └─────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────┘
  (previousButton / playPauseButton / nextButton removed from superview)
```

### 状态 B：歌词 + 播放控制按钮（`controlsVisible == true`，宽度 269 pt）

```text
┌─ NSStatusItem (length = 269) ───────────────────────────────────────────────────────┐
│ ┌─ NSStatusBarButton (269 x thickness) ───────────────────────────────────────────┐ │
│ │ ┌─ + MenuBarLyricsContentView : NSView (269 x height) ────────────────────────┐ │ │
│ │ │ ┌─ ~ marqueeLabel (183x24) ┐ 6pt ┌Prev┐ 4pt ┌Play┐ 4pt ┌Next┐               │ │ │
│ │ │ │  MenuBarMarqueeLabel     │     │24² │     │24² │     │24² │               │ │ │
│ │ │ └──────────────────────────┘     └────┘     └────┘     └────┘               │ │ │
│ │ └─────────────────────────────────────────────────────────────────────────────┘ │ │
│ └─────────────────────────────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────────────────┘
```

### 视图层级树

```text
  MenuBarLyricsController
    lyricStatusItem : NSStatusItem (fixed length: 183 or 269)
      button : NSStatusBarButton (menu: statusBarMenu in combined mode)
-       contentStackView : HStackView (SnapKit edges constraints)
+       contentView : MenuBarLyricsContentView : NSView (autoresizingMask: [.width, .height])
~         marqueeLabel : MenuBarMarqueeLabel : NSControl (macOS 26+) / MarqueeLabel (macOS < 26)
            data source: displayedScreenLyrics, PlaybackState
          previousButton : MenuBarControlButton : NSButton (only in hierarchy when controlsVisible; action: previousAction)
          playPauseButton : MenuBarControlButton : NSButton (only in hierarchy when controlsVisible; action: playPauseAction)
          nextButton : MenuBarControlButton : NSButton (only in hierarchy when controlsVisible; action: nextAction)
```

## 详细设计

### `MenuBarMarqueeLabel` 图层托管与更新入口

```swift
@available(macOS 26, *)
public final class MenuBarMarqueeLabel: NSControl {
    public override var wantsUpdateLayer: Bool { true }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    private let textContainerLayer = MenuBarMarqueeLabel.makePassiveLayer()
    private let sungClipLayer = MenuBarMarqueeLabel.makePassiveLayer(masksToBounds: true)
    private let sungImageLayer = MenuBarMarqueeLabel.makePassiveLayer()
    private let unsungClipLayer = MenuBarMarqueeLabel.makePassiveLayer(anchorPoint: CGPoint(x: 1, y: 0), masksToBounds: true)
    private let unsungImageLayer = MenuBarMarqueeLabel.makePassiveLayer()

    private var appliedUnsungBitmapKey: BitmapKey?
    private var appliedSungBitmapKey: BitmapKey?

    public override func updateLayer() {
        drawingObserver?()
        ensureLayerHierarchy()
        updateLayerContents()
        updateLayerGeometry()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateLayerContents()
    }
}
```

- **位图渲染与外观上下文**：在 `updateLayerContents()` 中通过 `effectiveAppearance.performAsCurrentDrawingAppearance { ... }` 渲染位图。由于 `performAsCurrentDrawingAppearance` 返回 `Void`，位图结果必须写入闭包外的局部 `CGImage?` 变量后再赋给子图层 `contents`。
- **子图层几何更新算法**：
  - 所有子图层操作包裹在 `CATransaction.begin()` / `CATransaction.setDisableActions(true)` / `CATransaction.commit()` 内。
  - `textContainerLayer.position = textFrame.origin`，`bounds = CGRect(origin: .zero, size: textFrame.size)`。
  - 若 `sungWidth` 存在且 `> 0` 且已唱位图非空：设 `clampedSungWidth = min(sungWidth, textFrame.width)`；`sungClipLayer.isHidden = false`，`bounds = CGRect(x: 0, y: 0, width: clampedSungWidth, height: textFrame.height)`，`sungImageLayer.bounds = CGRect(origin: .zero, size: textFrame.size)`；`unsungClipLayer.isHidden = clampedSungWidth >= textFrame.width`，`position = CGPoint(x: textFrame.width, y: 0)`，`bounds = CGRect(x: clampedSungWidth, y: 0, width: max(0, textFrame.width - clampedSungWidth), height: textFrame.height)`，`unsungImageLayer.bounds = CGRect(origin: .zero, size: textFrame.size)`。
  - 否则：`sungClipLayer.isHidden = true`，`unsungClipLayer.isHidden = false`，`unsungClipLayer.position = CGPoint(x: textFrame.width, y: 0)`，`unsungClipLayer.bounds = CGRect(origin: .zero, size: textFrame.size)`，`unsungImageLayer.bounds = CGRect(origin: .zero, size: textFrame.size)`。
- **帧更新与快照同步边界**：
  - `scrollPosition.didSet`：仅调用 `updateLayerGeometry()` 与 `scrollPositionObserver?(scrollPosition)`。
  - `sungWidth.didSet`：若 `sungWidth` 非空且大于 0 且 `sungImageLayer.contents == nil`，先调用 `updateLayerContents()` 懒加载已唱位图；再调用 `updateLayerGeometry()` 与 `sungWidthObserver?(sungWidth)`。
  - `setStringValue`：更新 `fieldSize`、清空缓存与已应用 key、同步更新子图层内容与几何，并设 `needsDisplay = true`。
  - `discardSungBitmaps`：清除 `cachedBitmaps` 中 `isSung == true` 项与 `appliedSungBitmapKey`、清零 `sungImageLayer.contents`；若当前存在 `sungWidth`，立即刷新 `updateLayerContents()`、`updateLayerGeometry()` 并设 `needsDisplay = true`。
  - `setPlaybackPaused(true)`：仅当从播放态切入暂停态且文本非空、已有位移或已唱进度时，设一次 `needsDisplay = true` 同步后台静态副本。
  - `setFrameSize` / `viewDidChangeBackingProperties`：更新 `fieldSize`（backing 变化时）、子图层内容与几何，并设一次 `needsDisplay = true`。

### `MenuBarLyricsContentView` 手算布局容器（位于 `LyricsXFoundation`）

```swift
public final class MenuBarLyricsContentView: NSView {
    public static let lyricsWidth: CGFloat = 183
    public static let lyricsHeight: CGFloat = 24
    public static let lyricsToControlsGap: CGFloat = 6
    public static let controlButtonSize: CGFloat = 24
    public static let controlSpacing: CGFloat = 4

    public static func requiredWidth(showsControls: Bool, controlButtonCount: Int = 3) -> CGFloat {
        guard showsControls, controlButtonCount > 0 else { return lyricsWidth }
        return lyricsWidth
            + lyricsToControlsGap
            + CGFloat(controlButtonCount) * controlButtonSize
            + CGFloat(controlButtonCount - 1) * controlSpacing
    }
}
```

- 隐藏播放控制时对三个 `MenuBarControlButton` 执行 `removeFromSuperview()`；`hitTest(_:)` 仅命中挂载中的播放按钮，歌词区与间隙返回 `nil` 穿透至 `NSStatusBarButton`。
- `MenuBarLyricsController.setupLyricStatusItem()` 直接按 `MenuBarLyricsContentView.requiredWidth(showsControls: controlsVisible)` 创建固定长度状态栏条目；`layoutLyricStatusItemContents()` 仅在容器未挂载、显示控制按钮状态变化或目标宽度改变时才更新 `contentView` 与 `lyricStatusItem.length`，不在应用切换通知上做多余操作。

## 影响

### 用户可见变化

- 菜单栏歌词（含长句滚动与卡拉OK进度）的外观、字体、位置、60 fps 流畅度及播放控制按钮交互均保持不变。
- 播放音乐时 LyricsX 与 WindowServer 的 CPU/GPU 占用显著下降，消除因状态栏歌词重绘引发的系统动画掉帧。
- 多显示器场景下，活跃屏幕的菜单栏以 60 fps 实时渲染滚动与卡拉OK进度；非活跃屏幕上的静态菜单栏在每次换行、换色和暂停时同步更新，不再逐帧跟随滚动或扫过进度。

### 可发现性

本改动是纯底层渲染与布局优化，不新增、修改或移除任何设置项、菜单项或快捷键；所有既有设置（包括隐藏偏好 `MenuBarLyricsScrollFramesPerSecond` 与卡拉OK进度颜色设置）照常生效。

### 平台与最低版本

- 最低支持系统版本保持不变。
- 纯 `CALayer` 渲染仅作用于 macOS 26 及以上的 `MenuBarMarqueeLabel`；macOS 26 以下仍使用 `MarqueeLabel`。
- `MenuBarLyricsContentView` 手算布局与固定长度状态栏条目在全部受支持 macOS 版本上统一生效。

## 落地步骤

1. ✅ **改造 `MenuBarMarqueeLabel` 为纯 `CALayer` 渲染** —— 改动地图第 1 行
   - 行为：`wantsUpdateLayer` 为 `true`，`intrinsicContentSize` 返回无固有尺寸，`clipsToBounds` 为 `true`。
   - 行为：5 层 `CALayer` 在 `updateLayer()`、换新行、外观变化、backing 变化、换进度色时正确渲染与裁切，离屏卡拉OK比对 36/36 通过。
   - 行为：`scrollPosition` 与 `sungWidth` 推进时只更新子图层几何与懒加载位图，不置 `needsDisplay = true`。
   - 行为：静止空闲探针零重绘，CoreGraphics 日志零报错。

2. ✅ **补齐无头单元测试并收紧真实状态栏探针断言** —— 改动地图第 2–5 行
   - 行为：`MenuBarMarqueeLabelLayerTests` 覆盖 `wantsUpdateLayer`、`intrinsicContentSize`、滚动/进度推进不触发 `needsDisplay` 与 `drawingObserver`、换新行/换色/暂停/关闭进度/改尺寸触发 `needsDisplay`。
   - 行为：`StatusItemDrawingErrorProbes` 断言初始沉淀有绘制、测量期有移动、推进期间零视图级重绘、CoreGraphics 零报错。
   - 行为：`StatusItemKaraokeCostProbes` 与 `StatusItemScrollCostProbes` 断言推进期间零视图级重绘。

3. ✅ **简化 `MenuBarLyricsController` 视图树并改用固定长度** —— 改动地图第 6–9 行
   - 行为：`MenuBarLyricsContentView` 手算歌词与播放按钮 frame、隐藏按钮时 `removeFromSuperview()`、非按钮区点击穿透，由 `MenuBarLyricsContentViewTests` 锁死。
   - 行为：`MenuBarLyricsController` 移除 `HStackView`、`SnapKit` 与 `UIFoundation` 依赖，固定正数 `statusItem.length` 仅在变化时赋值，App Debug 构建零新增告警通过。

4. ✅ **同步文档与记录最终实测数据** —— 改动地图第 10–12 行
   - 行为：更新 `Documentations/Internal/MenuBarLyricsRendering.md`、`Documentations/Glossary.md`、`CLAUDE.md`。
   - 行为：在提案「实测结果」填入最终基准数据并同步更新配套 `.html` 页面且通过样式校验。

## 实测结果

- **自动化验证**：
  - `queued-build swift test --package-path LyricsXPackage --filter "MenuBarMarqueeLabelLayerTests|MenuBarLyricsContentViewTests|KaraokeLineTimingTests|MenuBarLyricsLinePolicyTests|StatusItemFixedLengthProbes|StatusItemKaraokeProbes|StatusItemDrawingErrorProbes"` → `EXIT_CODE=0`（全部通过：`LyricsXFoundationTests` 32 条测试全过，含 `MenuBarMarqueeLabelLayerTests` 8 条、`MenuBarLyricsContentViewTests` 5 条/7 组参数、`KaraokeLineTimingTests` 13 条、`MenuBarLyricsLinePolicyTests` 6 条；`StatusItemFixedLengthProbes` 实测 `flipped=true`、`183×22` / `269×22`、`moves=22`、`draws=0`；`StatusItemKaraokeProbes` 36/36 零问题；`StatusItemDrawingErrorProbes` 0 报错）。
  - 亮屏状态下运行 `queued-build swift test --package-path LyricsXPackage --filter "StatusItemKaraokeCostProbes|StatusItemScrollCostProbes|StatusItemIdleRedrawProbes"` → `EXIT_CODE=0`（`StatusItemIdleRedrawProbes` 0/9 异常重绘，滚动与卡拉OK推进均 `0.0 draws/s`，实测数据见下表）。
  - `queued-build swift test --package-path LyricsXPackage --filter StatusItemTextParityProbes` → 28/32 逐像素一致，其余 4 项为 `"Señorita 🎵" @0.0` 在 4 种外观下 8 px 彩色 emoji 差异，与基线 `develop`（`b2cd0ca3`）在 macOS 27.2.1（Build 26B131）上的字节输出完全相同。
  - `queued-build swift-xcode-build build --project LyricsX.xcodeproj --scheme LyricsX --configuration Debug` → `BUILD SUCCEEDED`，本次改动文件零告警。
- **真实状态栏性能实测（macOS 27.2.1，M3 Ultra，Debug 构建）**：

  | 场景 | 改造前（`needsDisplay` 基线） | 改造后（纯 `CALayer`） | CPU 降幅 |
  |---|---|---|---|
  | 卡拉OK进度，无按钮 | 34.8% CPU · 286.1 draws/s | **1.2% CPU** · 47.9 moves/s · **0.0 draws/s** | -96.6% |
  | 卡拉OK进度 + 3 播放按钮 | 43.9% CPU · 1005.4 draws/s | **1.0% CPU** · 47.2 moves/s · **0.0 draws/s** | -97.7% |
  | 长句滚动，无按钮（3 次中位数） | 44.3% CPU · 350.7 draws/s（textField 48.5%） | **0.9% CPU** · 58.2 moves/s · **0.0 draws/s** | -98.0% |
  | 长句滚动 + 3 播放按钮 | 44.0% CPU · 1228.1 draws/s（textField 53.8%） | **0.9% CPU** · 58.5 moves/s · **0.0 draws/s** | -98.0% |
  | 静止空闲（3 种旁邻 × 3 次启动） | 0/9 异常重绘 | **0/9 异常重绘**（全部 0.0% · 0 draws/s） | — |

- **未做的验证**：未在独立多显示器物理配置下验证非活跃副屏静态副本的切换观感（单屏实机 2×8 秒预览已确认活跃屏 60 fps 流畅度与外观）。

## 后续项

- **桌面浮动歌词隐藏时 `orderOut`**：暂停隐藏桌面歌词时当前保持透明可见窗口，需单独评估与实现以进一步降低 WindowServer 合成开销。
- **`MediaRemoteAdapter` 状态读取与桌面小组件刷新频率**：各自独立排查与优化，不与状态栏渲染混在同一次变更。
- **是否将「菜单栏卡拉OK进度」改为默认开启**：待本次性能改造落地验证稳定后，再单独评估默认开关策略。
- **移除 `MarqueeLabel` 依赖**：待项目最低系统版本升至 macOS 26 时再统一清理旧路径。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-19 | Created & Accepted | 采样与 AppKit 27.2 逆向证实活跃屏幕状态栏为实时 `CAContext`、性能瓶颈在于 `needsDisplay` 触发双副本 CPU 截图与隐藏按钮布局；用户明确要求保留 60 fps 流畅度，经实机预览确认纯 `CALayer` 效果后批准本提案并限定范围为菜单栏歌词渲染优化 |
| 2026-12-19 | 放弃 `CAKeyframeAnimation`、独立悬浮窗与 `button.image` | 纯 `CALayer` + `CADisplayLink` 已将 CPU 从 ~44% 压至 ~1% 且保留设备像素步进与暂停/重锚定简洁性；`button.image` 会触发副本截图，悬浮窗丢失系统菜单栏交互特性 |
| 2026-12-19 | 实现完成，待用户看过后收尾 | 完成纯 `CALayer` 渲染、手算容器、固定长度状态栏、无头单测、真实固定长度探针与全部文档同步，并通过两轮独立代码审查；先在本地合进常驻 `develop` 检出（不推送），待用户实机验收后经 `finish-feature` 正式编号落地 |
| 2026-12-20 | 修正 `textFrame` 纵向基线偏高 0.5 pt（1 px） | 验收对比发现沿用 `MLMarqueeLabel` 的 `.rounded(.up)`（`4.0 pt`）比 AppKit `NSStatusBarButtonCell` 对 >13 pt 字体的菜单栏基线（40 px）偏高 0.5 pt；改为按设备像素向下取整居中（Retina 下精确 `3.5 pt`），补齐红转绿回归测试并同步参照探针 |
| 2026-12-20 | Implemented（编号 0037） | 用户实机验收确认后正式落地 `develop` 并编号 `0037`。文档判断：已更新实现说明 [MenuBarLyricsRendering.md](../Internal/MenuBarLyricsRendering.md)，属底层渲染与布局优化、无新增用户可见交互，不需要配使用指南；已同步更新术语表 [Glossary.md](../Glossary.md) 中的「截图副本（replicant）」词条，未引入新术语 |
