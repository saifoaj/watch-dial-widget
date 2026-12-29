import AppKit
import SwiftUI

/// Pictures for the guide come from the same light simulation as the clock.
@MainActor final class GuideModel: ObservableObject {
    @Published var page = 0
    @Published var pressed = 0
    @Published private(set) var pictures: [String: CGImage] = [:]
    @Published private(set) var now = Date()
    private let renderer: Renderer, bakery: DispatchQueue
    private(set) var setting = MoonSetting(Date())
    init(renderer: Renderer, bakery: DispatchQueue) { self.renderer = renderer; self.bakery = bakery }

    func restart(at t: Date = Date()) { now = t; setting = MoonSetting(t); page = 0; pressed = 0; pictures = [:]; for k in [setting.presses, 0] { want(k) }; wantDial() }
    func refresh(_ t: Date) { now = t }
    /// The counter as it looks after `k` presses from a centred full moon.
    func want(_ k: Int) {
        guard pictures["moon\(k)"] == nil else { return }
        let r = renderer
        bakery.async { let i = r.moonPicture(angle: MoonSetting.discAngle(presses: k), size: 600); DispatchQueue.main.async { self.pictures["moon\(k)"] = i } }
    }
    private func wantDial() {
        let r = renderer, t = now
        bakery.async {
            let m = Movement(t), i = r.snapshot(m, size: 640, from: r.bake(m, samples: 128)); DispatchQueue.main.async { self.pictures["dial"] = i }
        }
    }
}

struct GuideView: View {
    @ObservedObject var model: GuideModel
    let close: () -> Void
    private var n: Int { model.setting.presses }
    private var m: Movement { Movement(model.now) }
    private let minute = Timer.publish(every: 10, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 36) {
                picture.frame(width: 300, height: 300)
                VStack(alignment: .leading, spacing: 14) {
                    if (1...4).contains(model.page) { Text("Step \(model.page) of 4").font(.callout).foregroundStyle(.secondary) }
                    words
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 36).frame(maxHeight: .infinity)
            Divider()
            buttons.controlSize(.large).padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: 780, height: 500)
        .onReceive(minute) { model.refresh($0) }
    }

    // MARK: what each step says

    @ViewBuilder private var words: some View {
        switch model.page {
        case 0:
            title("Does your watch look like this?")
            say("This is where the moon belongs today. \(sinceFull)")
            say("Same place on your watch? Then there is nothing to do.")
        case 1:
            title("Get it running")
            say("Already running with the right day and time? Go to the next step.")
            line(1, "Leave the crown pushed in. Turn it clockwise a few times to wind the watch.")
            line(2, "Pull the crown out. Turn the hands **forward only**. The day changes each time you pass midnight.")
            line(3, "Stop when the day says **\(m.day)**, then set the time. \(afternoon ? "It is after midday now, so pass 12 noon once first." : "It is morning now, so do not go past 12 noon.")")
            line(4, "Push the crown back in.")
        case 2:
            title("Find the moon pusher")
            say("It is a tiny button set into the **side of the case at 8 o’clock**.")
            say("Press it with the stylus that came with the watch. Each press moves the moon forward **one day**.")
            warning
        case 3:
            title("Bring the full moon to the middle")
            say("Press until the whole round moon stands straight above the small blue hand’s centre, with the same amount of sky on both sides.")
            say("Went past it? Keep pressing. The next moon comes round after about 30 presses.")
            warning
        case 4:
            title(n == 0 ? "No more presses needed" : "Now press \(n) more \(n == 1 ? "time" : "times")")
            if n == 0 { say("Today is full moon, so the middle is exactly right.") } else {
                say("One for each day since the full moon on \(fullDate). Click below each time you press, and the picture shows what your watch should look like.")
                HStack(spacing: 16) {
                    Button(model.pressed < n ? "I pressed once" : "All done") { press() }.buttonStyle(.borderedProminent).controlSize(.large).disabled(model.pressed >= n)
                    Text("\(model.pressed) of \(n)").font(.title2.monospacedDigit()).contentTransition(.numericText())
                    if model.pressed > 0 { Button("Undo") { model.pressed -= 1 }.buttonStyle(.link) }
                }
            }
            warning
        default:
            title("Your moon is set")
            say("It should look like this. If the date is off too, press the pusher at **4 o’clock** until the red tip points to **\(m.dayOfMonth)**. The one at **2 o’clock** changes the month (**\(m.month)**).")
            say("**When you travel:** the moon is the same everywhere, but turning the hands forward past midnight also moves the day, date and moon on by one. Come back here if that happens.")
        }
    }

    private func title(_ s: String) -> some View { Text(s).font(.title.weight(.semibold)).fixedSize(horizontal: false, vertical: true) }
    private func say(_ s: String) -> some View { Text(.init(s)).font(.title3).foregroundStyle(.primary.opacity(0.85)).fixedSize(horizontal: false, vertical: true) }
    private func line(_ i: Int, _ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(i)").font(.title3.monospacedDigit().weight(.semibold)).foregroundStyle(.secondary); say(s) }
    }
    private var afternoon: Bool { Calendar.current.component(.hour, from: model.now) >= 12 }
    private var fullDate: String { model.setting.lastFull.formatted(.dateTime.day().month(.wide)) }
    private var sinceFull: String {
        n == 0 ? "It is full moon." : "The last full moon was on \(fullDate), \(n) \(n == 1 ? "day" : "days") ago."
    }
    @ViewBuilder private var warning: some View {
        if MoonSetting.isSafe(model.now) {
            Label("Never press it between 10 p.m. and 3 a.m.", systemImage: "clock").font(.callout).foregroundStyle(.secondary)
        } else {
            Label("**Not now.** Between 10 p.m. and 3 a.m. the watch is already changing its calendar, and the maker says not to press the pushers. Do this after 3 a.m.", systemImage: "exclamationmark.triangle.fill")
                .font(.callout).padding(12).background(.orange.opacity(0.18), in: .rect(cornerRadius: 10)).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: pictures

    @ViewBuilder private var picture: some View {
        switch model.page {
        case 1: shot("dial", round: false)
        case 2: shot("dial", round: false).padding(18).overlay { pointer }
        case 3: shot("moon0", round: true)
        case 4: shot("moon\(model.pressed)", round: true)
        default: shot("moon\(n)", round: true)
        }
    }
    @ViewBuilder private func shot(_ k: String, round: Bool) -> some View {
        if let i = model.pictures[k] {
            let p = Image(decorative: i, scale: 1).resizable().interpolation(.high).aspectRatio(1, contentMode: .fit)
            if round { p.clipShape(.circle).shadow(color: .black.opacity(0.25), radius: 10, y: 4) } else { p }
        } else { ProgressView() }
    }
    /// An arrow at the 8 o'clock side of the case.
    private var pointer: some View {
        GeometryReader { g in
            let c = g.size.width / 2, a = 240 * Double.pi / 180, r = c * 0.99
            Image(systemName: "arrow.right").font(.system(size: 34, weight: .bold)).foregroundStyle(.white).padding(9)
                .background(Color.accentColor, in: .circle).rotationEffect(.degrees(-30))
                .position(x: c + sin(a) * r, y: c - cos(a) * r)
        }
    }

    // MARK: moving between steps

    private func press() { model.pressed += 1; if model.pressed < n { model.want(model.pressed + 1) } }
    @ViewBuilder private var buttons: some View {
        HStack {
            if model.page > 0 { Button("Back") { model.page -= 1 } }
            Spacer()
            switch model.page {
            case 0:
                Button("It matches") { close() }
                Button("Help me set it") { model.page = 1; model.want(1) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            case 5: Button("Close") { close() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            default: Button("Next") { model.page += 1 }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(model.page == 4 && model.pressed < n)
            }
        }
    }
}

@MainActor final class GuideWindow {
    let model: GuideModel, window: NSWindow
    init(renderer: Renderer, bakery: DispatchQueue) {
        model = GuideModel(renderer: renderer, bakery: bakery)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 500), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Set the moon on your watch"; window.isReleasedWhenClosed = false; window.collectionBehavior = .moveToActiveSpace
        let w = window
        window.contentView = NSHostingView(rootView: GuideView(model: model) { w.close() }); window.center()
    }
    func open() { if !window.isVisible { model.restart() }; NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil) }
}

/// Renders every page to files, without showing a window.
@MainActor func guideTest(_ r: Renderer, at t: Date, to dir: String, dark: Bool) {
    let app = NSApplication.shared; app.setActivationPolicy(.prohibited); app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let g = GuideWindow(renderer: r, bakery: DispatchQueue(label: "guide")); g.model.restart(at: t); let n = g.model.setting.presses
    let shown = min(3, n); g.model.want(shown)
    func settle(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    let limit = Date().addingTimeInterval(40); while g.model.pictures.count < Set([0, n, shown]).count + 1 && Date() < limit { settle(0.1) }
    let v = g.window.contentView!, back = NSView(frame: v.frame); g.window.contentView = back; back.addSubview(v); back.wantsLayer = true
    for p in 0...5 {
        g.model.page = p; g.model.pressed = p == 4 ? shown : 0; settle(0.35)
        let w = Int(back.bounds.width * 2), h = Int(back.bounds.height * 2)
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        app.effectiveAppearance.performAsCurrentDrawingAppearance { c.setFillColor(NSColor.windowBackgroundColor.cgColor) }
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep)
        c.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: w, height: h)); writePNG(c.makeImage()!, "\(dir)/guide\(p).png")
    }
    print("guide: \(n) presses, last full moon \(g.model.setting.lastFull), pictures \(g.model.pictures.count)")
}
