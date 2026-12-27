import AppKit
import BarFoldCore

/// Offscreen examples only. No live process IDs, menu handles or permission checks.
@MainActor enum IconPoolFixtures {
    static func make() -> [MenuItem] {
        func app(_ bundle: String, _ name: String, _ section: ItemSection, title: String? = nil) -> MenuItem {
            let image = NSWorkspace.shared.icon(forFile: "/System/Applications/\(bundle).app")
            return MenuItem(id: "fixture.app.\(bundle)", pid: 0, title: title ?? name, appName: name,
                            rect: .zero, section: section, image: image)
        }

        func symbol(_ symbol: String, _ name: String) -> MenuItem {
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
            image?.isTemplate = true
            return MenuItem(id: "fixture.symbol.\(symbol)", pid: 0, title: name, appName: "控制中心",
                            rect: .zero, section: .visible, image: image)
        }

        return [
            app("Mail", "邮件", .visible),
            app("Messages", "信息", .visible),
            app("Notes", "备忘录", .visible),
            app("Reminders", "提醒事项", .visible),
            app("Calendar", "日历", .visible),
            app("Music", "音乐", .visible),
            app("Photos", "照片", .visible),
            app("Shortcuts", "快捷指令", .visible),
            app("Weather", "天气", .visible),
            symbol("wifi", "无线局域网"),
            symbol("speaker.wave.2", "声音"),
            symbol("battery.75percent", "电池"),

            app("Maps", "地图", .hidden),
            app("Books", "图书", .hidden),
            app("Podcasts", "播客", .hidden),
            app("Clock", "时钟", .hidden),
            app("Time Machine", "时间机器", .hidden, title: "时间机器 · 正在检查上次备份以来所有文件夹的最新更改"),

            app("Calculator", "计算器", .alwaysHidden),
            app("System Settings", "系统设置", .alwaysHidden)
        ]
    }
}
