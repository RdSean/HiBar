# Native Permission Bubble Design

## Goal

为 HiBar 增加一个原生 macOS 版本的 Claude permission bubble。第一阶段只覆盖原生浮卡、Allow / Deny、右下角向上堆叠、终端先答自动消失，以及 Claude 权限请求到 HiBar 的完整闭环。

## Scope

### Phase 1

- 通过 Claude `PermissionRequest` HTTP hook 捕获待审批请求
- AgentBridge 维护当前待处理权限请求并持续发布到 HiBar
- HiBar 使用原生 `NSPanel` 展示非抢焦点浮卡
- 浮卡提供 `Allow` 和 `Deny`
- 多个请求按屏幕右下角向上堆叠
- 如果用户先在终端处理，请求会自动从 HiBar 消失
- HiBar 可将按钮决策写回 AgentBridge，再由 AgentBridge 回写给 Claude

### Phase 2

- “Always allow Read” 之类的建议规则
- 需要文本输入时弹出可聚焦的原生编辑面板
- 更丰富的 Claude 权限元数据和规则编辑体验

## Requirements

### 用户体验

- 默认浮卡不能抢走当前终端焦点
- 浮卡位置固定在当前鼠标所在屏幕或宠物所在屏幕的右下角
- 新请求出现在最下方，旧请求向上移动
- 当前请求被终端或按钮解决后，对应浮卡自动移除，其余浮卡补位

### 数据与协议

- 第一阶段沿用现有最小模型：
  - `id`
  - `toolName`
  - `commandPreview`
- AgentBridge 需要额外保留内部的响应 continuation / 生命周期状态，但不暴露给 HiBar
- HiBar 到 AgentBridge 的回写继续使用已有 `BridgePermissionDecision`

## Approaches

### Approach 1: 全部做成原生 `NSPanel`

- 优点：符合用户要的 macOS 原生观感；可精准控制不抢焦点、层级、动画和堆叠
- 缺点：需要自己补一层布局和状态管理

### Approach 2: 继续用 WebView 气泡卡

- 优点：复用根项目现有 HTML 逻辑更快
- 缺点：不够原生；键盘输入和 IME 体验更差；与用户目标不符

### Approach 3: 直接在桌宠窗口内部叠加审批 UI

- 优点：视觉集中
- 缺点：会和 pet 拖拽、命中区域、点击穿透逻辑相互干扰；多请求堆叠复杂

## Recommendation

选择 Approach 1。权限请求本质上是短生命周期、强时效的小卡片，原生 `NSPanel` 最适合做非激活浮层，而且后续要扩展“需要输入时切到聚焦编辑面板”也自然。

## Architecture

### Claude side

- `ClaudeHookInstaller` 注册 `PermissionRequest` 的 HTTP hook
- hook 请求发给 AgentBridge 内置本地 HTTP server
- AgentBridge 将请求解析为内部 `PendingPermissionContext`
- AgentBridge 发布 `pendingPermissionRequest` 到 HiBar snapshot
- AgentBridge 持有等待中的 HTTP response，直到收到 HiBar 决策或请求已在外部终结

### HiBar side

- `AppDelegate` 启动 AgentBridge 时补上 `stdin` pipe
- 新增 `PermissionBubbleManager`
- 监听 `AgentStatusStore.$pendingPermissionRequest`
- 出现请求时创建非激活 `NSPanel`
- 点击 `Allow` / `Deny` 后，编码为 `BridgePermissionDecision` 写入 helper stdin

### Auto-dismiss

- 如果 HTTP 请求在终端先被回答或连接中断，AgentBridge 清空当前 `pendingPermissionRequest`
- 下一次 snapshot 到达 HiBar 后，`PermissionBubbleManager` 自动关闭对应面板

## Error Handling

- 权限请求 payload 解析失败：直接返回 deny，避免 Claude 卡死
- HiBar 未连接或 helper stdin 不可写：AgentBridge 在超时或连接关闭时默认 deny
- App 退出时仍有待处理请求：AgentBridge 显式 deny，避免悬挂

## Testing

- AgentBridge:
  - snapshot 会包含活动中的 `pendingPermissionRequest`
  - 收到 `permissionDecision` 后会清空待处理请求并回写允许/拒绝
  - 已完成或已中断的请求不会重复回写
  - `ClaudeHookInstaller` 会安全注册和更新 `PermissionRequest` HTTP hook
- HiBar:
  - `PermissionBubbleManager` 根据请求出现/消失创建和移除面板
  - 多面板按右下角向上布局
  - 点击按钮会生成正确的 bridge command

## Notes

- 第一阶段只支持单个活动请求通过 bridge model 对外发布；内部实现保留为队列，后续可无缝扩展到多请求 snapshot。
- 中文输入需求不在本阶段交付范围内；需要输入时将通过二阶段的独立聚焦面板实现。
