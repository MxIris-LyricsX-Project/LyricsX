# 设置窗口的尺寸（旧窗口，已删除）

> 这份说明讲的是 storyboard 做的旧设置窗口：`NSTabViewController` 切 tab 时怎么按选中页的 `fittingSize` 定窗口尺寸、
> 约束优先级为什么是 700、实验室页为什么改成可滚动，以及怎么离屏检查一页的布局。
> [0006](../Evolutions/0006-swiftui-settings.md) 把设置窗口换成了 UIFoundation 的 SwiftUI 窗口，旧窗口连同这些做法都删掉了。

现在的窗口有两种样式：侧栏样式宽度固定、高度可调，各页在表单里滚动；经典工具栏样式由 UIFoundation 按每页的理想高度定窗口、不可缩放。
尺寸怎么定见[设置窗口](SettingsWindow.md)「窗口尺寸」。

这份文件只为让旧提案里的链接不断。旧的全文在 git 历史里：
`git log --format='%h %s' -- Documentations/Internal/PreferenceWindowSizing.md` 找到把它改成这份指针的那次提交，
再 `git show <那次提交>^:Documentations/Internal/PreferenceWindowSizing.md`。
