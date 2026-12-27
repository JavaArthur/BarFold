import SwiftUI

struct AccessNotice: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    private var path: String { (Bundle.main.bundleURL.path as NSString).abbreviatingWithTildeInPath }
    private var color: Color { scheme == .dark ? .mint : Color(red: 0, green: 0.38, blue: 0.35) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: model.canMoveItems ? "checkmark.circle.fill" : "hand.raised")
                    .foregroundStyle(color)
                Text(model.canMoveItems ? "已获图标读取和移动权限" : model.accessibilityGranted ?
                     "可读取，尚未获得移动权限" : "当前版本的辅助功能授权尚未生效")
                    .font(.headline)
                Spacer(minLength: 0)
                if let date = model.permissionCheckedAt {
                    Text("已检测 \(date.formatted(.dateTime.hour().minute().second()))")
                        .foregroundStyle(.secondary).font(.caption)
                }
            }
            if !model.canMoveItems {
                Text("在「辅助功能」中开启 BarFold。已开启？先点「重新检测」。更新后仍无效，可移除旧条目，重新添加下方的应用。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text(path).lineLimit(1).truncationMode(.middle).font(.callout.monospaced()).textSelection(.enabled)
                    Button("定位应用") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }.buttonStyle(.link).help("在 Finder 中显示当前运行的 BarFold")
                }
            }
            HStack(spacing: 10) {
                if !model.canMoveItems {
                    Button("打开辅助功能") { model.openAccessibilitySettings() }
                        .buttonStyle(.borderedProminent)
                }
                Button("重新检测") { model.recheckPermissions() }
                Spacer(minLength: 0)
                if !model.canMoveItems {
                    Button(model.accessibilityGranted ? "请求移动权限" : "列表里没有？请求授权") { model.requestAccessibility() }
                        .buttonStyle(.link).help("请 macOS 发起授权请求")
                }
            }.controlSize(.regular)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
    }
}
