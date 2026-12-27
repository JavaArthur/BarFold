import SwiftUI
import BarFoldCore

private typealias PoolState<Value> = SwiftUI.State<Value>

// The board and the compact list validate the same live selection. A drag
// carries no application data and cannot outlive the editor that created it.
struct IconSelection {
    let items: [MenuItem]
    let session: UUID
    let enabled: Bool
    let allowsPermanent: Bool

    func accepts(_ section: ItemSection) -> Bool {
        enabled && (section != .alwaysHidden || allowsPermanent)
    }

    func resolve(_ references: [IconReference], to section: ItemSection) -> MenuItem? {
        guard accepts(section), references.count == 1,
              let item = references[0].resolve(in: items, session: session),
              item.section != section else { return nil }
        return item
    }
}

struct PoolFocus: Equatable {
    var hovered: String?
    var target: ItemSection?

    mutating func hover(_ id: String, inside: Bool) {
        if inside && target == nil { hovered = id }
        else if hovered == id { hovered = nil }
    }

    mutating func drag(from source: ItemSection, over zone: ItemSection?, selection: IconSelection) {
        hovered = nil
        target = zone.flatMap { $0 != source && selection.accepts($0) ? $0 : nil }
    }
}

private struct TileBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

private extension ItemSection {
    var poolHint: String {
        switch self {
        case .visible: return "一直显示"
        case .hidden: return "展开时显示"
        case .alwaysHidden: return "仅整理时显示"
        }
    }
    var poolSymbol: String {
        switch self {
        case .visible: return "pin.fill"
        case .hidden: return "chevron.left.2"
        case .alwaysHidden: return "eye.slash.fill"
        }
    }
    func poolColor(_ dark: Bool) -> Color {
        switch self {
        case .visible: return dark ? Color(red: 0.33, green: 0.94, blue: 0.81) : Color(red: 0.01, green: 0.44, blue: 0.39)
        case .hidden: return dark ? Color(red: 0.43, green: 0.75, blue: 1) : Color(red: 0.13, green: 0.37, blue: 0.78)
        case .alwaysHidden: return dark ? Color(red: 0.77, green: 0.64, blue: 1) : Color(red: 0.42, green: 0.25, blue: 0.73)
        }
    }
}

struct IconPools: View {
    let selection: IconSelection
    @Binding var focus: PoolFocus
    var filtering = false
    var animate = true
    var placement: PlacementGuide?
    var pendingID: String?
    let onMove: (MenuItem, ItemSection) -> Void
    @PoolState private var pickerID: String?
    @PoolState private var space = PoolSpace()
    @PoolState private var lifted: (id: String, point: CGPoint)?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || !animate }
    private var dark: Bool { scheme == .dark }
    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.74) }

    var body: some View {
        GeometryReader { canvas in
            let gap: CGFloat = canvas.size.height < 320 ? 10 : 14
            let height = max(0, canvas.size.height - gap)
            VStack(spacing: gap) {
                pool(.visible).frame(height: height * 0.52)
                HStack(spacing: gap) {
                    pool(.hidden)
                    pool(.alwaysHidden)
                }
            }
        }
        .background(PoolMarker(space: space))
        .overlay(alignment: .topLeading) {
            if let lifted, let item = selection.items.first(where: { $0.id == lifted.id }) {
                PoolImage(item: item, size: 62)
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 6)
                    .rotationEffect(.degrees(reduceMotion ? 0 : -6))
                    .position(lifted.point)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transaction { $0.animation = nil }
            }
        }
        .overlayPreferenceValue(TileBounds.self) { anchor in
            if let anchor, let item = selection.items.first(where: { $0.id == focus.hovered }) {
                GeometryReader { proxy in
                    let rect = proxy[anchor]
                    let name = item.hoverName
                    let textWidth = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium)]).width
                    let width = min(212, ceil(textWidth) + 28)
                    Text(name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(dark ? Color.black : .white).lineLimit(1).truncationMode(.middle)
                        .padding(.horizontal, 10).frame(width: width, height: 29)
                        .background(dark ? Color.white : Color(white: 0.12), in: Capsule())
                        .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
                        .position(x: min(max(rect.midX, width / 2), proxy.size.width - width / 2),
                                  y: max(14, rect.minY - 23))
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .onChange(of: selection.items.map(\.id)) { _, ids in
            if let lifted, !ids.contains(lifted.id) { endDrag() }
            if let id = pickerID, !ids.contains(id) { pickerID = nil }
            if let id = focus.hovered, !ids.contains(id) { focus.hovered = nil }
        }
        .onChange(of: selection.session) { _, _ in endDrag(); pickerID = nil }
        .onChange(of: selection.enabled) { _, enabled in
            if !enabled { endDrag(); pickerID = nil }
        }
        .onDisappear { endDrag(); pickerID = nil }
    }

    private func endDrag() {
        lifted = nil
        focus = PoolFocus()
    }

    private func pool(_ section: ItemSection) -> some View {
        let color = section.poolColor(dark)
        let entries = selection.items.filter { $0.section == section }
        let active = focus.target == section && selection.accepts(section)
        let waiting = placement?.destination == section
        let ghost = waiting ? selection.items.first { $0.id == placement?.id && $0.section != section } : nil
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return GeometryReader { area in
            let compact = area.size.height < 156 || area.size.width < 285
            let inset: CGFloat = compact ? 13 : 18
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    Image(systemName: active ? "arrow.down.to.line" : section.poolSymbol)
                        .font(.system(size: 14, weight: .bold))
                    Text(section.label).font(.system(size: 15, weight: .semibold))
                    Text("\(entries.count)").font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit().padding(.horizontal, 7).frame(height: 20)
                        .background(color.opacity(0.12), in: Capsule())
                    Spacer(minLength: 3)
                    Text(active ? "松开放入" : waiting ? "等待放置" : section.poolHint)
                        .font(.system(size: 12, weight: active || waiting ? .semibold : .regular))
                        .foregroundStyle(active || waiting ? color : Color.primary.opacity(dark ? 0.68 : 0.62))
                }
                .foregroundStyle(color).lineLimit(1)
                .padding(.horizontal, inset).padding(.top, compact ? 10 : 15)
                if entries.isEmpty && ghost == nil {
                    HStack(spacing: 7) {
                        Image(systemName: selection.accepts(section) ? "plus.circle.dashed" : "lock")
                        Text(filtering ? "无匹配图标" : selection.accepts(section) ? "拖到这里" : "暂无图标")
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(color)
                    .opacity(active ? 0 : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    tiles(entries, ghost: ghost, color: color).padding(.horizontal, compact ? 6 : 12)
                }
            }
            .frame(width: area.size.width, height: area.size.height)
            // Animate decoration only. Animating the whole grid keeps outgoing
            // pointer views alive when the last item leaves a pool.
            .background(PoolWater(section: section, accent: color, dark: dark, active: active)
                .animation(spring, value: active))
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(color.opacity(active ? 0.98 : waiting ? 0.68 : dark ? 0.24 : 0.17),
                                   style: StrokeStyle(lineWidth: active || waiting ? 2 : 1,
                                                      dash: (waiting || (entries.isEmpty && !active)) ? [6, 5] : []))
                    .allowsHitTesting(false)
            }
            .shadow(color: color.opacity(active ? 0.26 : 0), radius: 14, y: 2)
            .overlay {
                if !reduceMotion {
                    shape.strokeBorder(color, lineWidth: 2).allowsHitTesting(false)
                        .keyframeAnimator(initialValue: CGFloat(1), trigger: entries.count) { ring, phase in
                            ring.scaleEffect(0.89 + phase * 0.11).opacity(0.58 * (1 - phase))
                        } keyframes: { _ in
                            MoveKeyframe(0)
                            CubicKeyframe(1, duration: 0.42)
                        }
                }
            }
            .contentShape(Rectangle())
            .background(PoolMarker(space: space, section: section))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(section.label)，\(entries.count) 个图标，\(section.poolHint)")
        }
    }

    private func tiles(_ entries: [MenuItem], ghost: MenuItem?, color: Color) -> some View {
        let count = entries.count + (ghost == nil ? 0 : 1)
        return GeometryReader { frame in
            let compact = frame.size.height < 134
            let pitch: CGFloat = compact ? 49 : 60
            let capacity = max(1, Int(frame.size.width / pitch))
            let rows = max(1, (count + capacity - 1) / capacity)
            let columns = (count + rows - 1) / rows
            let side = min(pitch + 13, frame.size.width / CGFloat(columns))
            let rowHeight = max(pitch - 4, min(side, (frame.size.height - 12) / CGFloat(rows)))
            let stackHeight = CGFloat(rows) * rowHeight
            let scroll = stackHeight > frame.size.height - 4
            ScrollView(.vertical, showsIndicators: scroll) {
                VStack(spacing: 0) {
                    ForEach(0..<rows, id: \.self) { row in
                        let start = row * columns
                        let end = min(count, start + columns)
                        HStack(spacing: 0) {
                            ForEach(entries.dropFirst(start).prefix(columns)) { item in
                                tile(item, side: side, height: rowHeight, accent: color)
                                    .zIndex(focus.hovered == item.id ? 2 : 0)
                            }
                            if let ghost, end == count {
                                PoolImage(item: ghost, size: min(side, rowHeight) * 0.80)
                                    .opacity(0.50)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .stroke(color, style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
                                    }
                                    .frame(width: side, height: rowHeight)
                                    .accessibilityLabel("\(ghost.title)，等待在菜单栏放置")
                            }
                        }
                        .zIndex(entries.dropFirst(start).prefix(columns).contains(where: { $0.id == focus.hovered }) ? 1 : 0)
                    }
                }
                .padding(.vertical, scroll ? 8 : 0)
                .frame(maxWidth: .infinity, minHeight: frame.size.height)
            }
            .scrollDisabled(!scroll)
            .scrollClipDisabled(!scroll)
        }
    }

    @ViewBuilder private func tile(_ item: MenuItem, side: CGFloat, height: CGFloat, accent: Color) -> some View {
        let highlighted = focus.hovered == item.id
        let size = min(56, min(side, height) * 0.84)
        let pending = placement?.id == item.id || pendingID == item.id
        let content = ZStack {
            if highlighted {
                Circle().fill(RadialGradient(colors: [accent.opacity(0.4), accent.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: size * 0.78))
            }
            PoolImage(item: item, size: size)
                .shadow(color: .black.opacity(highlighted ? 0.24 : 0.09), radius: highlighted ? 6 : 2, y: highlighted ? 5 : 1)
                .overlay(alignment: .bottomTrailing) {
                    if pending {
                        Image(systemName: "arrow.up.forward.circle.fill").font(.system(size: 16, weight: .medium))
                            .symbolRenderingMode(.palette).foregroundStyle(.white, accent)
                    }
                }
                .scaleEffect(highlighted && !reduceMotion ? 1.30 : 1)
                .offset(y: highlighted && !reduceMotion ? -4 : 0)
                .animation(spring, value: highlighted)
        }
        .frame(width: side, height: height)
        .contentShape(Rectangle())
        .opacity(lifted?.id == item.id ? 0.23 : 1)

        if selection.enabled {
            let pick = {
                endDrag()
                pickerID = item.id
            }
            content
            .overlay {
                PoolPointer(item: item, session: selection.session, space: space, onClick: pick) { point, zone in
                    focus.drag(from: item.section, over: zone, selection: selection)
                    lifted = (item.id, point)
                } onFinish: { zone in
                    endDrag()
                    let ref = IconReference(session: selection.session, id: item.id)
                    guard let zone, let current = selection.resolve([ref], to: zone) else { return }
                    onMove(current, zone)
                }
            }
            .onHover { inside in
                if lifted == nil && pickerID == nil { focus.hover(item.id, inside: inside) }
            }
            .focusable()
            .onKeyPress(.space) { pick(); return .handled }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("\(item.poolName)，\(item.section.label)")
            .accessibilityHint("按住拖到另一个分区，或打开分区选择")
            .accessibilityAction { pick() }
            .popover(isPresented: Binding(get: { pickerID == item.id }, set: { open in
                if !open && pickerID == item.id { pickerID = nil }
            }), arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.poolName).font(.headline).lineLimit(2).padding(.horizontal, 9).padding(.bottom, 7)
                    ForEach(ItemSection.allCases, id: \.self) { destination in
                        let current = item.section == destination
                        Button {
                            pickerID = nil
                            let ref = IconReference(session: selection.session, id: item.id)
                            if let live = selection.resolve([ref], to: destination) { onMove(live, destination) }
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: destination.poolSymbol)
                                    .frame(width: 18).foregroundStyle(destination.poolColor(dark))
                                Text(destination.label)
                                Spacer()
                                if current { Image(systemName: "checkmark") }
                            }
                            .padding(.horizontal, 8).frame(height: 27).contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .disabled(current || !selection.accepts(destination))
                    }
                }.frame(width: 172).padding(10)
            }
            .anchorPreference(key: TileBounds.self, value: .bounds) { highlighted ? $0 : nil }
        } else {
            content.accessibilityLabel(item.poolName)
                .onHover { focus.hover(item.id, inside: $0) }
                .anchorPreference(key: TileBounds.self, value: .bounds) { highlighted ? $0 : nil }
        }
    }
}

private extension MenuItem {
    var hoverName: String {
        // Status titles often include lengthy progress or update messages.
        if title.count > 18 && title.hasPrefix(appName) && !appName.isEmpty { return appName }
        return poolName
    }

    var poolName: String {
        if title.isEmpty { return appName }
        if title.contains(appName) || image?.isTemplate == true { return title }
        return "\(appName) · \(title)"
    }
}

struct PoolImage: View {
    let item: MenuItem
    let size: CGFloat
    var body: some View {
        Group {
            if let image = item.image, !image.isTemplate {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                let symbol = item.image.map { Image(nsImage: $0) } ?? Image(systemName: "app.dashed")
                symbol.resizable().scaledToFit().foregroundStyle(.primary)
                    .frame(width: size * 0.50, height: size * 0.45)
                    .frame(width: size * 0.78, height: size * 0.78)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: size * 0.20, style: .continuous))
            }
        }.frame(width: size, height: size)
    }
}
