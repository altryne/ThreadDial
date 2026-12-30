import SwiftUI

/// A scale drawing of the controls. Shared by the setup window and the demo renderer.
/// Coordinates are in a 320-point square so the indicator always lines up with the key.
struct PadArt: View {
    var lights = [0xffb551, 0x619aff, 0x8aafff, 0x86a7ff, 0x65dfb5, 0xa3a8bd]
    var pulse = 0.75
    var dialAngle = 0.0
    var pressed = -1
    var micOn = false
    var voiceOn = false

    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width, size.height) / 320
            ctx.scaleBy(x: scale, y: scale)
            func shape(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path {
                Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous)
            }
            func paint(_ path: Path, _ top: Int, _ bottom: Int, _ outline: Color = .clear) {
                let box = path.boundingRect
                ctx.fill(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [Color(rgb: top), Color(rgb: bottom)]),
                        startPoint: CGPoint(x: box.minX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY))
                )
                ctx.stroke(path, with: .color(outline), lineWidth: 1.3)
            }
            func light(_ path: Path, _ shade: Color, _ power: Double) {
                var glow = ctx
                glow.addFilter(.shadow(color: shade.opacity(power), radius: 12))
                glow.fill(path, with: .color(shade.opacity(power)))
            }
            func circle(_ x: Double, _ y: Double, _ r: Double) -> Path {
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
            }
            func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: Double) {
                var p = Path()
                p.move(to: a)
                p.addLine(to: b)
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            // Translucent shell, gasket and recessed aluminum plate.
            paint(shape(7, 9, 306, 305, 42), 0x9588d5, 0x665993, Color(rgb: 0xb6a9ff))
            paint(shape(7, 5, 306, 303, 42), 0xe1dfff, 0xa492f8, .white.opacity(0.9))
            paint(shape(14, 12, 292, 289, 36), 0xb4b4ed, 0xdbd6ff, .white.opacity(0.7))
            paint(shape(25, 23, 270, 266, 27), 0xaeb2c8, 0x494d60, Color(rgb: 0x636876))
            paint(shape(27, 26, 266, 260, 25), 0xe1e5f0, 0x9b9fb1, .white.opacity(0.7))
            for (x, y) in [(41.0, 40.0), (279, 40), (41, 272), (279, 272)] {
                paint(circle(x, y, 6.5), 0x5b5d6c, 0x171a2a, .white.opacity(0.4))
                ctx.fill(circle(x, y, 3), with: .color(Color(rgb: 0x181829)))
            }
            let symbols = [
                "bolt", "checkmark.circle", "xmark.circle", "arrow.triangle.branch", "mic.fill", "waveform",
            ]
            for (i, col, row, span) in [
                (0, 1, 0, 1), (1, 2, 0, 1), (2, 0, 1, 1), (3, 1, 1, 1), (4, 2, 1, 1), (5, 3, 1, 1),
                (6, 0, 2, 1), (7, 1, 2, 1), (8, 2, 2, 1), (9, 3, 2, 1), (10, 1, 3, 2), (11, 3, 3, 1),
            ] {
                let x = Double(49 + 56 * col)
                let y = Double(44 + 56 * row)
                let w = Double(56 * span - 4)
                let cy = y + (pressed == i ? 3 : 0)
                let tint: Color =
                    i < 6 ? Color(rgb: lights[i]) : (i == 10 ? Color(rgb: 0xff536a) : Color(rgb: 0x41e6bf))
                let lit = i < 6 || i == 10 && micOn || i == 11 && voiceOn
                paint(shape(x - 1, y + 2, w + 2, 54, 13), 0x808397, 0x585b6e)
                paint(
                    shape(x, cy, w, 51, 12), lit ? 0xd2d9ed : 0xffffff, lit ? 0x999cb2 : 0xd9dfe6,
                    .white.opacity(0.75))
                let inner = shape(x + 5, cy + 5, w - 10, 41, 10)
                paint(inner, lit ? 0x818699 : 0xcdd2d9, lit ? 0xb2b6cb : 0xf8fafc, .white.opacity(0.45))
                if lit {
                    let brightness = [0, 1, 2, 3].contains(i) ? 0.47 + pulse * 0.53 : 0.91
                    light(shape(x + 1, cy + 1, w - 2, 49, 12), tint, brightness)
                    ctx.stroke(inner, with: .color(.white.opacity(0.33)), lineWidth: 1.8)
                }
                let mid = CGPoint(x: x + w / 2, y: cy + 25.5)
                if i < 6 {
                    let text = Text("\(i+1)").font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(Color(rgb: 0x15203a).opacity(0.86))
                    ctx.draw(text, at: mid)
                } else {
                    ctx.draw(
                        Text(Image(systemName: symbols[i - 6])).font(.system(size: 17, weight: .medium))
                            .foregroundColor(Color(rgb: 0x151a26)), at: mid)
                }
                if pressed == i {
                    ctx.stroke(shape(x - 2, cy - 2, w + 4, 55, 14), with: .color(.white), lineWidth: 3)
                }
            }
            // Encoder and joystick.
            let dialY = pressed == 12 ? 72.0 : 68.0
            paint(circle(75, 73, 27), 0x777c8a, 0x525863)
            paint(circle(75, dialY, 26), 0xffffff, 0xc1c8d6, .white)
            let a = dialAngle - 0.8
            let start = CGPoint(x: 75 - 23 * cos(a), y: dialY - 23 * sin(a))
            let end = CGPoint(x: 75 + 23 * cos(a), y: dialY + 23 * sin(a))
            line(start, end, Color(rgb: 0x818593), 5)
            line(CGPoint(x: start.x - 1, y: start.y - 2), CGPoint(x: end.x - 1, y: end.y - 2), .white, 3)
            paint(shape(217, 44, 53, 52, 15), 0x8f939e, 0xb1b2c1, .white.opacity(0.4))
            paint(circle(244, 71, 22), 0x171722, 0x323341)
            paint(circle(244, 67, 20), 0x505463, 0x222331, .black.opacity(0.45))
            for n in 0..<4 {
                let b = Double(n) * Double.pi / 2
                line(
                    CGPoint(x: 244 + 9 * cos(b), y: 67 + 9 * sin(b)),
                    CGPoint(x: 244 + 14 * cos(b), y: 67 + 14 * sin(b)), .black.opacity(0.65), 2)
            }
            paint(circle(75, 238, 18), 0x7a7c8b, 0xcaced8, .white.opacity(0.5))
            paint(circle(75, 238, 12), 0x171827, 0x292b39)
            for y in [230.0, 238, 246] {
                ctx.fill(circle(48, y, 2.6), with: .color(y == 238 ? Color(rgb: 0xffefb6) : Color(rgb: 0x676d78)))
            }
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}
