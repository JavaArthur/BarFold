import SwiftUI
import BarFoldCore
import BarFoldDesign

// The stand-alone Command Line Tools may not include SwiftUIMacros.
private typealias LocalState<Value> = SwiftUI.State<Value>

extension ItemSection {
    var label: String { switch self { case .visible: return "常驻"; case .hidden: return "折叠"; case .alwaysHidden: return "始终隐藏" } }
    var symbol: String { switch self { case .visible: return "pin"; case .hidden: return "chevron.left.2"; case .alwaysHidden: return "eye.slash" } }
}

struct SettingsView: View {
    enum Page: String, CaseIterable {
        case general = "菜单栏"
        case controls = "操作与启动"
        case permissions = "权限"
    }
    @ObservedObject var model: AppModel
    @LocalState private var page: Page
    @Environment(\.colorScheme) private var scheme
    private var manual: Bool { model.mode == .manual }
    private var accent: Color { scheme == .dark ? Color(red: 0.29, green: 0.88, blue: 0.78) : Color(red: 0.01, green: 0.43, blue: 0.42) }

    init(model: AppModel, initialPage: Page = .general) {
        self.model = model
        _page = LocalState(initialValue: initialPage)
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
                    Text(manual ? "手动整理中" : model.mode == .collapsed ? "已折叠" : model.isArranging ? "整理全部" : "已展开")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("设置页面", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }.padding(.horizontal, 22).frame(height: 72)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch page {
                    case .general: general
                    case .controls: controls
                    case .permissions: permissions
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .padding(.horizontal, 24).padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }.id(page)
            if !model.message.isEmpty {
                Text(model.message).font(.callout).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.vertical, 8).background(.orange.opacity(0.1))
            }
            Divider()
            HStack(spacing: 12) {
                Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("图标面板") { model.showPalette() }
                Button(model.preferences.setupCompleted || model.configurationLocked ? "关闭" : "完成设置") { model.finishSetup() }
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
                    Text(manual ? "按住 ⌘，把图标拖到「← 折叠 ┃」左侧，再点「完成」。" : "点「开始整理」，按住 ⌘ 把菜单栏图标拖到实线左侧。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(manual ? "完成并折叠" : "开始整理") { model.toggleManualArrangement() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(model.operationInProgress)
            }
            SectionGuide(permanent: model.preferences.alwaysHiddenEnabled)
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
            row("始终隐藏", detail: "虚线左侧的图标只在整理时出现") {
                toggle("始终隐藏", \.alwaysHiddenEnabled)
            }
        }.disabled(model.configurationLocked)
        Text("整理时会保持展开。下次也可以按住 ⇧ 点击 BarFold 按钮开始整理。")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var controls: some View {
        section {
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
        VStack(alignment: .leading, spacing: 6) {
            Text("按需授权").font(.title3.weight(.semibold))
            Text("折叠、悬停和按住 ⌘ 拖动图标，无需额外权限。").foregroundStyle(.secondary)
        }
        section {
            row("辅助功能", detail: "在面板中识别图标、打开原菜单或调整分区") {
                permission("辅助功能", granted: model.accessibilityGranted, request: model.requestAccessibility)
            }
            Divider()
            row("屏幕录制", detail: "仅用于单个图标窗口的缩略图，图片只保留在内存中") {
                permission("屏幕录制", granted: model.screenGranted, request: model.requestScreenshots)
            }
            Divider()
            row("显示图标缩略图") {
                toggle("显示图标缩略图", \.thumbnailsEnabled)
                    .disabled(!model.screenGranted || model.configurationLocked)
            }
        }
        Text("macOS 27 可能将多个图标合并在一个窗口。此时面板需要辅助功能来识别图标，并使用应用图标代替缩略图。")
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

struct SectionGuide: View {
    let permanent: Bool
    @Environment(\.colorScheme) private var scheme
    private var ink: Color { scheme == .dark ? .mint : Color(red: 0, green: 0.4, blue: 0.37) }

    var body: some View {
        HStack(spacing: 4) {
            if permanent {
                group("始终隐藏", symbols: ["moon", "timer"], tint: .secondary)
                boundary(true)
            }
            group("折叠", symbols: ["cloud", "headphones", "bell"], tint: ink)
            boundary(false)
            group("常驻", symbols: ["wifi", "battery.75percent", "clock"], tint: .primary)
            Image(nsImage: BrandIcon.status(.folded))
                .frame(width: 30).accessibilityLabel("BarFold 入口")
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .background(LinearGradient(colors: [Color.teal.opacity(0.14), Color.teal.opacity(0.035)],
                                   startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.teal.opacity(0.17)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(permanent ? "从左到右依次为始终隐藏、虚线、折叠、实线、常驻和入口" : "实线左侧折叠，右侧常驻")
    }

    private func group(_ title: String, symbols: [String], tint: Color) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 12) {
                ForEach(symbols, id: \.self) { symbol in
                    Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                }
            }.frame(height: 19)
            Text(title).font(.system(size: 11, weight: .medium))
        }.foregroundStyle(tint).frame(maxWidth: .infinity)
    }
    private func boundary(_ dashed: Bool) -> some View {
        Image(nsImage: BrandIcon.separator(permanent: dashed, compact: true))
            .resizable().frame(width: 8, height: 34).foregroundStyle(ink)
    }
}
