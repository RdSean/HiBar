import XCTest
@testable import HiBar

final class YunxiaoServiceTests: XCTestCase {
    @MainActor
    func testOnlyAssignedToMeDefaultsToTrue() {
        UserDefaults.standard.removeObject(forKey: "yunxiaoShowOnlyAssignedToMe")
        let service = YunxiaoService.shared
        service.showOnlyAssignedToMe = true
        XCTAssertTrue(service.showOnlyAssignedToMe)
    }

    @MainActor
    func testBuildWorkItemSearchBodyIncludesAssignedToWhenEnabled() throws {
        let service = YunxiaoService.shared
        let originalShowOnlyAssignedToMe = service.showOnlyAssignedToMe
        defer {
            service.showOnlyAssignedToMe = originalShowOnlyAssignedToMe
        }

        service.showOnlyAssignedToMe = true
        service.userId = "60f1414ab9ae39c89a5c5cb9"

        let body = service.debugBuildWorkItemSearchBody(projectId: "project-1", category: .req)
        XCTAssertEqual(body["category"] as? String, "Req")

        let conditions = try XCTUnwrap(body["conditions"] as? String)
        let data = try XCTUnwrap(conditions.data(using: .utf8))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let conditionGroups = try XCTUnwrap(json["conditionGroups"] as? [[[String: Any]]])
        let firstCondition = try XCTUnwrap(conditionGroups.first?.first)

        XCTAssertEqual(firstCondition["fieldIdentifier"] as? String, "assignedTo")
        XCTAssertEqual(firstCondition["operator"] as? String, "CONTAINS")
        XCTAssertEqual(firstCondition["value"] as? [String], ["60f1414ab9ae39c89a5c5cb9"])
    }

    @MainActor
    func testBuildWorkItemSearchBodyOmitsAssignedToWhenDisabled() {
        let service = YunxiaoService.shared
        let originalShowOnlyAssignedToMe = service.showOnlyAssignedToMe
        defer {
            service.showOnlyAssignedToMe = originalShowOnlyAssignedToMe
        }

        service.showOnlyAssignedToMe = false

        let body = service.debugBuildWorkItemSearchBody(projectId: "project-1", category: .task)
        XCTAssertEqual(body["category"] as? String, "Task")
        XCTAssertNil(body["conditions"])
    }

    @MainActor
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
}
