# Yunxiao Filter and Category Toggle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Yunxiao settings toggle for “only show items assigned to me”, plus a segmented control in the panel to switch between 需求 / 任务 / 缺陷 and search only within the active category.

**Architecture:** Keep the current two-pane Yunxiao panel and extend the existing `YunxiaoService` rather than introducing a second data source. The service becomes responsible for category-aware refreshes and assigned-to-self filtering, while the panel stays responsible for UI-only state such as the currently selected category and current search text.

**Tech Stack:** SwiftUI, AppKit, Foundation, URLSession, XCTest, xcodebuild

---

## File structure

- `HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift`
  - Extend the service configuration with the “only show assigned to me” setting
  - Add category-aware refresh behavior
  - Keep existing caches (detail/workflow/member) unchanged
- `HiBar/HiBar/Views/Yunxiao/YunxiaoSettingsView.swift`
  - Add the new toggle under the existing refresh/filter settings card
- `HiBar/HiBar/Views/Yunxiao/YunxiaoPanelView.swift`
  - Add the segmented control (`需求 / 任务 / 缺陷`)
  - Restrict visible list + search to the selected category
  - Handle selection reset when switching categories
- `HiBar/HiBarTests/YunxiaoServiceTests.swift`
  - New focused tests for filter settings + category filtering helper logic

---

### Task 1: Add service setting for “only assigned to me”

**Files:**
- Modify: `HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift`
- Test: `HiBar/HiBarTests/YunxiaoServiceTests.swift`

- [ ] **Step 1: Write the failing test for default filter mode**

```swift
import XCTest
@testable import HiBar

final class YunxiaoServiceTests: XCTestCase {
    func testOnlyAssignedToMeDefaultsToTrue() {
        let service = YunxiaoService.shared
        XCTAssertTrue(service.showOnlyAssignedToMe)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run:
```bash
cd /Users/seanlee/DevelopCode/clawd-on-desk/HiBar
xcodebuild test -project HiBar.xcodeproj -scheme HiBar -only-testing:HiBarTests/YunxiaoServiceTests/testOnlyAssignedToMeDefaultsToTrue CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
```

Expected: FAIL because `showOnlyAssignedToMe` does not exist yet.

- [ ] **Step 3: Add the persisted setting to the service**

Add to `YunxiaoService.swift` near `hideClosed`:

```swift
@Published var showOnlyAssignedToMe: Bool = {
    let hasStoredValue = UserDefaults.standard.object(forKey: "yunxiaoShowOnlyAssignedToMe") != nil
    return hasStoredValue ? UserDefaults.standard.bool(forKey: "yunxiaoShowOnlyAssignedToMe") : true
}() {
    didSet { UserDefaults.standard.set(showOnlyAssignedToMe, forKey: "yunxiaoShowOnlyAssignedToMe") }
}
```

- [ ] **Step 4: Run the targeted test again**

Run:
```bash
cd /Users/seanlee/DevelopCode/clawd-on-desk/HiBar
xcodebuild test -project HiBar.xcodeproj -scheme HiBar -only-testing:HiBarTests/YunxiaoServiceTests/testOnlyAssignedToMeDefaultsToTrue CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
```

Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift HiBar/HiBarTests/YunxiaoServiceTests.swift
git commit -m "feat: persist Yunxiao assigned-to-me filter"
```

---

### Task 2: Make work-item fetching optionally omit assigned-to-self filtering

**Files:**
- Modify: `HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift`
- Test: `HiBar/HiBarTests/YunxiaoServiceTests.swift`

- [ ] **Step 1: Write the failing test for category query helper with self filter on**

Add a tiny helper test around request-body construction:

```swift
func testBuildWorkItemSearchBodyIncludesAssignedToWhenEnabled() throws {
    let service = YunxiaoService.shared
    service.userId = "user-1"
    service.showOnlyAssignedToMe = true

    let body = try service.debugBuildWorkItemSearchBody(projectId: "project-1", category: .req)
    XCTAssertEqual(body["category"] as? String, "Req")
    XCTAssertNotNil(body["conditions"])
}
```

- [ ] **Step 2: Write the failing test for category query helper with self filter off**

```swift
func testBuildWorkItemSearchBodyOmitsAssignedToWhenDisabled() throws {
    let service = YunxiaoService.shared
    service.userId = "user-1"
    service.showOnlyAssignedToMe = false

    let body = try service.debugBuildWorkItemSearchBody(projectId: "project-1", category: .task)
    XCTAssertEqual(body["category"] as? String, "Task")
    XCTAssertNil(body["conditions"])
}
```

- [ ] **Step 3: Run the two tests to verify they fail**

Run:
```bash
cd /Users/seanlee/DevelopCode/clawd-on-desk/HiBar
xcodebuild test -project HiBar.xcodeproj -scheme HiBar -only-testing:HiBarTests/YunxiaoServiceTests/testBuildWorkItemSearchBodyIncludesAssignedToWhenEnabled -only-testing:HiBarTests/YunxiaoServiceTests/testBuildWorkItemSearchBodyOmitsAssignedToWhenDisabled CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
```

Expected: FAIL because helper does not exist yet.

- [ ] **Step 4: Add a small body-construction helper to the service**

Add to `YunxiaoService.swift`:

```swift
func debugBuildWorkItemSearchBody(projectId: String, category: YunxiaoCategory) throws -> [String: Any] {
    try buildWorkItemSearchBody(projectId: projectId, category: category)
}

private func buildWorkItemSearchBody(projectId: String, category: YunxiaoCategory) throws -> [String: Any] {
    var bodyDict: [String: Any] = [
        "category": category.rawValue,
        "spaceType": "Project",
        "spaceId": projectId,
        "page": 1,
        "perPage": 100
    ]

    if showOnlyAssignedToMe {
        let cond = conditionsJSON(
            className: "user",
            fieldIdentifier: "assignedTo",
            format: "list",
            op: "CONTAINS",
            values: [userId]
        )
        bodyDict["conditions"] = cond
    }

    return bodyDict
}
```

Then update `fetchWorkItems(projectId:category:)` to use it:

```swift
let bodyDict = try buildWorkItemSearchBody(projectId: projectId, category: category)
let body = try JSONSerialization.data(withJSONObject: bodyDict)
```

- [ ] **Step 5: Run the tests again**

Run the same `xcodebuild test` command as Step 3.

Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift HiBar/HiBarTests/YunxiaoServiceTests.swift
git commit -m "feat: support optional assigned-to-me Yunxiao filtering"
```

---

### Task 3: Support refreshing one category at a time

**Files:**
- Modify: `HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift`
- Test: `HiBar/HiBarTests/YunxiaoServiceTests.swift`

- [ ] **Step 1: Write the failing test for category merge behavior**

```swift
func testReplaceItemsForSingleCategoryKeepsOtherCategories() {
    let service = YunxiaoService.shared
    service.workItems = [
        YunxiaoWorkItem(id: "req-1", subject: "R1", serialNumber: nil, status: nil, space: nil, workitemType: nil, assignedTo: nil, categoryId: "Req", customFieldValues: nil, description: nil),
        YunxiaoWorkItem(id: "bug-1", subject: "B1", serialNumber: nil, status: nil, space: nil, workitemType: nil, assignedTo: nil, categoryId: "Bug", customFieldValues: nil, description: nil)
    ]

    service.debugReplaceCategoryItems(category: .req, newItems: [
        YunxiaoWorkItem(id: "req-2", subject: "R2", serialNumber: nil, status: nil, space: nil, workitemType: nil, assignedTo: nil, categoryId: "Req", customFieldValues: nil, description: nil)
    ])

    XCTAssertEqual(service.workItems.map(\.id).sorted(), ["bug-1", "req-2"])
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run the targeted `xcodebuild test` for `testReplaceItemsForSingleCategoryKeepsOtherCategories`.

Expected: FAIL because helper does not exist yet.

- [ ] **Step 3: Add category-aware replacement helper**

In `YunxiaoService.swift`:

```swift
func debugReplaceCategoryItems(category: YunxiaoCategory, newItems: [YunxiaoWorkItem]) {
    replaceItems(for: category, with: newItems)
}

private func replaceItems(for category: YunxiaoCategory, with newItems: [YunxiaoWorkItem]) {
    let retained = workItems.filter { $0.categoryId != category.rawValue }
    var merged = retained + newItems
    var seen = Set<String>()
    merged = merged.filter { seen.insert($0.id).inserted }
    workItems = merged
}
```

- [ ] **Step 4: Add a category-specific refresh method**

In `YunxiaoService.swift`:

```swift
func refresh(category: YunxiaoCategory) async {
    guard isConfigured, !trackedProjectIds.isEmpty else {
        replaceItems(for: category, with: [])
        return
    }

    isLoading = true
    errorMessage = nil
    defer { isLoading = false }

    var collected: [YunxiaoWorkItem] = []
    for projectId in trackedProjectIds {
        if let items = try? await fetchWorkItems(projectId: projectId, category: category) {
            collected.append(contentsOf: items)
        }
    }

    replaceItems(for: category, with: collected)
    lastFetchTime = Date()
}
```

Keep the existing `refresh()` as a convenience wrapper:

```swift
func refresh() async {
    await refresh(category: .req)
    await refresh(category: .task)
    await refresh(category: .bug)
}
```

- [ ] **Step 5: Run the test again**

Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift HiBar/HiBarTests/YunxiaoServiceTests.swift
git commit -m "feat: refresh Yunxiao items by category"
```

---

### Task 4: Add settings toggle for assigned-to-me filtering

**Files:**
- Modify: `HiBar/HiBar/Views/Yunxiao/YunxiaoSettingsView.swift`
- Modify: `HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift`

- [ ] **Step 1: Add the new toggle to the Refresh settings card**

Insert under `Hide completed/closed items`:

```swift
Toggle(NSLocalizedString("Only show items assigned to me", comment: "仅显示分配给自己"), isOn: Binding(
    get: { service.showOnlyAssignedToMe },
    set: { newValue in
        service.showOnlyAssignedToMe = newValue
        Task { await service.refresh() }
    }
))
.font(.system(size: 13))
```

- [ ] **Step 2: Build to catch SwiftUI binding mistakes early**

Run:
```bash
cd /Users/seanlee/DevelopCode/clawd-on-desk/HiBar
xcodebuild build -project HiBar.xcodeproj -scheme HiBar -configuration Debug CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
```

Expected: BUILD SUCCEEDED

- [ ] **Step 3: Commit**

```bash
git add HiBar/HiBar/Views/Yunxiao/YunxiaoSettingsView.swift HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift
git commit -m "feat: add Yunxiao assigned-to-me settings toggle"
```

---

### Task 5: Add category segmented control to the panel

**Files:**
- Modify: `HiBar/HiBar/Views/Yunxiao/YunxiaoPanelView.swift`

- [ ] **Step 1: Add panel-local selected category state**

Near the other `@State` properties:

```swift
@State private var selectedCategory: YunxiaoCategory = .req
```

- [ ] **Step 2: Replace the search-bar leading icon with a segmented control**

Replace the single checklist icon with:

```swift
Picker("", selection: $selectedCategory) {
    Text(NSLocalizedString("需求", comment: "需求")).tag(YunxiaoCategory.req)
    Text(NSLocalizedString("任务", comment: "任务")).tag(YunxiaoCategory.task)
    Text(NSLocalizedString("缺陷", comment: "缺陷")).tag(YunxiaoCategory.bug)
}
.pickerStyle(.segmented)
.frame(width: 180)
```

- [ ] **Step 3: Restrict filtered items to the active category before search**

Update `filtered` to:

```swift
var filtered: [YunxiaoWorkItem] {
    let source = service.hideClosed ? service.workItems.filter { !$0.isClosed } : service.workItems
    let categoryScoped = source.filter { $0.categoryId == selectedCategory.rawValue }
    guard !query.isEmpty else { return categoryScoped }
    let q = query.lowercased()
    return categoryScoped.filter {
        $0.title.lowercased().contains(q) ||
        $0.statusName.lowercased().contains(q) ||
        $0.assigneeName.lowercased().contains(q)
    }
}
```

- [ ] **Step 4: Refresh the active category when the segmented selection changes**

Add near the existing `.onChange(of: selectedId)`:

```swift
.onChange(of: selectedCategory) { _ in
    selectedId = nil
    Task { await service.refresh(category: selectedCategory) }
}
```

- [ ] **Step 5: Kick off the default category load on first appearance**

Extend `.onAppear` to:

```swift
.onAppear {
    searchFocused = true
    Task { await service.refresh(category: selectedCategory) }
}
```

- [ ] **Step 6: Build to verify SwiftUI control wiring**

Run `xcodebuild build` again.

Expected: BUILD SUCCEEDED

- [ ] **Step 7: Commit**

```bash
git add HiBar/HiBar/Views/Yunxiao/YunxiaoPanelView.swift
git commit -m "feat: add Yunxiao category segmented control"
```

---

### Task 6: Make selection behavior sane across category switches

**Files:**
- Modify: `HiBar/HiBar/Views/Yunxiao/YunxiaoPanelView.swift`

- [ ] **Step 1: Add a testable selection helper (inline if staying view-local is simpler)**

Use this policy in the view code:
- If current selection is not in `filtered`, clear it
- If `filtered` becomes non-empty and there is no selection, select the first row

Implement as:

```swift
private func normalizeSelection() {
    if let selectedId, filtered.contains(where: { $0.id == selectedId }) {
        return
    }
    selectedId = filtered.first?.id
}
```

- [ ] **Step 2: Invoke normalization after category refresh and search changes**

Add:

```swift
.onChange(of: query) { _ in normalizeSelection() }
.onChange(of: service.workItems) { _ in normalizeSelection() }
```

- [ ] **Step 3: Build and manually verify empty-state behavior**

Run `xcodebuild build`.

Expected: BUILD SUCCEEDED

Manual check target:
- Switching to a category with no rows shows the right-side empty state
- Switching back to a category with rows auto-selects the first row

- [ ] **Step 4: Commit**

```bash
git add HiBar/HiBar/Views/Yunxiao/YunxiaoPanelView.swift
git commit -m "feat: normalize Yunxiao selection across category switches"
```

---

### Task 7: Full regression build and focused manual verification

**Files:**
- Modify: none
- Test: existing app behavior in `YunxiaoPanelView`, `YunxiaoSettingsView`, `YunxiaoService`

- [ ] **Step 1: Run full project build**

```bash
cd /Users/seanlee/DevelopCode/clawd-on-desk/HiBar
xcodebuild build -project HiBar.xcodeproj -scheme HiBar -configuration Debug CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
```

Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 2: Manual verification checklist**

Verify in the running app:
- Settings → Yunxiao shows `Only show items assigned to me`
- Toggle ON → only your assigned items appear
- Toggle OFF → current tracked project’s category items appear regardless of assignee
- Panel top switch shows `需求 / 任务 / 缺陷`
- Search only filters inside the currently selected segment
- Switching from 需求 to 任务 to 缺陷 updates the list correctly
- Right detail still loads description, workflow status list, members, assignee menu, and Yunxiao link

- [ ] **Step 3: Final commit**

```bash
git add HiBar/HiBar/Models/Yunxiao/YunxiaoService.swift HiBar/HiBar/Views/Yunxiao/YunxiaoSettingsView.swift HiBar/HiBar/Views/Yunxiao/YunxiaoPanelView.swift HiBar/HiBarTests/YunxiaoServiceTests.swift
git commit -m "feat: add Yunxiao filtering and category toggle"
```

---

## Self-review

- **Spec coverage:**
  - “仅分配给个人” → Task 1 + Task 2 + Task 4
  - “需求/任务/缺陷切换” → Task 3 + Task 5 + Task 6
  - “搜索当前类目” → Task 5
- **Placeholder scan:** No TBD/TODO placeholders remain.
- **Type consistency:** Uses `YunxiaoCategory`, `YunxiaoWorkItem`, and `showOnlyAssignedToMe` consistently across tasks.

## Notes
- The spec requested no “全部”页签, no分页, and no新排序逻辑. This plan keeps that scope boundary.
- The plan references `YunxiaoService.shared` because the current codebase already uses a singleton service in both settings and panel views.
- I did **not** include a git commit for the spec itself because you explicitly said “不用，开始继续”, and this workflow should not commit on your behalf unless you ask.
