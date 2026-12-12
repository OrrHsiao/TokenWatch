# 主窗口总览页重设计文件

- 以[设计与开发约束](../../superpowers/specs/2026-12-12-dashboard-overview-redesign-design.md)为开发依据。
- `Main.dc.html`：整页设计（深色，近 7 天）。趋势图通过 `<dc-import name="TrendA">` 引入。
- `TrendA.dc.html`：用户选定的趋势图方案 A，即读数式堆叠柱，参考 macOS「屏幕使用时间」。支持悬停读数和 Tokens / 费用切换。
- 在线画布（仅作者可见）：<https://claude.ai/artifact/VRGd6CxFQWpyNKCNb8exoB>，另含未采用的方案 B、C。

两个 `.dc.html` 是 Claude Design 画布的源文件，依赖画布运行时（`support.js`），不能直接用浏览器打开；在本地只作为结构、尺寸和色值的参考。

## 数据说明

- 总量、费用、请求数、缓存命中率、token 构成，以及各来源和模型的 token 数，来自 2026-12-12 的一份真实 7 天统计。
- 项目名已替换为演示数据名称（TokenWatch、CoreEngine、DevTools、AgentFlow、PromptKit）。
- 环比、会话数、按模型和项目拆分的费用、时段分布、活跃日历都是示意值，实现时由本地记录计算。

## 主题

配色全部沿用现有 `DashboardPalette`，不引入新主题，对照表见设计约束文档的「视觉规范」。
