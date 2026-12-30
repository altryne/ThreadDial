import AppKit
import SwiftUI

// A click-through outline marks the row in T3. The panel never becomes key
// or receives a user's typing, and carries no question or answer text.
@MainActor final class MicroOverlay {
    private let selector = MicroOverlay.makeWindow("ThreadDial choice")
    private let hint = MicroOverlay.makeWindow("ThreadDial hint")
    private var follow: Timer?
    private var dismiss: Task<Void, Never>?
    private var current: (any RowHighlight)?

    private static func makeWindow(_ title: String) -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.title = title
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        panel.isReleasedWhenClosed = false
        return panel
    }
    func display(_ selection: (any RowHighlight)?, keepHint: Bool = false) {
        follow?.invalidate()
        follow = nil
        current = selection
        if !keepHint {
            dismiss?.cancel()
            hint.orderOut(nil)
        }
        guard let selection else {
            selector.orderOut(nil)
            return
        }
        let view = NSHostingView(rootView: ChoiceOutline(index: selection.index + 1, count: selection.count))
        view.sizingOptions = []
        selector.contentView = view
        place()
        let loop = Timer(timeInterval: 0.10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        follow = loop
        RunLoop.main.add(loop, forMode: .common)
    }
    private func place() {
        guard let current, let rect = current.visibleRect, let first = NSScreen.screens.first else {
            selector.orderOut(nil)
            return
        }
        let box = NSRect(
            x: rect.minX - 42, y: first.frame.maxY - rect.maxY - 2,
            width: rect.width + 46, height: rect.height + 4)
        if selector.frame != box { selector.setFrame(box, display: true) }
        if !selector.isVisible { selector.orderFrontRegardless() }
    }
    func show(_ message: String) {
        dismiss?.cancel()
        guard let screen = NSScreen.main else { return }
        let view = NSHostingView(
            rootView:
                HStack(spacing: 9) {
                    Image(systemName: "dial.medium").foregroundStyle(Color(rgb: 0xc3adff))
                    Text(message).foregroundStyle(.white).lineLimit(2)
                }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 17).padding(.vertical, 11)
                .background(Color(rgb: 0x292536), in: Capsule()).overlay(Capsule().stroke(.white.opacity(0.18))))
        hint.contentView = view
        var box = CGRect(origin: .zero, size: view.fittingSize)
        box.origin = CGPoint(
            x: screen.visibleFrame.midX - box.width / 2, y: screen.visibleFrame.maxY - box.height - 60)
        hint.setFrame(box, display: true)
        hint.orderFrontRegardless()
        dismiss = Task {
            try? await Task.sleep(nanoseconds: 2_100_000_000)
            if !Task.isCancelled { hint.orderOut(nil) }
        }
    }
}

private struct ChoiceOutline: View {
    let index: Int
    let count: Int
    var body: some View {
        let color = Color(rgb: 0x9657f7)
        HStack(spacing: 3) {
            Text("\(index)/\(count)").font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit().foregroundStyle(.white).minimumScaleFactor(0.65)
                .frame(width: 35, height: 22).background(color, in: Capsule())
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.opacity(0.10))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(color, lineWidth: 2.5))
        }.padding(.leading, 1).padding(.vertical, 1).padding(.trailing, 1)
            .accessibilityLabel("Option \(index) of \(count)")
    }
}
