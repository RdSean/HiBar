import SwiftUI

/// 云效「我负责的工作项」卡片，展示在 hover 详情面板里。
struct YunxiaoWorkItemsView: View {
    @ObservedObject var service = YunxiaoService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 标题栏
            HStack {
                Image(systemName: "checklist")
                    .foregroundColor(.accentColor)
                Text(NSLocalizedString("Yunxiao · My Work", comment: "云效·我负责的"))
                    .font(.caption)
                    .bold()

                if service.isConfigured {
                    Text("\(service.visibleWorkItems.count)")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15))
                        .cornerRadius(4)
                        .foregroundColor(.secondary)
                }

                Spacer()

                if service.isConfigured {
                    Button(action: {
                        Task { await service.refresh() }
                    }) {
                        if service.isLoading {
                            ProgressView()
                                .scaleEffect(0.6)
                                .frame(width: 14, height: 14)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(service.isLoading)
                }
            }

            content
        }
        .padding(.vertical, 4)
        .onAppear {
            if service.isConfigured && service.workItems.isEmpty {
                service.startAutoRefresh()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !service.isConfigured {
            // 未配置引导
            HStack(spacing: 6) {
                Image(systemName: "key.horizontal")
                    .foregroundColor(.secondary)
                Text(NSLocalizedString("Add your token in Settings → Yunxiao", comment: "去设置里填令牌"))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } else if service.trackedProjectIds.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "folder.badge.plus")
                    .foregroundColor(.secondary)
                Text(NSLocalizedString("Pick projects to track in Settings → Yunxiao", comment: "去设置里选项目"))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } else if let error = service.errorMessage, service.workItems.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundColor(.orange)
                Text(error)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if service.visibleWorkItems.isEmpty {
            if service.isLoading {
                HStack {
                    ProgressView().scaleEffect(0.7)
                    Text(NSLocalizedString("Loading...", comment: "加载中"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                        .foregroundColor(.green)
                    Text(NSLocalizedString("All clear — nothing assigned", comment: "暂无分配给你的工作项"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(service.visibleWorkItems) { item in
                    workItemRow(item)
                }
            }
        }
    }

    private func workItemRow(_ item: YunxiaoWorkItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            // 类别图标
            Image(systemName: categoryIcon(item.categoryId))
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .frame(width: 12)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.caption)
                    .foregroundColor(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if !item.projectName.isEmpty {
                    Text(item.projectName)
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            // 状态 pill
            if !item.statusName.isEmpty {
                Text(item.statusName)
                    .font(.system(size: 9, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(item.statusColor.opacity(0.15))
                    .foregroundColor(item.statusColor)
                    .cornerRadius(4)
            }
        }
    }

    private func categoryIcon(_ categoryId: String?) -> String {
        switch categoryId {
        case "Bug": return "ant"
        case "Task": return "checkmark.square"
        default: return "doc.text"
        }
    }
}

struct YunxiaoWorkItemsView_Previews: PreviewProvider {
    static var previews: some View {
        YunxiaoWorkItemsView()
            .padding()
            .frame(width: 300)
    }
}
