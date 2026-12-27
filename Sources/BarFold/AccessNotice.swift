import SwiftUI

struct AccessNotice: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    private var path: String { (Bundle.main.bundleURL.path as NSString).abbreviatingWithTildeInPath }
    private var color: Color { scheme == .dark ? .mint : Color(red: 0, green: 0.38, blue: 0.35) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: model.accessibilityGranted ? "checkmark.circle.fill" : "hand.raised")
                    .foregroundStyle(color)
                Text(model.accessibilityGranted ? "已获菜单栏图标读取权限" : "当前版本尚未获得图标读取权限")
                    .font(.headline)
                Spacer(minLength: 0)
                if let date = model.permissionCheckedAt {
                    Text("已检测 \(date.formatted(.dateTime.hour().minute().second()))")
                        .foregroundStyle(.secondary).font(.caption)
                }
            }
            if !model.accessibilityGranted {
                VStack(alignment: .leading, spacing: 4) {
                    Text("在「隐私与安全性 → 辅助功能」中开启 BarFold。部分版本称为「设备控制和数据访问」。")
                    if model.permissionCheckedAt != nil {
                        Text("更新后若应用签名变更，旧授权可能失效。请核对当前版本和路径。")
                    }
                }.font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                        Text("v\(version)").foregroundStyle(.secondary).font(.caption)
                    }
                    Text(path).lineLimit(1).truncationMode(.middle).font(.callout.monospaced()).textSelection(.enabled)
                        .help(path)
                    Button("定位应用") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }.buttonStyle(.link).help("在 Finder 中显示当前运行的 BarFold")
                }
            } else if StatusLayout.usesHostedBar || !model.canMoveItems {
                Text("按住 ⌘ 在菜单栏拖动图标即可调整位置，无需额外授权。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if !model.accessibilityGranted {
                    Button("打开系统设置") { model.openAccessibilitySettings() }
                        .buttonStyle(.borderedProminent)
                }
                Button("重新检测") { model.recheckPermissions() }
                    .disabled(model.refreshInProgress || model.operationInProgress)
                Spacer(minLength: 0)
                if !model.canChooseDestination {
                    Button(model.accessibilityGranted ? "请求移动权限" : "列表里没有？请求授权") { model.requestAccessibility() }
                        .buttonStyle(.link).help("请 macOS 发起授权请求")
                }
            }.controlSize(.regular)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
    }
}
