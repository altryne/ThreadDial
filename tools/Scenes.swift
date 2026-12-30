import SwiftUI

// Each movie is a loop made of native SwiftUI frames. The map and setup use the
// app views. The suggested text is a deliberately fictional composer example.
private let ink = Color(rgb: 0x12131c)
private let gray = Color(rgb: 0xb4b6cd)
private let lavender = Color(rgb: 0xc2a6ff)
private func ease(_ t: Double) -> Double {
    let a = min(max(t, 0), 1)
    return a * a * (3 - 2 * a)
}
private func pulse(_ t: Double) -> Double { 0.51 + 0.49 * cos(t * Double.pi * 2) }
private func bounce(_ t: Double) -> Double { sin(max(0, min(1, t)) * Double.pi) }

struct Stage: View {
    let w: Double, h: Double
    var body: some View {
        ZStack {
            Color(rgb: 0x101017)
            RadialGradient(
                colors: [Color(rgb: 0x393056), Color(rgb: 0x211e32), ink], center: .init(x: 0.17, y: 0.45),
                startRadius: 15, endRadius: h * 0.75)
            Canvas { ctx, size in
                for y in stride(from: 14.0, through: size.height, by: 20.0) {
                    for x in stride(from: 12.0, through: size.width, by: 20.0) {
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)),
                            with: .color(.white.opacity(0.08)))
                    }
                }
            }
        }.frame(width: w, height: h)
    }
}

struct KeyWalk: View {
    let t: Double
    let map: NSImage

    private var stage: Int { t < 2.25 ? 0 : t < 5.2 ? 1 : t < 7.35 ? 2 : 3 }
    private var title: String { ["Live threads", "Turn to browse", "Press to open", "Jump to a key"][stage] }
    private var text: String {
        [
            "Blue keys pulse as agents work.\nAmber means a thread needs you.",
            "Preview each thread without\nleaving the current conversation.",
            "Press the dial to open the\nhighlighted thread in T3 Code.",
            "Tap a lit key to go straight\nto its matching thread.",
        ][stage]
    }
    private var dial: Double {
        ease((t - 2.55) / 0.38) * 0.76 + ease((t - 3.85) / 0.38) * 0.76 - ease((t - 8.8) / 1.2) * 1.52
    }
    private var press: Int {
        if (5.62...5.98).contains(t) { return 12 }
        if (7.76...8.08).contains(t) { return 0 }
        if (9.32...9.58).contains(t) { return 1 }
        return -1
    }
    var body: some View {
        ZStack {
            Stage(w: 1056, h: 604)
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    ForEach(0..<4, id: \.self) { idx in
                        Capsule().fill(idx == stage ? lavender : Color.white.opacity(0.19))
                            .frame(width: idx == stage ? 28 : 8, height: 6)
                    }
                }
                Text(title).font(.system(size: 30, weight: .bold, design: .rounded))
                    .tracking(-0.6).foregroundStyle(.white).padding(.top, 14)
                Text(text).font(.system(size: 16, weight: .medium)).foregroundStyle(gray).lineSpacing(4)
                    .multilineTextAlignment(.center).padding(.top, 7).frame(height: 59)
                PadArt(pulse: pulse(t), dialAngle: dial, pressed: press)
                    .frame(width: 300, height: 300).shadow(color: Color.black.opacity(0.38), radius: 12, y: 11)
                    .overlay(alignment: .topLeading) {
                        if stage == 1 || stage == 2 {
                            Circle().stroke(lavender, lineWidth: 3).frame(width: 61, height: 61).offset(
                                x: 40, y: 35)
                        }
                    }
                    .padding(.top, 20)
                HStack(spacing: 17) {
                    ForEach(Array(["Working", "Waiting", "Done"].enumerated()), id: \.offset) { i, name in
                        HStack(spacing: 6) {
                            Circle().fill([Color(rgb: 0x77adff), Color(rgb: 0xffb95f), Color(rgb: 0x69e2b5)][i])
                                .frame(width: 8, height: 8)
                            Text(name).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                        }
                    }
                }.padding(.top, 25)
            }.frame(width: 354).position(x: 178, y: 302)
            Image(nsImage: map).resizable().frame(width: 674, height: 557).position(x: 695, y: 302)
        }.frame(width: 1056, height: 604)
    }
}

struct SuggestionWalk: View {
    let t: Double
    let state: Example
    private var down: Bool { (2.08...2.40).contains(t) || (5.22...5.56).contains(t) }
    private var ripple: Double {
        let start = t < 5.2 ? 2.1 : 5.2
        return ease((t - start) / 0.72)
    }
    var body: some View {
        ZStack {
            Stage(w: 1000, h: 414)
            PadArt(pulse: pulse(t), pressed: down ? 7 : -1)
                .frame(width: 307, height: 307).shadow(color: .black.opacity(0.33), radius: 11, y: 9)
                .overlay(alignment: .topLeading) {
                    ZStack {
                        let glow = Color(rgb: 0x0aa47a)
                        RoundedRectangle(cornerRadius: 12).fill(glow.opacity(down ? 0.48 : 0.06))
                        RoundedRectangle(cornerRadius: 12).stroke(glow, lineWidth: down ? 5 : 3)
                        RoundedRectangle(cornerRadius: 12).stroke(glow.opacity(1 - ripple), lineWidth: 3)
                            .scaleEffect(1 + ripple * 0.82)
                    }.frame(width: 52, height: 52).offset(x: 100, y: 148 + (down ? 3 : 0))
                }
                .position(x: 182, y: 207)
            ExampleView(state: state, cursor: pulse(t)).position(x: 668, y: 207)
        }.frame(width: 1000, height: 414)
    }
}

struct SetupWalk: View {
    let t: Double
    let screenshot: NSImage
    private var stage: Int { t < 2.7 ? 0 : t < 5.4 ? 1 : 2 }
    var body: some View {
        let allow = stage == 2 && t < 8.1
        let phase = t - (t < 8.1 ? Double(stage) * 2.7 : 8.1)
        let tap = bounce((phase - 2.14) / 0.50)
        return ZStack {
            Stage(w: 876, h: 630)
            Image(nsImage: screenshot).resizable().frame(width: 486, height: 580)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.18)))
                .position(x: 603, y: 315)
            VStack(alignment: .leading, spacing: 0) {
                Text(["01 / 03", "02 / 03", "03 / 03"][stage]).foregroundStyle(lavender)
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                Text(
                    [
                        "Connect\nthe pad", "Check\nthe layer",
                        allow ? "Enable\nshortcuts" : "Open the\nthread map",
                    ][stage]
                )
                .font(.system(size: 37, weight: .bold, design: .rounded)).tracking(-0.9)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 16)
                Text(
                    [
                        "Approve ThreadDial in Work Louder’s Input app.",
                        "Confirm the new layer. Your original keys stay available.",
                        allow
                            ? "Allow ThreadDial in System Settings to scroll and use shortcuts."
                            : "Press the dial to see which threads are working.",
                    ][stage]
                )
                .font(.system(size: 19, weight: .medium)).lineSpacing(6).foregroundStyle(gray)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 18)
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { n in
                        Capsule().fill(n <= stage ? lavender : Color.white.opacity(0.18)).frame(
                            width: 72, height: 4)
                    }
                }.padding(.top, 28)
            }.frame(width: 249, alignment: .leading).foregroundStyle(.white).position(x: 171, y: 315)
            let target = allow ? 415.0 : 528.0
            let x = (allow ? 758.0 : 727.0) + 40 * (1 - ease((phase - 0.42) / 1.3))
            let y = target - (allow ? -70 : 124) * (1 - ease((phase - 0.42) / 1.3))
            Circle().stroke(Color.white.opacity(0.96 * tap), lineWidth: 3).frame(
                width: 26 + 42 * tap, height: 26 + 42 * tap
            ).position(x: x, y: y)
            Image(systemName: "cursorarrow").font(.system(size: 27, weight: .medium)).foregroundStyle(.white)
                .shadow(color: .black, radius: 2).shadow(color: .black.opacity(0.55), radius: 1)
                .scaleEffect(1 - 0.18 * tap).position(x: x + 6, y: y + 11)
                .opacity(min(ease(phase / 0.2), 1 - ease((phase - 2.48) / 0.2)))
        }.frame(width: 876, height: 630)
    }
}
