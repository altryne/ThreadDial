import Cocoa

let fm = FileManager.default
let folder = URL(fileURLWithPath: ".build/AppIcon.iconset")
try fm.createDirectory(at: folder, withIntermediateDirectories: true)
extension NSColor {
    convenience init(hex: Int) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
for points in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let size = points * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let m = CGFloat(size) / 1024
        NSGraphicsContext.current?.cgContext.scaleBy(x: m, y: m)
        let panel = NSBezierPath(
            roundedRect: NSRect(x: 77, y: 77, width: 870, height: 870), xRadius: 204, yRadius: 204)
        NSGradient(starting: NSColor(hex: 0x42396b), ending: NSColor(hex: 0x171722))!.draw(in: panel, angle: -80)
        NSColor(hex: 0x574e7a).setStroke()
        panel.lineWidth = 4
        panel.stroke()
        let colors = [0x6c9cff, 0xae96ff, 0x377fff, 0x9674ff, 0x43dab0, 0xffb255]
        for (index, p) in [(350, 526), (526, 526), (174, 350), (350, 350), (526, 350), (702, 350)].enumerated() {
            let key = NSBezierPath(
                roundedRect: NSRect(x: p.0, y: p.1, width: 148, height: 148), xRadius: 41, yRadius: 41)
            NSColor(hex: colors[index]).setFill()
            key.fill()
            NSColor.white.withAlphaComponent(0.20).setStroke()
            key.lineWidth = 4
            key.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
