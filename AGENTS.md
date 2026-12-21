# AGENTS.md

## 更新记录（CHANGELOG）要求
- 每次完成功能新增、bug 修复、性能优化、破坏性变更或发版打包后，必须同步更新根目录下的 `CHANGELOG.md`。
- 新条目放在文件顶部（按日期倒序），写清楚改动内容、影响范围以及对应的 commit hash（提交后再补或与提交说明保持一致）。
- 如仅做纯探索、问答或未修改代码的检查，不需要更新 `CHANGELOG.md`。

## 项目约定
- 所有回复使用中文（见 `.agent/rules/response-language.md`）。
- 打包使用 `./scripts/package.sh`（默认面向 Apple Silicon `arm64`，优先使用本地固定签名证书 `HiBar Local Signing`，不要带上开了沙盒的 `HiBar/HiBar.entitlements`）。
- 新增或删除 Swift 文件时，记得同步更新 `HiBar.xcodeproj/project.pbxproj`（本项目使用显式文件引用，非同步目录）。
