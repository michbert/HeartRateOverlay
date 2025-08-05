
import SwiftUI

struct ContentView: View {
    // Use the shared ViewModel injected from AppDelegate to keep overlay and menubar in sync
    @EnvironmentObject private var viewModel: HeartRateViewModel
    
    // User-adjustable scale for the whole overlay (fonts, padding, etc.)
    @State private var overlayScale: CGFloat = 1.0
    @State private var isHovered: Bool = false
    
    // Limits and step for scroll scaling
    private let minScale: CGFloat = 0.6
    private let maxScale: CGFloat = 3.0
    private let scaleStepPerNotch: CGFloat = 0.08
    
    // Base sizes that will be multiplied by overlayScale
    private let baseMinSize = CGSize(width: 360, height: 140)
    private let baseNumberFont: CGFloat = 64
    private let baseLabelFont: CGFloat = 24
    private let baseHSpacing: CGFloat = 8
    private let baseVStackSpacing: CGFloat = 8
    private let basePaddingH: CGFloat = 16
    private let basePaddingV: CGFloat = 12
    
    var body: some View {
        let numberFont = baseNumberFont * overlayScale
        let labelFont = baseLabelFont * overlayScale
        let hSpacing = baseHSpacing * overlayScale
        let vStackSpacing = baseVStackSpacing * overlayScale
        let paddingH = basePaddingH * overlayScale
        let paddingV = basePaddingV * overlayScale
        let minWidth = baseMinSize.width * overlayScale
        let minHeight = baseMinSize.height * overlayScale
        
        VStack(spacing: vStackSpacing) {
            Text(viewModel.connectionState)
                // Make connection info smaller relative to heart rate
                .font(.system(size: 11 * overlayScale, weight: .regular))
                .foregroundColor(.white.opacity(0.9))
            
            HStack(alignment: .firstTextBaseline, spacing: hSpacing) {
                // Heart rate display: show "—" when not connected or when value is 0
                Text(viewModel.displayHeartRateText)
                    .font(.system(size: numberFont, weight: .bold, design: .default))
                    .monospacedDigit()
                    .foregroundColor(.white)
                
                // Rotated "BPM" to the right of the digits, 180° so "B" is at the top
                Text("BPM")
                    .font(.system(size: labelFont, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                    .rotationEffect(.degrees(90))
                    .fixedSize()
                    .offset(y: numberFont * -0.2)
            }
            .accessibilityLabel(Text("\(viewModel.heartRate) beats per minute"))
        }
        .padding(.horizontal, paddingH)
        .padding(.vertical, paddingV)
        .background(Color.black.opacity(0.5))
        .cornerRadius(15 * overlayScale)
        .frame(minWidth: minWidth, minHeight: minHeight)
        // Hover tracking and scroll-wheel scaling (macOS)
        .modifier(HoverAndScrollScaler(
            isHovered: $isHovered,
            onScroll: { delta in
                let direction: CGFloat = delta > 0 ? 1 : -1
                let newScale = (overlayScale + direction * scaleStepPerNotch).clamped(to: minScale...maxScale)
                if newScale != overlayScale {
                    overlayScale = newScale
                }
            }
        ))
    }
}

// Helper gesture to map scroll wheel to scaling
#if os(macOS)
import AppKit

// Modifier that tracks hover and, while hovered, monitors local scroll-wheel events to drive scaling.
private struct HoverAndScrollScaler: ViewModifier {
    @Binding var isHovered: Bool
    let onScroll: (CGFloat) -> Void
    
    func body(content: Content) -> some View {
        content
            .background(MonitoringOverlay(isHovered: $isHovered, onScroll: onScroll))
            .onHover { hovering in
                isHovered = hovering
            }
    }
    
    // Hosting overlay that installs a local event monitor only while hovered
    private struct MonitoringOverlay: NSViewRepresentable {
        @Binding var isHovered: Bool
        let onScroll: (CGFloat) -> Void
        
        func makeNSView(context: Context) -> NSView {
            let v = PassthroughView()
            v.wantsLayer = true
            v.layer?.backgroundColor = NSColor.clear.cgColor
            return v
        }
        
        func updateNSView(_ nsView: NSView, context: Context) {
            // Install/remove the monitor based on hover state
            if isHovered && context.coordinator.monitor == nil {
                context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                    // Only react when the mouse is within our nsView bounds
                    guard let window = nsView.window else { return event }
                    let windowPoint = window.mouseLocationOutsideOfEventStream
                    let viewPoint = nsView.convert(windowPoint, from: nil)
                    if nsView.bounds.contains(viewPoint) {
                        onScroll(event.scrollingDeltaY)
                        // Return event to allow normal propagation as well
                        return nil // consume to avoid accidental parent scrolling
                    }
                    return event
                }
            } else if !isHovered, let monitor = context.coordinator.monitor {
                NSEvent.removeMonitor(monitor)
                context.coordinator.monitor = nil
            }
        }
        
        func makeCoordinator() -> Coordinator {
            Coordinator()
        }
        
        final class Coordinator {
            var monitor: Any?
            deinit {
                if let monitor {
                    NSEvent.removeMonitor(monitor)
                }
            }
        }
        
        // Transparent view that still participates in hit testing to ensure accurate contains()
        final class PassthroughView: NSView {
            override func hitTest(_ point: NSPoint) -> NSView? { self }
        }
    }
}
#else
// Fallback for non-macOS platforms: no-op
private struct HoverAndScrollScaler: ViewModifier {
    @Binding var isHovered: Bool
    let onScroll: (CGFloat) -> Void
    func body(content: Content) -> some View { content }
}
#endif

// Utility clamp

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(HeartRateViewModel())
    }
}
