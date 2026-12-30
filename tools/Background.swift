import AppKit
import SwiftUI

struct InstallBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.96, green: 0.95, blue: 1.0), Color(red: 0.85, green: 0.84, blue: 0.96)],
                startPoint: .top, endPoint: .bottom)
            VStack(spacing: 9) {
                Text("Install ThreadDial").font(.system(size: 25, weight: .bold, design: .rounded)).tracking(-0.5)
                Text("Drag ThreadDial to Applications, then open it there.").font(
                    .system(size: 14, weight: .medium)
                ).opacity(0.75)
            }.foregroundStyle(Color(red: 0.14, green: 0.12, blue: 0.24)).position(x: 292, y: 61)
            Path { path in
                path.move(to: CGPoint(x: 252, y: 185))
                path.addLine(to: CGPoint(x: 330, y: 185))
                path.move(to: CGPoint(x: 316, y: 171))
                path.addLine(to: CGPoint(x: 330, y: 185))
                path.addLine(to: CGPoint(x: 316, y: 199))
            }.stroke(
                Color(red: 0.4, green: 0.29, blue: 0.77),
                style: .init(lineWidth: 5, lineCap: .round, lineJoin: .round))
            HStack(spacing: 7) {
                ForEach(0..<6) { i in
                    RoundedRectangle(cornerRadius: 3).fill(
                        [Color.blue, .indigo, .purple, .orange, .mint, .gray][i]
                    )
                    .frame(width: 10, height: 10)
                }
            }.position(x: 292, y: 318)
        }.frame(width: 584, height: 350)
    }
}
@main @MainActor struct DrawBackground {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        for ratio in [1.0, 2.0] {
            let renderer = ImageRenderer(content: InstallBackdrop())
            renderer.scale = ratio
            let data = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
            try data.write(to: URL(fileURLWithPath: ".build/Installer" + (ratio == 1 ? "" : "@2x") + ".png"))
        }
    }
}
