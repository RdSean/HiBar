# Random Idle Animation Design

## Goal

为 HiBar 桌宠增加“随机待机动画”行为：当鼠标静默 20 秒且桌宠处于普通 idle 状态时，随机播放一个待机动画，再回到默认跟随态；鼠标一旦恢复移动，立即回到跟随态。

## Behavior

- 默认 idle 仍然使用 `clawd-idle-follow.svg`
- 鼠标静默满 20 秒后，只播放一次随机待机动画
- 随机候选为：
  - `clawd-idle-look.svg`
  - `clawd-working-debugger.svg`
  - `clawd-idle-reading.svg`
- 动画播放结束后自动回到 `clawd-idle-follow.svg`
- 如果鼠标在动画期间恢复移动，立即中断并回到 `clawd-idle-follow.svg`
- 一次随机待机播放完成后，在下一次鼠标移动前不重复触发

## Scope

- 只影响 HiBar 桌宠 idle 渲染
- 不改变 Claude / Codex 活动态、通知态、错误态、睡眠态映射
- 不改动现有睡眠序列的阈值或时序

## Approach

在 HiBar 侧新增一个可测试的 idle 动画状态机，由 `DesktopPetWindowController` 在现有 50ms 轮询节奏中驱动。状态机只关心：

- 当前是否处于可触发 idle 动画的普通 idle 状态
- 鼠标是否发生移动
- 距离上次移动的静默时长
- 当前是否有随机待机动画正在播放
- 随机待机自上次鼠标移动后是否已播放过

状态机输出一个“当前 idle 应使用哪个 SVG”的结果，`DesktopPetState` 再用这个 override 决定最终渲染。

## Testing

- 状态机在 20 秒前不触发随机待机
- 达到 20 秒后会按注入的随机索引选中指定 SVG
- 播放结束后回到 `clawd-idle-follow.svg`
- 播放完成后在鼠标未再次移动前不重复触发
- 鼠标移动会立即中断随机待机并重置触发资格
- `DesktopPetState` 在 idle override 下关闭眼球跟踪
