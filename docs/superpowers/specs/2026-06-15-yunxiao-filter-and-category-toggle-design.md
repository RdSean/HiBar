# Yunxiao 面板筛选与类目切换设计

## Context
HiBar 当前的 Yunxiao 面板已经支持：
- 追踪项目列表
- 列出工作项
- 查看详情、描述、责任人
- 修改状态与改派责任人

但当前还缺两个核心能力：
1. **数据范围控制**：用户希望可配置「仅显示分配给自己」；关闭后，应能显示所选项目下该类目的全部工作项，而不仅是 assignedTo=self。
2. **类目切换**：用户希望在面板顶部像参考图那样，通过一个显式切换控件，在 `需求 / 任务 / 缺陷` 三个类目之间切换，并且让搜索只作用于当前类目。

目标是在不破坏当前面板结构（左侧列表、右侧详情）的前提下，让用户更容易在不同类目之间浏览、搜索和筛选工作项。

## Recommended approach
采用 **顶部 segmented control + 设置页总开关** 的方案：
- 在 `YunxiaoPanelView` 搜索栏左侧加入 `需求 / 任务 / 缺陷` 三段切换
- 搜索只在当前选中类目范围内生效
- 在 `YunxiaoSettingsView` 中加入一个开关：`Only show items assigned to me`
- 服务层 `YunxiaoService` 改为支持按类目刷新，并根据设置决定是否带 `assignedTo=self` 过滤条件

这是最贴近用户参考图、认知成本最低、后续扩展也最简单的结构。

## Files to modify

### 1. `HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift`
新增和调整：
- 新增持久化配置，例如：
  - `showOnlyAssignedToMe`（默认 `true`）
  - `selectedCategoryRawValue`（或只在 UI 层保留）
- 把当前固定的 `categories: [.req, .bug]` 改为支持：
  - `Req`
  - `Task`
  - `Bug`
- 为 `refresh()` 增加可选类目参数，或者新增 `refresh(category:)`
- 当 `showOnlyAssignedToMe == true` 时，保留现有 `assignedTo=self` 查询条件
- 当 `showOnlyAssignedToMe == false` 时，不传 `assignedTo` 过滤条件，直接拉该项目该类目的全部工作项
- 保持当前的：
  - `detailCache`
  - `workflowCache`
  - `memberCache`
  不变，继续作为详情/状态全集/项目成员缓存层

建议尽量复用现有：
- `makeRequest(...)`
- `perform(...)`
- `fetchWorkItems(projectId:category:)`
- `conditionsJSON(...)`

并把 `fetchWorkItems` 扩展为支持“条件可选”，而不是再复制一套新方法。

### 2. `HiBar/HiBar/Views/Yunxiao/YunxiaoSettingsView.swift`
新增一个设置项：
- `Only show items assigned to me`
- 中文文案可对应：`仅显示分配给自己`

位置建议：
- 放在已有 `Refresh` 分组内，和 `Hide completed/closed items` 同一张卡片里
- 理由：它属于刷新/筛选策略，而不是身份认证或项目选择

行为：
- 切换后立即触发 `service.refresh()`
- 持久化到 `UserDefaults` / `@Published` 配置中

### 3. `HiBar/HiBar/Views/Yunxiao/YunxiaoPanelView.swift`
顶部搜索栏加入三段切换控件：
- `需求`
- `任务`
- `缺陷`

行为：
- 当前 segment 决定左侧列表显示哪些工作项
- 搜索只过滤当前 segment 的数据
- 切换 segment 时，如当前数据为空或过期，触发对应类目的刷新

推荐实现：
- 新增一个本地状态：`selectedCategory: YunxiaoCategory = .req`
- `filtered` 改为两段过滤：
  1. 先按 `categoryId == selectedCategory.rawValue`
  2. 再做搜索文本过滤
- 左侧列表和右侧详情保持现有双栏结构不变
- 详情区在 segment 切换后，如果当前选中项不属于当前类目，应清空选择或自动选中当前类目第一项

UI 方向：
- 使用接近参考图的浅色 segmented control
- 选中态延续当前面板的明亮马卡龙风格
- 不引入新的底部工具栏或复杂导航

## Data flow
1. 用户在设置页切换“仅显示分配给自己”
2. `YunxiaoService` 更新配置并刷新当前类目数据
3. 用户在面板顶部切换 `需求 / 任务 / 缺陷`
4. `YunxiaoPanelView` 根据当前 segment 过滤 `service.workItems`
5. 若当前类目尚未拉取或需要重新拉取，则调用 `service.refresh(category:)`
6. 用户点击某项后，继续复用当前详情逻辑：
   - `fetchDetail(for:)`
   - `fetchWorkflow(for:)`
   - `fetchProjectMembers(for:)`

## Error handling
- 如果某个类目接口失败：
  - 保留其他类目已缓存的数据
  - 在当前类目下显示空态或错误提示
- 如果“全部项目 + 全部任务”返回量过大：
  - 先保持每项目 `perPage = 100`
  - 后续若真实数据量偏大，再讨论分页/增量加载
- 如果用户关闭“仅显示分配给自己”后数据量明显增多：
  - 这是预期行为，不做额外限制
  - 搜索和类目切换就是主要控制手段

## Testing / verification
### API / service verification
- 打开 `YunxiaoSettingsView`，切换“仅显示分配给自己”前后，对比左侧数量变化
- 在 `需求 / 任务 / 缺陷` 间切换，确认只显示对应 `categoryId`
- 搜索文本时，只搜索当前 segment 中的结果

### UI verification
- 搜索栏左侧显示三段切换控件
- 默认进入 `需求`
- 切换到 `任务` / `缺陷` 后右侧详情与左侧列表联动正常
- 当切换到一个没有选中项的类目时，右侧显示空态而不是旧详情

### Build verification
- 运行：
  - `xcodebuild build -project HiBar.xcodeproj -scheme HiBar -configuration Debug`
- 确保 `YunxiaoService.swift`、`YunxiaoSettingsView.swift`、`YunxiaoPanelView.swift` 编译通过

## Scope guard
本次设计**不包含**：
- 多类目同时混排（如“全部”页签）
- 分页/无限滚动
- 自定义排序（按优先级/更新时间）
- 底部额外操作栏
- 新的右侧详情字段（这轮只做筛选与切换）

这些都可以在这轮完成后再单独扩展。