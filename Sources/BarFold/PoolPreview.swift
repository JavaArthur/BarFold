import SwiftUI
import BarFoldCore
import BarFoldDesign

// Interactive review uses only in-memory examples and the same board as Settings.
// It deliberately has no AppModel, live catalog, status items or permission requests.
@MainActor struct PoolExamples {
    private(set) var items = IconPoolFixtures.make()
    let session = UUID()
    var selection: IconSelection {
        IconSelection(items: items, session: session, enabled: true, allowsPermanent: true)
    }

    mutating func move(_ item: MenuItem, to section: ItemSection) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let original = items.remove(at: index)
        items.append(MenuItem(id: original.id, pid: 0, title: original.title, appName: original.appName,
                              rect: .zero, section: section, image: original.image))
    }
}

private typealias ExampleState<Value> = SwiftUI.State<Value>

struct PoolPreview: View {
    @ExampleState private var examples = PoolExamples()
    @ExampleState private var focus = PoolFocus()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 17) {
            HStack(spacing: 10) {
                Image(nsImage: BrandIcon.appIcon(pixels: 96)).resizable().frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("试试图标池").font(.title2.bold())
                    Text("这里使用示例图标，拖动不会改变你的菜单栏。").foregroundStyle(.secondary)
                }
                Spacer()
                Button("还原示例") {
                    focus = PoolFocus()
                    examples = PoolExamples()
                }
            }
            IconPools(selection: examples.selection, focus: $focus) { item, destination in
                withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.78)) {
                    examples.move(item, to: destination)
                }
            }
            Label("悬停看名称，拖放到目标区，或点图标选择分区。", systemImage: "hand.draw")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .frame(minWidth: 580, minHeight: 435)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    static func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 555),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "BarFold · 图标池体验"
        window.contentMinSize = NSSize(width: 580, height: 435)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PoolPreview())
        window.center()
        return window
    }
}
