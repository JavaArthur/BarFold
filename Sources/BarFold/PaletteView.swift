import SwiftUI
import BarFoldCore

// Command Line Tools builds may ship without SwiftUIMacros.
private typealias LocalState<Value> = SwiftUI.State<Value>

struct PaletteView: View {
    @ObservedObject var model: AppModel
    @LocalState private var query = ""
    @LocalState private var scope = PaletteScope.all
    @LocalState private var selection: String?

    private var canShowPermanent: Bool { model.isArranging && model.preferences.alwaysHiddenEnabled }
    private var pinLabel: String { model.preferences.palettePinned ? "取消置顶" : "面板置顶" }

    var body: some View {
        let matches = model.items.filter {
            PaletteScope.all.includes($0.section, arranging: canShowPermanent) &&
                PaletteScope.matches(query, title: $0.title, appName: $0.appName)
        }
        let order: [ItemSection] = [.hidden, .visible, .alwaysHidden]
        let entries = order.filter { scope.includes($0, arranging: canShowPermanent) }
            .flatMap { section in matches.filter { $0.section == section } }
        let selected = entries.first { $0.id == selection } ?? entries.first

        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                searchBar(entries, selected: selected, proxy: proxy)
                if !model.items.isEmpty {
                    filters(matches)
                }
                Divider()
                if entries.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(entries) { item in
                                row(item, selected: selected?.id == item.id).id(item.id)
                            }
                        }.padding(8)
                    }
                    .background(Color(nsColor: .controlBackgroundColor))
                    .onChange(of: entries.first?.id) { _, id in
                        if selection == nil, let id { proxy.scrollTo(id, anchor: .top) }
                    }
                }
            }
            if model.layoutUnavailable && !model.items.isEmpty {
                LayoutNotice(model: model).padding(.horizontal, 8)
            } else if let guide = model.placement, !model.layoutUnavailable {
                PlacementNotice(model: model, guide: guide).padding(.horizontal, 8)
            }
            if !model.message.isEmpty { notice }
            Divider()
            footer
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(.teal)
        .frame(minWidth: 540, minHeight: 350)
        .onChange(of: model.searchFocusRequest) { _, _ in
            query = ""
            scope = .all
            selection = nil
        }
        .onChange(of: query) { _, _ in selection = nil }
        .onChange(of: scope) { _, _ in selection = nil }
        .onChange(of: canShowPermanent) { _, enabled in
            if !enabled && scope == .alwaysHidden { scope = .all }
        }
        .onExitCommand { model.closePalette() }
    }

    private func searchBar(_ entries: [MenuItem], selected: MenuItem?, proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 10) {
            PaletteSearch(query: $query, focusRequest: model.searchFocusRequest, move: { delta in
                guard !entries.isEmpty else { return }
                let index = entries.firstIndex { $0.id == selected?.id } ?? 0
                let next = entries[(index + delta + entries.count) % entries.count]
                selection = next.id
                proxy.scrollTo(next.id)
            }, submit: {
                if let selected { model.activateItem(selected) }
            }, close: { model.closePalette() })
                .frame(maxWidth: .infinity).frame(height: 30)

            Button { model.updatePreferences { $0.palettePinned.toggle() } } label: {
                Image(systemName: model.preferences.palettePinned ? "pin.fill" : "pin")
                    .foregroundStyle(model.preferences.palettePinned ? Color.teal : Color.secondary)
                    .frame(width: 26, height: 26)
                    .background(model.preferences.palettePinned ? Color.teal.opacity(0.12) : .clear,
                                in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.borderless)
            .help(pinLabel)
            .accessibilityLabel(pinLabel)
            .disabled(model.configurationLocked)

            Button { model.refresh() } label: {
                ZStack {
                    if model.refreshInProgress || model.operationInProgress {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }.frame(width: 26, height: 26)
            }
            .buttonStyle(.borderless)
            .help("刷新图标 (⌘R)")
            .accessibilityLabel("刷新图标")
            .keyboardShortcut("r")
            .disabled(model.operationInProgress || model.refreshInProgress)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func filters(_ matches: [MenuItem]) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 16) {
                Picker("显示分区", selection: $scope) {
                    Text("全部  \(matches.count)").tag(PaletteScope.all)
                    Text("折叠  \(matches.filter { $0.section == .hidden }.count)").tag(PaletteScope.hidden)
                    Text("常驻  \(matches.filter { $0.section == .visible }.count)").tag(PaletteScope.visible)
                    if canShowPermanent {
                        Text("始终隐藏  \(matches.filter { $0.section == .alwaysHidden }.count)").tag(PaletteScope.alwaysHidden)
                    }
                }
                .pickerStyle(.segmented).labelsHidden()
                arrangementButton
            }
            if model.isArranging {
                HStack(spacing: 12) {
                    Button { model.beginManualArrangement() } label: {
                        Label("去菜单栏整理", systemImage: "menubar.arrow.up.rectangle")
                    }
                    .buttonStyle(.link)
                    Spacer()
                    permanentToggle
                }.controlSize(.small)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
        .disabled(model.operationInProgress)
    }

    @ViewBuilder private var arrangementButton: some View {
        if model.isArranging {
            Button("完成整理") { model.toggleArrangement() }
                .buttonStyle(.borderedProminent)
        } else {
            Button("整理全部") { model.toggleArrangement() }
                .help("显示全部分区，在图标右侧选择要移入的分区")
        }
    }

    private var permanentToggle: some View {
        Toggle("始终隐藏（虚线）", isOn: Binding(get: { model.preferences.alwaysHiddenEnabled },
            set: { enabled in model.updatePreferences { $0.alwaysHiddenEnabled = enabled } }))
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(model.configurationLocked || model.operationInProgress)
    }

    private var emptyState: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 12) {
                    if model.items.isEmpty {
                        if model.accessibilityGranted && model.refreshInProgress {
                            Text("正在读取菜单栏…").foregroundStyle(.secondary)
                        } else if model.accessibilityGranted && model.layoutUnavailable {
                            LayoutNotice(model: model)
                        } else {
                            guide
                        }
                    } else {
                        Image(systemName: query.isEmpty ? "tray" : "magnifyingglass")
                            .font(.system(size: 26)).foregroundStyle(.secondary)
                        Text(query.isEmpty ? "这个分区还没有图标" : "没有匹配的图标").font(.headline)
                        Button("查看全部") {
                            query = ""
                            scope = .all
                        }
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28).padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
    }

    @ViewBuilder private var guide: some View {
        Text(model.accessibilityGranted ? "暂未识别到图标" : "直接在菜单栏隐藏图标")
            .font(.title3.weight(.semibold))
        Text(model.accessibilityGranted
             ? "检查分界线的位置，确认其他菜单栏工具没有隐藏图标，再按 ⌘R 刷新。"
             : "点「去菜单栏整理」，按住 ⌘ 拖动图标，松手后点「完成」。")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        ArrangementExample(permanent: model.preferences.alwaysHiddenEnabled, time: 4, playing: false, hover: model.preferences.hoverToExpand)
            .frame(maxWidth: 460)
        HStack(spacing: 16) {
            Button("去菜单栏整理") { model.beginManualArrangement() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .help("收起面板，保持菜单栏展开，按住 ⌘ 拖动图标")
            if !model.accessibilityGranted || model.isArranging { permanentToggle }
        }.padding(.top, 3)
    }

    private var notice: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
            Text(model.message).font(.callout).textSelection(.enabled)
                .lineLimit(2).help(model.message)
            Spacer(minLength: 4)
            if !model.configurationLocked {
                Button { model.message = "" } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).help("关闭提示").accessibilityLabel("关闭提示")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(.quaternary.opacity(0.5))
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button { model.showSettings() } label: { Label("设置", systemImage: "gearshape") }
                .buttonStyle(.borderless)
                .help("打开 BarFold 设置")
            Spacer(minLength: 6)
            if !model.accessibilityGranted {
                Text("授权后可查找和打开图标").font(.caption).foregroundStyle(.secondary)
                Button("检查授权") { model.showSettings(page: .permissions) }
            } else if model.items.isEmpty {
                arrangementButton.disabled(model.operationInProgress)
            } else {
                Text("↑ ↓ 选择    ↩ 打开    Esc 关闭").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private func row(_ item: MenuItem, selected: Bool) -> some View {
        let source = item.isScreenshot ? "菜单栏缩略图" : "应用图标"
        let detail = item.title == item.appName ? source : "\(item.appName) · \(source)"
        return HStack(spacing: 10) {
            Button { model.activateItem(item) } label: {
                HStack(spacing: 10) {
                    Group {
                        if let image = item.image { Image(nsImage: image).resizable().scaledToFit() }
                        else { Image(systemName: "app.dashed").resizable().scaledToFit().foregroundStyle(.secondary) }
                    }.frame(width: 32, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                        Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if !model.isArranging || !model.canChooseDestination {
                        Label(item.section.label, systemImage: item.section.symbol)
                            .font(.callout)
                            .foregroundStyle(item.section == .hidden ? Color.teal : Color.secondary)
                        if model.accessibilityGranted {
                            Image(systemName: "return").foregroundStyle(.secondary).opacity(selected ? 1 : 0)
                        }
                    }
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(item.appName) · \(item.title)")
            .accessibilityLabel("打开 \(item.title)，\(item.section.label)")
            if model.isArranging && model.canChooseDestination {
                Menu(item.section.label) { destinations(for: item) }
                    .frame(width: 110)
                    .help("移动到其他分区")
                    .accessibilityLabel("移动 \(item.title) 到其他分区")
            }
        }
        .padding(.vertical, 7).padding(.horizontal, 12)
        .background(selected ? Color.teal.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) {
            if selected { Capsule().fill(.teal).frame(width: 3, height: 20).padding(.leading, 3) }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { if $0 { selection = item.id } }
        .contextMenu {
            if model.isArranging && model.canChooseDestination {
                destinations(for: item)
            } else if !model.isArranging {
                Button("整理全部图标…") { model.toggleArrangement() }
            } else {
                Button("去菜单栏整理") { model.beginManualArrangement() }
            }
        }
        .disabled(model.operationInProgress || model.layoutUnavailable)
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
