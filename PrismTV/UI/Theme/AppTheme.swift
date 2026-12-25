import SwiftUI

public enum PrismColors {
    // Pure OLED Canvas & Tonal Neutral Containers (Stitch DESIGN.md)
    public static let oledBlack = Color(hex: 0x000000)
    public static let surfaceLowest = Color(hex: 0x08080A)
    public static let surfaceLow = Color(hex: 0x0F0F13)
    public static let surface = Color(hex: 0x16161C)
    public static let surfaceHigh = Color(hex: 0x202028)
    public static let surfaceHighest = Color(hex: 0x2C2C36)

    // Ink & Hierarchy
    public static let textPrimary = Color(hex: 0xF2F2F7)
    public static let textSecondary = Color(hex: 0x9E9EA9)
    public static let textMuted = Color(hex: 0x6E6E78)

    // System & Editorial Accents
    public static let primaryAccent = Color(hex: 0xAAC7FF)
    public static let primaryContainer = Color(hex: 0x3E90FF)
    public static let editorialAmber = Color(hex: 0xFFB691)
    public static let destructiveRed = Color(hex: 0xFFB4AB)

    // Specular Glass Rims & Hairlines
    public static let glassFill = Color(red: 36.0 / 255.0, green: 36.0 / 255.0, blue: 42.0 / 255.0).opacity(0.62)
    public static let reduceTransparencyFill = Color(hex: 0x1C1C22)
    public static let hairline = Color.white.opacity(0.10)
    public static let specularTop = Color.white.opacity(0.16)
    public static let subtleBorder = Color.white.opacity(0.08)
}

public enum PrismSpacing {
    public static let xs: CGFloat = 4
    public static let sm: CGFloat = 8
    public static let md: CGFloat = 12
    public static let lg: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let section: CGFloat = 28
    public static let pageMargin: CGFloat = 16
    public static let bottomTabClearance: CGFloat = 100
}

public enum PrismRadii {
    public static let sm: CGFloat = 8
    public static let regular: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 20
    public static let xl: CGFloat = 28
    public static let pill: CGFloat = 9999
}

public enum PrismTypography {
    public static let displayLarge = Font.system(size: 40, weight: .semibold, design: .default)
    public static let displayMobile = Font.system(size: 28, weight: .semibold, design: .default)
    public static let headlineLarge = Font.system(size: 28, weight: .semibold, design: .default)
    public static let headlineMedium = Font.system(size: 22, weight: .semibold, design: .default)
    public static let titleLarge = Font.system(size: 18, weight: .semibold, design: .default)
    public static let titleMedium = Font.system(size: 15, weight: .medium, design: .default)
    public static let bodyLarge = Font.system(size: 15, weight: .regular, design: .default)
    public static let bodyMedium = Font.system(size: 13, weight: .regular, design: .default)
    public static let labelLarge = Font.system(size: 14, weight: .medium, design: .default)
    public static let labelMedium = Font.system(size: 12, weight: .medium, design: .default)
    public static let labelSmall = Font.system(size: 11, weight: .medium, design: .default)
    public static let monoBadge = Font.system(size: 12, weight: .medium, design: .monospaced)
}

public enum PrismMotion {
    public static let stateChange = Animation.easeOut(duration: 0.12)
    public static let surfaceSpring = Animation.spring(response: 0.26, dampingFraction: 0.92)
    public static let pressSpring = Animation.spring(response: 0.22, dampingFraction: 0.88)
}

// MARK: - Native iOS 26 Liquid Glass Chrome + iOS 17..25 Adaptive Fallback

public struct PrismGlassModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let shape: S
    private let interactive: Bool

    public init(shape: S, interactive: Bool = true) {
        self.shape = shape
        self.interactive = interactive
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(PrismColors.reduceTransparencyFill, in: shape)
                .overlay(
                    shape.strokeBorder(PrismColors.hairline, lineWidth: 0.75)
                )
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(
                        interactive ? .regular.interactive() : .regular,
                        in: shape
                    )
            } else {
                fallbackGlass(content: content)
            }
            #else
            fallbackGlass(content: content)
            #endif
        }
    }

    private func fallbackGlass(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(PrismColors.glassFill)
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [PrismColors.specularTop, PrismColors.subtleBorder],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
    }
}

public extension View {
    func prismGlass<S: InsettableShape>(
        in shape: S = Capsule(),
        interactive: Bool = true
    ) -> some View {
        modifier(PrismGlassModifier(shape: shape, interactive: interactive))
    }

    func prismPressedScale(_ isPressed: Bool, reduceMotion: Bool = false) -> some View {
        scaleEffect(isPressed && !reduceMotion ? 0.965 : 1.0)
            .animation(reduceMotion ? nil : PrismMotion.pressSpring, value: isPressed)
    }
}

public struct PrismGlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    public init(spacing: CGFloat = 10, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

public struct AmbientAuraBackground: View {
    private let tint: Color
    private let topHeight: CGFloat

    public init(tint: Color = PrismColors.primaryContainer, topHeight: CGFloat = 460) {
        self.tint = tint
        self.topHeight = topHeight
    }

    public var body: some View {
        ZStack(alignment: .top) {
            PrismColors.oledBlack
                .ignoresSafeArea()

            RadialGradient(
                colors: [
                    tint.opacity(0.28),
                    tint.opacity(0.10),
                    PrismColors.oledBlack.opacity(0)
                ],
                center: .top,
                startRadius: 20,
                endRadius: topHeight
            )
            .frame(height: topHeight)
            .ignoresSafeArea(edges: .top)
        }
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
