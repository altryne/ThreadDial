import AppKit
import SwiftUI

@main @MainActor struct Frames {
    static let dir = URL(fileURLWithPath: ".build/media", isDirectory: true)
    static func write<V: View>(_ v: V, _ name: String, scale: CGFloat = 1) throws {
        let renderer = ImageRenderer(content: v.environment(\.colorScheme, .dark))
        renderer.scale = scale
        guard let cg = renderer.cgImage,
            let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        else {
            throw MicroError("Frame failed to render")
        }
        try data.write(to: dir.appendingPathComponent(name + ".png"))
    }
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let m = SetupModel()
        m.inputAvailable = true
        m.hostAvailable = true
        m.access = false
        m.atLogin = false
        m.plan = LayerPlan(
            device: MicroDevice(id: 1, serial: "sample", profile: 0, active: 1, usb: true),
            pairing: Pairing(serial: "sample", profile: 0, layer: 2, original: 1),
            adding: true, keymap: Data(), smartActions: Data())
        for step in [SetupModel.Page.connect, .review, .finish] {
            m.page = step
            try write(SetupView(model: m), "step\(step.rawValue)")
        }
        m.access = true
        try write(SetupView(model: m), "step4")
        let demo = Controller.sample()
        let welcome = (1...4).map { NSImage(contentsOf: dir.appendingPathComponent("step\($0).png"))! }
        var maps = [NSImage]()
        for state in ["", "next", "next", "map", "thread.1", "thread.2"] {
            if !state.isEmpty { demo.simulate("threaddial." + state) }
            demo.note = nil
            let name = "map\(maps.count)"
            try write(MicroMap(model: demo, menu: {}), name)
            maps.append(NSImage(contentsOf: dir.appendingPathComponent(name + ".png"))!)
        }
        var example = Example.suggestion
        for (group, count) in [("switch", 100), ("suggestion", 80), ("setup", 108)] {
            let frames = dir.appendingPathComponent(group)
            try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
            for i in 0..<count {
                try autoreleasepool {
                    let t = Double(i) / 10
                    let file = String(format: "%@/%03d", group, i)
                    switch group {
                    case "switch":
                        let stage = [27, 40, 58, 79, 94].filter { i >= $0 }.count
                        try write(KeyWalk(t: t, map: maps[stage]), file)
                    case "setup":
                        try write(SetupWalk(t: t, screenshot: welcome[i / 27]), file)
                    default:
                        if [23, 55, 77].contains(i) { example.advance() }
                        try write(SuggestionWalk(t: t, state: example), file)
                    }
                }
            }
            print("Rendered", group, count)
        }
    }
}
