import SwiftUI
import BarFoldCore
import BarFoldDesign

// Select the property wrapper even on Command Line Tools builds without SwiftUIMacros.
private typealias LocalState<Value> = SwiftUI.State<Value>

extension ItemSection {
    var label: String { switch self { case .visible: return "常驻"; case .hidden: return "折叠"; case .alwaysHidden: return "始终隐藏" } }
    var symbol: String { switch self { case .visible: return "pin"; case .hidden: return "rectangle.compress.vertical"; case .alwaysHidden: return "eye.slash" } }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    private func binding<T>(_ key: WritableKeyPath<Preferences, T>) -> Binding<T> {
        Binding(get: { model.preferences[keyPath: key] }, set: { value in model.updatePreferences { $0[keyPath: key] = value } })
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Image(nsImage: BrandIcon.appIcon(pixels: 128)).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("BarFold").font(.system(size: 26, weight: .semibold, design: .rounded))
                    Text("⌥ 点击入口查看图标，右键打开菜单。").foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.mode == .collapsed ? "已折叠" : model.mode == .allVisible ? "整理中" : "已展开").font(.caption).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.quaternary, in: Capsule())
            }.padding(.horizontal, 24).padding(.vertical, 16)
            Divider()
            Form {
                Section {
                    SectionGuide(permanent: model.preferences.alwaysHiddenEnabled)
                    Text("点“整理图标”，按住 ⌘ 把不常用的图标拖到菜单栏实线左侧。完成后，点击入口或悬停即可展开。")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("整理图标") { model.showPalette(arrange: true) }
                        Button(model.mode == .collapsed ? "展开" : "折叠") { model.toggle() }
                        Spacer()
                        if !model.preferences.setupCompleted {
                            Button(model.preferences.launchCollapsed ? "完成并折叠" : "完成设置") { model.finishSetup() }
                                .buttonStyle(.borderedProminent).disabled(model.configurationLocked)
                        }
                    }
                } header: { Text("菜单栏分区") }
                Section("自动展开与收起") {
                    Toggle("悬停在 BarFold 入口时展开", isOn: binding(\.hoverToExpand))
                    if model.preferences.hoverToExpand {
                        Picker("悬停时间", selection: binding(\.hoverDelay)) {
                            Text("0.2 秒").tag(0.2)
                            Text("0.4 秒").tag(0.4)
                            Text("0.8 秒").tag(0.8)
                            Text("1.2 秒").tag(1.2)
                        }
                    }
                    Picker("自动收起", selection: binding(\.autoCollapseSeconds)) {
                        Text("不自动收起").tag(0.0)
                        Text("快速收起（1 秒）").tag(1.0)
                        Text("3 秒").tag(3.0)
                        Text("5 秒").tag(5.0); Text("8 秒").tag(8.0); Text("15 秒").tag(15.0); Text("30 秒").tag(30.0)
                    }
                    Toggle("启动时折叠", isOn: binding(\.launchCollapsed))
                    Text("设置和图标面板打开时暂停自动操作。指针仍在菜单栏或正在拖动时，暂缓收起。")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("启用“始终隐藏”分区", isOn: binding(\.alwaysHiddenEnabled))
                    if model.preferences.alwaysHiddenEnabled {
                        Text("整理时将图标拖到虚线 ┊ 左侧；日常展开仍保持隐藏。“整理全部”会临时显示它们。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.disabled(model.configurationLocked)
                Section("入口与面板") {
                    Picker("点击菜单栏按钮", selection: binding(\.primaryAction)) {
                        Text("展开 / 折叠").tag(PrimaryAction.fold)
                        Text("打开图标面板").tag(PrimaryAction.palette)
                    }
                    Toggle("面板置顶", isOn: binding(\.palettePinned))
                    Toggle("面板可见时自动刷新", isOn: binding(\.paletteAutoRefresh))
                    Text("置顶后可切换到其他应用继续使用；未置顶时，切走会自动关闭。")
                        .font(.caption).foregroundStyle(.secondary)
                }.disabled(model.configurationLocked)
                Section("快捷键与启动") {
                    Toggle("启用全局快捷键", isOn: binding(\.shortcutEnabled))
                    HStack {
                        Text("主操作快捷键")
                        Spacer()
                        ShortcutRecorder(label: model.shortcutLabel, changed: { key, modifiers, display in
                            model.updatePreferences { $0.shortcutKeyCode = key; $0.shortcutModifiers = modifiers; $0.shortcutDisplayKey = display }
                        }, recordingChanged: model.setRecordingShortcut)
                        .frame(width: 180, height: 26)
                        .disabled(!model.preferences.shortcutEnabled || model.configurationLocked)
                    }
                    Text("点击录入组合键，Esc 取消。快捷键与菜单栏按钮执行相同操作。")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("登录时启动 BarFold", isOn: Binding(get: { model.loginEnabled }, set: { model.setLogin($0) }))
                }
                Section("图标面板 · 可选权限") {
                    permissionRow("辅助功能", detail: "识别图标、打开菜单和移动分区。macOS 27 的图标列表需要此权限", granted: model.accessibilityGranted, action: model.requestAccessibility)
                    permissionRow("屏幕录制", detail: "仅在系统提供独立图标窗口时，可显示实时缩略图", granted: model.screenGranted, action: model.requestScreenshots)
                    Toggle("显示图标缩略图", isOn: binding(\.thumbnailsEnabled)).disabled(!model.screenGranted || model.configurationLocked)
                    Text("基础折叠不需要这些权限。图标识别受系统版本限制，未识别时显示所属应用。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !model.message.isEmpty { Section { Text(model.message).font(.callout).foregroundStyle(.orange).textSelection(.enabled) } }
            }.formStyle(.grouped)
            HStack {
                Text("BarFold \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · 本地运行").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("图标面板") { model.showPalette() }
            }.padding(.horizontal, 24).padding(.vertical, 12)
        }.background(Color(nsColor: .windowBackgroundColor)).tint(.teal).frame(minWidth: 630, minHeight: 630)
    }
    private func permissionRow(_ title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) { Text(title); Text(detail).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            if granted { Label("已授权", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.caption) }
            else { Button("授权", action: action) }
        }
    }
}

private struct SectionGuide: View {
    let permanent: Bool
    var body: some View {
        HStack(spacing: 12) {
            if permanent {
                Label("始终隐藏", systemImage: "eye.slash").foregroundStyle(.secondary)
                Text("┊").font(.title3)
            }
            Label("日常折叠", systemImage: "chevron.left.2").foregroundStyle(.teal)
            Text("│").font(.title3)
            Label("常驻", systemImage: "pin")
            Image(nsImage: BrandIcon.status(.folded)).accessibilityLabel("BarFold 入口")
        }
        .font(.callout.weight(.medium))
        .frame(maxWidth: .infinity).padding(.vertical, 7)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct PaletteView: View {
    @ObservedObject var model: AppModel
    @LocalState private var query = ""
    @LocalState private var scope = PaletteScope.all
    @LocalState private var selection: String?

    private var canShowPermanent: Bool { model.isArranging && model.preferences.alwaysHiddenEnabled }
    private var filtered: [MenuItem] {
        let order: [ItemSection] = [.hidden, .visible, .alwaysHidden]
        let matches = model.items.filter {
            scope.includes($0.section, arranging: canShowPermanent) &&
                PaletteScope.matches(query, title: $0.title, appName: $0.appName)
        }
        return order.flatMap { section in matches.filter { $0.section == section } }
    }

    var body: some View {
        let entries = filtered
        let selected = entries.first { $0.id == selection } ?? entries.first
        VStack(spacing: 0) {
            header
            PaletteSearch(query: $query, focusRequest: model.searchFocusRequest, move: { delta in
                guard !entries.isEmpty else { return }
                let index = entries.firstIndex { $0.id == selected?.id } ?? 0
                selection = entries[(index + delta + entries.count) % entries.count].id
            }, submit: {
                if let selected { model.activateItem(selected) }
            }, close: { model.closePalette() })
                .frame(height: 28).padding(.horizontal, 18)
            Picker("显示分区", selection: $scope) {
                Text("全部").tag(PaletteScope.all)
                Text("折叠").tag(PaletteScope.hidden)
                Text("常驻").tag(PaletteScope.visible)
                if canShowPermanent { Text("始终隐藏").tag(PaletteScope.alwaysHidden) }
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 18).padding(.vertical, 12)
            if model.isArranging {
                HStack {
                    Text("按住 ⌘ 在顶部菜单栏拖动图标，或从下方选择分区。").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Toggle("启用始终隐藏", isOn: Binding(get: { model.preferences.alwaysHiddenEnabled },
                        set: { enabled in model.updatePreferences { $0.alwaysHiddenEnabled = enabled } }))
                        .toggleStyle(.switch).controlSize(.small).disabled(model.configurationLocked || model.operationInProgress)
                }.padding(.horizontal, 18).padding(.bottom, 10)
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    if entries.isEmpty {
                        emptyState
                    } else {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(entries) { item in
                                row(item, selected: selected?.id == item.id).id(item.id)
                            }
                        }.padding(12)
                    }
                }
                .onChange(of: selected?.id) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
            if !model.message.isEmpty {
                HStack(alignment: .top) {
                    Text(model.message).font(.caption).textSelection(.enabled)
                    Spacer()
                    if !model.configurationLocked {
                        Button { model.message = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain).help("关闭提示")
                    }
                }.padding(12).background(.quaternary.opacity(0.5))
            }
            Divider()
            HStack {
                Button(model.isArranging ? "完成整理" : "整理全部") { model.toggleArrangement() }
                    .disabled(model.operationInProgress)
                Button("设置") { model.showSettings() }
                Spacer()
                if model.accessibilityGranted {
                    Text("↑ ↓ 选择    ↩ 打开    Esc 关闭").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button("授权辅助功能") { model.requestAccessibility() }.controlSize(.small)
                }
            }.padding(14)
        }.background(Color(nsColor: .windowBackgroundColor)).tint(.teal).frame(minWidth: 540, minHeight: 350)
            .onChange(of: model.searchFocusRequest) { _, _ in query = ""; scope = .all; selection = nil }
            .onChange(of: query) { _, _ in selection = nil }
            .onChange(of: scope) { _, _ in selection = nil }
            .onChange(of: canShowPermanent) { _, enabled in
                if !enabled && scope == .alwaysHidden { scope = .all }
            }
            .onExitCommand { model.closePalette() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(model.isArranging ? "整理菜单栏" : "图标面板").font(.title2.weight(.semibold))
            if model.refreshInProgress || model.operationInProgress { ProgressView().controlSize(.small) }
            Spacer()
            Button { model.updatePreferences { $0.palettePinned.toggle() } } label: {
                Image(systemName: model.preferences.palettePinned ? "pin.fill" : "pin")
                    .foregroundStyle(model.preferences.palettePinned ? Color.teal : Color.secondary)
            }.help(model.preferences.palettePinned ? "取消置顶" : "面板置顶")
                .accessibilityLabel(model.preferences.palettePinned ? "取消置顶" : "面板置顶")
                .disabled(model.configurationLocked)
            Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .help("刷新图标").accessibilityLabel("刷新图标").keyboardShortcut("r")
                .disabled(model.operationInProgress)
        }.padding(.horizontal, 18).padding(.vertical, 14)
    }

    @ViewBuilder private var emptyState: some View {
        VStack(spacing: 10) {
            if model.refreshInProgress {
                Text("正在读取菜单栏…").foregroundStyle(.secondary)
            } else if !query.isEmpty || scope != .all {
                Text("没有匹配的图标").font(.headline)
                Button("查看全部") { query = ""; scope = .all }
            } else {
                SectionGuide(permanent: model.preferences.alwaysHiddenEnabled)
                Text(model.accessibilityGranted ? "暂未识别到图标" : "可直接在屏幕顶部整理图标").font(.headline)
                Text(model.accessibilityGranted
                     ? "检查分界线位置后刷新。其他菜单栏工具也可能隐藏图标。"
                     : "按住 ⌘ 将图标拖到实线左侧即可折叠。授权辅助功能后，BarFold 可在这里列出系统能识别的图标。")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: 430).frame(maxWidth: .infinity).padding(24)
    }

    private func row(_ item: MenuItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Button { model.activateItem(item) } label: {
                HStack(spacing: 12) {
                    Group {
                        if let image = item.image { Image(nsImage: image).resizable().scaledToFit() }
                        else { Image(systemName: "app.dashed").resizable().scaledToFit() }
                    }.frame(width: 30, height: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                        Text(item.isScreenshot ? item.appName : "\(item.appName) · 应用图标")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if !model.isArranging {
                        Label(item.section.label, systemImage: item.section.symbol).font(.caption).foregroundStyle(.secondary)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("\(item.appName) · \(item.title)")
                .accessibilityLabel("打开 \(item.title)，\(item.section.label)")
            if model.isArranging {
                Menu(item.section.label) { destinations(for: item) }
                    .frame(width: 110).disabled(!model.accessibilityGranted)
            }
        }.padding(.vertical, 8).padding(.horizontal, 12)
            .background(selected ? Color.teal.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
            .onHover { if $0 { selection = item.id } }
            .contextMenu {
                if model.isArranging { destinations(for: item) }
                else { Button("整理全部图标…") { model.toggleArrangement() } }
            }
            .disabled(model.operationInProgress)
    }

    @ViewBuilder private func destinations(for item: MenuItem) -> some View {
        ForEach(ItemSection.allCases, id: \.self) { section in
            if section != .alwaysHidden || canShowPermanent {
                Button("移到\(section.label)") { model.moveItem(item, section: section) }
                    .disabled(item.section == section || !model.accessibilityGranted)
            }
        }
    }
}
