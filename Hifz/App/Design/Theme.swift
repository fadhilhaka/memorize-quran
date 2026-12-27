import SwiftUI
import QuranCore

extension Color {
    init(_ rgb: RGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1)
    }
}

/// Colors for the current sky. With Increase Contrast on, text goes to pure
/// black or white (Guitar Wiz's lesson: never rely on a tint alone).
struct SkyTheme: Equatable {
    let phase: SkyPhase
    let colors: SkyColors
    let highContrast: Bool

    init(phase: SkyPhase, highContrast: Bool = false) {
        self.phase = phase
        self.colors = SkyPalette.colors(for: phase)
        self.highContrast = highContrast
    }

    var isDark: Bool { colors.text.luminance > 0.5 }
    var top: Color { Color(colors.top) }
    var bottom: Color { Color(colors.bottom) }
    var accent: Color { Color(colors.accent) }
    var text: Color { highContrast ? (isDark ? .white : .black) : Color(colors.text) }
    var secondaryText: Color { text.opacity(highContrast ? 0.9 : 0.72) }
    var colorScheme: ColorScheme { isDark ? .dark : .light }

    var gradient: LinearGradient {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }
}

/// Full-bleed sky that follows the hour, redrawn every minute.
struct SkyBackground: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.everyMinute) { context in
            let theme = SkyTheme(phase: SkyPhase.phase(for: context.date), highContrast: contrast == .increased)
            theme.gradient
                .ignoresSafeArea()
                .animation(reduceMotion ? nil : .easeInOut(duration: 2), value: theme.phase)
        }
    }
}

/// Liquid Glass on iOS 26 and later (as in Moonlitt); a material surface
/// before that, and a solid one when Reduce Transparency is on.
struct GlassSurface<S: Shape>: ViewModifier {
    var shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Color(uiColor: .secondarySystemBackground), in: shape)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}

extension View {
    func glassSurface<S: Shape>(_ shape: S) -> some View {
        modifier(GlassSurface(shape: shape))
    }

    func glassCard(cornerRadius: CGFloat = 24) -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Reads the theme for "now" in any view.
@propertyWrapper
struct CurrentSkyTheme: DynamicProperty {
    @Environment(\.colorSchemeContrast) private var contrast

    init() {}

    var wrappedValue: SkyTheme {
        SkyTheme(phase: SkyPhase.phase(for: Date()), highContrast: contrast == .increased)
    }
}

enum Typography {
    /// Uthmani script needs a proper Quran font. Add the font file to the target,
    /// list it under UIAppFonts and put its PostScript name here; until then the
    /// system Arabic font is used.
    static let quranFontName: String? = nil

    static func arabic(size: CGFloat) -> Font {
        if let name = quranFontName {
            return .custom(name, size: size, relativeTo: .title)
        }
        return .system(size: size, weight: .regular, design: .serif)
    }
}
