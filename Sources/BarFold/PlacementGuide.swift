import SwiftUI
import BarFoldCore

// With no individual status window on macOS 27 the app process receives
// private drag events but does not own the slot that needs to move.
extension MenuItem {
    func needsNativeDrag(canPost: Bool) -> Bool {
        StatusLayout.usesHostedBar && (window == nil || !canPost)
    }
}

struct PlacementGuide {
    let id: String
    let pid: pid_t
    let title: String
    let destination: ItemSection

    init(_ item: MenuItem, to section: ItemSection) {
        id = item.id
        pid = item.pid
        title = item.title
        destination = section
    }

    func isConfirmed(in items: [MenuItem]) -> Bool {
        items.contains { $0.id == id && $0.pid == pid && $0.section == destination }
    }

    func location(permanent: Bool) -> String {
        switch destination {
        case .visible: return "「← 折叠」右边，越过旁边的空隙"
        case .hidden: return permanent ? "「← 始终隐藏」和「← 折叠」之间" : "「← 折叠」左边"
        case .alwaysHidden: return "「← 始终隐藏」左边"
        }
    }
}

struct PlacementNotice: View {
    @ObservedObject var model: AppModel
    let guide: PlacementGuide

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "command").font(.title2).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text("移到\(guide.destination.label) · \(guide.title)").fontWeight(.medium).lineLimit(1)
                Text("按住 ⌘，在顶部菜单栏把图标拖到\(guide.location(permanent: model.preferences.alwaysHiddenEnabled))。")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("核对位置") { model.refresh() }.disabled(model.refreshInProgress)
            Button("取消") { model.cancelPlacement() }
        }
        .padding(10).background(.tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
    }
}
