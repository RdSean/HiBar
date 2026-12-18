import SwiftUI

/// 云效集成设置页：填令牌、验证、搜索并勾选要追踪的项目、刷新频率。
struct YunxiaoSettingsView: View {
    @ObservedObject var service = YunxiaoService.shared

    @State private var tokenInput: String = ""
    @State private var isVerifying = false
    @State private var verifyMessage: String?
    @State private var verifySucceeded = false

    @State private var projectQuery: String = ""
    @State private var searchResults: [YunxiaoProject] = []
    @State private var isSearching = false

    private let intervalOptions: [(String, Double)] = [
        ("1 分钟", 60),
        ("5 分钟", 5 * 60),
        ("15 分钟", 15 * 60),
        ("30 分钟", 30 * 60),
        ("1 小时", 3600)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                tokenSection
                if service.isConfigured {
                    projectSection
                    frequencySection
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.vertical, Theme.verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.backgroundColor)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(SettingsPage.yunxiao.displayName)
        .onAppear {
            if service.isConfigured && service.token != nil {
                tokenInput = service.token ?? ""
            }
        }
    }

    // MARK: - 令牌

    private var tokenSection: some View {
        VStack(alignment: .leading, spacing: Theme.itemSpacing) {
            Text(NSLocalizedString("Yunxiao Access Token", comment: "云效访问令牌"))
                .settingsSectionTitle()

            Text(NSLocalizedString("Enter your Yunxiao personal access token (PAT). It is stored securely in the macOS Keychain.", comment: "令牌说明"))
                .settingsDescription()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(NSLocalizedString("Token:", comment: "令牌"))
                        .settingsLabel()
                    SecureField("pt-xxxxxxxx", text: $tokenInput)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 350)
                }

                HStack(spacing: 12) {
                    Button(action: verify) {
                        if isVerifying {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(NSLocalizedString("Verify & Save", comment: "验证并保存"))
                        }
                    }
                    .disabled(tokenInput.trimmingCharacters(in: .whitespaces).isEmpty || isVerifying)

                    if service.isConfigured {
                        Button(role: .destructive) {
                            service.disconnect()
                            tokenInput = ""
                            verifyMessage = nil
                            verifySucceeded = false
                            searchResults = []
                        } label: {
                            Text(NSLocalizedString("Disconnect", comment: "断开"))
                        }
                    }
                }

                if let msg = verifyMessage {
                    HStack(spacing: 6) {
                        Image(systemName: verifySucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(verifySucceeded ? .green : .orange)
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                if service.isConfigured {
                    Text(String(format: NSLocalizedString("Signed in as %@ · %@", comment: "已登录身份"),
                                service.userName, service.orgName))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .settingsCardStyle()
        }
    }

    private func verify() {
        isVerifying = true
        verifyMessage = nil
        Task {
            let ok = await service.verifyToken(tokenInput)
            await MainActor.run {
                isVerifying = false
                verifySucceeded = ok
                if ok {
                    verifyMessage = NSLocalizedString("Token verified.", comment: "验证成功")
                } else {
                    verifyMessage = service.errorMessage ?? NSLocalizedString("Verification failed.", comment: "验证失败")
                }
            }
        }
    }

    // MARK: - 项目选择

    private var projectSection: some View {
        VStack(alignment: .leading, spacing: Theme.itemSpacing) {
            Text(NSLocalizedString("Tracked Projects", comment: "追踪的项目"))
                .settingsSectionTitle()

            Text(NSLocalizedString("Search a project by name and add it. HiBar fetches work items assigned to you in the selected projects.", comment: "项目说明"))
                .settingsDescription()

            VStack(alignment: .leading, spacing: 12) {
                // 搜索框
                HStack {
                    TextField(NSLocalizedString("Project name…", comment: "项目名"), text: $projectQuery, onCommit: search)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 280)
                    Button(action: search) {
                        if isSearching {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "magnifyingglass")
                        }
                    }
                    .disabled(isSearching)
                }

                // 搜索结果
                if !searchResults.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(searchResults) { project in
                            HStack {
                                Text(project.name)
                                    .font(.caption)
                                Spacer()
                                if service.trackedProjectIds.contains(project.id) {
                                    Label(NSLocalizedString("Added", comment: "已添加"), systemImage: "checkmark")
                                        .font(.caption2)
                                        .foregroundColor(.green)
                                } else {
                                    Button(NSLocalizedString("Add", comment: "添加")) {
                                        addProject(project)
                                    }
                                    .font(.caption2)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Divider()

                // 已追踪列表
                Text(NSLocalizedString("Currently tracking:", comment: "当前追踪"))
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)

                if service.trackedProjectIds.isEmpty {
                    Text(NSLocalizedString("None yet.", comment: "暂无"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(trackedProjectsDisplay, id: \.0) { id, name in
                        HStack {
                            Image(systemName: "folder")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Text(name)
                                .font(.caption)
                            Spacer()
                            Button(role: .destructive) {
                                removeProject(id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .settingsCardStyle()
        }
    }

    /// 已追踪项目的展示名（搜索结果里有就用名字，否则退回 id）。
    private var trackedProjectsDisplay: [(String, String)] {
        service.trackedProjectIds.map { id in
            let name = searchResults.first(where: { $0.id == id })?.name
                ?? UserDefaults.standard.string(forKey: "yunxiaoProjectName_\(id)")
                ?? id
            return (id, name)
        }
    }

    private func search() {
        let q = projectQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        isSearching = true
        Task {
            let results = await service.searchProjects(name: q)
            await MainActor.run {
                searchResults = results
                isSearching = false
            }
        }
    }

    private func addProject(_ project: YunxiaoProject) {
        guard !service.trackedProjectIds.contains(project.id) else { return }
        service.trackedProjectIds.append(project.id)
        // 记住名字，便于在已追踪列表里显示。
        UserDefaults.standard.set(project.name, forKey: "yunxiaoProjectName_\(project.id)")
        service.startAutoRefresh()
    }

    private func removeProject(_ id: String) {
        service.trackedProjectIds.removeAll { $0 == id }
        Task { await service.refresh() }
    }

    // MARK: - 刷新频率

    private var frequencySection: some View {
        VStack(alignment: .leading, spacing: Theme.itemSpacing) {
            Text(NSLocalizedString("Refresh", comment: "刷新"))
                .settingsSectionTitle()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(NSLocalizedString("Interval:", comment: "间隔"))
                        .settingsLabel()
                    Picker("", selection: Binding(
                        get: { service.refreshInterval },
                        set: { service.refreshInterval = $0; service.startAutoRefresh() }
                    )) {
                        ForEach(intervalOptions, id: \.1) { option in
                            Text(option.0).tag(option.1)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }

                Toggle(NSLocalizedString("Hide completed/closed items", comment: "隐藏已完成"), isOn: $service.hideClosed)
                    .font(.system(size: 13))

                Toggle(NSLocalizedString("Only show items assigned to me", comment: "仅显示分配给自己"), isOn: Binding(
                    get: { service.showOnlyAssignedToMe },
                    set: { newValue in
                        service.showOnlyAssignedToMe = newValue
                        Task { await service.refresh() }
                    }
                ))
                .font(.system(size: 13))

                HStack {
                    Text(NSLocalizedString("Shortcut:", comment: "快捷键"))
                        .settingsLabel()
                    HotkeyRecorderView()
                }
            }
            .settingsCardStyle()
        }
    }
}

// MARK: - 快捷键录制控件

/// 显示当前快捷键；点击进入录制模式，按下新组合即保存。
private struct HotkeyRecorderView: View {
    @State private var isRecording = false
    @State private var displayLabel: String = HotkeyRecorderView.currentLabel()

    var body: some View {
        Button(action: { isRecording = true }) {
            Text(isRecording
                 ? NSLocalizedString("Press keys…", comment: "按键中")
                 : displayLabel)
                .font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(isRecording
                            ? Color.accentColor.opacity(0.15)
                            : Color(NSColor.controlBackgroundColor))
                .cornerRadius(6)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(isRecording ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .background(KeyRecorderHelper(isRecording: $isRecording, onRecord: { keyCode, mods in
            UserDefaults.standard.set(Int(keyCode), forKey: "yunxiaoHotkeyKeyCode")
            UserDefaults.standard.set(Int(mods.rawValue), forKey: "yunxiaoHotkeyModifiers")
            displayLabel = HotkeyRecorderView.labelFor(keyCode: keyCode, mods: mods)
            // 重新注册热键
            if let delegate = NSApplication.shared.delegate as? AppDelegate {
                delegate.registerYunxiaoHotkey()
            }
        }))
    }

    static func currentLabel() -> String {
        let kc = UserDefaults.standard.integer(forKey: "yunxiaoHotkeyKeyCode")
        let rm = UserDefaults.standard.integer(forKey: "yunxiaoHotkeyModifiers")
        let keyCode: UInt16 = kc > 0 ? UInt16(kc) : 13
        let mods = NSEvent.ModifierFlags(rawValue: rm > 0 ? UInt(rm) : NSEvent.ModifierFlags.option.rawValue)
        return labelFor(keyCode: keyCode, mods: mods)
    }

    static func labelFor(keyCode: UInt16, mods: NSEvent.ModifierFlags) -> String {
        var s = ""
        if mods.contains(.control) { s += "⌃" }
        if mods.contains(.option)  { s += "⌥" }
        if mods.contains(.shift)   { s += "⇧" }
        if mods.contains(.command) { s += "⌘" }
        // keyCode 13 = W
        let keyNames: [UInt16: String] = [
            0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",
            11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",
            31:"O",32:"U",34:"I",35:"P",
            37:"L",38:"J",40:"K",45:"N",46:"M",
            49:"Space",36:"Return",48:"Tab",51:"Delete",53:"Esc",
        ]
        s += keyNames[keyCode] ?? "?\(keyCode)"
        return s
    }
}

/// NSViewRepresentable 桥接：在录制模式下捕获 keyDown 事件。
private struct KeyRecorderHelper: NSViewRepresentable {
    @Binding var isRecording: Bool
    var onRecord: (UInt16, NSEvent.ModifierFlags) -> Void

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.recording = isRecording
    }

    func makeCoordinator() -> Coordinator { Coordinator(isRecording: $isRecording, onRecord: onRecord) }

    class Coordinator: NSObject {
        @Binding var isRecording: Bool
        var onRecord: (UInt16, NSEvent.ModifierFlags) -> Void
        private var monitor: Any?

        init(isRecording: Binding<Bool>, onRecord: @escaping (UInt16, NSEvent.ModifierFlags) -> Void) {
            _isRecording = isRecording
            self.onRecord = onRecord
        }

        var recording: Bool = false {
            didSet {
                if recording { startListening() } else { stopListening() }
            }
        }

        private func startListening() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self = self else { return event }
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                // 需要至少一个修饰键
                if !mods.isEmpty {
                    self.onRecord(event.keyCode, mods)
                    self.isRecording = false
                    return nil
                }
                if event.keyCode == 53 { // Esc 取消
                    self.isRecording = false
                    return nil
                }
                return event
            }
        }

        private func stopListening() {
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        }
    }
}

struct YunxiaoSettingsView_Previews: PreviewProvider {
    static var previews: some View {
        YunxiaoSettingsView()
            .frame(width: Theme.minWindowWidth, height: Theme.minWindowHeight)
    }
}
