import SwiftUI

enum LiquidGlassMetrics {
    static let cardCornerRadius: CGFloat = 20
    static let tileCornerRadius: CGFloat = 14
    static let sheetCornerRadius: CGFloat = 28
}

private struct ContentCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct LiquidGlassShapeModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    let shape: S
    let interactive: Bool
    let tint: Color?

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background {
                    shape
                        .fill(Color(.secondarySystemGroupedBackground))
                        .overlay {
                            if let tint {
                                shape.fill(tint.opacity(colorScheme == .dark ? 0.14 : 0.08))
                            }
                        }
                }
                .overlay {
                    shape
                        .strokeBorder(Color(.separator).opacity(0.6), lineWidth: 0.75)
                }
        } else if #available(iOS 26.0, *) {
            let glass: Glass = {
                var base = Glass.regular
                if let tint {
                    base = base.tint(tint)
                }
                if interactive {
                    base = base.interactive()
                }
                return base
            }()
            content
                .glassEffect(glass, in: shape)
        } else {
            content
                .background {
                    shape
                        .fill(.regularMaterial)
                        .overlay {
                            if let tint {
                                shape.fill(tint.opacity(colorScheme == .dark ? 0.14 : 0.10))
                            }
                        }
                }
                .overlay {
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.22 : 0.82),
                                    Color.white.opacity(colorScheme == .dark ? 0.06 : 0.22),
                                    Color.black.opacity(colorScheme == .dark ? 0.28 : 0.06),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.75
                        )
                }
                .shadow(
                    color: colorScheme == .dark ? .clear : Color.black.opacity(0.06),
                    radius: 12,
                    x: 0,
                    y: 4
                )
        }
    }
}

struct LiquidGlassContainer<Content: View>: View {
    private let spacing: CGFloat?
    private let content: Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

struct LiquidGlassPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(reduceMotion ? .none : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct LiquidGlassPrimaryButtonModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glassProminent)
        } else {
            content
                .foregroundStyle(fallbackForegroundColor)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
        }
    }

    private var fallbackForegroundColor: Color {
        guard isEnabled else {
            return .secondary
        }
        return colorScheme == .dark
            ? Color(white: 0.08)
            : .white
    }
}

private struct LiquidGlassSecondaryButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glass)
        } else {
            content
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        }
    }
}

extension View {
    func contentCard(
        cornerRadius: CGFloat = LiquidGlassMetrics.cardCornerRadius
    ) -> some View {
        modifier(ContentCardModifier(cornerRadius: cornerRadius))
    }

    func liquidGlassCapsule(
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(
            LiquidGlassShapeModifier(
                shape: Capsule(),
                interactive: interactive,
                tint: tint
            )
        )
    }

    func liquidGlassCircle(
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(
            LiquidGlassShapeModifier(
                shape: Circle(),
                interactive: interactive,
                tint: tint
            )
        )
    }

    func liquidGlassRounded(
        cornerRadius: CGFloat = LiquidGlassMetrics.cardCornerRadius,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(
            LiquidGlassShapeModifier(
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                interactive: interactive,
                tint: tint
            )
        )
    }

    func liquidGlassPrimary() -> some View {
        modifier(LiquidGlassPrimaryButtonModifier())
    }

    func liquidGlassSecondary() -> some View {
        modifier(LiquidGlassSecondaryButtonModifier())
    }

    @ViewBuilder
    func applyLiquidGlassTabBar() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }

    @ViewBuilder
    func applyNativeSheetChrome() -> some View {
        if #available(iOS 26.0, *) {
            self
        } else {
            presentationCornerRadius(LiquidGlassMetrics.sheetCornerRadius)
        }
    }
}
