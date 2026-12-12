# 主窗口「总览」页重设计：设计与开发约束

日期：2026-12-12。状态：用户已确认设计，趋势图选定方案 A；本次只记录设计，未修改应用实现，待后续开发。

## 交付物

- [本地设计源与说明](../../design/dashboard-overview-redesign/README.md)：`Main.dc.html`（整页）与 `TrendA.dc.html`（趋势图方案 A），示例项目名已替换为演示数据。
- 在线设计画布（Claude Design，仅作者可见）：<https://claude.ai/artifact/VRGd6CxFQWpyNKCNb8exoB>。画布上另有未采用的方案 B、C，仅作参考。
- 现状对照：[`snapshots/raw/zh-Hans/02-overview.png`](../../../snapshots/raw/zh-Hans/02-overview.png)。

## 用户明确的决定（优先于其他内容）

1. 范围是主窗口「总览」页，即 `DashboardViewController` 的 overview 内容。小组件、会话、设置页不在此次范围。
2. **主题色保持 App 原有的 `DashboardPalette`**。用户否决了改用靛紫、青碧、琥珀等新主题，因此不新增主题、不改强调色。
3. **趋势图采用方案 A**：读数式堆叠柱，参考 macOS「屏幕使用时间」。不在柱状图上叠加费用折线，不做双 Y 轴；Tokens 与费用通过分段控件切换。
4. 目标是更紧凑、统计更全面。

## 现状问题

- **不紧凑**：只有 3 张 KPI 卡，单卡约 128pt 高、数值 28pt；来源占比卡下半部分空置；时间范围用 5 个独立大按钮。
- **可读性差**：模型、项目排行把文字压在粗色条上，底部行被截断；趋势图 X 轴标签折成两行，Token 线和费用线几乎重叠。
- **统计不全**：没有环比、日均、峰值、真实会话数、token 构成可视化和活跃时段；模型与项目没有费用和占比列。
- **标签错误**：「会话数」卡片实际显示的是 `entryCount`（请求记录数）。

## 参考与取舍

| 参考 | 借鉴点 | 用在 |
|---|---|---|
| macOS「屏幕使用时间」 | 顶部大号读数（默认日均，悬停显示当天）、分类堆叠柱、日均虚线、右侧 Y 轴、底部图例带合计 | 趋势图（方案 A） |
| Vercel / Stripe 后台 | 紧凑 KPI 卡 + 环比标签 | KPI 行 |
| ccusage | 表格列出 Tokens / 费用 / 占比 | 模型、项目排行 |
| GitHub 贡献图 | 年度活跃日历 + 连续天数 | 活跃日历 |
| Anthropic Console 用量图（方案 B，未采用） | 按模型分组堆叠 + 悬停明细卡 | — |
| Stripe / OpenAI 环比图（方案 C，未采用） | 本期与上期并排柱 | 可选：在读数中补「较上周同日」 |

## 页面布局

基准为默认窗口 1180×840。现有侧边栏宽 244pt，内容区宽度 = 1180 − 244 − 2×24 = 888pt；设计稿把侧边栏画成 220pt（内容 912pt），见「可选项」。

页面边距：上 22、左右 24、下 28；行间距 12。整页约 1140pt 高，可纵向滚动。首屏显示页头、KPI、趋势图和第三行的开头。

| 顺序 | 区块 | 约高 | 结构 |
|---|---|---|---|
| 1 | 页头 | 46 | 标题 + 副标题；右侧数据源下拉、范围分段控件、刷新图标按钮 |
| 2 | KPI 行 | 86 | 6 张等宽小卡，间距 10 |
| 3 | 用量趋势（方案 A） | 340 | 通栏 |
| 4 | Token 构成 / 来源分布 / 活跃时段 | 216 | 三等分，间距 10，同高 |
| 5 | 模型排行 / 项目排行 | 214 | 二等分表格，间距 10 |
| 6 | 活跃日历 | 164 | 通栏 |

卡片统一为圆角 8pt、1pt 边框，内边距 12×14。macOS 26 上继续使用 `DashboardGlassCardView`；设计稿里的平色只是非玻璃环境下的对照。

## 视觉规范（映射到现有色板）

深色值取自 `DashboardPalette`。浅色沿用各 token 已有的 light 值；标注「新增」的需要补浅色值。

| 用途 | 深色 | 对应 token / 说明 |
|---|---|---|
| 页面底色 | `#0B0F14` | `appBackground` |
| 侧边栏 | `#05070A` | `sidebarBackground` |
| 卡片 | `#151B23` | `panelBackground`（玻璃回退色） |
| 卡片边框 | `#2B3440` | `border` |
| 分隔线 / 网格 | `#223041` | `subtleBorder` |
| 主文字 | `#F5F7FA` | `primaryText` |
| 次要文字（含 10–11pt 小字） | `#9CA3AF` | `secondaryText`；`mutedText` 对比度不足 4.5:1，只用于非文字元素 |
| 强调色 | `#5AA2FF` | `accent` |
| 范围选中态 | 强调色 32% 底 + 50% 内描边 | `rangeSelectedBackground` / `rangeSelectedBorder` |
| 侧栏选中态 | 强调色 24% 底 | `navigationSelectedBackground` |
| 环比上升 | `#5FE3A1` 字 + 14% 同色底 | `green`；下降用 `chartRed` `#F87171`，颜色只表示方向 |
| 日均线 | `#F5C451` 1pt 虚线 | `yellow` |
| 系列色 | 蓝 `#5AA2FF`、绿 `#4ADE80`、琥珀 `#FBBF24`、青 `#36C6D9`、红 `#F87171`、紫 `#A78BFA` | `DashboardColors.palette` 原顺序 |
| Token 类型 | 输入 蓝、输出 绿、缓存读取 `#3E5874`、缓存写入 紫、推理 `#F472B6` | 新增：缓存读取色、推理色 |
| 时段柱 | 峰值 `#5AA2FF`，其余 `#2F4A6B` | 新增 |
| 日历色阶 | `#1A222C` `#173A5E` `#1F5A94` `#2F7FD0` `#5AA2FF` | 新增；浅色建议 `#EEF2F7` `#C7DDF9` `#8DBBF5` `#4C8FE8` `#2563EB` |

**来源颜色**：建议按 `ProviderID` 固定分配（Claude Code 蓝、Codex 绿、opencode 琥珀、Antigravity 青、DeepSeek Harness 紫），切换时间范围时颜色不变。现有实现按排名取色，时间范围变化时同一来源会变色。

**字体**：系统字体（SF Pro / 苹方）；所有数值用 `monospacedDigitSystemFont`。标题 20pt bold，卡片标题 13pt semibold，KPI 数值 22pt semibold，读数 24pt semibold，正文 12pt，辅助 11pt，坐标轴 10pt。

## 各模块规格

### 1. 页头

- 标题「用量总览」。副标题格式为 `{日期范围} · {有用量的来源数} 个来源有用量 · {项目数} 个项目`，例如「12月6日 – 12月12日 · 2 个来源有用量 · 14 个项目」。当天显示「12月12日（今天）」，全部显示「2026年6月 – 2026年12月」。
- 数据源下拉保持现有行为。
- 范围改为一个分段控件（当天 / 7天 / 30天 / 全部），高 28pt，选中项用范围选中态。各项仍是独立按钮，并保留 `DashboardRange.*` identifier。
- 刷新改为 30×30 图标按钮，保留 `DashboardRefreshButton` identifier 和「立即刷新」辅助标题；加载时显示转圈。

### 2. KPI 行（6 张）

每张卡依次为：标签 11pt → 数值 22pt → 辅助行 11pt，内边距 10×12。

| 卡片 | 数值 | 辅助行 |
|---|---|---|
| 总 Tokens | 区间 `totalTokens` | 环比标签 + 「较上 7 天」 |
| 总费用 | 区间费用 | 环比标签 + 「较上 7 天」 |
| 日均费用 | 总费用 ÷ 区间天数 | 「日均 {tokens}」 |
| 会话 | 区间内去重的会话数 | 「{entryCount} 次请求」 |
| 缓存命中率 | 沿用现有公式 `(cacheRead + cacheCreation) / 全部` | 「${单价} / 百万 tokens」，单价 = 费用 ÷ tokens × 10⁶ |
| 峰值日 | 区间内 token 最多的桶，如「12/8 周二」 | 「{tokens} · {费用}」 |

口径说明：

- **环比**：7 天、30 天与紧邻的前一个等长窗口比较；当天与昨天同一时刻之前的累计比较；全部不显示环比，辅助行改为「自 {首月} 起」。上一期为 0 时显示「新增」，不算百分比。
- **区间天数**：7 天、30 天固定为 7、30，含零用量日，今天算 1 天。全部为首条记录日到今天。当天的天数为 1，此时辅助行改为「近 7 天日均 {费用}」作参照。
- **峰值**：当天取峰值小时（如「15:00」），全部取峰值月（如「2026-11」）。
- **会话数**：统计区间内 `entries` 的去重 `sessionID`（provider + sessionID）。从快照恢复、`entries` 为空时，显示「—」或改用聚合层的会话-日索引（见数据层）。

### 3. 用量趋势（方案 A）

设计源：`TrendA.dc.html`。

- **页头读数**：
  - 第一行：「用量趋势 · 日均 Tokens · 近 7 天」（13pt 标题 + 12pt 说明）。
  - 第二行：24pt 数值 + 环比标签 + 「较上 7 天」。
  - 悬停某根柱时，第一行变为「12月8日 周二」（今天显示「今天 · 进行中」），数值换成当天合计，后面依次列出各系列数值，再附另一指标（Tokens 模式附费用，费用模式附 Tokens）。
  - 鼠标移出图表后恢复日均。
- **指标切换**：右上角 Tokens / 费用 分段控件，高 22pt。费用模式下柱、轴、日均、图例全部换成费用。
- **系列**：按来源堆叠，只包含区间内有用量的来源；最多 4 个系列，其余合并为「其他」（用 `mutedText`）。总量最大的系列放在最底部。
- **柱**：
  - 柱宽为每格的 42%，最大 46pt，最小高度 3pt。
  - 只有最上面一段有 4pt 顶部圆角，各段之间留 1pt 缝。
  - 今天的柱用 135° 斜纹（系列色与 35% 同色交替，3pt 间隔）表示进行中。
- **坐标**：
  - 绘图区高 172pt。3 条 `#2B3440` 点线 + `#3A4554` 实线基线。
  - Y 轴在右侧，宽 36pt，10pt `secondaryText`；刻度为 0、⅓、⅔ 和取整后的最大值。
  - 日均线为 `#F5C451` 1pt 虚线，右端在绘图区内标「日均」（10pt semibold）。
- **X 轴**：两行，星期（11pt medium）+ M/D（10pt）。今天显示「今天」，用 `primaryText`；悬停项加粗、用主文字色。
- **悬停**：其他柱降到 38% 不透明度，读数同步更新。
- **不同范围的粒度**：

  | 范围 | 柱 | X 轴标签 | 读数口径 |
  |---|---|---|---|
  | 当天 | 24 根小时柱 | 每 6 小时一个（0/6/12/18），省略星期行 | 时均 |
  | 7 天 | 7 根日柱 | 每天，含星期行 | 日均 |
  | 30 天 | 30 根日柱，柱宽 60% | 每 5 天一个，省略星期行 | 日均 |
  | 全部 | 按月一根 | 「2026-06」 | 月均 |

- **底部图例**：上方一条分隔线。每个系列显示色块、名称、合计、占比，然后是日均；最右侧提示「悬停柱子查看当日明细」。
- **辅助功能**：每根柱的标签示例为「12月8日 周二，Claude Code 210.0M，Codex 52.0M，合计 262.0M，费用 $103.40」。图表获得焦点后可选支持左右方向键切换日期。
- **可选**：读数里补一行方案 C 的「较上周同日 ▲81%」。

### 4. Token 构成

- 标题右侧显示「缓存命中 {x}%」。
- 一条 10pt 高、圆角 5 的 100% 堆叠条，每段最小 3pt。下面每行依次为色块、类型、数值、占比，行高 22。
- 维度可见性沿用现有规则：缓存写入、推理只有在数据源声明了该能力且区间值大于 0 时才显示；缓存读取始终显示。
- 页脚为「费用：输入类 $x · 输出 $y · 推理 $z」，拆分公式沿用现有 `formatCostBreakdown`。

### 5. 来源分布

- 每个来源一行：色块、名称、Tokens、占比；下方是 4pt 细条，再下一行是「{费用} · ${单价} / 百万 tokens」。
- 标题右侧显示「{有用量数} / {已授权数} 有用量」。
- 页脚列出已授权但区间内无用量的来源：「本期无用量：…」。未授权的来源不出现，仍由侧边栏提示。

### 6. 活跃时段

- 24 根柱，表示区间内按小时（0–23 时）汇总的 tokens，取自 `byHour`。峰值小时用强调色。
- 标题右侧显示「高峰 15:00 – 16:00」。页脚显示「9–18 点占 x% · 0–6 点占 y%」。
- 当天范围下趋势图已经是 24 小时柱，为避免重复，本模块改用近 7 天数据，标题注明「近 7 天」。

### 7. 模型排行 / 项目排行

- 标准表格。列为：名称 42%、Tokens 17%（右对齐）、费用 17%（右对齐）、占比 24%（4pt 细条 + 百分比）。行高 29，默认显示前 5 行。
- 标题右侧链接「{N} 个模型 · 查看全部」，点击后在卡片内展开到 10 行，超出部分滚动。
- 模型行前有系列色圆点；项目条形色沿用现有的按序取色。
- 继续使用 `DashboardModelRowsScrollView` / `DashboardProjectRowsScrollView` identifier，两卡顶部、底部对齐，且不随范围变化（现有测试约束）。
- 项目行需要费用：`DashboardProjectRow` 增加 `cost`，从 `projectBreakdown` 取值。

### 8. 活跃日历

- 显示近 40 周（每格 11pt、间距 3pt），周起始日跟随 `calendar.firstWeekday`。不受时间范围控制，但受数据源筛选影响。
- 色阶 0–4 级：0 表示无用量，1–4 按非零日 tokens 的四分位划分。
- 右侧 2×2 统计：活跃天数、最长连续、当前连续（截止今天，或今天还没有用量时截止昨天）、本月累计。
- 每格悬停显示日期、tokens、费用。

## 数据层需求

- **上一期汇总**：`DashboardRangeSnapshot` 增加一个前移一个窗口的汇总，用于环比。
- **按系列拆分**：`DashboardTrendBucket` 增加按来源拆分的 tokens 和费用，供堆叠与读数使用。
- **峰值桶、时段分布、日历**：时段分布从 `byHour` 的 key（`yyyy-MM-ddTHH`）按小时汇总；日历取 `byDay` 近 280 天。
- **项目费用**：项目行增加费用，单价按需计算。
- **会话数**：优先从 `ProviderState.entries` 计算。如需在只有快照时也可用，可在 `AggregatedStats` 增加「日 → 会话 ID」索引；这会改动 `ProviderStatsSnapshot` 的 Codable 结构，需要提升 `currentSchemaVersion` 并处理旧快照。

## 测试影响

以下现有测试绑定了旧布局，需要随实现更新。语义不变的 identifier 一律保留。

- `dashboardHeaderMatchesPencilOverview`、`dashboardRangeControlsAreCenteredPaddedAndRightAligned`：刷新按钮改成图标按钮；分段控件内边距需满足「按钮宽 ≥ 标题宽 + 24」，或者同步修改断言。
- `dashboardShowsPencilMetricCardsAndPanels`：文案变化，包括「会话数」→「会话」、「趋势」→「用量趋势」、「模型消耗排行」→「模型排行」、「来源占比」→「来源分布」、「项目消耗」→「项目排行」；趋势图例的 identifier 也会变。
- `dashboardPlacesCacheHitRateAfterTotalTokenValue`：缓存命中率移到独立的卡片，字号断言（11/13pt）失效。
- 断言明细文本的测试，如 `dashboardTotalCostDetailMatchesPencilCostBreakdown`、缓存写入或推理可见性相关测试：token 明细从「输入 x / 输出 y」一行改为 Token 构成里的多行，费用拆分改为页脚格式。断言要改为检查各行内容；能力位规则本身不变。
- `dashboardTrendLegendAlignsWithDescription`、`dashboardTrendUsesStatusBarLineChartStyle`、`dashboardTrendHoverShowsTokenAndCostInsteadOfCacheHitRate`、`dashboardTrendBucketsFollowSelectedRangeGranularity`：趋势图整体替换，需要重写。
- `dashboardSourceLegendKeepsPositionAcrossRanges`、`dashboardSourceLegendUsesPencilLightChartColors`：来源面板结构变化。
- UI 测试 `testDashboardAnalysisPanelsAreLeadingAligned` 和 `AppStoreScreenshotUITests`：商店截图需要重新生成。

## 实现顺序建议

1. **数据层**：扩展 `DashboardRangeSnapshot`（环比、峰值、系列拆分、时段、项目费用、会话数），先写单元测试。
2. **组件**：KPI 卡、分段控件（范围 / 指标）、堆叠柱图（方案 A）、构成条、时段直方图、排行表、日历热力图，分别实现为独立视图。
3. **组装**：搭好总览页布局，更新受影响的测试。
4. **核对**：用 Xcode MCP 构建、跑测试，并截图核对浅色和深色、中英文、四个时间范围、空数据和加载态；最后更新商店截图。

每一步单独提交，遵守 `AGENT_GUIDE.md` 的提交规范。

## 可选项

- 侧边栏收紧（设计稿画法）：宽度 244 → 220，「上次本地扫描」卡改为一行「刚刚扫描 · 仅读取本地记录」。涉及侧边栏相关测试，可在总览页落地后单独提交。
- 在方案 A 的读数中补「较上周同日」。
- 来源颜色按 `ProviderID` 固定（见视觉规范）。
