import AppKit
import SwiftUI

enum VBeepGlassVariant {
    case regular
    case clear
}

struct GlassContainer<Content: View>: View {
    let spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    init(
        spacing: CGFloat? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

private struct VBeepGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let shape: S
    let variant: VBeepGlassVariant
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !reduceTransparency {
            content.glassEffect(resolvedGlass, in: shape)
        } else {
            fallbackSurface(for: content)
        }
        #else
        fallbackSurface(for: content)
        #endif
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    private var resolvedGlass: Glass {
        var glass: Glass = variant == .regular ? .regular : .clear
        if let tint {
            glass = glass.tint(tint)
        }
        if interactive {
            glass = glass.interactive()
        }
        return glass
    }
    #endif

    @ViewBuilder
    private func fallbackSurface(for content: Content) -> some View {
        if reduceTransparency {
            content
                .background(
                    Color(nsColor: .controlBackgroundColor),
                    in: shape
                )
                .overlay {
                    shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.75)
                }
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(
                            variant == .regular
                                ? AnyShapeStyle(.regularMaterial)
                                : AnyShapeStyle(.ultraThinMaterial)
                        )
                        if let tint {
                            shape.fill(tint.opacity(0.45))
                        }
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(0.28),
                                .white.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                }
        }
    }
}

private struct VBeepGlassButtonModifier: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else {
            fallbackButton(for: content)
        }
        #else
        fallbackButton(for: content)
        #endif
    }

    @ViewBuilder
    private func fallbackButton(for content: Content) -> some View {
        if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

private struct VBeepPopoverBackdropModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !reduceTransparency {
            content.background(.clear)
        } else if reduceTransparency {
            content.background(Color(nsColor: .windowBackgroundColor))
        } else {
            content.background(.ultraThinMaterial)
        }
        #else
        if reduceTransparency {
            content.background(Color(nsColor: .windowBackgroundColor))
        } else {
            content.background(.ultraThinMaterial)
        }
        #endif
    }
}

#if compiler(>=6.2)
@available(macOS 26.0, *)
private struct NativeWindowGlassView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        return view
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {}
}
#endif

private struct LegacyWindowMaterialView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct VBeepWindowBackdropModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.background {
            backdropView
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var backdropView: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                NativeWindowGlassView()
            } else {
                LegacyWindowMaterialView()
            }
            #else
            LegacyWindowMaterialView()
            #endif
        }
    }
}

extension View {
    func vbeepGlassSurface<S: InsettableShape>(
        in shape: S,
        variant: VBeepGlassVariant = .regular,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(
            VBeepGlassSurfaceModifier(
                shape: shape,
                variant: variant,
                tint: tint,
                interactive: interactive
            )
        )
    }

    func vbeepGlassButton(prominent: Bool = false) -> some View {
        modifier(VBeepGlassButtonModifier(prominent: prominent))
    }

    func vbeepPopoverBackdrop() -> some View {
        modifier(VBeepPopoverBackdropModifier())
    }

    func vbeepWindowBackdrop() -> some View {
        modifier(VBeepWindowBackdropModifier())
    }
}
