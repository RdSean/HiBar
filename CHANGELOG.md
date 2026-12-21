# 更新记录（CHANGELOG）

记录 HiBar 近期的功能迭代、修复与性能优化（按时间倒序，覆盖最近 10 次提交）。

## 2026-12-21

### 网站多选批量分类 (`46354da`)
- `StatsDashboardView` 的「网站」与「待分类 → 未分类网站」子视图支持多选：
  - 新增复选框、整行点击勾选、`Shift + 点击` 连续区间选择、全选 / 取消全选。
  - 新增批量操作工具栏：批量设为类别、批量设为效率等级（含恢复类别默认）、批量忽略、清空选择；多选时右键菜单同步支持「忽略所选」。
  - 切换日期或子 Tab 时自动清空选择。
- `WebCategorizer` 新增 `setDomains(_:category:level:)` 与 `ignoreDomains(_:)` 批量接口，一次操作只触发一次缓存清理与落盘。

### 性能优化 & 桌面宠物开关 (`5080019`)
- **消除热力图头号 CPU 热点**：`ContributionGraphView.tooltipText()` 改为复用 `static let DateFormatter`，避免每个格子重复创建格式化器。
- **图标内存缓存**：`AppIconUtils.getAppIcon()` 增加 `NSCache`（按 `bundleId` / 系统符号缓存），避免重复调用 `NSWorkspace.icon(forFile:)`。
- **白噪音波形停播零开销**：`WhiteNoiseView` 移除空跑的 50ms `Timer.publish`，改用仅在播放时驱动帧更新的 `TimelineView`。
- **统计重算缓存与降频刷新**：
  - `AppUsageTracker` 移除每秒变动的 4 个 `@Published`，改为随 `ActivityStore.revision`（最多每 5 秒一次）或显式操作刷新界面。
  - `metrics(for:)` 按 `(date, revision, rulesVersion, fallback)` 做内存缓存，避免重复排序和逐条分类。
  - `weeklyTrend` 的日期格式化器改为 `static let`。
- **历史数据迁出 `UserDefaults`**：`historyUsageStats` 迁移到 `~/Library/Application Support/HiBar/history.json`（首次启动自动迁移并清理旧大字段），仅在跨天、重算、清理时写盘，不再每 60 秒全量重写。
- **隐藏浮窗零后台重绘**：`AppDelegate` 在 hover 浮窗收起后卸载 `detailPanel.contentView`，展开时再挂载。
- **桌面宠物开关与降频**：
  - 菜单栏右键菜单新增「桌面宠物」勾选开关（`desktopPet.enabled`），关闭时自动禁用「Pet Size」。
  - 新增 `teardown()` 停掉定时器、事件监听、Combine 订阅并移除 `WKWebView` 的 `scriptMessageHandler` 循环引用，关闭后 WebKit 子进程彻底退出。
  - 眼球追踪频率从 `20Hz` 降为 `15Hz`。

### 修复 (`11bff6d`)
- **记事备注框中文输入法被打断**：`QuickNotesView` 备注框改用原生 AppKit `NSTextView` 包装（`NoteDetailTextView`）；`hasMarkedText()` 为 true 时跳过 Store 回写和外部字符串覆盖，避免组字期间被 SwiftUI 重绘终止。
- **Esc 组字保护**：`YunxiaoPanel` 的 `Esc` 监听检测到 `hasMarkedText()` 时先交给输入法取消候选词，不关闭整个面板。

---

## 2026-12-19

### 浮窗个性化 (`899e528`)
- 新增 `HoverPanelConfig` 与 **设置 → 浮窗** 页面，支持拖拽（`.onDrag`/`.onDrop`）与上下箭头调整 8 个区块顺序及显隐。
- 将 `UsageStatsView` 拆分为 `UsageHistorySection` / `UsageEfficiencySummarySection` / `UsageActivityPeriodSection` / `UsageTodayAppsSection` 供 `DetailView` 动态编排。
- 暴露「今日活跃」`TOP N` 控制（`1~30` 步进器及快捷档位），列表由 `ScrollView` 改为自适应高度 `VStack`，浮窗打开时随配置实时重算高度并锚定菜单栏图标。

### 修复 (`6e7cb87`)
- 移除 `DetailView` 中残留的旧待办/目标详情文案（`appState.detailText`）；顶部无 Agent 状态时默认显示 `HiBar`。

### 清理 (`fb620ea`)
- 下线 **设置 → 目标设定** 页面（删除 `TargetSettingsView.swift` 及路由入口），避免与「记事」及新菜单栏配置重叠。

### 快捷切换 & 菜单栏个性化 (`eaf45b2`)
- **顶层 Tab 键帽提示与 `⌘T` 轮换**：在 `YunxiaoPanel` 本地键盘监听中支持 `⌘T` / `⇧⌘T` 轮换及 `⌘1` / `⌘2` / `⌘3` 直达（输入框聚焦时同样生效），并在三个 Tab 顶栏补齐圆角键帽样式提示。
- **菜单栏自定义**：新增 `MenuBarConfig` 与 **设置 → 菜单栏** 页面（含实时预览、`经典 / 效率+彩条 / 极简 / 全览` 预设、模块开关与排序、分隔符及小图标选项）。
- `MenuBarView` 支持自定义文字、云效待办数（总数或 `需求·任务·缺陷`）、记事待办数、当天效率得分、有效/专注时长及迷你效率颜色条（占比彩条 / 得分进度条 / 迷你时间线）。

### 桌面活动与效率统计全面升级 (`7b7ab9a`)
- **数据修复与网站采集（P1）**：修复 `loadStats()` 跨天结算顺序导致的丢数据 bug；移除 mock 生成并自动备份清理 2025-12-21 及之前的早期演示数据；重写 `BrowserMonitor` 为后台每 2 秒采样前台浏览器 URL（支持 16 个浏览器），补齐 `NSAppleEventsUsageDescription` 并对落盘 URL 去参脱敏。
- **新分类体系与规则库（P2）**：`AppCategory` 扩展至 18 个类别 + 五档效率等级 `ProductivityLevel`（`-2~+2`），兼容解码旧分类；`AppCategorizer` 改为 `bundleId` 优先（内置 281 条规则，未分类时长由 72.9h 降至 0.1h）；`WebCategorizer` 支持正则 → 最长域名后缀匹配（内置 388 个域名 + 11 条正则）。
- **时间线与效率指标（P3）**：新增 `ActivityTimeline`（按天落盘 `Application Support/HiBar/activity/YYYY-MM-DD.json`）及默认关闭的 `WindowTitleSampler`；新增 `ProductivityMetricsCalculator`（效率得分、25 分钟+ 专注段、碎片化、开工/收工、沟通占比、分心排行、待分类队列）。
- **仪表盘与设置页（P4）**：Option+W 面板新增 **统计** Tab（`⌘3`），包含 KPI 卡片、时间线横条、Swift Charts 7 日趋势与每小时效率分布、应用/网站排行与待分类队列；浮窗统计卡精简并支持跳转；升级 App/网站规则编辑器及浏览器的自动化权限管理。

### 修复 (`7e2052f`)
- **支持 `⌘,` 打开设置**：补上隐藏主菜单（设置 `⌘,`、编辑 `⌘C/⌘V`、窗口控制）；鼠标悬停在菜单栏图标、详情浮窗或桌面宠物上时临时注册 `⌘,` 热键，离开即注销，无需辅助功能权限。

### 构建与签名 (`f90752c`)
- 重写 `scripts/package.sh`：一键完成 `arm64`（可选 `universal` / `x86_64`）归档 → 嵌入 `AgentBridge` → 完整代码签名（优先使用本地固定证书 `HiBar Local Signing`）→ 生成 DMG 与 ZIP。
- 版本号默认取最近数字 tag，构建号取提交数；预留 Developer ID + 公证参数路径。

### 云效快捷创建 (`45729be`)
- 云效 Tab 输入框逻辑调整为：`↩` 刷新并搜索，`⇧↩` 在当前子分类（需求/任务/缺陷）下直接新建工作项（默认负责人为自己），多项目时支持下拉切换目标项目并记住上次选择；HTTP 报错优先显示云效返回的 `errorMessage`。
