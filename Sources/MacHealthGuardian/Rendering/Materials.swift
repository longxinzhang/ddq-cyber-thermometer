import AppKit
import SwiftUI

enum WindowFinish: String, Codable, CaseIterable {
    case automatic = "自动"
    case frost = "磨砂"
    case opaque = "实色"
    var label: String {
        if self == .automatic && WindowMaterialPolicy.supportsGlass { return "玻璃" }
        return rawValue
    }
}

struct WindowMaterialPolicy: Equatable {
    static var supportsGlass: Bool {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }
    let opaque: Bool
    let glass: Bool
    let baseOpacity: Double
    let cardOpacity: Double
    init(finish: WindowFinish, clarity: Double, dark: Bool, reduce: Bool, contrast: Bool) {
        opaque = reduce || contrast || finish == .opaque
        glass = Self.supportsGlass && finish == .automatic && !opaque
        let strength = min(1, max(0, clarity))
        baseOpacity = opaque ? 1 : (dark ? 0.50 : 0.48) - strength * 0.41
        cardOpacity = opaque ? 1 : (dark ? 0.60 : 0.66) - strength * 0.45
    }
}

private struct ClarityKey: EnvironmentKey { static let defaultValue = 0.74 }
private struct FinishKey: EnvironmentKey { static let defaultValue = WindowFinish.frost }
extension EnvironmentValues {
    var windowClarity: Double {
        get { self[ClarityKey.self] }
        set { self[ClarityKey.self] = newValue }
    }
    var windowFinish: WindowFinish {
        get { self[FinishKey.self] }
        set { self[FinishKey.self] = newValue }
    }
}

/// A single compositor-backed blur samples the desktop, never the labels or graphs.
/// The optional clear glass surface sits above the blur and does not receive clicks.
@MainActor
final class NativeBackdrop: NSView {
    let blur = NSVisualEffectView()
    private(set) var glassLayer: NSView?
    private var activeRadius: CGFloat = -1
    override init(frame: NSRect) {
        super.init(frame: frame)
        blur.autoresizingMask = [.width, .height]
        blur.frame = bounds
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.masksToBounds = true
        blur.layer?.cornerCurve = .continuous
        addSubview(blur)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(glass: Bool, radius: CGFloat) {
        if activeRadius == radius && (glassLayer != nil) == glass { return }
        activeRadius = radius
        blur.material = glass ? .sidebar : .popover
        blur.layer?.cornerRadius = radius
        #if compiler(>=6.2)
            if #available(macOS 26.0, *), glass {
                let panel = (glassLayer as? NSGlassEffectView) ?? NSGlassEffectView(frame: bounds)
                panel.autoresizingMask = [.width, .height]
                panel.style = .clear
                panel.cornerRadius = radius
                if glassLayer == nil {
                    let clear = NSView(frame: bounds)
                    clear.autoresizingMask = [.width, .height]
                    panel.contentView = clear
                    addSubview(panel, positioned: .above, relativeTo: blur)
                    glassLayer = panel
                }
                return
            }
        #endif
        glassLayer?.removeFromSuperview()
        glassLayer = nil
    }
}

struct DesktopBlur: NSViewRepresentable {
    let radius: CGFloat
    let glass: Bool
    func makeNSView(context: Context) -> NativeBackdrop {
        let v = NativeBackdrop(frame: .zero)
        v.configure(glass: glass, radius: radius)
        return v
    }
    func updateNSView(_ view: NativeBackdrop, context: Context) {
        view.configure(glass: glass, radius: radius)
    }
}
struct WindowSurface: View {
    var accent: Color = .teal
    var radius: CGFloat = 0
    var insidePopover = false
    @Environment(\.windowFinish) private var finish
    @Environment(\.windowClarity) private var clarity
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let dark = scheme == .dark
        let policy = WindowMaterialPolicy(
            finish: finish, clarity: clarity, dark: dark, reduce: solid, contrast: contrast == .increased)
        let backing =
            dark ? Color(red: 0.085, green: 0.11, blue: 0.145) : Color(red: 0.945, green: 0.96, blue: 0.98)
        ZStack {
            if policy.opaque {
                backing
            } else {
                if !insidePopover { DesktopBlur(radius: radius, glass: policy.glass) }
                backing.opacity(policy.baseOpacity)
                LinearGradient(
                    colors: [accent.opacity(0.065), Color.clear, Color.indigo.opacity(0.04)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }.allowsHitTesting(false)
    }
}

private struct SurfaceStyle: ViewModifier {
    let tint: Color
    let radius: CGFloat
    @Environment(\.windowClarity) private var clarity
    @Environment(\.accessibilityReduceTransparency) private var reduce
    @Environment(\.colorScheme) private var scheme
    @Environment(\.windowFinish) private var finish
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let policy = WindowMaterialPolicy(
            finish: finish, clarity: clarity, dark: dark, reduce: reduce, contrast: contrast == .increased)
        let base = dark ? Color(red: 0.18, green: 0.2, blue: 0.235) : Color.white
        content.background {
            shape.fill(base.opacity(policy.cardOpacity))
                .overlay(
                    shape.fill(
                        LinearGradient(
                            colors: [tint.opacity(0.055), tint.opacity(0.01)], startPoint: .topLeading,
                            endPoint: .bottomTrailing))
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(dark ? 0.18 : 0.9), .primary.opacity(0.065)],
                            startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                )
        }
    }
}

private struct ControlGlass: ViewModifier {
    var radius: CGFloat
    var interactive: Bool
    var tint: Color?
    @Environment(\.windowFinish) private var finish
    @Environment(\.accessibilityReduceTransparency) private var reduce
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduce || finish == .opaque || contrast == .increased {
            content.background(Color(nsColor: .controlBackgroundColor), in: shape).overlay(
                shape.strokeBorder(.primary.opacity(0.18)))
        } else if finish == .frost {
            fallback(content, shape)
        } else {
            #if compiler(>=6.2)
                if #available(macOS 26.0, *) {
                    content.background {
                        Color.clear.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
                    }
                    .overlay(shape.strokeBorder(.white.opacity(0.17), lineWidth: 0.7).allowsHitTesting(false))
                } else {
                    fallback(content, shape)
                }
            #else
                fallback(content, shape)
            #endif
        }
    }
    private func fallback(_ content: Content, _ shape: RoundedRectangle) -> some View {
        // The window already blurs its backdrop. Do not allocate a blur pass per control.
        content.background(Color.primary.opacity(0.065), in: shape)
            .background((tint ?? Color.clear).opacity(0.09), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.7).allowsHitTesting(false))
    }
}

struct TouchStyle: ButtonStyle {
    var glass = false
    var radius: CGFloat = 10
    func makeBody(configuration: Configuration) -> some View {
        TouchBody(configuration: configuration, glass: glass, radius: radius)
    }
    private struct TouchBody: View {
        let configuration: ButtonStyle.Configuration
        let glass: Bool
        let radius: CGFloat
        @State private var over = false
        @Environment(\.accessibilityReduceMotion) private var reduce
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            Group {
                if glass {
                    configuration.label.padding(.horizontal, 10).frame(minHeight: 30).controlGlass(
                        radius: radius, interactive: true)
                } else {
                    configuration.label
                }
            }
            .contentShape(shape)
            .background(
                shape.fill(.primary.opacity(!enabled ? 0 : configuration.isPressed ? 0.11 : over ? 0.065 : 0))
            )
            .scaleEffect(reduce ? 1 : configuration.isPressed ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.55)
            .onHover { over = $0 }
            .animation(reduce ? nil : .easeOut(duration: 0.14), value: over)
            .animation(reduce ? nil : .easeOut(duration: 0.10), value: configuration.isPressed)
        }
    }
}

extension View {
    @ViewBuilder
    func onValueChange<Value: Equatable>(of value: Value, perform action: @escaping (Value) -> Void)
        -> some View
    {
        if #available(macOS 14, *) {
            onChange(of: value) { _, current in action(current) }
        } else {
            onChange(of: value, perform: action)
        }
    }

    func surface(_ color: Color = .clear, radius: CGFloat = 16) -> some View {
        modifier(SurfaceStyle(tint: color, radius: radius))
    }
    func controlGlass(radius: CGFloat = 16, interactive: Bool = false, tint: Color? = nil) -> some View {
        modifier(ControlGlass(radius: radius, interactive: interactive, tint: tint))
    }
    func monitorTheme(_ settings: MonitorSettings) -> some View {
        environment(\.windowFinish, settings.windowFinish)
            .environment(\.windowClarity, settings.windowClarity)
            .preferredColorScheme(settings.scheme)
    }
    func touch(glass: Bool = false, radius: CGFloat = 10) -> some View {
        buttonStyle(TouchStyle(glass: glass, radius: radius))
    }
}

struct Segments<Value: Hashable>: View {
    let entries: [Value]
    @Binding var selected: Value
    let text: (Value) -> String
    @Namespace private var slot
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        HStack(spacing: 2) {
            ForEach(entries, id: \.self) { v in
                Button {
                    selected = v
                } label: {
                    Text(text(v)).font(.system(size: 12, weight: selected == v ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.78).frame(maxWidth: .infinity, minHeight: 25)
                        .padding(.horizontal, 3)
                        .background {
                            if selected == v {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                                    .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "selection", in: slot)
                            }
                        }
                }.touch().accessibilityAddTraits(selected == v ? .isSelected : [])
            }
        }.padding(3).controlGlass(radius: 14)
            .animation(reduce ? nil : .spring(response: 0.28, dampingFraction: 0.86), value: selected)
    }
}
