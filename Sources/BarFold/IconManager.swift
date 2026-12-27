import SwiftUI
import UniformTypeIdentifiers
import BarFoldCore

private typealias IconState<Value> = SwiftUI.State<Value>

// Both views use process-local references scoped to one editor session.
struct IconReference: Codable, Transferable {
    let session: UUID
    let id: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "cn.aichanning.barfold.menu-item", conformingTo: .data))
            .visibility(.ownProcess)
    }

    func resolve(in items: [MenuItem], session current: UUID) -> MenuItem? {
        guard session == current else { return nil }
        return items.first { $0.id == id }
    }
}

struct IconManager: View {
    @ObservedObject var model: AppModel
    @IconState private var query = ""
    @IconState private var session = UUID()
    @IconState private var targeted: ItemSection?
    @IconState private var showList: Bool
    @IconState private var focus = PoolFocus()
    @Environment(\.colorScheme) private var scheme
    private let column: CGFloat = 85

    init(model: AppModel, startInList: Bool = false) {
        self.model = model
        _showList = IconState(initialValue: startInList)
    }
    private var ink: Color { scheme == .dark ? .mint : Color(red: 0.0, green: 0.41, blue: 0.37) }
    private var filtered: [MenuItem] {
        model.items.filter { PaletteScope.matches(query, title: $0.title, appName: $0.appName) }
    }
    private var movable: Bool { model.canChooseDestination && !model.operationInProgress && !model.layoutUnavailable }
    private func selection(for matches: [MenuItem]) -> IconSelection {
        IconSelection(items: matches, session: session, enabled: movable,
                      allowsPermanent: model.preferences.alwaysHiddenEnabled || !model.configurationLocked)
    }

    var body: some View {
        let matches = filtered
        VStack(spacing: 12) {
            if !model.canChooseDestination { AccessNotice(model: model) }
            if !model.items.isEmpty {
                HStack(spacing: 10) {
                    Picker("显示方式", selection: $showList) {
                        Image(systemName: "square.grid.2x2.fill").accessibilityLabel("图标池").tag(false)
                        Image(systemName: "list.bullet").accessibilityLabel("勾选列表").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                        .help("切换图标池和勾选列表")
                    Text(query.isEmpty ? "共 \(model.items.count) 个" : "匹配 \(matches.count) 个")
                        .foregroundStyle(.secondary).monospacedDigit()
                    Spacer(minLength: 4)
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索图标或应用", text: $query).textFieldStyle(.plain)
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("清空搜索")
                        }
                    }
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                    .frame(maxWidth: 226)
                    refresh
                }
                if showList {
                    list(selection(for: matches))
                } else {
                    IconPools(selection: selection(for: matches), focus: $focus, filtering: !query.isEmpty,
                              placement: model.placement, pendingID: model.pendingItemID,
                              onPoolDrop: { model.dropInPool($0, section: $1) },
                              onMove: { model.moveItem($0, section: $1) })
                }
                if model.canChooseDestination || model.layoutUnavailable {
                    // Keep the same space for guidance during and after a drop.
                    // Resizing the board here can change the number of columns.
                    ZStack {
                        if model.layoutUnavailable {
                            LayoutNotice(model: model)
                        } else if let guide = model.placement {
                            PlacementNotice(model: model, guide: guide)
                        } else if let note = model.dropNote {
                            Label(note, systemImage: "info.circle").font(.callout)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Label(poolHint, systemImage: "hand.draw")
                                .font(.callout).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(height: 48)
                }
            } else if model.refreshInProgress {
                ProgressView("正在读取菜单栏…").controlSize(.small).frame(maxHeight: .infinity)
            } else if model.layoutUnavailable && model.accessibilityGranted {
                LayoutNotice(model: model).frame(maxHeight: .infinity)
            } else if model.accessibilityGranted {
                VStack(spacing: 10) {
                    Image(systemName: "menubar.rectangle").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text("已获读取权限，暂未找到可识别的图标").font(.headline)
                    Text("检查菜单栏是否还有可用空间，或有其他工具隐藏了图标。")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("重新读取") { model.refresh() }
                }.frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 10) {
                    Text("也可以直接在菜单栏整理").font(.headline)
                    ArrangementExample(permanent: model.preferences.alwaysHiddenEnabled, time: 4, playing: false,
                                       hover: model.preferences.hoverToExpand)
                    Text("按住 ⌘ 拖动图标，无需授权。").font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth: 460, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: model.editorVisible) { _, open in
            if !open { session = UUID(); query = ""; targeted = nil; focus = PoolFocus() }
        }
    }

    private var poolHint: String {
        if showList { return "勾选分区，或拖到目标列" }
        if StatusLayout.usesHostedBar && model.preferences.assistedPoolDrop && model.canMoveItems {
            return "拖到目标区松手。指针会短暂移到菜单栏，手动操作可中断。"
        }
        return "按住图标拖到目标区，亮起后松手"
    }

    private func list(_ selection: IconSelection) -> some View {
        let matches = selection.items
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("菜单栏图标").foregroundStyle(.secondary).padding(.leading, 14)
                Spacer(minLength: 0)
                ForEach(ItemSection.allCases, id: \.self) { section in
                    HStack(spacing: 5) {
                        Text(section.label).fontWeight(.medium)
                        Text("\(model.items.filter { $0.section == section }.count)")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    .frame(width: column, height: 39)
                    .background(targeted == section ? ink.opacity(0.19) : .clear)
                    .contentShape(Rectangle())
                    .dropDestination(for: IconReference.self) { refs, _ in
                        drop(refs, into: section)
                    } isTargeted: { over in
                        if over { targeted = section } else if targeted == section { targeted = nil }
                    }
                    .help(explanation(section))
                }
            }.font(.callout)
            Divider()
            if matches.isEmpty {
                VStack(spacing: 10) {
                    Text("没有匹配的图标").foregroundStyle(.secondary)
                    Button("清空搜索") { query = "" }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(matches) { item in
                            row(item, selection: selection)
                            if item.id != matches.last?.id { Divider().padding(.leading, 43) }
                        }
                    }
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09)))
    }

    private var refresh: some View {
        Button { model.recheckPermissions() } label: {
            Group {
                if model.refreshInProgress { ProgressView().controlSize(.small) }
                else { Image(systemName: "arrow.clockwise") }
            }.frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless).help("刷新图标和授权状态 (⌘R)")
        .accessibilityLabel("刷新图标和授权状态").keyboardShortcut("r")
        .disabled(model.refreshInProgress || model.operationInProgress)
    }

    private func row(_ item: MenuItem, selection: IconSelection) -> some View {
        HStack(spacing: 0) {
            if movable {
                identity(item).draggable(IconReference(session: session, id: item.id)) {
                    identity(item).frame(width: 240, height: 42)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                }
            } else { identity(item) }
            ForEach(ItemSection.allCases, id: \.self) { section in
                let selected = item.section == section
                let guiding = model.placement?.id == item.id && model.placement?.destination == section
                Button {
                    model.moveItem(item, section: section)
                } label: {
                    Image(systemName: selected ? "checkmark.circle.fill" : guiding ? "arrow.down.circle" : "circle")
                        .font(.system(size: selected ? 18 : 15, weight: .medium))
                        .foregroundStyle(selected || guiding ? ink : Color.secondary.opacity(0.52))
                        .frame(width: column, height: 46)
                        .background(targeted == section ? ink.opacity(0.09) : .clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.title)，\(section.label)")
                .accessibilityValue(selected ? "已选择" : guiding ? "等待在菜单栏拖动" : "未选择")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(selected ? "当前为\(section.label)" : explanation(section))
                .disabled(!selection.accepts(section))
                .dropDestination(for: IconReference.self) { refs, _ in
                    drop(refs, into: section)
                } isTargeted: { over in
                    if over { targeted = section } else if targeted == section { targeted = nil }
                }
            }
        }
    }

    private func identity(_ item: MenuItem) -> some View {
        HStack(spacing: 9) {
            Group {
                if let image = item.image { Image(nsImage: image).resizable().scaledToFit() }
                else { Image(systemName: "app.dashed").resizable().scaledToFit().foregroundStyle(.secondary) }
            }.frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).fontWeight(.medium).lineLimit(1)
                if item.title != item.appName {
                    Text(item.appName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 2)
            if model.pendingItemID == item.id { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 42)
        .contentShape(Rectangle()).help("\(item.appName) · \(item.title)")
    }
    private func drop(_ refs: [IconReference], into section: ItemSection) -> Bool {
        targeted = nil
        guard let item = selection(for: filtered).resolve(refs, to: section) else { return false }
        model.moveItem(item, section: section)
        return true
    }
    private func explanation(_ section: ItemSection) -> String {
        switch section {
        case .visible: return "常驻在菜单栏"
        case .hidden: return "平时收起，展开时可见"
        case .alwaysHidden: return "仅整理时显示，首次选择会自动开启虚线"
        }
    }
}

struct LayoutNotice: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "menubar.rectangle")
            VStack(alignment: .leading, spacing: 3) {
                Text(model.items.isEmpty ? "暂时无法确认分区" : "位置待核对，已保留上次的图标").fontWeight(.medium)
                Text(model.preferences.alwaysHiddenEnabled
                     ? "从左到右应为「始终隐藏」「折叠」和 BarFold 入口。"
                     : "「折叠」应在 BarFold 入口左侧。").foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("重新读取") { model.refresh() }.disabled(model.refreshInProgress)
        }
        .font(.callout).padding(.horizontal, 10).frame(height: 48)
        .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}
