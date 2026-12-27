import SwiftUI

// Draw only example icons. The same strip works before the first permission grant.
struct ArrangementExample: View {
    let permanent: Bool
    let time: Double
    let playing: Bool
    let hover: Bool
    @Environment(\.colorScheme) private var scheme
    private var ink: Color { scheme == .dark ? .mint : Color(red: 0.0, green: 0.39, blue: 0.37) }
    private var placed: Double {
        let t = min(1.0, max(0.0, (time - 1.2) / 1.7))
        return t * t * (3 - 2 * t)
    }
    private var step: Int { time < 3 ? 1 : time < 5.4 ? 2 : time < 7.6 ? 3 : 4 }
    private var folded: Bool { time >= 6.7 }
    private var revealed: Bool { time >= 8.5 }
    private var target: String { permanent ? "两条线之间" : "实线左边" }
    private var instruction: String {
        if !playing { return "像小云朵这样，放在\(target)" }
        switch step {
        case 1: return "按住 ⌘，把云朵往左拖"
        case 2: return "等\(target)让出空位，再松手"
        case 3: return "点「完成」，云朵就收起来了"
        default: return hover ? "指针停在入口上，云朵就回来了" : "展开菜单栏，云朵就回来了"
        }
    }

    var body: some View {
        VStack(spacing: 7) {
            ZStack(alignment: .topLeading) {
                if !folded {
                    if permanent {
                        marker("← 始终隐藏", dashed: true)
                            .position(x: 112 - 49 * placed, y: 25)
                    }
                    marker("← 折叠", dashed: false).position(x: 201, y: 25)
                } else if revealed {
                    marker("←", dashed: false).position(x: 220, y: 25)
                }
                Image(systemName: "wifi").position(x: 290, y: 25)
                Image(systemName: "battery.75percent").position(x: 326, y: 25)
                if !folded {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                        Text("完成")
                    }.font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 8).frame(height: 29)
                        .background(step == 3 ? ink.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .position(x: 382, y: 25)
                } else {
                    HStack(spacing: 2) {
                        Image(systemName: revealed ? "chevron.right" : "chevron.left")
                        Capsule().frame(width: 2.5, height: 15)
                    }.font(.system(size: 15, weight: .bold))
                        .frame(width: 36, height: 30)
                        .background(step == 4 ? ink.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .position(x: 382, y: 25)
                }
                if !folded || revealed {
                    Image(systemName: "cloud.fill").font(.system(size: 19)).foregroundStyle(ink)
                        .frame(width: 37, height: 31)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ink.opacity(0.55)))
                        .position(x: revealed ? 178 : 250 - 111 * placed, y: 25 - 9 * sin(.pi * placed))
                }
            }
            .font(.system(size: 15, weight: .medium))
            .frame(width: 424, height: 50)
            .background(.background.opacity(0.92), in: RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 8) {
                if playing {
                    Text("\(step)/4").monospacedDigit().foregroundStyle(ink)
                }
                Text(instruction)
            }.font(.system(size: 13, weight: .medium))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(instruction)
    }

    private func marker(_ label: String, dashed: Bool) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 13, weight: .semibold))
            if dashed {
                VStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in Capsule().frame(width: 3, height: 5) }
                }
            } else {
                Capsule().frame(width: 3, height: 21).foregroundStyle(ink)
            }
        }.fixedSize()
    }
}

private typealias GuideState<Value> = SwiftUI.State<Value>

struct ArrangementGuide: View {
    let permanent: Bool
    let hover: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GuideState private var playing = false
    @GuideState private var time: Double = 4

    var body: some View {
        VStack(spacing: 8) {
            ArrangementExample(permanent: permanent, time: playing ? time : 4, playing: playing, hover: hover)
            Button {
                time = 0
                playing.toggle()
            } label: {
                Label(playing ? "结束演示" : "看 10 秒演示", systemImage: playing ? "stop.circle" : "play.circle")
            }.buttonStyle(.link).controlSize(.regular)
        }
        .task(id: playing) {
            guard playing else { return }
            let start = ProcessInfo.processInfo.systemUptime
            do {
                while !Task.isCancelled {
                    let elapsed = ProcessInfo.processInfo.systemUptime - start
                    if elapsed >= 10 { playing = false; break }
                    time = reduceMotion && elapsed < 3 ? 0 : elapsed
                    try await Task.sleep(for: .milliseconds(reduceMotion ? 200 : 50))
                }
            } catch { return }
        }
        .onDisappear { playing = false }
    }
}
