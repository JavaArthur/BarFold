import AppKit
import BarFoldDesign

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let set = root.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        guard let data = BrandIcon.png(pixels: size * scale) else { fatalError("Unable to render \(name)") }
        try data.write(to: set.appendingPathComponent(name))
    }
}
let task = Process(); task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", set.path, "-o", root.appendingPathComponent("AppIcon.icns").path]
try task.run(); task.waitUntilExit(); guard task.terminationStatus == 0 else { exit(1) }
try BrandIcon.png(pixels: 256)!.write(to: root.appendingPathComponent("AppIcon-preview.png"))
try FileManager.default.removeItem(at: set)
