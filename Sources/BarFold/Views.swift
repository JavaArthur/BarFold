import SwiftUI
import BarFoldCore
import BarFoldDesign

extension ItemSection {
    var label: String { switch self { case .visible: return "常驻"; case .hidden: return "折叠"; case .alwaysHidden: return "始终隐藏" } }
    var symbol: String { switch self { case .visible: return "pin"; case .hidden: return "chevron.left.2"; case .alwaysHidden: return "eye.slash" } }
}

struct SettingsView: View {
    enum Page: String, CaseIterable {
        case icons = "图标"
        case general = "菜单栏"
        case controls = "操作与启动"
        case permissions = "权限"
    }
    @ObservedObject var model: AppModel
    private let initialPage: Page?
    private var page: Page { initialPage ?? model.settingsPage }
    @Environment(\.colorScheme) private var scheme
    private var manual: Bool { model.mode == .manual }
    private var accent: Color { scheme == .dark ? Color(red: 0.29, green: 0.88, blue: 0.78) : Color(red: 0.01, green: 0.43, blue: 0.42) }

    init(model: AppModel, initialPage: Page? = nil) {
        self.model = model
        self.initialPage = initialPage
    }
    private func binding<T>(_ key: WritableKeyPath<Preferences, T>) -> Binding<T> {
        Binding(get: { model.preferences[keyPath: key] }, set: { value in model.updatePreferences { $0[keyPath: key] = value } })
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: BrandIcon.appIcon(pixels: 96))
                    .resizable().frame(width: 44, height: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("BarFold").font(.system(size: 19, weight: .semibold, design: .rounded))
                    Text(page == .icons ? "图标管理" : manual ? "手动整理中" : model.mode == .collapsed ? "已折叠" : model.isArranging ? "整理全部" : "已展开")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("设置页面", selection: Binding(get: { page }, set: model.selectSettingsPage)) {
                    ForEach(Page.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }.labelsHidden().pickerStyle(.segmented).fixedSize().disabled(model.operationInProgress)
            }.padding(.horizontal, 22).frame(height: 72)
            Divider()
            if page == .icons {
                IconManager(model: model)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch page {
                        case .general: general
                        case .controls: controls
                        case .permissions: permissions
                        case .icons: EmptyView()
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .padding(.horizontal, 24).padding(.vertical, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.id(page)
            }
            if !model.message.isEmpty {
                HStack {
                    Text(model.message).font(.callout).textSelection(.enabled)
                    Spacer(minLength: 0)
                    if !model.configurationLocked {
                        Button { model.message = "" } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).accessibilityLabel("关闭提示")
                    }
                }.padding(.horizontal, 24).padding(.vertical, 8).background(.orange.opacity(0.1))
            }
            Divider()
            HStack(spacing: 12) {
                Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if page == .icons {
                    if !(StatusLayout.usesHostedBar && model.preferences.assistedPoolDrop && model.canMoveItems) {
                        Button("在菜单栏拖动") { model.beginManualArrangement() }
                            .disabled(model.operationInProgress)
                    }
                } else {
                    Button("管理图标") { model.selectSettingsPage(.icons) }
                }
                Button(page == .icons ? "完成并收起" : model.preferences.setupCompleted || model.configurationLocked ? "关闭" : "完成设置") { model.finishSetup() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.operationInProgress)
            }.padding(.horizontal, 24).frame(height: 52)
        }
        .frame(minWidth: 580, minHeight: 510)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(accent)
    }

    @ViewBuilder private var general: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(manual ? "正在整理菜单栏" : "隐藏不常用的图标")
                        .font(.title3.weight(.semibold))
                    Text(model.preferences.alwaysHiddenEnabled ? "按住 ⌘ 拖到两条线之间，松手后点「完成」。" : "按住 ⌘ 拖到「← 折叠」左边，松手后点「完成」。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(manual ? "完成并折叠" : "开始整理") { model.toggleManualArrangement() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(model.operationInProgress)
            }
            ArrangementGuide(permanent: model.preferences.alwaysHiddenEnabled, hover: model.preferences.hoverToExpand)
        }
        section {
            row("悬停展开", detail: "指针停在 BarFold 按钮上时展开") {
                if model.preferences.hoverToExpand {
                    timePicker("悬停时间", \.hoverDelay, choices: [0.2, 0.4, 0.8, 1.2])
                }
                toggle("悬停展开", \.hoverToExpand)
            }
            Divider()
            row("自动收起", detail: "指针仍在菜单栏或正在拖动时会等待") {
                timePicker("自动收起", \.autoCollapseSeconds, choices: [0, 1, 3, 5, 8, 15, 30])
            }
            Divider()
            row("始终隐藏（虚线）", detail: model.preferences.alwaysHiddenEnabled ? "仅整理时显示虚线和它左边的图标" : "开启后，点「开始整理」就能看到虚线") {
                toggle("始终隐藏", \.alwaysHiddenEnabled)
            }
        }.disabled(model.configurationLocked)
        Text("按住 ⇧ 点击 BarFold 也能开始整理。整理时会一直展开。")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var controls: some View {
        section {
            if StatusLayout.usesHostedBar {
                row("图标池单次拖放", detail: "图标池和列表均可直接拖放。松手后指针短暂移动并还原。") {
                    toggle("图标池单次拖放", \.assistedPoolDrop)
                }
                Divider()
            }
            row("点击入口", detail: "按住 ⌥ 点击始终打开图标面板") {
                Picker("点击入口", selection: binding(\.primaryAction)) {
                    Text("展开或折叠").tag(PrimaryAction.fold)
                    Text("打开图标面板").tag(PrimaryAction.palette)
                }.labelsHidden().fixedSize().controlSize(.regular)
            }
            Divider()
            row("全局快捷键", detail: "与点击入口相同。点按键组合重新录入") {
                if model.preferences.shortcutEnabled {
                    ShortcutRecorder(label: model.shortcutLabel, changed: { key, modifiers, display in
                        model.updatePreferences { $0.shortcutKeyCode = key; $0.shortcutModifiers = modifiers; $0.shortcutDisplayKey = display }
                    }, recordingChanged: model.setRecordingShortcut)
                    .frame(width: 114, height: 26)
                }
                toggle("全局快捷键", \.shortcutEnabled)
            }
        }.disabled(model.configurationLocked)
        section {
            row("面板置顶", detail: "切换到其他应用时保持面板可见") { toggle("面板置顶", \.palettePinned) }
            Divider()
            row("自动刷新图标", detail: "仅在面板可见时每 5 秒刷新一次") { toggle("自动刷新图标", \.paletteAutoRefresh) }
        }.disabled(model.configurationLocked)
        section {
            row("登录时启动") {
                Toggle("登录时启动", isOn: Binding(get: { model.loginEnabled }, set: model.setLogin)).labelsHidden()
            }
            Divider()
            row("启动后折叠") { toggle("启动后折叠", \.launchCollapsed).disabled(model.configurationLocked) }
        }
    }

    @ViewBuilder private var permissions: some View {
        AccessNotice(model: model)
        section {
            row("屏幕录制（可选）", detail: "只为独立窗口生成缩略图，分区和移动无需开启") {
                permission("屏幕录制", granted: model.screenGranted, request: model.requestScreenshots)
            }
            Divider()
            row("显示图标缩略图") {
                toggle("显示图标缩略图", \.thumbnailsEnabled)
                    .disabled(!model.screenGranted || model.configurationLocked)
            }
        }
        Text("返回 BarFold 会自动检测授权。系统可能将多个图标合并到同一窗口，此时显示应用图标。按住 ⌘ 在菜单栏拖动无需额外权限。")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func section<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content).padding(.horizontal, 16)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.82), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.08)))
    }
    private func row<Content: View>(_ title: String, detail: String? = nil, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                if let detail { Text(detail).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            content()
        }.frame(minHeight: detail == nil ? 44 : 59)
    }
    private func toggle(_ title: String, _ key: WritableKeyPath<Preferences, Bool>) -> some View {
        Toggle(title, isOn: binding(key)).labelsHidden()
    }
    private func timePicker(_ title: String, _ key: WritableKeyPath<Preferences, Double>, choices: [Double]) -> some View {
        let current = model.preferences[keyPath: key]
        return Picker(title, selection: binding(key)) {
            ForEach(choices.contains(current) ? choices : choices + [current], id: \.self) { delay in
                Text(delay == 0 ? "关闭" : "\(delay.formatted()) 秒").tag(delay)
            }
        }.labelsHidden().controlSize(.regular).frame(width: 96)
    }
    @ViewBuilder private func permission(_ title: String, granted: Bool, request: @escaping () -> Void) -> some View {
        if granted { Label("已授权", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
        else { Button("授权", action: request).controlSize(.regular).accessibilityLabel("授权\(title)") }
    }
}
