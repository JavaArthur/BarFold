import SwiftUI
import BarFoldCore

extension MenuItem {
    // Clicks and keyboard selection never authorize a pointer gesture.
    func requiresManualPlacement(canPost: Bool, assistedRelease: Bool) -> Bool {
        StatusLayout.usesHostedBar && (!assistedRelease || axElement == nil || !canPost)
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
        case .visible: return "「← 折叠」右边"
        case .hidden: return permanent ? "「← 始终隐藏」和「← 折叠」之间" : "「← 折叠」左边"
        case .alwaysHidden: return "「← 始终隐藏」左边"
        }
    }
}

struct PlacementNotice: View {
    @ObservedObject var model: AppModel
    let guide: PlacementGuide

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "command").font(.title3).foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("移到\(guide.destination.label) · \(guide.title)").fontWeight(.medium)
                    .lineLimit(1).truncationMode(.middle).help(guide.title)
                Text("按住 ⌘，将菜单栏图标拖到\(guide.location(permanent: model.preferences.alwaysHiddenEnabled))。")
                    .font(.callout).lineLimit(1).minimumScaleFactor(0.9)
            }
            Spacer(minLength: 0)
            Button("核对位置") { model.refresh() }.disabled(model.refreshInProgress).fixedSize()
            Button("取消") { model.cancelPlacement() }.fixedSize()
        }
        .controlSize(.small).padding(.horizontal, 10).frame(height: 48)
        .background(.tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
    }
}
