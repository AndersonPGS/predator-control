import AppKit
import SwiftUI

/// Small on-screen overlay, like the system volume HUD, shown when the turbo key switches profiles.
@MainActor
final class HUD {
    static let shared = HUD()
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(symbol: String, text: String) {
        let view = NSHostingView(rootView: HUDView(symbol: symbol, text: text))
        let size = NSSize(width: 200, height: 200)
        let p = panel ?? {
            let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.level = .statusBar
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel = p
            return p
        }()
        p.contentView = view
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            p.setFrame(NSRect(x: f.midX - size.width / 2, y: f.minY + f.height * 0.18, width: size.width, height: size.height),
                       display: true)
        }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        p.alphaValue = 1
        p.orderFrontRegardless()
        NSAccessibility.post(element: p, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak p] in
            guard let p else { return }
            if reduceMotion { p.orderOut(nil); return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; p.animator().alphaValue = 0 }) { p.orderOut(nil) }
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: w)
    }
}

private struct HUDView: View {
    let symbol: String
    let text: String
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 64, weight: .regular))
            Text(text).font(.title3.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
        }
        .foregroundStyle(.primary)
        .padding(20)
        .frame(width: 200, height: 200)
        .background(VisualEffect().clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)))
    }
}

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
